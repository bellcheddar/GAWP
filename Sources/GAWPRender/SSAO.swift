// Screen-space ambient occlusion and dynamic resolution (task 2.12).
//
// `RENDERER.md` §9 budgets SSAO at ~1.0 ms of the 8.3 ms frame. It earns that
// because ambient occlusion is what makes a protein's shape readable — the
// grooves, the pockets, the interface between two chains. `STYLE.md` names
// `clay` (AO only, no specular) as the best material for reading shape
// precisely because of this, and observes that almost nobody knows to build it
// by hand.
//
// The pass reads only the depth buffer the main pass already wrote. No normal
// buffer, no second geometry pass: normals are reconstructed from depth
// derivatives, which costs four extra taps and avoids a whole G-buffer
// attachment. For impostor spheres that reconstruction is exact enough, because
// the depth surface IS the sphere surface — there is no interpolated geometry
// to disagree with.
//
// Dynamic resolution is in the same file because it is the same lever: §12
// wants 0.7x while the camera moves and full resolution once it settles, and
// the thing that makes that invisible is that AO is the blurriest term in the
// frame. Scaling it down is the cheapest quality to give up.

import Foundation
import Metal
import simd

/// How large the render target should be right now (`RENDERER.md` task 2.12).
public struct ResolutionPolicy: Sendable, Equatable {
    /// Scale applied while the camera is moving.
    public var interactiveScale: Float
    /// Scale once it has settled.
    public var settledScale: Float
    /// How long after the last camera change to consider the view settled.
    public var settleDelay: TimeInterval

    public static let `default` = ResolutionPolicy(
        interactiveScale: 0.7, settledScale: 1.0, settleDelay: 0.15)

    public init(interactiveScale: Float, settledScale: Float,
                settleDelay: TimeInterval) {
        self.interactiveScale = interactiveScale
        self.settledScale = settledScale
        self.settleDelay = settleDelay
    }

    public func scale(interacting: Bool) -> Float {
        interacting ? interactiveScale : settledScale
    }

    /// Target pixel dimensions, rounded to even numbers so a half-resolution
    /// pass divides cleanly and no half-pixel offset creeps in.
    public func dimensions(width: Int, height: Int, interacting: Bool)
        -> (width: Int, height: Int) {
        let s = scale(interacting: interacting)
        func even(_ v: Int) -> Int { max(2, (v / 2) * 2) }
        return (even(Int((Float(width) * s).rounded())),
                even(Int((Float(height) * s).rounded())))
    }

    /// Dropping to 0.7x in each axis is roughly half the pixels, which is why
    /// 0.7 and not 0.5: half the cost for a change most people cannot see while
    /// the view is moving.
    public func pixelFraction(interacting: Bool) -> Float {
        let s = scale(interacting: interacting)
        return s * s
    }
}

public final class SSAOPass {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState

    /// Radius in Å. A protein's grooves are a few Ångström across, so a radius
    /// tuned for architectural scenes (metres) washes them out entirely.
    public var radius: Float = 4.0
    /// Strength of the darkening, 0–1.
    public var intensity: Float = 0.85
    /// Raw SSAO is noisy at any affordable sample count, so the standard
    /// completion is a depth-aware blur. §9 budgets 1.0 ms for the whole term
    /// and the raw pass measured 0.15 ms at 12 samples, so the headroom is
    /// spent on quality rather than banked: more samples plus a blur.
    public var sampleCount: Int = 24
    /// Blur radius in pixels. Depth-aware, so it does not bleed occlusion
    /// across a silhouette and halo the edge of every atom.
    public var blurRadius: Int = 2
    public var blurEnabled = true

