// DragResolutionTests.swift — a drag picks its resolution once.
import Testing
import Foundation
@testable import GAWPRender

/// **A FIGURE THAT DOES NOT FIT AT FULL SIZE STAYS AT 0.7×.**
///
/// The rule this replaces compared the recent GPU time with the budget at
/// whatever resolution was in force — down above it, back up below 60% of
/// it — and 0.7× is 49% of the pixels, so any figure between 1.0 and 1.22
/// budgets at full size satisfied both and changed resolution about once a
/// second for as long as it was dragged. Each change reallocates the
/// tracer's targets and, until the same day, moved the figure 80 pt across
/// the window. See `DragResolution`.
@Suite("a traced drag settles on one resolution")
struct DragResolutionTests {

    static let full = 2880 * 1800
    static let budget = 11.7

    /// Drives the decision as the app does: each frame costs what its pixel
    /// count costs, is recorded, and the scale is asked for again.
    static func changes(fullCost: Double, frames: Int = 600)
        -> (changes: Int, last: Double) {
        var decision = DragResolution()
        var scale = 1.0, changes = 0
        for _ in 0..<frames {
            let pixels = Int(Double(full) * scale * scale)
            decision.record(
                milliseconds: fullCost * Double(pixels) / Double(full),
                pixels: pixels)
            let next = decision.scale(current: scale, fullPixels: full,
                                      budget: budget)
            if next != scale { changes += 1 }
            scale = next
        }
        return (changes, scale)
    }

    @Test("a figure a fifth over the budget goes down once and stays down")
    func overBudget() {
        // 14 ms at full size is 6.9 ms at 0.7×: under 60% of the budget,
        // which is where the old rule sent it back up.
        let r = Self.changes(fullCost: 14)
        #expect(r.changes == 1,
                "a figure costing 14 ms at full size changed resolution \(r.changes) times in 600 frames of one drag")
        #expect(r.last == DragResolution.reduced)
    }

    @Test("a figure inside the budget never leaves full resolution",
          arguments: [4.0, 9.0, 10.7, 11.6])
    func inside(_ cost: Double) {
        let r = Self.changes(fullCost: cost)
        #expect(r.changes == 0 && r.last == 1,
                "a figure costing \(cost) ms at full size changed resolution \(r.changes) times and ended at \(r.last)")
    }

    @Test("full resolution comes back when the figure becomes cheap")
    func recovers() {
        var decision = DragResolution()
        var scale = 1.0
        for _ in 0..<60 {
            let pixels = Int(Double(Self.full) * scale * scale)
            decision.record(milliseconds: 20 * Double(pixels) / Double(Self.full),
                            pixels: pixels)
            scale = decision.scale(current: scale, fullPixels: Self.full,
                                   budget: Self.budget)
        }
        #expect(scale == DragResolution.reduced)
        for _ in 0..<60 {
            let pixels = Int(Double(Self.full) * scale * scale)
            decision.record(milliseconds: 5 * Double(pixels) / Double(Self.full),
                            pixels: pixels)
            scale = decision.scale(current: scale, fullPixels: Self.full,
                                   budget: Self.budget)
        }
        #expect(scale == 1)
    }

    @Test("nothing is decided from fewer than eight frames")
    func tooFew() {
        var decision = DragResolution()
        for _ in 0..<(DragResolution.minimum - 1) {
            decision.record(milliseconds: 40, pixels: Self.full)
        }
        #expect(decision.cost(pixels: Self.full) == nil)
        #expect(decision.scale(current: 1, fullPixels: Self.full,
                               budget: Self.budget) == 1)
    }
}
