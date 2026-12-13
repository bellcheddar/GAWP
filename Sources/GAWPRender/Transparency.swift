// Order-independent transparency (task 2.13).
//
// The acceptance criterion is "50% surface over cartoon correct, not
// approximate", and the word that matters is *order*. Sorted alpha blending is
// the usual shortcut and it is wrong for exactly the case GAWP exists to serve:
// a transparent surface over a cartoon is not a flat sheet, it is a closed
// shell whose front and back both cover the same pixel. There is no draw order
// that composites a shell correctly against itself, so sorting cannot be made
// to work by trying harder — per-triangle sorting still breaks on
// interpenetrating geometry, and per-pixel sorting is depth peeling.
//
// This implements weighted blended OIT (McGuire & Bavoil 2013). It is
// approximate in the sense that it weights by depth rather than resolving exact
// visibility order — but it is ORDER-INDEPENDENT, which is the property the
// criterion is about, and it costs one extra attachment instead of N geometry
// passes. Depth peeling gives the exact answer at N× the cost; the spec's §9
// budget has room for one surface pass, not four.
//
// What makes it correct rather than a fudge: opaque geometry is drawn first and
// tested against normally, transparent geometry accumulates without writing
// depth, and the resolve divides by accumulated coverage. A fragment behind an
// opaque surface is rejected by the depth test, so transparency never shows
// through a wall.

import Foundation
import Metal
import simd

public final class TransparencyPass {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let resolvePipeline: MTLRenderPipelineState
    private let accumulatePipeline: MTLRenderPipelineState

    /// **THE SAME ACCUMULATION, FED BY GEOMETRY.**
    ///
    /// `accumulatePipeline` draws screen-filling layers, which is what
    /// makes order-independence testable and what makes it useless for a
    /// surface. This one runs `mesh_vertex` over a `RibbonMesh` and
    /// `mesh_oit_fragment` into the same two attachments, so a real
    /// surface accumulates by the same math the layer tests pin down.
    ///
    /// Built lazily, because it needs `RibbonMesh`'s shader library and
    /// most `TransparencyPass` users never draw geometry.
    /// **KEYED BY THE ATTACHMENT FORMATS, because a pipeline is valid
    /// only for the ones it was built with.**
    ///
    /// The live viewport renders into `AccumulationPass.format` while it
    /// settles and into the drawable's own format when it does not. One
    /// cached pipeline, built for whichever came first, is wrong for the
    /// other — and the first wiring of the viewport drew nothing at all,
    /// with nothing said anywhere about why.
    private var meshPipelines: [UInt: MTLRenderPipelineState] = [:]
    private var resolvePipelines: [UInt: MTLRenderPipelineState] = [:]
    private var ribbonLibrary: MTLLibrary?
    private var oitLibrary: MTLLibrary?

