import Testing
import Foundation
import Metal
@testable import GAWPRender
@testable import GAWPData
@testable import GAWPGrammar

/// **WHAT ONE BOUNCE COSTS THE PICTURE, since a drag now uses one.**
///
/// Marc, of build 68: *"molecule now flickers and stutters on rotation"*.
/// Showing every frame of a drag — which is what fixed "not rotating at
/// all" — put the cost of a full-resolution traced frame in front of the
/// eye for the first time. On 6VXX it measured **31.78 ms median, 86.06 ms
/// p95** against an 11.7 ms budget, so the picture arrived every 16.7 ms
/// sometimes and every 50 ms at others, which is the stutter.
///
/// `RENDERER.md` forbids the usual fix: Marc ruled *"use full sharpened
/// resolution while turning"* after watching 0.7× stair-step every
/// silhouette. Bounces are not resolution, so a moving frame takes one and
/// a settled frame two.
///
/// | 6VXX, during a drag | 2 bounces | 1 while moving |
/// |---|---|---|
/// | frames per second | 47.2 | **57.9** |
/// | frame interval p95 | 31.1 ms | **16.8 ms** |
/// | GPU median | 31.78 ms | **13.80 ms** |
///
/// **AND IT WAS REVERTED, because the hand-over costs more than the
/// stutter.** The settled picture keeps two bounces, so at the release the
/// eye meets the difference between them:
///
/// | moves a pixel by | |
/// |---|---|
/// | dropping the second bounce | **5.82** |
/// | one whole sample of noise | 2.63 |
///
/// The lighting change is 2.2× more visible than the noise it was meant to
/// hide, which would make the release the most noticeable thing about a
/// drag — a plausible wrong answer, which R2 forbids. This test holds that
/// measurement so the idea is not had twice.
@Suite("one bounce while moving", .serialized,
       .disabled(if: Pregate.isFast, Pregate.reason))
struct MovingBouncesTests {
    @Test("the second bounce changes the picture less than the noise does")
    func handover() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        try #require(device.supportsRaytracing)
        let w = MotionFlickerTests.width, h = MotionFlickerTests.height
        let ground = MotionFlickerTests.ground
        let (tracer, camera) = try DenoiseErrorTests.build(
            ["hide water", "show the protein as cartoon"],
            device: device, width: w, height: h)
        let renderer = try ImpostorRenderer(device: device)

        func luma(_ f: ImpostorRenderer.Frame) -> [Double] {
            MotionFlickerTests.luma(f).map(Double.init)
        }
        let one = try renderer.renderTraced(tracer, camera: camera,
                                            width: w, height: h,
                                            samples: 64, bounces: 1,
                                            background: ground)
        let two = try renderer.renderTraced(tracer, camera: camera,
                                            width: w, height: h,
                                            samples: 64, bounces: 2,
                                            background: ground)
        let a = luma(one), b = luma(two)
        #expect(a.count == b.count && !a.isEmpty)
        var sum = 0.0
        for i in 0..<min(a.count, b.count) { sum += abs(a[i] - b[i]) }
        let bounceDifference = sum / Double(min(a.count, b.count))

        // And what ONE SAMPLE of noise does to the same view, which is what
        // the eye is already being shown every frame of a drag.
        let noisy = try renderer.renderTraced(tracer, camera: camera,
                                              width: w, height: h,
                                              samples: 1, bounces: 2,
                                              background: ground)
        let n = luma(noisy)
        var noiseSum = 0.0
        for i in 0..<min(n.count, b.count) { noiseSum += abs(n[i] - b[i]) }
        let noise = noiseSum / Double(min(n.count, b.count))

        print(String(format:
            "bounces   dropping the second bounce moves a pixel %.4f; "
            + "one sample of noise moves it %.4f", bounceDifference, noise))

        // **AND THIS IS WHY A MOVING FRAME STILL TAKES TWO.**
        //
        // The fix was written, measured and reverted in that order. One
        // bounce while moving bought everything it promised — 6VXX went
        // 47.2 fps to 57.9, frame interval p95 31.1 ms to 16.8, GPU median
        // 31.78 ms to 13.80 — and it cost more than it bought, because the
        // settled picture keeps both bounces and the eye meets the
        // difference at the release.
        #expect(bounceDifference > noise, """
            dropping the second bounce now changes a pixel by \
            \(String(format: "%.4f", bounceDifference)), LESS than the \
            \(String(format: "%.4f", noise)) one sample of noise already \
            changes it. That reverses the measurement this test was \
            written around, so one bounce while moving is worth trying \
            again — see the drag figures in the comment above.
            """)
    }
}
