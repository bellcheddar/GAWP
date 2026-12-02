// Task 4.12 — tier B progressive accumulation. `RENDERER.md` §2.
//
// §2's claim about this tier is specific: "Tier B is the differentiator and
// nobody currently does it: the image visibly **settles** over ~20 frames
// rather than showing a preview-quality placeholder."
//
// So the behaviour being built is not "render better when idle". It is that the
// image is CONTINUOUSLY VALID while improving — every intermediate frame is a
// correct image at a lower sample count, never a placeholder to be replaced.
// That distinction is the whole user-visible difference: a settling image can
// be looked at while it settles, and a placeholder cannot.
//
// Three properties follow, and all three are testable without a GPU:
//
//   1. The accumulator is a MEAN, so frame N is a valid image for every N.
//   2. Any scene or camera change RESETS it, because accumulating across a
//      change blends two different scenes into an image of neither — which
//      looks like a bug and is worse than starting again.
//   3. Convergence is MEASURED, not assumed: §2 budgets ~250 ms, and the tier
//      has to be able to say whether it met that.
//
// §2's other claim here — dynamic resolution, "0.7× while dragging, full res
// when settled… nearly free, and is most of how 120 Hz is held on a capsid" —
// belongs to the same state machine, because the resolution switch is exactly
// the transition that must reset accumulation.

import Foundation

/// Which tier is currently producing frames.
public enum RenderTier: String, Sendable, Equatable {
    /// During drag. §2: 8.3 ms budget, impostor raster + SSAO.
    case interactive
    /// Camera stopped. §2: ~250 ms, progressive accumulation.
    case settled
    /// On export. §2: <1 s, path traced.
    case publication

    /// §2's own budgets, in milliseconds.
    public var budgetMilliseconds: Double {
        switch self {
        case .interactive: 8.3
        case .settled: 250
        case .publication: 1000
        }
    }

    /// **EVERY TIER RENDERS EVERY PIXEL, which reverses §2.**
    ///
    /// §2 asks for "dynamic resolution during interaction (0.7× while
    /// dragging, full res when settled)… standard in games, absent from
    /// every molecular viewer, nearly free, and… most of how 120 Hz is held
    /// on a capsid". That was written for a RASTERED drag, where the
    /// upscale hides under the rasteriser's own hard edges.
    ///
    /// Since 1.53 a drag PATH TRACES, and 0.7× upscales a one-sample
    /// denoised image: every silhouette stair-steps, and no denoiser mends
    /// it, because aliasing is missing resolution rather than noise. Marc
    /// saw both and ruled on 2026-12-02: *"Use full sharpened resolution
    /// while turning"*.
    ///
    /// The case stays, and so does the property, because the tier still
    /// means "the camera is moving" and the next thing to be traded away
    /// under the hand will be traded here. What it no longer does is trade
    /// pixels. See `RENDERER.md` §2 and its decision log.
    public var resolutionScale: Double {
        switch self {
        case .interactive, .settled, .publication: 1.0
        }
    }
}

/// What invalidates accumulated samples.
///
/// Named rather than boolean because the reason matters: a scene edit and a
/// camera move both reset, but a *style* change that does not move geometry
/// could in principle be accumulated over. Keeping the causes distinct means
/// that optimisation stays available instead of being lost to a bare `reset()`.
/// `CaseIterable` so a guard can cover every reason without keeping its own
/// copy of the list. `ProgressiveAccumulationTests` had all five written out,
/// which was correct and would have drifted the moment a sixth was added —
/// and a reset that is missed shows a STALE image, which R2 calls a plausible
/// wrong answer.
public enum AccumulationReset: String, Sendable, Equatable, CaseIterable {
    case cameraMoved
    case sceneChanged
    case resolutionChanged
    case tierChanged
    case lightingChanged
}

