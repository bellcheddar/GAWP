// TemporalReuse.swift — a moving traced frame borrows from the one before.
//
// A frame traced while the camera moves is ONE sample: the accumulator is
// reset by every movement, because averaging frames from two cameras smears.
// So a drag was a sequence of unrelated one-sample images, each filtered on
// its own, and the speckle the filter could not remove boiled from frame to
// frame — the thing Marc sees as a figure that is not smooth while it turns.
//
// `Denoiser.swift` says why there was no temporal half: "This renderer
// traces a still figure from a stationary camera, so there is no motion to
// vector and no history to reproject". That stopped being true when a drag
// began to trace (aa5dda0). The motion is the camera's, which is known
// exactly, so there is no motion-vector buffer to render: the first hit's
// distance is already in the albedo guide, the world point follows from it,
// and last frame's view-projection says where that point was on screen.
//
// WHAT IS REUSED, AND WHEN IT IS REFUSED. For each pixel the world point is
// projected into the previous frame. The history there is used only if the
// previous frame saw THE SAME SURFACE at that pixel: the distance from the
// previous eye must agree and so must the albedo. Anything newly uncovered
// starts again from this frame's sample, so nothing is smeared across a
// silhouette — the failure the accumulator's reset exists to prevent.
//
// TWO HISTORIES, BECAUSE THE LIGHT MOVES WITH THE CAMERA. The key and fill
// are fixed to the view, so a turn changes the direct shading — and the
// shadows — of a point that has not moved, and history carried across it is
// lit from where the camera WAS. The first version reused the whole pixel
// for six frames whatever the camera did, and measured exactly that: at one
// degree a frame the reused frame was further from the converged image than
// the frame with no reuse at all (2.29 against 1.70 of 255, 1UBQ as
// spheres). So the tracer hands over the first hit's direct light
// separately, and:
//
//   * the INDIRECT light — the sky an escaping bounce collects, and what
//     arrives off the rest of the molecule — belongs to the surface and not
//     to the view, and keeps its whole history however the camera turns;
//   * the DIRECT light keeps none across a move and all of it at rest. It
//     kept six frames through a slow turn until the first sample of a view
//     was traced without jitter (`RayTracedTierC.trace(centred:)`): a
//     moving frame's direct light is exact now, with nothing for a history
//     to average away and everything for it to smear.
//
// THE TWO HALVES LEAVE HERE APART, because only one of them is noise. See
// `MovingFrame`.

import Foundation
import Metal
import simd

final class TemporalReuse {

    /// The longest history a pixel may carry, in frames, and so the number
    /// of samples the accumulator's own mean must have behind it before
    /// `tracedLiveFrame` hands over to it.
    ///
    /// **SIXTEEN, NOT SIX**, since 2026-12-01 (the third time). What is
    /// kept this long is the INDIRECT light, which belongs to the surface:
    /// the molecule does not deform under a drag, so a point's view of the
    /// sky is the same from every camera and its history never goes stale.
    /// Six frames left that term at 1/√6 of a one-sample frame's noise and
    /// it boiled; sixteen is 1/4.
    static let maxHistory = 16

    /// How many frames of DIRECT light may be reused.
    ///
    /// **NONE ACROSS A MOVE, ALL OF THEM AT REST.** The first sample of a
    /// view is traced with no random choice before the bounce
    /// (`RayTracedTierC.trace(centred:)`), so the direct light of a moving
    /// frame has no noise in it for a history to average away, and the lamp
    /// is fixed to the camera, so history carried across a turn is lit from
    /// where the camera was. It used to keep between one and six frames
    /// according to the turn, which traded one of those for the other.
    ///
    /// At rest the samples after the first are jittered — the lens and the
    /// lamp's width — and those do converge by being averaged.
    static func directHistoryLimit(moved: Bool) -> Int {
        moved ? 1 : maxHistory
    }

    /// The history 1.55 kept, for `blend(split: false)`: six frames of
    /// everything, the direct light fewer as the turn per frame grew.
    static let legacyHistory = 6

    /// How many frames of direct light 1.55 reused, given how far the view
    /// turned since the last one. Its direct light was jittered and so had
    /// noise worth averaging; measured then on 1UBQ as spheres, six frames
    /// won at a quarter of a degree (1.37 against 1.63), broke even at half
    /// a degree and lost at one.
    static func directHistoryLimit(turnDegrees d: Float) -> Int {
        guard d.isFinite else { return 1 }
        return max(1, min(legacyHistory, Int((1.5 / max(d, 0.01)).rounded())))
    }

