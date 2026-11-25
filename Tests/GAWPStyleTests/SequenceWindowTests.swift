// SequenceWindowTests.swift — Fable step 4's zoom and minimap.
import Testing
import Foundation
import GAWPStyle

@Suite("what part of the chain the panel shows")
struct SequenceWindowTests {

    /// **A CHAIN THAT ALREADY FITS IS NEVER WINDOWED.** Crambin is 46
    /// residues and reads fine across any window, so it must behave exactly
    /// as it did before this existed — and its minimap must be absent,
    /// because a map of the whole thing under a view of the whole thing is
    /// furniture claiming to be information.
    @Test("a short chain is shown whole, with no minimap")
    func shortChainUnchanged() {
        let w = SequenceWindow.initial(total: 46, width: 900)
        #expect(w.range == 0...45)
        #expect(w.isWholeChain)
    }

    /// A kinase at 350 residues does not fit at a readable size, so it opens
    /// windowed — and on the user's own site when there is one.
    @Test("a long chain opens windowed, centred on the focus")
    func longChainWindows() {
        let width: CGFloat = 900
        let w = SequenceWindow.initial(total: 350, width: width, focus: 184)
        #expect(!w.isWholeChain)
        #expect(w.range.contains(184),
                "the window missed the focus: \(w.range)")
        // **THE CLAIM, NOT A NUMBER DERIVED FROM THE CONSTANT.** This
        // asserted `count == 150`, which was simply `900 / 6` written out
        // — so it tracked the constant rather than the thing the constant
        // is for, and said nothing when a window of 176 residues on 1ATP
        // came out at exactly 6.0 points per cell and drew no letters at
        // all. What matters is that a letter fits with room to spare.
        let cell = width / CGFloat(w.range.count)
        #expect(cell >= 6,
                "cells are \(cell) pt, below the width a glyph is drawn at")
        // Interpolated, never concatenated: a `+` here is a String and
        // `#expect` wants a `Comment`.
        #expect(cell >= 8,
                "cells are \(cell) pt, which the row's own padding can take back under the threshold")
    }

    /// **THE WINDOW NEVER RUNS OFF EITHER END.** One showing blank space
    /// past the C-terminus has lost the thread, and the commonest way to
    /// get there is centring on a residue near one of the termini.
    @Test("centring near a terminus clamps rather than overhanging")
    func clampsAtBothEnds() {
        let w = SequenceWindow(span: 100, first: 0, total: 350)
        let atStart = w.centred(on: 2)
        #expect(atStart.range.lowerBound == 0, "\(atStart.range)")
        #expect(atStart.range.count == 100)
        let atEnd = w.centred(on: 349)
        #expect(atEnd.range.upperBound == 349, "\(atEnd.range)")
        #expect(atEnd.range.count == 100)
    }

    /// Zoom keeps the middle where it is, so the residue you were looking
    /// at is still the residue you are looking at.
    @Test("zooming keeps the middle")
    func zoomKeepsTheMiddle() {
        let w = SequenceWindow(span: 100, first: 100, total: 350)
        let middle = w.range.lowerBound + w.range.count / 2
        let inz = w.zoomed(by: 0.5)
        #expect(inz.range.count == 50, "\(inz.range)")
        #expect(inz.range.contains(middle),
                "zooming in lost the middle: \(inz.range)")
    }

    /// Clamped at both ends: never narrower than any motif worth looking
    /// at, never wider than the chain.
    @Test("zoom is bounded")
    func zoomBounded() {
        let w = SequenceWindow(span: 100, first: 0, total: 350)
        var tight = w
        for _ in 0..<12 { tight = tight.zoomed(by: 0.5) }
        #expect(tight.range.count >= 8, "zoomed past a motif: \(tight.range)")
        var wide = w
        for _ in 0..<12 { wide = wide.zoomed(by: 2) }
        #expect(wide.range.count == 350, "zoomed past the chain: \(wide.range)")
        #expect(wide.isWholeChain)
    }

    /// Fit Chain means the whole chain, from one end to the other.
    @Test("fit shows all of it")
    func fitShowsAll() {
        let w = SequenceWindow(span: 40, first: 120, total: 350).fitted()
        #expect(w.range == 0...349)
        #expect(w.isWholeChain)
    }

    /// The minimap's geometry: where the window sits, as fractions, and
    /// where a click lands. A click at the far right must reach the last
    /// residue and not one past it.
    @Test("the minimap maps both ways")
    func minimapGeometry() {
        let w = SequenceWindow(span: 100, first: 50, total: 400)
        let f = w.mapFraction
        #expect(abs(f.start - 0.125) < 0.001, "start: \(f.start)")
        #expect(abs(f.width - 0.25) < 0.001, "width: \(f.width)")
        #expect(w.column(atFraction: 0) == 0)
        #expect(w.column(atFraction: 1) == 399,
                "a click at the end gave \(w.column(atFraction: 1))")
        #expect(w.column(atFraction: 0.5) == 200)
    }
}
