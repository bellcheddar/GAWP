// Task 4.12 — tier B, the pass that makes the image settle.
//
// `ProgressiveAccumulator` modelled the arithmetic and `TierScheduler` the
// state machine, both tested, and **nothing on the GPU ever accumulated
// anything**. §2's claim — "the image visibly settles over ~20 frames rather
// than showing a preview-quality placeholder" — was a CPU mean with no frames
// to average.
//
// WHAT SETTLES, AND WHY IT IS NOT JUST ANTIALIASING. Each settled frame is
// rendered through a sub-pixel jittered projection and averaged into a float
// target. Edges converge first, which is what a reader notices; but the same
// machinery carries any per-frame-randomised effect — AO ray directions, soft
// shadow samples — so tier B's later contents drop in without re-plumbing.
//
// Every intermediate frame is a MEAN, never a partial sum, so frame N is a
// correct image at a lower sample count rather than a placeholder waiting to
// be replaced. That is §2's actual distinction and the reason a settling image
// can be looked at while it settles.

import Foundation
import Metal
import simd

public final class AccumulationPass {
    /// Float, not 8-bit: averaging twenty frames in 8-bit quantises away the
    /// sub-pixel differences that are the entire point, and the result looks
    /// identical to the unaccumulated frame.
    public static let format: MTLPixelFormat = .rgba16Float

    /// Pipelines that write the accumulated frame to a destination of a
    /// given format. Cached, because there is only ever the drawable's.
    private var resolvePipelines: [UInt: MTLRenderPipelineState] = [:]

    private let device: MTLDevice
    /// Kept so the resolve pipeline can be built when a destination format
    /// is first seen, rather than guessed at construction.
    private let library: MTLLibrary
    private let pipeline: MTLRenderPipelineState
    private var target: MTLTexture?
    public private(set) var samples = 0

    /// Halton (2,3) — the standard low-discrepancy sequence for this.
    ///
    /// Random offsets clump, and a clumped set of sixteen samples leaves
    /// visible structure in the averaged edge; Halton fills the pixel evenly
    /// at every prefix length, so stopping early is still a good set.
    public static func jitter(_ index: Int) -> SIMD2<Float> {
        func halton(_ i: Int, _ base: Int) -> Float {
            var f: Float = 1, r: Float = 0, n = i + 1
            while n > 0 {
                f /= Float(base)
                r += f * Float(n % base)
                n /= base
            }
            return r
        }
        return SIMD2(halton(index, 2) - 0.5, halton(index, 3) - 0.5)
    }

