// DragResolution.swift — whether a traced drag can afford every pixel.
//
// `RENDERER.md` §2 renders a drag at 0.7× when a frame at full size does not
// fit the display's interval. Which it is has to be decided from what moving
// frames actually cost, and decided ONCE: every change of resolution
// reallocates the tracer's float targets, throws away the history a moving
// frame is smoothed with, and is visible as the figure changing sharpness
// under the hand.
//
// Until 2026-12-01 the decision was two thresholds on the recent GPU time at
// whatever resolution was in force: down to 0.7× above the budget, back to
// full below 60% of it. A frame at 0.7× has 49% of the pixels, so a figure
// that costs 1.2 budgets at full size costs 0.59 at 0.7× — under the second
// threshold. Any figure between 1.0 and 1.22 budgets goes down, comes back
// thirty frames later, finds itself over budget and goes down again, for as
// long as the button is held. That is arithmetic and `DragResolutionTests`
// reproduces it; neither fixture sits in the band on this machine (1UBQ is
// 0.92 budgets, over the line only when the machine is busy, and 1ATP
// between 1.6 and 1.9), so it was not seen on one.
//
// The same window was also fed every frame the GPU drew, and a settled
// figure being re-presented costs almost nothing, so the first frames of a
// drag were judged by frames that traced nothing.
//
// So the cost is kept PER PIXEL and the question asked is always the same
// one, whatever resolution the answer was measured at: what would a frame
// at full size take?

import Foundation

public struct DragResolution: Sendable, Equatable {

    /// §2's drag resolution, as a linear scale.
    public static let reduced = RenderTier.interactive.resolutionScale

    /// How many moving frames the decision rests on.
    public static let window = 30
    /// Fewer than this and nothing is decided: the first frames after a
    /// resize carry the cost of allocating their own targets.
    public static let minimum = 8
    /// Full resolution comes back only with this much of the budget to
    /// spare, so a figure sitting on the line does not cross it twice a
    /// second.
    public static let headroom = 0.85

    private var perPixel: [Double] = []

    public init() {}

    /// One moving traced frame: what the GPU took and how many pixels it
    /// traced.
    public mutating func record(milliseconds: Double, pixels: Int) {
        guard milliseconds > 0, pixels > 0 else { return }
        perPixel.append(milliseconds / Double(pixels))
        if perPixel.count > Self.window {
            perPixel.removeFirst(perPixel.count - Self.window)
        }
    }

    /// What a moving frame of `pixels` is expected to take, in
    /// milliseconds: the median of the recent ones, scaled. Nil until there
    /// are enough to say.
    public func cost(pixels: Int) -> Double? {
        guard perPixel.count >= Self.minimum else { return nil }
        let s = perPixel.sorted()
        return s[s.count / 2] * Double(pixels)
    }

    /// The scale a drag should render at, given the one it is at.
    public func scale(current: Double, fullPixels: Int,
                      budget: Double) -> Double {
        guard let full = cost(pixels: fullPixels) else { return current }
        if full > budget { return Self.reduced }
        if full < budget * Self.headroom { return 1 }
        return current
    }
}
