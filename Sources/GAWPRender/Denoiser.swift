// The denoiser `RENDERER.md` §2 names for tier C.
//
// A path-traced image converges as 1/sqrt(samples), so the last factor of two
// in noise costs four times the samples. A denoiser is how the 256-sample
// image gets 1024-sample smoothness inside the one-second budget — which is
// the difference between tier C being usable for a figure and being a slide
// about ray tracing.
//
// EDGE-AWARE À-TROUS, not a blur. The filter widens its sample spacing each
// pass (1, 2, 4, 8 pixels) so a few passes reach far, and it weights every
// neighbour by how similar its NORMAL and ALBEDO are to the centre pixel's.
// Those guides come from the first hit and are noise-free by construction, so
// the filter can tell a real edge from a noisy one — which a colour buffer
// alone cannot, because at low sample counts noise and detail look identical.
//
// The alternative, MPSSVGF, wants motion vectors and a temporal history. This
// renderer traces a still figure from a stationary camera, so there is no
// motion to vector and no history to reproject: the spatial half is the whole
// of what applies.

import Foundation
import Metal
import simd

public final class Denoiser {
    private let device: MTLDevice
    private let pipeline: MTLComputePipelineState

    public init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "atrous") else {
            throw RayTraceError.unsupported
        }
        pipeline = try device.makeComputePipelineState(function: fn)
    }

    /// Runs `passes` à-trous iterations, ping-ponging between two textures.
    ///
    /// Returns whichever texture holds the result, because an even number of
    /// passes lands back in the source — returning the wrong one is a silent
    /// no-op that looks exactly like a denoiser that did not help.
    @discardableResult
    public func denoise(_ colour: MTLTexture, scratch: MTLTexture,
                        normal: MTLTexture, albedo: MTLTexture,
                        passes: Int = 4,
                        in buffer: MTLCommandBuffer) -> MTLTexture {
        var source = colour, destination = scratch
        for i in 0..<max(passes, 0) {
            guard let enc = buffer.makeComputeCommandEncoder() else { break }
            enc.setComputePipelineState(pipeline)
            enc.setTexture(source, index: 0)
            enc.setTexture(destination, index: 1)
            enc.setTexture(normal, index: 2)
            enc.setTexture(albedo, index: 3)
            var step = Int32(1 << i)
            enc.setBytes(&step, length: MemoryLayout<Int32>.stride, index: 0)
            let w = pipeline.threadExecutionWidth
            let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
            enc.dispatchThreads(
                MTLSize(width: colour.width, height: colour.height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
            enc.endEncoding()
            swap(&source, &destination)
        }
        return source
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    // The 5x5 B3-spline kernel the à-trous wavelet transform uses.
    constant float kernelWeights[5] = {
        1.0 / 16.0, 1.0 / 4.0, 3.0 / 8.0, 1.0 / 4.0, 1.0 / 16.0
    };

    kernel void atrous(uint2 tid [[thread_position_in_grid]],
                       texture2d<float, access::read> src [[texture(0)]],
                       texture2d<float, access::write> dst [[texture(1)]],
                       texture2d<float, access::read> normalTex [[texture(2)]],
                       texture2d<float, access::read> albedoTex [[texture(3)]],
                       constant int &step [[buffer(0)]]) {
        uint w = src.get_width(), h = src.get_height();
        if (tid.x >= w || tid.y >= h) { return; }

        float3 centreN = normalTex.read(tid).xyz;
        float3 centreA = albedoTex.read(tid).xyz;

        float3 sum = float3(0.0);
        float weightSum = 0.0;

        for (int dy = -2; dy <= 2; ++dy) {
            for (int dx = -2; dx <= 2; ++dx) {
                int2 q = int2(tid) + int2(dx, dy) * step;
                if (q.x < 0 || q.y < 0 || q.x >= int(w) || q.y >= int(h)) {
                    continue;
                }
                uint2 qu = uint2(q);
                float3 n = normalTex.read(qu).xyz;
                float3 a = albedoTex.read(qu).xyz;

                // EDGE STOPPING. A neighbour across a silhouette has a very
                // different normal, and one on another atom a different
                // albedo; both drive the weight towards zero, so the filter
                // blurs along surfaces and never across them. Without this it
                // is a box blur, and a box blur removes the noise and the
                // molecule together.
                float nw = pow(max(dot(centreN, n), 0.0), 32.0);
                float aw = exp(-length(centreA - a) * 12.0);
                float kw = kernelWeights[dx + 2] * kernelWeights[dy + 2];
                float weight = kw * nw * aw;

                sum += src.read(qu).xyz * weight;
                weightSum += weight;
            }
        }
        float3 result = weightSum > 0.0 ? sum / weightSum
                                        : src.read(tid).xyz;
        dst.write(float4(result, 1.0), tid);
    }
    """
}