    public static let outputFormat = MTLPixelFormat.r8Unorm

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
            library = try device.makeLibrary(source: SSAOShaders.source, options: nil)
        } catch {
            throw RenderError.shaderCompilation(String(describing: error))
        }
        guard let v = library.makeFunction(name: "ssao_vertex"),
              let f = library.makeFunction(name: "ssao_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = v
        d.fragmentFunction = f
        d.colorAttachments[0].pixelFormat = Self.outputFormat
        pipeline = try device.makeRenderPipelineState(descriptor: d)

        guard let bf = library.makeFunction(name: "ssao_blur_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let bd = MTLRenderPipelineDescriptor()
        bd.vertexFunction = v
        bd.fragmentFunction = bf
        bd.colorAttachments[0].pixelFormat = Self.outputFormat
        blurPipeline = try device.makeRenderPipelineState(descriptor: bd)
    }

    public struct Uniforms {
        var inverseProjection: simd_float4x4
        var projection: simd_float4x4
        /// (radius, intensity, sampleCount, aspect)
        var params: SIMD4<Float>
        /// (blurRadius, 0, 0, 0)
        var blur: SIMD4<Float>
        /// (width, height, 1/width, 1/height)
        var viewport: SIMD4<Float>
    }

    /// Runs the pass over a depth texture and returns the occlusion texture.
    /// `readBack` fills `occlusion` for tests; a real frame leaves it on the GPU.
    @discardableResult
    public func run(depth: MTLTexture, camera: Camera,
                    into output: MTLTexture? = nil,
                    readBack: inout [UInt8]?) throws -> (texture: MTLTexture,
                                                         milliseconds: Double) {
        let width = depth.width, height = depth.height
        let target: MTLTexture
        if let output { target = output } else {
            let d = MTLTextureDescriptor()
            d.pixelFormat = Self.outputFormat
            d.width = width; d.height = height
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let t = device.makeTexture(descriptor: d) else {
                throw GPUError.allocationFailed(bytes: width * height)
            }
            target = t
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        // Cleared to white: unoccluded. A cleared-to-black AO buffer that fails
        // to run would darken the whole frame, which looks like a lighting bug
        // rather than a missing pass.
        pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 1, 1, 1)

        let aspect = Float(width) / Float(max(height, 1))
        let projection = camera.projectionMatrix(aspect: aspect)
        var uniforms = Uniforms(
            inverseProjection: projection.inverse,
            projection: projection,
            params: SIMD4(radius, intensity, Float(sampleCount), aspect),
            blur: SIMD4(Float(blurRadius), 0, 0, 0),
            viewport: SIMD4(Float(width), Float(height),
                            1 / Float(width), 1 / Float(height)))

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(depth, index: 0)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride,
                             index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()

        // The blur reads the raw pass's result, so it needs a second target
        // and the final answer ends up back in `target`.
        var finalTexture = target
        if blurEnabled, blurRadius > 0 {
            let bd = MTLTextureDescriptor()
            bd.pixelFormat = Self.outputFormat
            bd.width = width; bd.height = height
            bd.usage = [.renderTarget, .shaderRead]
            bd.storageMode = .shared
            guard let blurred = device.makeTexture(descriptor: bd) else {
                throw GPUError.allocationFailed(bytes: width * height)
            }
            let bpass = MTLRenderPassDescriptor()
            bpass.colorAttachments[0].texture = blurred
            bpass.colorAttachments[0].loadAction = .clear
            bpass.colorAttachments[0].storeAction = .store
            bpass.colorAttachments[0].clearColor = MTLClearColorMake(1, 1, 1, 1)
            guard let benc = cmd.makeRenderCommandEncoder(descriptor: bpass) else {
                throw RenderError.noCommandQueue
            }
            benc.setRenderPipelineState(blurPipeline)
            benc.setFragmentTexture(target, index: 1)
            benc.setFragmentTexture(depth, index: 0)
            benc.setFragmentBytes(&uniforms,
                                  length: MemoryLayout<Uniforms>.stride, index: 0)
            benc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            benc.endEncoding()
            finalTexture = blurred
        }

        cmd.commit()
        cmd.waitUntilCompleted()
        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }

        if readBack != nil {
            var bytes = [UInt8](repeating: 0, count: width * height)
            bytes.withUnsafeMutableBytes {
                finalTexture.getBytes($0.baseAddress!, bytesPerRow: width,
                                      from: MTLRegionMake2D(0, 0, width, height),
                                      mipmapLevel: 0)
            }
            readBack = bytes
        }
        return (finalTexture, (cmd.gpuEndTime - cmd.gpuStartTime) * 1000)
    }
}

public enum SSAOShaders {