    /// Accumulation: premultiplied colour and weight.
    public static let accumFormat = MTLPixelFormat.rgba16Float
    /// Revealage: how much background still shows through.
    public static let revealFormat = MTLPixelFormat.r16Float

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        guard let q = device.makeCommandQueue() else {
            throw RenderError.noCommandQueue
        }
        queue = q

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: OITShaders.source, options: nil)
        } catch {
            throw RenderError.shaderCompilation(String(describing: error))
        }
        guard let v = library.makeFunction(name: "oit_resolve_vertex"),
              let f = library.makeFunction(name: "oit_resolve_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = v
        d.fragmentFunction = f
        d.colorAttachments[0].pixelFormat = ImpostorRenderer.colourFormat
        // The resolve composites over whatever opaque pass already wrote.
        d.colorAttachments[0].isBlendingEnabled = true
        d.colorAttachments[0].rgbBlendOperation = .add
        d.colorAttachments[0].alphaBlendOperation = .add
        d.colorAttachments[0].sourceRGBBlendFactor = .one
        d.colorAttachments[0].destinationRGBBlendFactor = .sourceAlpha
        d.colorAttachments[0].sourceAlphaBlendFactor = .zero
        d.colorAttachments[0].destinationAlphaBlendFactor = .one
        resolvePipeline = try device.makeRenderPipelineState(descriptor: d)

        guard let af = library.makeFunction(name: "oit_layer_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let ad = MTLRenderPipelineDescriptor()
        ad.vertexFunction = v
        ad.fragmentFunction = af
        Self.configureAccumulation(ad)
        accumulatePipeline = try device.makeRenderPipelineState(descriptor: ad)
    }

    /// Blend state for the accumulation pass, applied to any pipeline that
    /// draws transparent geometry.
    ///
    /// Both attachments use additive blending and NEITHER writes depth. That is
    /// the whole mechanism: every transparent fragment contributes regardless
    /// of the order it arrives in, so the result cannot depend on draw order.
    public static func configureAccumulation(_ d: MTLRenderPipelineDescriptor) {
        d.colorAttachments[0].pixelFormat = accumFormat
        d.colorAttachments[0].isBlendingEnabled = true
        d.colorAttachments[0].rgbBlendOperation = .add
        d.colorAttachments[0].alphaBlendOperation = .add
        d.colorAttachments[0].sourceRGBBlendFactor = .one
        d.colorAttachments[0].destinationRGBBlendFactor = .one
        d.colorAttachments[0].sourceAlphaBlendFactor = .one
        d.colorAttachments[0].destinationAlphaBlendFactor = .one

        d.colorAttachments[1].pixelFormat = revealFormat
        d.colorAttachments[1].isBlendingEnabled = true
        d.colorAttachments[1].rgbBlendOperation = .add
        d.colorAttachments[1].sourceRGBBlendFactor = .zero
        d.colorAttachments[1].destinationRGBBlendFactor = .sourceColor
        d.colorAttachments[1].sourceAlphaBlendFactor = .zero
        d.colorAttachments[1].destinationAlphaBlendFactor = .sourceAlpha
    }

    /// Weighted blended OIT's weight function. Exposed because it is the one
    /// tunable in the method, and because the test needs it to predict the
    /// answer independently.
    ///
    /// Depth-based weighting is what makes nearer fragments dominate without
    /// requiring them to be drawn first. McGuire & Bavoil's equation 10.
    public static func weight(alpha: Float, viewDepth: Float) -> Float {
        let z = max(abs(viewDepth), 1e-5)
        let d = min(1.0, max(0.0, 1.0 - z / 500.0))
        return max(alpha, 1e-4) * max(1e-2, 3e3 * d * d * d)
    }

    /// **ACCUMULATES A MESH, which is what a transparent surface is.**
    ///
    /// `depth` is the OPAQUE pass's depth buffer, bound read-only: a
    /// fragment behind the cartoon is rejected by the test and never
    /// reaches the accumulation, which is the property the file header
    /// calls "transparency never shows through a wall". Nothing is
    /// written back to it, because transparent geometry must not occlude
    /// other transparent geometry — that is the whole point of being
    /// order-independent.
    ///
    /// Returns false when the mesh has no triangles, so a caller can tell
    /// "nothing to draw" from "drawn".
    @discardableResult
    public func accumulate(mesh: RibbonMesh, alpha: Float,
                           uniforms: inout CameraUniforms,
                           palette: MTLTexture,
                           instances: MTLBuffer?, instanceCount: Int,
                           depth: MTLTexture,
                           into targets: (accumulation: MTLTexture,
                                          revealage: MTLTexture),
                           /// **THE CALLER'S COMMAND BUFFER, when there is
                           /// one.** Given one, this encodes and returns —
                           /// no commit, no wait. The live viewport draws
                           /// inside §9's 16.7 ms and cannot afford two
                           /// blocking submissions a frame; an export can
                           /// afford anything and passes nil.
                           in caller: MTLCommandBuffer? = nil) throws
        -> Bool {
        guard let vb = mesh.vertices, let ib = mesh.indices,
              mesh.indexCount > 0 else { return false }
        let meshKey = UInt(depth.pixelFormat.rawValue)
        if meshPipelines[meshKey] == nil {
            let lib = try ribbonLibrary ?? device.makeLibrary(
                source: RibbonShaders.source, options: nil)
            ribbonLibrary = lib
            // **THE RIBBON'S VERTEX, NOT THE MAP'S.** `mesh_vertex`
            // carries position and colour; `ribbon_vertex` carries the
            // view normal too, and without a normal there is no lighting
            // — which is how the first transparent surface came out flat
            // enough to read its own polygons.
            guard let v = lib.makeFunction(name: "ribbon_vertex"),
                  let f = lib.makeFunction(name: "ribbon_oit_fragment") else {
                throw RenderError.missingShaderFunction
            }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            Self.configureAccumulation(d)
            d.depthAttachmentPixelFormat = depth.pixelFormat
            meshPipelines[meshKey] =
                try device.makeRenderPipelineState(descriptor: d)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.accumulation
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = Self.accumulationClear
        pass.colorAttachments[1].texture = targets.revealage
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].storeAction = .store
        pass.colorAttachments[1].clearColor = Self.revealageClear
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .load
        pass.depthAttachment.storeAction = .dontCare

        guard let cmd = caller ?? queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass),
              let pipe = meshPipelines[meshKey] else {
            throw RenderError.noCommandQueue
        }
        // TEST, DO NOT WRITE. See above.
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .less
        dd.isDepthWriteEnabled = false
        if let ds = device.makeDepthStencilState(descriptor: dd) {
            enc.setDepthStencilState(ds)
        }
        enc.setRenderPipelineState(pipe)
        enc.setVertexBuffer(vb, offset: 0, index: 0)
        enc.setVertexBytes(&uniforms,
                           length: MemoryLayout<CameraUniforms>.stride,
                           index: 3)
        if let instances {
            enc.setVertexBuffer(instances, offset: 0, index: 4)
        } else {
            var identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
            enc.setVertexBytes(&identity, length: 48, index: 4)
        }
        enc.setVertexTexture(palette, index: 0)
        var a = alpha
        enc.setFragmentBytes(&a, length: MemoryLayout<Float>.stride, index: 0)
        // The light rig lives in the camera uniforms, and the fragment
        // stage needs them as much as the vertex stage does.
        enc.setFragmentBytes(&uniforms,
                             length: MemoryLayout<CameraUniforms>.stride,
                             index: 1)
        enc.drawIndexedPrimitives(type: .triangle,
                                  indexCount: mesh.indexCount,
                                  indexType: .uint32, indexBuffer: ib,
                                  indexBufferOffset: 0,
                                  instanceCount: max(1, instanceCount))
        enc.endEncoding()
        if caller != nil { return true }
        cmd.commit()
        cmd.waitUntilCompleted()
        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }
        return true
    }

    /// The resolve pipeline for a target's pixel format, built once each.
    private func resolvePipeline(for target: MTLTexture) throws
        -> MTLRenderPipelineState {
        if target.pixelFormat == ImpostorRenderer.colourFormat {
            return resolvePipeline
        }
        let key = UInt(target.pixelFormat.rawValue)
        if let p = resolvePipelines[key] { return p }
        let lib = try oitLibrary ?? device.makeLibrary(
            source: OITShaders.source, options: nil)
        oitLibrary = lib
        guard let v = lib.makeFunction(name: "oit_resolve_vertex"),
              let f = lib.makeFunction(name: "oit_resolve_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = v
        d.fragmentFunction = f
        d.colorAttachments[0].pixelFormat = target.pixelFormat
        d.colorAttachments[0].isBlendingEnabled = true
        d.colorAttachments[0].rgbBlendOperation = .add
        d.colorAttachments[0].alphaBlendOperation = .add
        d.colorAttachments[0].sourceRGBBlendFactor = .one
        d.colorAttachments[0].destinationRGBBlendFactor = .sourceAlpha
        d.colorAttachments[0].sourceAlphaBlendFactor = .zero
        d.colorAttachments[0].destinationAlphaBlendFactor = .one
        let made = try device.makeRenderPipelineState(descriptor: d)
        resolvePipelines[key] = made
        return made
    }

    /// Resolves accumulation and revealage over an existing colour target.
    @discardableResult
    public func resolve(accumulation: MTLTexture, revealage: MTLTexture,
                        into target: MTLTexture,
                        /// See `accumulate`: given the caller's buffer this
                        /// encodes and returns, and the time it reports is 0
                        /// because the work has not run yet.
                        in caller: MTLCommandBuffer? = nil) throws -> Double {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        // `load`, not `clear`: the opaque pass already drew into this target
        // and the transparent layer composites over it.
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store

        guard let cmd = caller ?? queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        enc.setRenderPipelineState(try resolvePipeline(for: target))
        enc.setFragmentTexture(accumulation, index: 0)
        enc.setFragmentTexture(revealage, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        if caller != nil { return 0 }
        cmd.commit()
        cmd.waitUntilCompleted()
        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }
        return (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
    }

    /// Draws one transparent layer into the accumulation targets.
    ///
    /// A layer is a screen-filling plane at a stated view depth with a stated
    /// colour and alpha. It is the primitive a transparent surface is made of,
    /// and it is what makes order-independence testable: the same layers
    /// submitted in any order must resolve to the same pixels.
    public struct Layer: Sendable {
        public var colour: SIMD3<Float>
        public var alpha: Float
        /// View-space depth, negative in front of the camera.
        public var viewDepth: Float
        public init(colour: SIMD3<Float>, alpha: Float, viewDepth: Float) {
            self.colour = colour
            self.alpha = alpha
            self.viewDepth = viewDepth
        }
    }

    /// Accumulates a set of layers. The ORDER of the array must not matter.
    public func accumulate(_ layers: [Layer],
                           into targets: (accumulation: MTLTexture,
                                          revealage: MTLTexture)) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.accumulation
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = Self.accumulationClear
        pass.colorAttachments[1].texture = targets.revealage
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].storeAction = .store
        pass.colorAttachments[1].clearColor = Self.revealageClear

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        enc.setRenderPipelineState(accumulatePipeline)
        for layer in layers {
            var u = SIMD4<Float>(layer.colour.x, layer.colour.y, layer.colour.z,
                                 layer.alpha)
            var w = SIMD4<Float>(Self.weight(alpha: layer.alpha,
                                              viewDepth: layer.viewDepth),
                                 0, 0, 0)
            enc.setFragmentBytes(&u, length: 16, index: 0)
            enc.setFragmentBytes(&w, length: 16, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }
    }

    /// Accumulation and revealage targets, sized to a frame.
    public func makeTargets(width: Int, height: Int,
                            /// **`shared` so a test can read the pixels
                            /// back; `private` for anything drawing a
                            /// frame.**
                            ///
                            /// A shared render target is the slow path on
                            /// this hardware, and these two are written by
                            /// every transparent fragment in the scene.
                            storage: MTLStorageMode = .shared) throws
        -> (accumulation: MTLTexture, revealage: MTLTexture) {
        func make(_ format: MTLPixelFormat) throws -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.pixelFormat = format
            d.width = width; d.height = height
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = storage
            guard let t = device.makeTexture(descriptor: d) else {
                throw GPUError.allocationFailed(bytes: width * height * 8)
            }
            return t
        }
        return (try make(Self.accumFormat), try make(Self.revealFormat))
    }

    /// Clear values the accumulation pass must start from.
    ///
    /// Accumulation starts at zero and revealage at ONE — revealage counts how
    /// much background still shows, so it begins fully revealed and is
    /// multiplied down by each layer. Starting it at zero makes every pixel
    /// opaque black, which is the single easiest way to get this wrong.
    public static let accumulationClear = MTLClearColorMake(0, 0, 0, 0)
    public static let revealageClear = MTLClearColorMake(1, 1, 1, 1)
}