    public init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader,
                                             options: nil)
        self.library = library
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "accumulate_vertex")
        d.fragmentFunction = library.makeFunction(name: "accumulate_fragment")
        d.colorAttachments[0].pixelFormat = Self.format
        pipeline = try device.makeRenderPipelineState(descriptor: d)
    }

    /// Discards accumulated samples. Called on any camera or scene change:
    /// averaging across a change blends two different scenes into an image of
    /// neither, which looks like a bug and is worse than starting again.
    public func reset() { samples = 0 }

    private func ensureTarget(width: Int, height: Int) throws -> MTLTexture {
        if let t = target, t.width == width, t.height == height { return t }
        let d = MTLTextureDescriptor()
        d.pixelFormat = Self.format
        d.width = width; d.height = height
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else {
            throw GPUError.allocationFailed(bytes: width * height * 8)
        }
        // A resize invalidates everything accumulated at the old size.
        samples = 0
        target = t
        return t
    }

    /// Mixes `frame` into the running mean and returns the accumulated texture.
    ///
    /// The weight is `1/(n+1)`, so the target holds a true mean at every step
    /// rather than a sum that must be divided later — a sum would overflow the
    /// half-float target long before twenty frames.
    /// **WRITE THE ACCUMULATED FRAME ONTO A TARGET OF ANOTHER FORMAT.**
    ///
    /// Replaces a `blit.copy`, which cannot convert between formats and
    /// was undefined behaviour every frame the camera was still. See
    /// `resolve_fragment`.
    public func resolve(_ frame: MTLTexture, onto target: MTLTexture,
                        in buffer: MTLCommandBuffer) throws {
        let key = UInt(target.pixelFormat.rawValue)
        let pipe: MTLRenderPipelineState
        if let p = resolvePipelines[key] {
            pipe = p
        } else {
            guard let vfn = library.makeFunction(name: "accumulate_vertex"),
                  let ffn = library.makeFunction(name: "resolve_fragment")
            else { throw RenderError.missingShaderFunction }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vfn
            d.fragmentFunction = ffn
            d.colorAttachments[0].pixelFormat = target.pixelFormat
            pipe = try device.makeRenderPipelineState(descriptor: d)
            resolvePipelines[key] = pipe
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        PassTimer.current?.attach("resolve", to: pass)
        guard let enc = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { throw RenderError.noCommandQueue }
        enc.setRenderPipelineState(pipe)
        enc.setFragmentTexture(frame, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// **THE SAME RESOLVE, FADING FROM WHAT IS ALREADY ON SCREEN.**
    ///
    /// `t` of 0 draws `outgoing` and 1 draws `incoming`. Used while a
    /// newly refined picture is replacing the one before it, so the change
    /// arrives over a few frames instead of in a single swap — see
    /// `ImpostorRenderer.fadeSeconds`.
    public func resolveBlend(_ incoming: MTLTexture,
                             from outgoing: MTLTexture,
                             t: Float,
                             onto target: MTLTexture,
                             in buffer: MTLCommandBuffer) throws {
        let key = UInt(target.pixelFormat.rawValue) | 1 << 32
        let pipe: MTLRenderPipelineState
        if let p = resolvePipelines[key] {
            pipe = p
        } else {
            guard let vfn = library.makeFunction(name: "accumulate_vertex"),
                  let ffn = library.makeFunction(
                      name: "resolve_blend_fragment")
            else { throw RenderError.missingShaderFunction }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vfn
            d.fragmentFunction = ffn
            d.colorAttachments[0].pixelFormat = target.pixelFormat
            pipe = try device.makeRenderPipelineState(descriptor: d)
            resolvePipelines[key] = pipe
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        PassTimer.current?.attach("resolve+fade", to: pass)
        guard let enc = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { throw RenderError.noCommandQueue }
        enc.setRenderPipelineState(pipe)
        enc.setFragmentTexture(incoming, index: 0)
        enc.setFragmentTexture(outgoing, index: 1)
        var mix = max(0, min(1, t))
        enc.setFragmentBytes(&mix, length: MemoryLayout<Float>.size, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    public func accumulate(_ frame: MTLTexture,
                           in buffer: MTLCommandBuffer) throws -> MTLTexture {
        let t = try ensureTarget(width: frame.width, height: frame.height)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t
        // The first sample LOADS nothing: clearing and blending against an
        // undefined target is how accumulation picks up whatever was in GPU
        // memory, which shows as a faint ghost of the previous structure.
        pass.colorAttachments[0].loadAction = samples == 0 ? .clear : .load
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)

        PassTimer.current?.attach("accumulate", to: pass)
        guard let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw GPUError.allocationFailed(bytes: 0)
        }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(frame, index: 0)
        var weight = 1 / Float(samples + 1)
        enc.setFragmentBytes(&weight, length: MemoryLayout<Float>.stride,
                             index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        samples += 1
        return t
    }

    /// **THE SETTLED IMAGE, so it can be shown again without redrawing it.**
    ///
    /// A traced figure costs path-traced samples, and **how many of them a
    /// frame carries is `GAWPApp.traceBatch`'s decision, not one each** —
    /// one sample while a drag could still be resumed, up to two for the
    /// next couple of seconds, and as wide as 66 ms buys after that. This
    /// comment said "a sample per frame", which was true before the batch
    /// existed, and a reader taking it at face value would conclude a frame
    /// at rest should cost what one sample costs. It does not, and that
    /// reading is exactly what sent an afternoon of 2026-12-16 looking for
    /// a dropped frame that was a deliberate wide batch.
    ///
    /// Once it has settled there is nothing left to add, and the live
    /// view's only way to keep showing it was to trace another sample at 60
    /// fps forever — so it stopped tracing instead and fell through to the
    /// rasteriser, which replaced the finished picture with a plainer one.
    /// Marc saw it as a flash of the good figure that reverted.
    ///
    /// Handing back the texture lets the view present what it already has.
    /// `nil` before the first sample, when there is nothing to present.
    public var settledImage: MTLTexture? { samples > 0 ? target : nil }

    /// Whether §2's "~20 frames" target has been reached.
    public func hasSettled(target n: Int = 20) -> Bool { samples >= n }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct VOut { float4 position [[position]]; float2 uv; };

    // A full-screen triangle, not a quad: one primitive, no seam down the
    // diagonal where two triangles meet and interpolate separately.
    vertex VOut accumulate_vertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        VOut o;
        o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        o.uv = float2(p.x, 1.0 - p.y);
        return o;
    }

    // **RESOLVE: THE ACCUMULATED FRAME ONTO THE DRAWABLE.**
    //
    // This used to be a `blit.copy`, with a comment explaining that "the
    // formats differ but the dimensions match, and a blit costs no
    // pipeline state". A Metal blit REQUIRES matching pixel formats and
    // does not convert; the validation layer says so plainly:
    //
    //     [sourceTexture pixelFormat](MTLPixelFormatRGBA16Float) must
    //     equal [destinationTexture pixelFormat](MTLPixelFormatBGRA8Unorm)
    //
    // Without the layer it is undefined behaviour, and what Marc saw was
    // the screen flashing magenta after a rotation — accumulation starts
    // when the camera stops.
    //
    // A sample and a write, which is the conversion a blit cannot do.
    fragment float4 resolve_fragment(VOut in [[stage_in]],
                                     texture2d<float> frame [[texture(0)]]) {
        constexpr sampler s(filter::nearest);
        return frame.sample(s, in.uv);
    }

    // **TWO PICTURES OF THE SAME THING, ONE TURNING INTO THE OTHER.**
    //
    // `outgoing` is what the screen already holds and `incoming` is the
    // better estimate that has just become available. Both are estimates
    // of one image, so every weighted average of them is also an estimate
    // of it: there is no frame during the fade that shows something the
    // scene is not.
    fragment float4 resolve_blend_fragment(
            VOut in [[stage_in]],
            texture2d<float> incoming [[texture(0)]],
            texture2d<float> outgoing [[texture(1)]],
            constant float &t [[buffer(0)]]) {
        constexpr sampler s(filter::nearest);
        return mix(outgoing.sample(s, in.uv), incoming.sample(s, in.uv), t);
    }

    fragment float4 accumulate_fragment(VOut in [[stage_in]],
                                        texture2d<float> frame [[texture(0)]],
                                        constant float &weight [[buffer(0)]],
                                        float4 prior [[color(0)]]) {
        constexpr sampler s(filter::nearest);
        float4 sample = frame.sample(s, in.uv);
        // mean_{n+1} = mean_n + (sample - mean_n) / (n + 1)
        return prior + (sample - prior) * weight;
    }
    """
}
