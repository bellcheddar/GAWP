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
    private let livePipeline: MTLComputePipelineState

    public init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "atrous"),
              let live = library.makeFunction(name: "atrousLive") else {
            throw RayTraceError.unsupported
        }
        pipeline = try device.makeComputePipelineState(function: fn)
        livePipeline = try device.makeComputePipelineState(function: live)
    }

    /// **THE SHADOW STOP'S WIDTH ON EACH PASS, for one sample.**
    ///
    /// The shadow's share of the direct light runs from nought to one,
    /// and one sample of it is one or the other. The first version gave
    /// it the bounced light's schedule — 1, 1/2, 1/4, 1/8 — and left a
    /// weave in every penumbra: a stop that compares a pixel with its own
    /// one-sample value keeps a lit pixel lit among shadowed ones, and
    /// each halving protects what the pass before failed to remove.
    ///
    /// So the first two passes have no stop of their own at one sample:
    /// they average along the surface, which the guides bound, over the
    /// nearest eighty pixels. What is left is a few hundredths, the two
    /// wider passes then stop only at a difference that is a shadow's
    /// edge, and all four narrow as the count grows — faster than 1/√n,
    /// because the lamp is sampled by a low-discrepancy sequence and its
    /// error falls nearer n^-3/4.
    static let shadowSigma: [Float] = [8, 8, 0.5, 0.25]

    /// How far across a surface the shadow's share is averaged, in
    /// angstroms. The lamp is 2.4 degrees to each side, so an occluder
    /// six angstroms off casts an edge half an angstrom wide.
    static let penumbra: Float = 0.5

    /// What the live filter needs to know about the view: which way it
    /// looks, and how much of the world one pixel covers at a distance
    /// `d` from the eye, as `pixelSize + pixelAngle * d` — the first for
    /// an orthographic camera and the second for a perspective one.
    struct View {
        var forward: SIMD3<Float>
        var pixelSize: Float
        var pixelAngle: Float

        init(camera: Camera, height: Int) {
            forward = simd_normalize(camera.target - camera.eye)
            let t = 2 * tan(camera.fieldOfView * .pi / 360)
                / Float(max(height, 1))
            pixelSize = camera.isOrthographic ? t * camera.distance : 0
            pixelAngle = camera.isOrthographic ? 0 : t
        }
    }

    /// **THE VIEWPORT'S FILTER: the bounced light and the shadow, in the
    /// same four passes.**
    ///
    /// Apart from `denoise` so that an export, which filters a whole
    /// picture once, goes on doing exactly what it did. This one filters
    /// the two things in a live frame that are noise and nothing else:
    ///
    ///   * `indirect`, the bounced light, with each pixel's sample count
    ///     in its alpha, as `denoise(perPixelSamples:)` does;
    ///   * `shadow`, the share of the direct light the shadow left
    ///     (`TemporalReuse` keeps it), whose count is `direct`'s alpha.
    ///
    /// The last pass multiplies the smoothed share back into the direct
    /// light and writes that to `shownDirect`: `unshadowed * share` for a
    /// pixel with one sample behind it, where the tracer's unshadowed
    /// light is exact, and `direct * smoothed / kept` where it is a mean
    /// of many jittered ones.
    ///
    /// **AND THE DEPTH STOP FOLLOWS THE SURFACE.** `denoise` stops at 0.4
    /// Å of difference in distance from the eye, which on a face turned
    /// well away from the view is two or three pixels: the filter had
    /// nothing to average over exactly where a ribbon curls away, and
    /// that is where its speckle was left. Here the slope the normal
    /// implies is allowed for first, and the stop is on what is left.
    ///
    /// Neither source is written to: both are histories the next frame
    /// reads. Returns the filtered bounced light, which is `scratch` or
    /// `second`, and whether `shownDirect` was written.
    func live(indirect: MTLTexture, scratch: MTLTexture, second: MTLTexture,
              normal: MTLTexture, albedo: MTLTexture,
              shadow: MTLTexture, shadowScratch: MTLTexture,
              shadowSecond: MTLTexture,
              direct: MTLTexture, unshadowed: MTLTexture,
              shownDirect: MTLTexture,
              view: View, passes: Int = 4,
              in buffer: MTLCommandBuffer)
        -> (indirect: MTLTexture, direct: MTLTexture?) {
        var source = indirect, destination = scratch
        var shadowSource = shadow, shadowDestination = shadowScratch
        var wrote = false
        let count = max(passes, 1)
        for i in 0..<count {
            guard let enc = PassTimer.current.map({
                      buffer.makeComputeCommandEncoder(
                          descriptor: $0.computePass("denoise \(i + 1)"))
                  }) ?? buffer.makeComputeCommandEncoder()
            else { break }
            let last = i == count - 1
            enc.setComputePipelineState(livePipeline)
            enc.setTexture(source, index: 0)
            enc.setTexture(destination, index: 1)
            enc.setTexture(normal, index: 2)
            enc.setTexture(albedo, index: 3)
            enc.setTexture(shadowSource, index: 4)
            enc.setTexture(shadowDestination, index: 5)
            enc.setTexture(direct, index: 6)
            enc.setTexture(unshadowed, index: 7)
            enc.setTexture(shadow, index: 8)
            enc.setTexture(shownDirect, index: 9)
            var params = SIMD4<Float>(
                Float(1 << i), Self.depthSigma,
                Self.shadowSigma[min(i, Self.shadowSigma.count - 1)],
                Self.colourSigma / Float(1 << i))
            enc.setBytes(&params, length: MemoryLayout<SIMD4<Float>>.stride,
                         index: 0)
            var v = SIMD4<Float>(view.forward.x, view.forward.y,
                                 view.forward.z, last ? 1 : 0)
            enc.setBytes(&v, length: MemoryLayout<SIMD4<Float>>.stride,
                         index: 1)
            var pixel = SIMD2<Float>(view.pixelSize, view.pixelAngle)
            enc.setBytes(&pixel, length: MemoryLayout<SIMD2<Float>>.stride,
                         index: 2)
            let w = livePipeline.threadExecutionWidth
            let h = max(livePipeline.maxTotalThreadsPerThreadgroup / w, 1)
            enc.dispatchThreads(
                MTLSize(width: indirect.width, height: indirect.height,
                        depth: 1),
                threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
            enc.endEncoding()
            wrote = wrote || last
            // The histories are read on the first pass and never written:
            // after it the two scratch textures of each kind take turns.
            source = destination
            destination = destination === scratch ? second : scratch
            shadowSource = shadowDestination
            shadowDestination = shadowDestination === shadowScratch
                ? shadowSecond : shadowScratch
        }
        return (source, wrote ? shownDirect : nil)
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

    // The viewport's filter. See `Denoiser.live`.
    #define PENUMBRA \(Denoiser.penumbra)
    kernel void atrousLive(uint2 tid [[thread_position_in_grid]],
                           texture2d<float, access::read> src [[texture(0)]],
                           texture2d<float, access::write> dst [[texture(1)]],
                           texture2d<float, access::read> normalTex [[texture(2)]],
                           texture2d<float, access::read> albedoTex [[texture(3)]],
                           texture2d<float, access::read> shadowSrc [[texture(4)]],
                           texture2d<float, access::write> shadowDst [[texture(5)]],
                           texture2d<float, access::read> directTex [[texture(6)]],
                           texture2d<float, access::read> unshadowedTex [[texture(7)]],
                           texture2d<float, access::read> shadowKept [[texture(8)]],
                           texture2d<float, access::write> shownDirect [[texture(9)]],
                           constant float4 &params [[buffer(0)]],
                           constant float4 &view [[buffer(1)]],
                           constant float2 &pixel [[buffer(2)]]) {
        // step, depth sigma, one-sample shadow sigma, one-sample colour
        // sigma; the view's forward and whether this is the last pass
        int step = int(params.x);
        uint w = src.get_width(), h = src.get_height();
        if (tid.x >= w || tid.y >= h) { return; }

        float3 centreN = normalTex.read(tid).xyz;
        float4 centreAD = albedoTex.read(tid);
        float3 centreA = centreAD.xyz;
        float centreZ = centreAD.w;
        float4 centreCN = src.read(tid);
        float3 centreC = centreCN.xyz;
        float centreS = shadowSrc.read(tid).x;
        float4 centreD = directTex.read(tid);
        // **THE GROUND IS NOT FILTERED.** Nothing bounces off it and
        // nothing falls on it, and every weight below would refuse every
        // neighbour that is not ground too. It is most of the picture —
        // four pixels in five behind 1UBQ — and `atrous` spends
        // twenty-five taps on each of them to arrive back where it
        // started: measured with `--passtiming`, the four passes were
        // 8 ms of a frame whose tracing was 3.
        if (centreAD.w < 0.0) {
            dst.write(centreCN, tid);
            shadowDst.write(float4(centreS), tid);
            if (view.w > 0.5) { shownDirect.write(centreD, tid); }
            return;
        }
        float sigmaC = params.w / sqrt(max(centreCN.w, 1.0));
        // No stop of its own on the wide passes at one sample; from the
        // second on, three times what the lamp's sequence leaves.
        float lampSamples = max(centreD.w, 1.0);
        float sigmaS = (params.z > 1.0 && lampSamples >= 1.5 ? 1.2 : params.z)
            / pow(lampSamples, 0.75);
        // **A COUNT OF NOUGHT IS A PIXEL WITH NOTHING BEHIND IT**
        // (`TemporalReuse` writes one where a drag uncovered a pixel on a
        // frame it did not bounce). It has no value to compare a
        // neighbour's with, so it takes whatever its surface has, and no
        // neighbour takes anything from it.
        bool empty = centreCN.w < 0.5;

        // **HOW FAST THE DISTANCE CHANGES ACROSS THIS SURFACE**, in
        // angstroms a pixel: the tangent of the angle between the normal
        // and the view, times what a pixel covers out there. A face
        // turned 70 degrees from the eye recedes 2.7 pixels' width for
        // each pixel across it, and none of that is an edge.
        float facing = clamp(abs(dot(centreN, view.xyz)), 0.2, 1.0);
        float across = pixel.x + pixel.y * max(centreZ, 0.0);
        float slope = sqrt(1.0 - facing * facing) / facing * across;

        float3 sum = float3(0.0), looseSum = float3(0.0);
        float weightSum = 0.0, looseWeight = 0.0, support = 0.0;
        float shadowSum = 0.0, shadowWeight = 0.0;
        float looseShadow = 0.0, looseShadowWeight = 0.0, room = 0.0;

        for (int dy = -2; dy <= 2; ++dy) {
            for (int dx = -2; dx <= 2; ++dx) {
                int2 q = int2(tid) + int2(dx, dy) * step;
                if (q.x < 0 || q.y < 0 || q.x >= int(w) || q.y >= int(h)) {
                    continue;
                }
                uint2 qu = uint2(q);
                float3 n = normalTex.read(qu).xyz;
                float4 ad = albedoTex.read(qu);
                float4 held = src.read(qu);
                float3 c = held.xyz;
                float has = held.w > 0.5 ? 1.0 : 0.0;
                float s = shadowSrc.read(qu).x;

                float facingEachOther = dot(centreN, n);
                float nw = pow(max(facingEachOther, 0.0), 32.0);
                // **A STOP FOR A SURFACE TOO NARROW TO HAVE NEIGHBOURS.**
                // The rim of a ribbon is three pixels wide and faces
                // sideways, and a water is a sphere ten pixels across:
                // within 32nd-power agreement of the normal there is
                // nothing to average with, so the one sample went through
                // untouched and the rim came out as a row of dashes. This
                // one only refuses a neighbour that faces the other way.
                float lw = clamp(facingEachOther + 0.5, 0.0, 1.0);
                float aw = exp(-length(centreA - ad.xyz) * 12.0);
                float kw = kernelWeights[dx + 2] * kernelWeights[dy + 2];
                // The slope's worth of difference is the surface; what
                // is left over is a step to another one.
                float reach = slope * length(float2(dx, dy)) * float(step);
                float zw = exp(-max(abs(centreZ - ad.w) - reach, 0.0)
                               / params.y);
                float guide = kw * aw * zw;
                float3 dc = centreC - c;
                float cw = empty ? has
                    : has * exp(-dot(dc, dc) / (sigmaC * sigmaC));
                float ds = centreS - s;
                // **A PENUMBRA IS A WIDTH IN ANGSTROMS, not in pixels.**
                // The stop above is open on the first passes, which is
                // right where a penumbra is twenty pixels wide and wrong
                // where an atom is eight: there the shadow's edge is a
                // pixel or two, one sample of it is already nearly the
                // answer, and averaging over six pixels each way spread
                // each atom's shadow over the whole of it (the frames
                // read 2.75 of 255 from the converged picture at
                // 320 x 240 where the unfiltered ones read 2.10). So the
                // shadow's taps fall off with the distance across the
                // surface, whatever that is in pixels.
                float away = length(float2(dx, dy)) * float(step) * across
                    / PENUMBRA;
                float sw = exp(-ds * ds / (sigmaS * sigmaS) - away * away);

                sum += c * guide * nw * cw;
                weightSum += guide * nw * cw;
                looseSum += c * guide * lw * cw;
                looseWeight += guide * lw * cw;
                if (dx != 0 || dy != 0) { support += guide * nw * has; }
                // The shadow's share by both stops as well, and for the
                // same reason. Its room is counted apart: a pixel the drag
                // left with no bounced light still has a shadow.
                if (dx != 0 || dy != 0) { room += guide * nw; }
                shadowSum += s * guide * nw * sw;
                shadowWeight += guide * nw * sw;
                looseShadow += s * guide * lw * sw;
                looseShadowWeight += guide * lw * sw;
            }
        }
        float3 strict = weightSum > 0.0 ? sum / weightSum : centreC;
        float3 loose = looseWeight > 0.0 ? looseSum / looseWeight : centreC;
        // The neighbours carry 0.86 of the kernel between them. Under a
        // quarter of it within the strict stop is a surface with no room.
        float3 result = mix(loose, strict, clamp(support / 0.25, 0.0, 1.0));
        float strictShare = shadowWeight > 0.0 ? shadowSum / shadowWeight
                                               : centreS;
        float looseShare = looseShadowWeight > 0.0
            ? looseShadow / looseShadowWeight : centreS;
        float share = mix(looseShare, strictShare,
                          clamp(room / 0.25, 0.0, 1.0));
        // Filled from its surroundings, it is an estimate now, and the
        // next pass may treat it as one.
        float behind = empty ? (looseWeight > 0.0 ? 1.0 : 0.0) : centreCN.w;
        dst.write(float4(result, behind), tid);
        shadowDst.write(float4(share), tid);
        if (view.w > 0.5) {
            // **THE SMOOTHED SHARE, BACK INTO THE LIGHT IT WAS TAKEN
            // FROM.** With one sample behind the pixel the tracer's
            // unshadowed light is this pixel's exactly. With more, the
            // samples were jittered across the pixel and at an edge they
            // met different surfaces, so there is no one unshadowed light
            // to multiply: the mean is scaled by how far the filter moved
            // the share, which is the same thing wherever the pixel is
            // one surface and leaves an edge its antialiasing.
            float kept = shadowKept.read(tid).x;
            float3 shown = centreD.xyz;
            if (centreD.w < 1.5) {
                shown = unshadowedTex.read(tid).xyz * share;
            } else if (kept > 1e-3) {
                // **NOT AT AN EDGE.** A still view's samples are jittered
                // across the pixel, and beside a silhouette some of them
                // met the ground or another strand: the kept share is then
                // a mixture of two surfaces' and the smoothed one is this
                // surface's alone, so their ratio darkens the part of the
                // pixel that was never in shadow. Measured: with this
                // missing, the settled picture's error rose from 0.99 to
                // 1.16 of 255. An edge keeps its mean as it is — the noise
                // left in one pixel of penumbra on a silhouette is not
                // something anyone can see.
                bool edge = false;
                for (int k = 0; k < 4; ++k) {
                    int2 q = int2(tid) + int2(k == 0 ? -1 : (k == 1 ? 1 : 0),
                                              k == 2 ? -1 : (k == 3 ? 1 : 0));
                    if (q.x < 0 || q.y < 0 || q.x >= int(w)
                        || q.y >= int(h)) { continue; }
                    float z = albedoTex.read(uint2(q)).w;
                    if (z < 0.0 || abs(z - centreZ) - slope > 0.3) {
                        edge = true;
                    }
                }
                if (!edge) { shown = centreD.xyz * (share / kept); }
            }
            shownDirect.write(float4(shown, centreD.w), tid);
        }
    }
    """
}
