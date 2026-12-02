import Testing
import Foundation
@testable import GAWPRender

@Suite("Tier B progressive accumulation · RENDERER.md §2")
struct ProgressiveAccumulationTests {

    static func constantSample(_ v: Float, pixels: Int) -> [Float] {
        [Float](repeating: v, count: pixels * 4)
    }

    /// THE PROPERTY THAT IS THE WHOLE TIER. §2: "the image visibly SETTLES over
    /// ~20 frames rather than showing a preview-quality placeholder."
    ///
    /// So every intermediate frame must be a CORRECT image at a lower sample
    /// count — never a placeholder to be replaced. A running mean has that
    /// property; a running sum does not, and would invite displaying an
    /// un-normalised buffer, which is exactly the placeholder behaviour §2 is
    /// written against.
    @Test("every intermediate frame is a valid image, not a placeholder")
    func everyFrameIsValid() {
        var acc = ProgressiveAccumulator(width: 4, height: 4)
        #expect(!acc.hasImage, "nothing to show before the first sample")

        // Twenty identical samples: the mean must equal the sample at EVERY
        // step, not just at the end.
        for n in 1...20 {
            acc.accumulate(Self.constantSample(0.5, pixels: 16))
            #expect(acc.hasImage)
            #expect(acc.sampleCount == n)
            for v in acc.mean {
                #expect(abs(v - 0.5) < 1e-5,
                        "frame \(n) held \(v), not a valid image")
            }
        }
    }

    /// A mean, not a sum: the average of 0 and 1 is 0.5 at two samples, and a
    /// buffer holding 1.0 would be an un-normalised sum.
    @Test("the accumulator holds a mean")
    func isAMean() {
        var acc = ProgressiveAccumulator(width: 2, height: 2)
        acc.accumulate(Self.constantSample(0, pixels: 4))
        acc.accumulate(Self.constantSample(1, pixels: 4))
        for v in acc.mean {
            #expect(abs(v - 0.5) < 1e-5, "got \(v), expected the mean 0.5")
        }
        // A third sample moves it to 1/3 · (0+1+1) = 0.667.
        acc.accumulate(Self.constantSample(1, pixels: 4))
        for v in acc.mean {
            #expect(abs(v - 2.0 / 3.0) < 1e-5, "got \(v)")
        }
    }

    /// Accumulating across a change blends two different scenes into an image
    /// of NEITHER — which reads as a bug and is worse than starting again.
    @Test("any change that moves geometry or the camera resets accumulation")
    func changesReset() {
        // EVERY RESET REASON, from allCases. All five were listed and
        // correct; nothing asserted the list was complete, so a sixth reason
        // would be added to the enum and silently left unverified here —
        // and an accumulation that fails to reset shows a STALE image, which
        // R2 calls a plausible wrong answer.
        for reason in AccumulationReset.allCases {
            var acc = ProgressiveAccumulator(width: 2, height: 2)
            acc.accumulate(Self.constantSample(1, pixels: 4))
            #expect(acc.sampleCount == 1)
            acc.reset(reason)
            #expect(acc.sampleCount == 0, "\(reason) did not reset")
            #expect(!acc.hasImage)
            #expect(acc.lastReset == reason,
                    "the reason must be recorded, not just the fact")
            // The buffer is cleared, not left holding the old scene.
            for v in acc.mean { #expect(v == 0) }
        }
    }

    /// §2's budgets, verbatim: 8.3 ms interactive, ~250 ms settled, <1 s
    /// publication.
    @Test("the tier budgets are the ones §2 states")
    func budgets() {
        #expect(RenderTier.interactive.budgetMilliseconds == 8.3)
        #expect(RenderTier.settled.budgetMilliseconds == 250)
        #expect(RenderTier.publication.budgetMilliseconds == 1000)
    }

    /// §2: "Dynamic resolution during interaction (0.7× while dragging, full
    /// res when settled)… is most of how 120 Hz is held on a capsid."
    @Test("resolution scales down only during interaction")
    func dynamicResolution() {
        // §2's 0.7× was reversed on 2026-12-02: a traced drag at 0.7×
        // stair-steps every silhouette. See `RenderTier.resolutionScale`.
        #expect(RenderTier.interactive.resolutionScale == 1.0)
        #expect(RenderTier.settled.resolutionScale == 1.0)
        #expect(RenderTier.publication.resolutionScale == 1.0)
    }

    /// The resolution switch is exactly the transition that must reset
    /// accumulation — samples taken at 0.7× are not samples of the same image.
    @Test("interacting and settling both reset, and the tier follows")
    func tierTransitionsReset() {
        var s = TierScheduler(width: 8, height: 8)
        #expect(s.tier == .interactive)

        s.settle()
        #expect(s.tier == .settled)
        for _ in 0..<5 { s.accumulate(Self.constantSample(1, pixels: 64)) }
        #expect(s.accumulator.sampleCount == 5)

        // A drag discards the settled image: it was rendered at a different
        // resolution and a different camera.
        s.beginInteraction()
        #expect(s.tier == .interactive)
        #expect(s.accumulator.sampleCount == 0)
        #expect(s.accumulator.lastReset == .tierChanged)
    }

    /// Tier A must not accumulate: it is the 8.3 ms budget, and samples taken
    /// during a drag are of a moving camera.
    @Test("accumulation only happens in tier B")
    func onlyTierBAccumulates() {
        var s = TierScheduler(width: 4, height: 4)
        #expect(!s.shouldAccumulate, "tier A should not accumulate")
        s.accumulate(Self.constantSample(1, pixels: 16))
        #expect(s.accumulator.sampleCount == 0,
                "a sample was accumulated during interaction")

        s.settle()
        #expect(s.shouldAccumulate)
        s.accumulate(Self.constantSample(1, pixels: 16))
        #expect(s.accumulator.sampleCount == 1)
    }

    /// §2: "settles over ~20 frames". Convergence stops there rather than
    /// accumulating for ever, and the state is reported rather than guessed.
    @Test("convergence is measured and stops at the sample target")
    func convergesAndStops() {
        var s = TierScheduler(width: 2, height: 2)
        s.settle()
        #expect(!s.isConverged)
        for _ in 0..<20 { s.accumulate(Self.constantSample(1, pixels: 4)) }
        #expect(s.isConverged)
        #expect(s.accumulator.sampleCount == 20)
        #expect(!s.shouldAccumulate, "it kept accumulating past the target")

        // Further samples are ignored rather than silently overshooting.
        s.accumulate(Self.constantSample(0, pixels: 4))
        #expect(s.accumulator.sampleCount == 20)
        #expect(s.accumulator.convergence(target: 20) == 1.0)
        #expect(s.accumulator.convergence(target: 40) == 0.5)
    }

    /// The per-sample budget is DERIVED from §2's 250 ms and the sample target,
    /// so changing the target cannot silently break the budget.
    @Test("the per-sample budget follows from the tier budget")
    func perSampleBudget() {
        var s = TierScheduler(width: 2, height: 2)
        #expect(abs(s.millisecondsPerSample - 12.5) < 1e-9,
                "250 ms over 20 samples is 12.5 ms each")
        s.sampleTarget = 50
        #expect(abs(s.millisecondsPerSample - 5.0) < 1e-9)
        // And a degenerate target does not divide by zero.
        s.sampleTarget = 0
        #expect(s.millisecondsPerSample == 250)
    }

    @Test("convergence of an empty target does not divide by zero")
    func degenerateConvergence() {
        let acc = ProgressiveAccumulator(width: 1, height: 1)
        #expect(acc.convergence(target: 0) == 1)
    }
}
