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

    private let device: MTLDevice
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
        let library = try device.makeLibrary(source: Self.shader, options: nil)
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
