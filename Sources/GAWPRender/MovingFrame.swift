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
    private let coverPipeline: MTLComputePipelineState
    private let device: MTLDevice
    private var output: MTLTexture?

    init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "compose") else {
            throw RayTraceError.unsupported
        }
        pipeline = try device.makeComputePipelineState(function: fn)
        guard let cover = library.makeFunction(name: "cover") else {
            throw RayTraceError.unsupported
        }
        coverPipeline = try device.makeComputePipelineState(function: cover)
    }

    /// `direct + indirect`, with the staircases blended. `edges: false` is
    /// the sum alone, for the test of what the blending is worth.
    ///
    /// **AND THE HAND-OVER TO THE SETTLED MEAN, which used to be a cliff.**
    ///
    /// `settled` is the accumulator's running mean and `blend` how much of
    /// it to show, 0 for all of this composite and 1 for all of the mean.
    /// `ImpostorRenderer.tracedLiveFrame` showed the composite whole for
    /// the first fifteen samples of a settle and the mean whole from the
    /// sixteenth, and the two are not the same picture: the composite is an
    /// exponential average with a sixteen-frame window, so it never stops
    /// moving, while the mean is a true 1/N average, which does. Measured
    /// by `SettleFlickerTests` with the camera STILL: ubiquitin as sticks
    /// changed by 1.1 of 255 every frame up to the fifteenth, jumped 1.4 at
    /// it, and then changed by 0.1. Marc, 2026-12-07: *"raytracing is still
    /// flickering and speckling after rotation"* — that, and the jump is
    /// the flicker.
    ///
    /// Crossfading costs nothing a sum does not and removes both: the
    /// composite's wobble is weighted down as the mean takes over, and the
    /// frame the switch used to happen on is now 1/16 of a step rather than
    /// a whole one. At `blend == 0` the arithmetic is bit-for-bit what it
    /// was, which is what keeps a DRAG — where every frame is sample zero —
    /// exactly as `MotionFlickerTests` measured it.
    func compose(direct: MTLTexture, indirect: MTLTexture,
                 settled: MTLTexture? = nil, blend: Float = 0,
                 edges: Bool = true,
                 /// **HOW MUCH OF THE STAIR-BLENDING TO APPLY**, 1 for a
                 /// frame that is one centred sample and 0 for one whose
                 /// edges are already the mean of many jittered ones. A
                 /// settling view goes from the first to the second over
                 /// its first sixteen samples, and blending an edge that
                 /// has been antialiased properly only softens it.
                 edgeWeight: Float = 1,
                 /// **WHAT EACH PART OF AN EDGE PIXEL SEES**, from
                 /// `RayTracedTierC.coverage`, and the ground's colour.
                 /// A pixel it lists is shown as the mean of the
                 /// neighbours its rays landed on, which is what the
                 /// edge really covers of it, in place of the
                 /// stair-blending's guess. Weighted by `edgeWeight` as
                 /// that guess is, and let go the same way as a settling
                 /// view's own samples take over.
                 coverage: RayTracedTierC.Coverage? = nil,
                 ground: SIMD3<Float> = .zero,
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
              let enc = (PassTimer.current.map { buffer.makeComputeCommandEncoder(descriptor: $0.computePass("moving-frame reuse")) } ?? buffer.makeComputeCommandEncoder()) else { return nil }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(direct, index: 0)
        enc.setTexture(indirect, index: 1)
        enc.setTexture(output, index: 2)
        // The mean, or the composite again when there is none: the kernel
        // reads texture 3 unconditionally, and binding `indirect` twice
        // with a weight of zero is cheaper than a second pipeline.
        enc.setTexture(settled ?? indirect, index: 3)
        var flag = SIMD2<Float>(edges ? max(0, min(1, edgeWeight)) : 0,
                                settled == nil ? 0 : max(0, min(1, blend)))
        enc.setBytes(&flag, length: MemoryLayout<SIMD2<Float>>.stride,
                     index: 0)
        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: direct.width, height: direct.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        // **THE EDGE PIXELS, OVER THE TOP, and only those.** The same
        // encoder and the same textures; one thread for each listed
        // pixel. In the kernel above it would be a branch a whole group
        // of threads waits on wherever one of them is on an edge.
        if edges, edgeWeight > 0, let coverage,
           coverage.codes.width == direct.width,
           coverage.codes.height == direct.height {
            enc.setComputePipelineState(coverPipeline)
            enc.setTexture(coverage.codes, index: 4)
            enc.setBuffer(coverage.state, offset: 0, index: 2)
            enc.setBuffer(coverage.list, offset: 0, index: 3)
            var groundColour = SIMD4<Float>(ground.x, ground.y, ground.z, 1)
            enc.setBytes(&groundColour,
                         length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.dispatchThreadgroups(
                indirectBuffer: coverage.state,
                indirectBufferOffset: MemoryLayout<UInt32>.stride,
                threadsPerThreadgroup: MTLSize(width: coverage.group,
                                               height: 1, depth: 1))
        }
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
                        texture2d<float, access::sample> settled [[texture(3)]],
                        constant float2 &params [[buffer(0)]]) {
        constexpr sampler ms(filter::linear, address::clamp_to_edge);
        float edges = params.x, blend = params.y;
        uint w = outTex.get_width(), h = outTex.get_height();
        if (tid.x >= w || tid.y >= h) { return; }
        float2 px = 1.0 / float2(w, h);
        float2 uv = (float2(tid) + 0.5) * px;
        // THE SETTLED MEAN this pixel hands over to. Sampled once, mixed in
        // at the end, so the edge blending below still runs on the moving
        // picture rather than on the mixture.
        float3 settledColour = settled.sample(ms, uv, level(0)).xyz;
        float3 m = both(direct, indirect, uv);
        if (edges <= 0.0) {
            outTex.write(float4(mix(m, settledColour, blend), 1.0), tid);
            return;
        }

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
            outTex.write(float4(mix(m, settledColour, blend), 1.0), tid);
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
        float3 moving = (lf < lo || lf > hi) ? near : far;
        // `edges` is 1 for every moving frame, where this line is what
        // it always was.
        moving = mix(m, moving, edges);
        outTex.write(float4(mix(moving, settledColour, blend), 1.0), tid);
    }

    // **AN EDGE WHOSE COVERAGE IS KNOWN IS NOT GUESSED AT.** Rays went
    // through this pixel and each says which neighbour's surface it landed
    // on, or the ground: the pixel is their mean. See
    // `RayTracedTierC.coverage`, whose list this runs over.
    kernel void cover(uint gid [[thread_position_in_grid]],
                      texture2d<float, access::sample> direct [[texture(0)]],
                      texture2d<float, access::sample> indirect [[texture(1)]],
                      texture2d<float, access::write> outTex [[texture(2)]],
                      texture2d<float, access::sample> settled [[texture(3)]],
                      texture2d<uint, access::read> coverage [[texture(4)]],
                      constant float2 &params [[buffer(0)]],
                      constant float4 &ground [[buffer(1)]],
                      device const uint *state [[buffer(2)]],
                      device const uint *list [[buffer(3)]]) {
        constexpr sampler ms(filter::linear, address::clamp_to_edge);
        if (gid >= state[4]) { return; }
        float edges = params.x, blend = params.y;
        uint w = outTex.get_width(), h = outTex.get_height();
        // The top bit says the pixel is listed for a colour boundary and
        // not a silhouette; the pixel is the rest.
        uint listed = list[gid] & 0x7FFFFFFFu;
        uint2 tid = uint2(listed % w, listed / w);
        if (tid.y >= h) { return; }
        uint code = coverage.read(tid).x;
        if (code == 0u) { return; }
        float2 px = 1.0 / float2(w, h);
        float2 uv = (float2(tid) + 0.5) * px;
        float3 m = both(direct, indirect, uv);
        float3 sum = float3(0.0);
        float n = 0.0;
        for (uint s = 0u; s < 8u; ++s) {
            uint which = (code >> (4u * s)) & 15u;
            if (which == 0u || which > 10u) { continue; }
            if (which == 10u) {
                sum += ground.xyz;
            } else if (which == 5u) {
                sum += m;
            } else {
                float2 at = float2(float((which - 1u) % 3u) - 1.0,
                                   float((which - 1u) / 3u) - 1.0);
                sum += both(direct, indirect, uv + at * px);
            }
            n += 1.0;
        }
        float3 covered = mix(m, sum / max(n, 1.0), edges);
        float3 settledColour = settled.sample(ms, uv, level(0)).xyz;
        outTex.write(float4(mix(covered, settledColour, blend), 1.0), tid);
    }
    """
}