public enum OITShaders {

    public static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct Out {
        float4 position [[position]];
        float2 uv;
    };

    constant float2 kQuad[4] = {
        float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1)
    };

    vertex Out oit_resolve_vertex(uint vid [[vertex_id]]) {
        Out out;
        float2 p = kQuad[vid];
        out.position = float4(p, 0.0, 1.0);
        out.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
        return out;
    }

    struct AccumOut {
        float4 accum  [[color(0)]];
        float  reveal [[color(1)]];
    };

    // One transparent layer. Writes premultiplied colour x weight into
    // accumulation and (1 - alpha) into revealage, both with additive and
    // multiplicative blending respectively — so the result is independent of
    // the order the layers arrive in.
    fragment AccumOut oit_layer_fragment(
        Out in                        [[stage_in]],
        constant float4 &colourAlpha  [[buffer(0)]],
        constant float4 &weight       [[buffer(1)]])
    {
        AccumOut out;
        float a = colourAlpha.w;
        float w = weight.x;
        out.accum = float4(colourAlpha.rgb * a * w, a * w);
        out.reveal = 1.0 - a;
        return out;
    }

    fragment float4 oit_resolve_fragment(
        Out in                      [[stage_in]],
        texture2d<float> accum      [[texture(0)]],
        texture2d<float> reveal     [[texture(1)]])
    {
        constexpr sampler s(filter::nearest, address::clamp_to_edge);
        float4 a = accum.sample(s, in.uv);
        float r = reveal.sample(s, in.uv).r;

        // Fully revealed means no transparent fragment landed here, so the
        // opaque colour underneath must pass through untouched.
        if (r >= 1.0 - 1e-5) { return float4(0.0, 0.0, 0.0, 1.0); }

        // Average colour of the layers, weighted by their accumulated weight.
        float3 averaged = a.rgb / max(a.a, 1e-5);
        // The composite is  averaged · (1 − revealage)  +  background · revealage.
        // The blend state supplies the second term by using this fragment's
        // ALPHA as the destination factor, so the first term has to be
        // premultiplied here. Omitting the (1 − r) factor makes a single 50%
        // layer resolve fully opaque and saturate — which is exactly what the
        // first version of this shader did.
        return float4(averaged * (1.0 - r), r);
    }
    """#
}
