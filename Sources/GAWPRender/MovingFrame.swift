// MovingFrame.swift — the two halves of a moving traced frame, put together.
//
// A frame traced while the camera moves is one sample. Its first hit and its
// direct light are exact (`RayTracedTierC.trace(centred:)`), and what a
// bounce brings back is noise that `TemporalReuse` carries between frames
// and `Denoiser` filters. Until 2026-12-01 the two were summed BEFORE the
// filter, so the filter ran over the whole picture: at one sample its colour
// stop is wide open, and the shading on every atom and the edge of every
// shadow were averaged away along with the noise. A drag looked flat and
// soft beside the figure it settled into, and sparkled where the filter
// could not reach.
//
// So only the indirect light is filtered, and this adds the direct light
// back untouched. The picture in motion then has the same shading and the
// same shadows as the settled one, with a smoothed estimate of the one term
// that cannot be had exactly in a frame.
//
// AND THE EDGES. One ray through the centre of each pixel is the figure or
// the ground and nothing between, so every silhouette is a staircase. The
// settled figure mends that by averaging jittered samples; a moving frame
// has one. The same kernel therefore looks for a stair and blends along it,
// which is FXAA (Lottes, 2009) and costs nine taps. It is not a blur: where
// the four neighbours agree to within an eighth of the brightest, the pixel
// goes through untouched.

import Foundation
import Metal
import simd

final class MovingFrame {
    private let pipeline: MTLComputePipelineState
    private let device: MTLDevice
    private var output: MTLTexture?

    init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "compose") else {
            throw RayTraceError.unsupported
        }
        pipeline = try device.makeComputePipelineState(function: fn)
    }

    /// `direct + indirect`, with the staircases blended. `edges: false` is
    /// the sum alone, for the test of what the blending is worth.
    func compose(direct: MTLTexture, indirect: MTLTexture,
                 edges: Bool = true,
                 in buffer: MTLCommandBuffer) -> MTLTexture? {
        if output?.width != direct.width || output?.height != direct.height {
            let d = MTLTextureDescriptor()
            d.pixelFormat = RayTracedTierC.outputFormat
            d.width = direct.width; d.height = direct.height
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .shared
            output = device.makeTexture(descriptor: d)
        }
        guard let output,
              let enc = buffer.makeComputeCommandEncoder() else { return nil }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(direct, index: 0)
        enc.setTexture(indirect, index: 1)
        enc.setTexture(output, index: 2)
        var flag: Float = edges ? 1 : 0
        enc.setBytes(&flag, length: MemoryLayout<Float>.stride, index: 0)
        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: direct.width, height: direct.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        enc.endEncoding()
        return output
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    static float3 both(texture2d<float, access::sample> a,
                       texture2d<float, access::sample> b, float2 uv) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        return a.sample(s, uv, level(0)).xyz + b.sample(s, uv, level(0)).xyz;
    }

    static float luma(float3 c) {
        return dot(clamp(c, 0.0, 1.0), float3(0.299, 0.587, 0.114));
    }

    kernel void compose(uint2 tid [[thread_position_in_grid]],
                        texture2d<float, access::sample> direct [[texture(0)]],
                        texture2d<float, access::sample> indirect [[texture(1)]],
                        texture2d<float, access::write> outTex [[texture(2)]],
                        constant float &edges [[buffer(0)]]) {
        uint w = outTex.get_width(), h = outTex.get_height();
        if (tid.x >= w || tid.y >= h) { return; }
        float2 px = 1.0 / float2(w, h);
        float2 uv = (float2(tid) + 0.5) * px;
        float3 m = both(direct, indirect, uv);
        if (edges < 0.5) { outTex.write(float4(m, 1.0), tid); return; }

        // The four diagonal neighbours, each a bilinear tap on a corner, so
        // four fetches see all eight pixels round this one.
        float3 nw = both(direct, indirect, uv + float2(-0.5, -0.5) * px);
        float3 ne = both(direct, indirect, uv + float2( 0.5, -0.5) * px);
        float3 sw = both(direct, indirect, uv + float2(-0.5,  0.5) * px);
        float3 se = both(direct, indirect, uv + float2( 0.5,  0.5) * px);
        float lm = luma(m), lnw = luma(nw), lne = luma(ne);
        float lsw = luma(sw), lse = luma(se);
        float lo = min(lm, min(min(lnw, lne), min(lsw, lse)));
        float hi = max(lm, max(max(lnw, lne), max(lsw, lse)));
        // NOT AN EDGE: leave it exactly as it was traced.
        if (hi - lo < max(0.03, hi * 0.125)) {
            outTex.write(float4(m, 1.0), tid);
            return;
        }
        // Along the edge, which is across the gradient.
        float2 dir = float2(-((lnw + lne) - (lsw + lse)),
                             ((lnw + lsw) - (lne + lse)));
        float reduce = max((lnw + lne + lsw + lse) * 0.03125, 0.0078125);
        float scale = 1.0 / (min(abs(dir.x), abs(dir.y)) + reduce);
        dir = clamp(dir * scale, float2(-8.0), float2(8.0)) * px;
        float3 near = 0.5 * (both(direct, indirect, uv + dir * (1.0 / 3.0 - 0.5))
                           + both(direct, indirect, uv + dir * (2.0 / 3.0 - 0.5)));
        float3 far = near * 0.5
            + 0.25 * (both(direct, indirect, uv - dir * 0.5)
                    + both(direct, indirect, uv + dir * 0.5));
        float lf = luma(far);
        // The long tap ran off the edge it was following: keep the short.
        outTex.write(float4((lf < lo || lf > hi) ? near : far, 1.0), tid);
    }
    """
}