/// A progressive accumulator over one pixel buffer.
///
/// Stores the running MEAN rather than a sum, so the buffer is a displayable
/// image at every sample count. A sum would need a division before display and
/// would overflow at high sample counts — and more importantly it would invite
/// showing the un-normalised buffer, which is the placeholder behaviour §2 is
/// written against.
public struct ProgressiveAccumulator: Sendable {
    public let width: Int
    public let height: Int
    /// Running mean, RGBA per pixel.
    public private(set) var mean: [Float]
    public private(set) var sampleCount: Int = 0
    public private(set) var lastReset: AccumulationReset?

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.mean = [Float](repeating: 0, count: width * height * 4)
    }

    public var pixelCount: Int { width * height }

    /// Whether the buffer currently holds a valid image.
    ///
    /// False only before the first sample. §2's claim is that every frame is
    /// valid, so this is the one state where there is nothing to show.
    public var hasImage: Bool { sampleCount > 0 }

    /// Folds one new sample into the running mean.
    ///
    /// The incremental form `mean += (sample − mean) / n` rather than
    /// `sum / n`: it keeps the buffer displayable at every step and does not
    /// grow without bound.
    public mutating func accumulate(_ sample: [Float]) {
        precondition(sample.count == mean.count,
                     "sample size does not match the accumulator")
        sampleCount += 1
        let n = Float(sampleCount)
        for i in 0..<mean.count {
            mean[i] += (sample[i] - mean[i]) / n
        }
    }

    /// Discards accumulated samples.
    ///
    /// §2's behaviour depends on this being unconditional for any change that
    /// moves geometry or the camera: accumulating across a change blends two
    /// different scenes into an image of NEITHER, which reads as a bug and is
    /// worse than starting again.
    public mutating func reset(_ reason: AccumulationReset) {
        sampleCount = 0
        lastReset = reason
        for i in 0..<mean.count { mean[i] = 0 }
    }

    /// An estimate of how converged the image is, 0…1.
    ///
    /// Sample count against the target, not a noise measurement: a real noise
    /// estimate needs a second buffer and §2's criterion is about time to a
    /// sample target. Reported so the interface can show settling honestly
    /// rather than guessing.
    public func convergence(target: Int) -> Double {
        guard target > 0 else { return 1 }
        return min(1, Double(sampleCount) / Double(target))
    }
}

/// The tier state machine.
///
/// Holds the rule that §2 states in prose: interaction drops to tier A at 0.7×,
/// and stopping promotes to tier B, which accumulates until its budget or its
/// sample target is reached.
public struct TierScheduler: Sendable {
    public private(set) var tier: RenderTier = .interactive
    /// §2: "the image visibly settles over ~20 frames".
    public var sampleTarget = 20
    public private(set) var accumulator: ProgressiveAccumulator

    public init(width: Int, height: Int) {
        self.accumulator = ProgressiveAccumulator(width: width, height: height)
    }

    /// The user is interacting. Drops to tier A and discards accumulation.
    public mutating func beginInteraction() {
        if tier != .interactive {
            accumulator.reset(.tierChanged)
            tier = .interactive
        }
    }

    /// The camera stopped. Promotes to tier B and starts accumulating.
    public mutating func settle() {
        if tier != .settled {
            accumulator.reset(.tierChanged)
            tier = .settled
        }
    }

    /// Anything that moves geometry or the camera.
    public mutating func invalidate(_ reason: AccumulationReset) {
        accumulator.reset(reason)
    }

    /// Whether tier B should keep taking samples.
    public var shouldAccumulate: Bool {
        tier == .settled && accumulator.sampleCount < sampleTarget
    }

    /// Whether the settled image has finished converging.
    public var isConverged: Bool {
        accumulator.sampleCount >= sampleTarget
    }

    /// Per-sample budget to meet §2's ~250 ms over the sample target.
    ///
    /// Stated as a derived number rather than a constant so that changing the
    /// sample target cannot silently break the budget.
    public var millisecondsPerSample: Double {
        RenderTier.settled.budgetMilliseconds / Double(max(sampleTarget, 1))
    }

    public mutating func accumulate(_ sample: [Float]) {
        guard shouldAccumulate else { return }
        accumulator.accumulate(sample)
    }
}
