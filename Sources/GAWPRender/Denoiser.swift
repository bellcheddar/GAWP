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
// file is the SPATIAL half. It was the whole of what applied while tier C
// traced only a stationary camera; a drag traces now, and the temporal half
// is `TemporalReuse.swift`, which needs no motion-vector buffer because the
// only thing that moves is the camera.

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

    /// **HOW FAR APART IN DEPTH TWO PIXELS MAY BE AND STILL BE AVERAGED**,
    /// in ångströms of distance from the eye.
    ///
    /// The normal and albedo stops were the only two, and a molecule defeats
    /// both at once: it is hundreds of spheres of one colour, so a pixel on
    /// a lit atom at the front and one on a shadowed atom four ångströms
    /// behind it agree in albedo exactly and in normal wherever they face
    /// the same way. Four passes reach thirty pixels, and the filter spread
    /// each atom's shading over its neighbours. Measured against a 512
    /// sample reference on 1UBQ as spheres, the filtered frame was FURTHER
    /// from it than the unfiltered one at every count the viewport filters
    /// at: 3.94 against 3.36 at one sample, 3.54 against 1.20 at eight.
    ///
    /// A carbon is 1.7 Å in radius, so 0.4 Å keeps a filter on the atom it
    /// started on and still lets it run along a ribbon's face.
    static let depthSigma: Float = 0.4

    /// **THE COLOUR STOP'S WIDTH FOR A ONE-SAMPLE FRAME**, in linear
    /// radiance. It narrows as 1/√samples, because that is how the noise it
    /// has to tolerate falls, and halves again on each pass.
    ///
    /// A fixed width cannot be right at both ends. Swept on 1UBQ against a
    /// 512-sample reference, mean absolute error of 255, spheres:
    ///
    ///     width   1 sample   4 samples   8 samples
    ///     (raw)     3.36       1.72        1.20
    ///     1.0       2.58       1.74        1.54
    ///     0.5       2.75       1.61        1.32
    ///     0.25      3.03       1.57        1.17
    ///
    /// The best width at each count is the diagonal, which is 1/√N.
    static let colourSigma: Float = 1.0

    /// Runs `passes` à-trous iterations, ping-ponging between two textures.
    ///
    /// Returns whichever texture holds the result, because an even number of
    /// passes lands back in the source — returning the wrong one is a silent
    /// no-op that looks exactly like a denoiser that did not help.
    @discardableResult
    public func denoise(_ colour: MTLTexture, scratch: MTLTexture,
                        normal: MTLTexture, albedo: MTLTexture,
                        passes: Int = 4, samples: Int = 1,
                        /// The colour's ALPHA is each pixel's own sample
                        /// count (`TemporalReuse` writes it), and overrides
                        /// `samples`: a pixel uncovered this frame has one
                        /// sample behind it beside neighbours with six.
                        perPixelSamples: Bool = false,
                        in buffer: MTLCommandBuffer) -> MTLTexture {
        var source = colour, destination = scratch
        for i in 0..<max(passes, 0) {
            // **EACH WAVELET PASS ON ITS OWN LINE.** They are four
            // dispatches of the same kernel at doubling stride, and the
            // first is far the most expensive, so one total would hide
            // where the filter's time actually goes.
            guard let enc = PassTimer.current.map({
                      buffer.makeComputeCommandEncoder(
                          descriptor: $0.computePass("denoise \(i + 1)"))
                  }) ?? buffer.makeComputeCommandEncoder()
            else { break }
            enc.setComputePipelineState(pipeline)
            enc.setTexture(source, index: 0)
            enc.setTexture(destination, index: 1)
            enc.setTexture(normal, index: 2)
            enc.setTexture(albedo, index: 3)
            // The colour stop tightens each pass, as in Dammertz et al.:
            // the first pass meets raw noise and must be lenient, and by
            // the last the image is smooth enough that a remaining
            // difference is a shadow's edge and not a speckle.
            var params = SIMD4<Float>(Float(1 << i), Self.depthSigma,
                                      Self.colourSigma
                                          / (Float(max(samples, 1)).squareRoot()
                                             * Float(1 << i)),
                                      perPixelSamples ? Self.colourSigma
                                          / Float(1 << i) : 0)
            enc.setBytes(&params, length: MemoryLayout<SIMD4<Float>>.stride,
                         index: 0)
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
                       constant float4 &params [[buffer(0)]]) {
        // step, depth sigma, colour sigma, and the one-sample colour
        // sigma when the source's alpha is a per-pixel sample count
        int step = int(params.x);
        uint w = src.get_width(), h = src.get_height();
        if (tid.x >= w || tid.y >= h) { return; }

        float3 centreN = normalTex.read(tid).xyz;
        float4 centreAD = albedoTex.read(tid);
        float3 centreA = centreAD.xyz;
        float centreZ = centreAD.w;
        float4 centreCN = src.read(tid);
        float3 centreC = centreCN.xyz;
        float sigmaC = params.w > 0.0
            ? params.w / sqrt(max(centreCN.w, 1.0)) : params.z;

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
                float4 ad = albedoTex.read(qu);
                float3 a = ad.xyz;
                float3 c = src.read(qu).xyz;

                // EDGE STOPPING. A neighbour across a silhouette has a very
                // different normal, and one on another atom a different
                // albedo; both drive the weight towards zero, so the filter
                // blurs along surfaces and never across them. Without this it
                // is a box blur, and a box blur removes the noise and the
                // molecule together.
                float nw = pow(max(dot(centreN, n), 0.0), 32.0);
                float aw = exp(-length(centreA - a) * 12.0);
                float kw = kernelWeights[dx + 2] * kernelWeights[dy + 2];
                // DEPTH: the stop that keeps the filter on the atom it
                // started on. See `depthSigma`.
                float zw = exp(-abs(centreZ - ad.w) / params.y);
                // COLOUR: a shadow's edge is in neither guide, because the
                // guides know the surface and not what falls on it.
                float3 dc = centreC - c;
                float cw = exp(-dot(dc, dc) / (sigmaC * sigmaC));
                float weight = kw * nw * aw * zw * cw;

                sum += c * weight;
                weightSum += weight;
            }
        }
        float3 result = weightSum > 0.0 ? sum / weightSum
                                        : src.read(tid).xyz;
        // The alpha is carried, not set to one: with a per-pixel count
        // in it, the next pass needs it as much as this one did.
        dst.write(float4(result, centreCN.w), tid);
    }
    """
}