    private struct Uniforms {
        var inverseViewProjection: simd_float4x4
        var previousViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var previousEye: SIMD4<Float>
        var params: SIMD4<Float>   // indirect limit, valid, direct limit, 0
    }

    private let device: MTLDevice
    private let pipeline: MTLComputePipelineState
    private var history: MTLTexture?
    private var next: MTLTexture?
    private var output: MTLTexture?
    private var directHistory: MTLTexture?
    private var directNext: MTLTexture?
    private var previousGuide: MTLTexture?
    private var previousCamera: Camera?
    private var previousSource: ObjectIdentifier?
    private var previousBuild = -1

    init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "reproject") else {
            throw RayTraceError.unsupported
        }
        pipeline = try device.makeComputePipelineState(function: fn)
    }

    /// Forgets the history. The next frame starts from its own sample.
    func reset() { previousCamera = nil }

    private func ensure(width: Int, height: Int) -> Bool {
        if let h = history, h.width == width, h.height == height,
           next != nil, output != nil, previousGuide != nil { return true }
        let d = MTLTextureDescriptor()
        d.pixelFormat = RayTracedTierC.outputFormat
        d.width = width; d.height = height
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        history = device.makeTexture(descriptor: d)
        next = device.makeTexture(descriptor: d)
        output = device.makeTexture(descriptor: d)
        directHistory = device.makeTexture(descriptor: d)
        directNext = device.makeTexture(descriptor: d)
        previousGuide = device.makeTexture(descriptor: d)
        previousCamera = nil
        return history != nil && next != nil && output != nil
            && directHistory != nil && directNext != nil
            && previousGuide != nil
    }

    /// Blends this frame's light with what the last frame held at the same
    /// world point: the indirect over `maxHistory` frames, the direct over
    /// as many only while the camera is still. Returns the blended picture
    /// and its two halves apart, each with the number of frames behind a
    /// pixel in its ALPHA — the denoiser reads the indirect's to know how
    /// much noise is left there.
    ///
    /// `sample` is the tracer's raw output for this frame, `direct` the
    /// first hit's direct light out of it, and `guide` its
    /// albedo guide, with the first hit's distance from the eye in w and a
    /// negative w where the ray met nothing. `tracer` identifies the scene:
    /// a rebuilt tracer is a different figure, and its history is not this
    /// one's.
    func blend(sample: MTLTexture, direct: MTLTexture,
                      guide: MTLTexture,
                      camera: Camera, tracer: RayTracedTierC,
                      /// `false` keeps 1.55's limits. See `legacyHistory`.
                      split: Bool = true,
                      in buffer: MTLCommandBuffer)
        -> (picture: MTLTexture, indirect: MTLTexture, direct: MTLTexture)? {
        guard ensure(width: sample.width, height: sample.height),
              let history, let next, let output, let previousGuide,
              let directHistory, let directNext
        else { return nil }
        let aspect = Float(sample.width) / Float(max(sample.height, 1))
        let sameScene = previousSource == ObjectIdentifier(tracer)
            && previousBuild == tracer.buildCount
        let before = sameScene ? previousCamera : nil
        var directLimit = 1
        if let before {
            directLimit = split
                ? Self.directHistoryLimit(moved: before != camera)
                : Self.directHistoryLimit(turnDegrees: Camera.deviation(
                    before.orientation, camera.orientation))
        }
        let prior = before ?? camera
        let e = camera.eye, pe = prior.eye
        var u = Uniforms(
            inverseViewProjection: camera.viewProjection(aspect: aspect).inverse,
            previousViewProjection: prior.viewProjection(aspect: aspect),
            eye: SIMD4(e.x, e.y, e.z, 1),
            previousEye: SIMD4(pe.x, pe.y, pe.z, 1),
            params: SIMD4(Float(split ? Self.maxHistory : Self.legacyHistory),
                          before == nil ? 0 : 1,
                          Float(directLimit), 0))
        guard let enc = (PassTimer.current.map { buffer.makeComputeCommandEncoder(descriptor: $0.computePass("temporal reuse")) } ?? buffer.makeComputeCommandEncoder()) else { return nil }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(sample, index: 0)
        enc.setTexture(guide, index: 1)
        enc.setTexture(history, index: 2)
        enc.setTexture(previousGuide, index: 3)
        enc.setTexture(next, index: 4)
        enc.setTexture(direct, index: 5)
        enc.setTexture(output, index: 6)
        enc.setTexture(directHistory, index: 7)
        enc.setTexture(directNext, index: 8)
        enc.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: sample.width, height: sample.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        enc.endEncoding()
        // This frame's guide is the next frame's "what was there".
        if let blit = buffer.makeBlitCommandEncoder() {
            blit.copy(from: guide, sourceSlice: 0, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                      sourceSize: MTLSize(width: guide.width,
                                          height: guide.height, depth: 1),
                      to: previousGuide, destinationSlice: 0,
                      destinationLevel: 0,
                      destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            blit.endEncoding()
        }
        self.history = next
        self.next = history
        self.directHistory = directNext
        self.directNext = directHistory
        previousCamera = camera
        previousSource = ObjectIdentifier(tracer)
        previousBuild = tracer.buildCount
        // After the swap `history` and `directHistory` are what this frame
        // wrote: the two halves of `output`, apart, each with its own count
        // in alpha.
        guard let kept = self.history, let keptDirect = self.directHistory
        else { return nil }
        return (output, kept, keptDirect)
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4x4 inverseViewProjection;
        float4x4 previousViewProjection;
        float4 eye;
        float4 previousEye;
        float4 params;   // indirect limit, valid, direct limit, 0
    };

    kernel void reproject(uint2 tid [[thread_position_in_grid]],
                          texture2d<float, access::read> sampleTex [[texture(0)]],
                          texture2d<float, access::read> guideTex [[texture(1)]],
                          texture2d<float, access::read> historyTex [[texture(2)]],
                          texture2d<float, access::read> previousGuideTex [[texture(3)]],
                          texture2d<float, access::write> nextTex [[texture(4)]],
                          texture2d<float, access::read> directTex [[texture(5)]],
                          texture2d<float, access::write> outTex [[texture(6)]],
                          texture2d<float, access::read> directHistoryTex [[texture(7)]],
                          texture2d<float, access::write> directNextTex [[texture(8)]],
                          constant Uniforms &u [[buffer(0)]]) {
        uint w = outTex.get_width(), h = outTex.get_height();
        if (tid.x >= w || tid.y >= h) { return; }
        float3 current = sampleTex.read(tid).xyz;
        // What reached this pixel by way of a bounce: the whole sample
        // less the first hit's direct light. This is what is kept between
        // frames; `nextTex` holds it and `outTex` is the picture.
        float4 direct4 = directTex.read(tid);
        float3 direct = direct4.xyz;
        // **DID THIS PIXEL TRACE ITS BOUNCE THIS FRAME?**
        //
        // While the view moves, one pixel of each 2x2 block does — see the
        // phase in `RayTracedTierC`'s kernel. For the other three `current`
        // holds the direct light alone, so `current - direct` would be
        // zero, and mixing that in would walk the indirect down towards
        // black at 1/n a frame. The alpha says which, and the three
        // without it keep what they had.
        bool hasIndirect = direct4.w > 0.5;
        float3 indirect = max(current - direct, 0.0);
        if (!hasIndirect) {
            // **THE NEIGHBOUR THAT DID TRACE IT**, for the frames where
            // there is no history to keep: a disocclusion, the first frame
            // of a figure, a pixel the reprojection rejects. Indirect is
            // low frequency, so the one traced pixel of this 2x2 block is
            // a better stand-in than black, and it is one block away at
            // most. Without this the holes appear exactly at silhouettes,
            // which is where history fails and where the eye is.
            uint2 base = tid & ~uint2(1u, 1u);
            for (uint dy = 0; dy < 2; ++dy) {
                for (uint dx = 0; dx < 2; ++dx) {
                    uint2 q = base + uint2(dx, dy);
                    if (q.x >= w || q.y >= h) { continue; }
                    float4 qd = directTex.read(q);
                    if (qd.w <= 0.5) { continue; }
                    indirect = max(sampleTex.read(q).xyz - qd.xyz, 0.0);
                }
            }
        }
        direct = current - max(current - direct, 0.0);
        float4 guide = guideTex.read(tid);
        // Nothing here, or nothing to reuse: this frame's sample, alone.
        if (guide.w < 0.0 || u.params.y < 0.5) {
            nextTex.write(float4(indirect, 1.0), tid);
            directNextTex.write(float4(direct, 1.0), tid);
            outTex.write(float4(current, 1.0), tid);
            return;
        }
        // The world point this pixel's first hit was at. The guide holds
        // its distance from the eye, and the pixel says which way.
        float2 ndc = (float2(tid) + 0.5) / float2(w, h) * 2.0 - 1.0;
        ndc.y = -ndc.y;
        float4 farH = u.inverseViewProjection * float4(ndc, 1.0, 1.0);
        float3 dir = normalize(farH.xyz / farH.w - u.eye.xyz);
        float3 p = u.eye.xyz + dir * guide.w;

        float4 clip = u.previousViewProjection * float4(p, 1.0);
        if (clip.w <= 0.0) {
            nextTex.write(float4(indirect, 1.0), tid);
            directNextTex.write(float4(direct, 1.0), tid);
            outTex.write(float4(current, 1.0), tid);
            return;
        }
        float2 prev = clip.xy / clip.w;
        float2 uv = float2(prev.x * 0.5 + 0.5, 0.5 - prev.y * 0.5);
        if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
            nextTex.write(float4(indirect, 1.0), tid);
            directNextTex.write(float4(direct, 1.0), tid);
            outTex.write(float4(current, 1.0), tid);
            return;
        }
        // THE SAME SURFACE, or no history — judged tap by tap. The point
        // lands between four of last frame's pixels, and near a silhouette
        // some of those four are another atom or the ground. Each is kept
        // only if the previous eye recorded THIS point's distance and
        // albedo there, and the bilinear weights are renormalised over the
        // ones that pass: a plain bilinear fetch would bleed the ground
        // into every edge, and a single nearest tap throws away the whole
        // history wherever that one pixel happens to be the neighbour.
        //
        // Half-float guides are good to about an eighth of an ångström at
        // a hundred, so the tolerance grows with the distance.
        float expected = length(p - u.previousEye.xyz);
        float slack = max(0.5, expected * 0.006);
        float2 pos = uv * float2(w, h) - 0.5;
        float2 base = floor(pos);
        float2 f = pos - base;
        float3 sum = float3(0.0), directSum = float3(0.0);
        float count = 0.0, directCount = 0.0, weight = 0.0;
        for (int dy = 0; dy <= 1; ++dy) {
            for (int dx = 0; dx <= 1; ++dx) {
                int2 q = int2(base) + int2(dx, dy);
                if (q.x < 0 || q.y < 0 || q.x >= int(w) || q.y >= int(h)) {
                    continue;
                }
                float4 was = previousGuideTex.read(uint2(q));
                if (was.w < 0.0 || abs(was.w - expected) > slack
                    || length(was.xyz - guide.xyz) > 0.1) { continue; }
                float bw = (dx == 0 ? 1.0 - f.x : f.x)
                         * (dy == 0 ? 1.0 - f.y : f.y);
                float4 held = historyTex.read(uint2(q));
                float4 heldDirect = directHistoryTex.read(uint2(q));
                sum += held.xyz * bw;
                count += max(held.w, 1.0) * bw;
                directSum += heldDirect.xyz * bw;
                directCount += max(heldDirect.w, 1.0) * bw;
                weight += bw;
            }
        }
        if (weight < 0.05) {
            nextTex.write(float4(indirect, 1.0), tid);
            directNextTex.write(float4(direct, 1.0), tid);
            outTex.write(float4(current, 1.0), tid);
            return;
        }
        // **A PIXEL THAT DID NOT TRACE ITS BOUNCE ADDS NOTHING TO THE
        // AVERAGE; it keeps it.** `n` does not advance either: the count is
        // how many samples are behind this estimate, and this frame
        // contributed none.
        float n = hasIndirect ? min(count / weight + 1.0, u.params.x)
                              : max(count / weight, 1.0);
        float3 kept = hasIndirect ? mix(sum / weight, indirect, 1.0 / n)
                                  : sum / weight;
        nextTex.write(float4(kept, n), tid);
        float nd = min(directCount / weight + 1.0, u.params.z);
        float3 keptDirect = mix(directSum / weight, direct, 1.0 / nd);
        directNextTex.write(float4(keptDirect, nd), tid);
        // The alpha is the DIRECT count: that is where the noise the
        // denoiser has left to deal with is.
        outTex.write(float4(keptDirect + kept, nd), tid);
    }
    """
}