    public static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4x4 inverseProjection;
        float4x4 projection;
        float4   params;      // radius, intensity, sampleCount, aspect
        float4   blur;        // blurRadius, unused
        float4   viewport;    // w, h, 1/w, 1/h
    };

    struct Out {
        float4 position [[position]];
        float2 uv;
    };

    constant float2 kQuad[4] = {
        float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1)
    };

    vertex Out ssao_vertex(uint vid [[vertex_id]]) {
        Out out;
        float2 p = kQuad[vid];
        out.position = float4(p, 0.0, 1.0);
        // Metal's texture origin is top-left while clip space is bottom-up.
        out.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
        return out;
    }

    // View-space position from a depth sample. Reconstructing from depth avoids
    // a whole G-buffer attachment, and for impostor spheres it is exact: the
    // depth surface IS the sphere surface, with no interpolated geometry to
    // disagree with.
    static float3 viewPosition(float2 uv, float depth, constant Uniforms &u) {
        float4 clip = float4(uv.x * 2.0 - 1.0, (1.0 - uv.y) * 2.0 - 1.0,
                             depth, 1.0);
        float4 view = u.inverseProjection * clip;
        return view.xyz / max(view.w, 1e-6);
    }

    fragment float ssao_fragment(Out in [[stage_in]],
                                 depth2d<float> depthTex [[texture(0)]],
                                 constant Uniforms &u [[buffer(0)]])
    {
        constexpr sampler depthSampler(filter::nearest, address::clamp_to_edge);
        float d = depthTex.sample(depthSampler, in.uv);
        // Background: nothing to occlude. Returning 1 keeps the sky unshaded
        // rather than ringing it with a dark halo.
        if (d >= 1.0) { return 1.0; }

        float3 p = viewPosition(in.uv, d, u);

        // Normal from depth derivatives. Four taps instead of a normal buffer.
        float2 texel = u.viewport.zw;
        float dl = depthTex.sample(depthSampler, in.uv - float2(texel.x, 0));
        float dr = depthTex.sample(depthSampler, in.uv + float2(texel.x, 0));
        float du = depthTex.sample(depthSampler, in.uv - float2(0, texel.y));
        float dd = depthTex.sample(depthSampler, in.uv + float2(0, texel.y));
        float3 px = viewPosition(in.uv + float2(texel.x, 0),
                                 (dr < 1.0 ? dr : d), u);
        float3 nx = viewPosition(in.uv - float2(texel.x, 0),
                                 (dl < 1.0 ? dl : d), u);
        float3 py = viewPosition(in.uv + float2(0, texel.y),
                                 (dd < 1.0 ? dd : d), u);
        float3 ny = viewPosition(in.uv - float2(0, texel.y),
                                 (du < 1.0 ? du : d), u);
        float3 normal = normalize(cross(px - nx, py - ny));
        // Face the viewer: view space looks down -Z, so the normal must have
        // positive z toward the eye.
        if (normal.z < 0.0) { normal = -normal; }

        float radius = u.params.x;
        float intensity = u.params.y;
        int samples = int(u.params.z);

        // A rotated golden-angle spiral in screen space. Deterministic per
        // pixel, so the result does not shimmer frame to frame the way a
        // random kernel does without temporal accumulation.
        float seed = fract(sin(dot(in.uv, float2(12.9898, 78.233))) * 43758.5453);
        float occlusion = 0.0;
        float golden = 2.39996323;

        for (int i = 0; i < samples; ++i) {
            float t = (float(i) + 0.5) / float(samples);
            float angle = golden * float(i) + seed * 6.28318;
            // sqrt spacing so samples are uniform over the disc rather than
            // clustered at the centre.
            float r = radius * sqrt(t);
            float3 offset = float3(cos(angle) * r, sin(angle) * r, 0.0);
            // Into the hemisphere above the surface.
            if (dot(offset, normal) < 0.0) { offset = -offset; }
            float3 samplePoint = p + offset * 0.5 + normal * (radius * 0.05);

            float4 clip = u.projection * float4(samplePoint, 1.0);
            if (clip.w <= 0.0) { continue; }
            float2 suv = clip.xy / clip.w;
            suv = float2(suv.x * 0.5 + 0.5, 0.5 - suv.y * 0.5);
            if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) {
                continue;
            }
            float sd = depthTex.sample(depthSampler, suv);
            if (sd >= 1.0) { continue; }
            float3 sp = viewPosition(suv, sd, u);

            // Occluded when the geometry at that pixel is nearer than the
            // sample point, with a range check so a distant surface behind the
            // sample does not count.
            float diff = sp.z - samplePoint.z;
            float rangeCheck = smoothstep(0.0, 1.0, radius / max(abs(diff), 1e-4));
            if (diff > 0.02) { occlusion += rangeCheck; }
        }
        occlusion = (samples > 0) ? (occlusion / float(samples)) : 0.0;
        return saturate(1.0 - occlusion * intensity);
    }

    // Depth-aware blur. A plain box blur bleeds occlusion across silhouettes
    // and haloes the edge of every atom, which is worse than the noise it
    // removes — so a neighbour only contributes when its depth is close to the
    // centre's.
    fragment float ssao_blur_fragment(Out in [[stage_in]],
                                      depth2d<float> depthTex [[texture(0)]],
                                      texture2d<float> aoTex  [[texture(1)]],
                                      constant Uniforms &u [[buffer(0)]])
    {
        constexpr sampler s(filter::nearest, address::clamp_to_edge);
        float centreDepth = depthTex.sample(s, in.uv);
        if (centreDepth >= 1.0) { return 1.0; }

        int r = int(u.blur.x);
        float2 texel = u.viewport.zw;
        float sum = 0.0, weight = 0.0;
        for (int dy = -r; dy <= r; ++dy) {
            for (int dx = -r; dx <= r; ++dx) {
                float2 uv = in.uv + float2(float(dx), float(dy)) * texel;
                float d = depthTex.sample(s, uv);
                if (d >= 1.0) { continue; }
                // Reject across a depth discontinuity. The threshold is
                // relative, because depth precision varies with distance.
                if (abs(d - centreDepth) > 0.0015 * max(centreDepth, 0.01)) {
                    continue;
                }
                sum += aoTex.sample(s, uv).r;
                weight += 1.0;
            }
        }
        return (weight > 0.0) ? (sum / weight) : aoTex.sample(s, in.uv).r;
    }
    """#
}
