// SequenceLettersTests.swift — a row called "sequence" shows the sequence.
import Testing
import Foundation
@testable import GAWPStyle

@Suite("the sequence panel shows sequence")
struct SequenceLettersTests {

    static func appSource() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **MARC: "these panels need fleshing out with more annotation and
    /// actual sequences with numbering."**
    ///
    /// `RibbonColumn` has carried `oneLetter`, `authorNumber`, `secondary`
    /// and `isObserved` since it was written. The view drew one coloured
    /// rectangle per residue and none of it — a row labelled "sequence"
    /// that showed no sequence. Built, and not wired to the only thing that
    /// could show it.
    @Test("the track row draws the one-letter code and the DSSP code")
    func lettersAreDrawn() throws {
        let app = try Self.appSource()
        #expect(app.contains("String(column.oneLetter)"),
                "the sequence row no longer draws its letters")
        #expect(app.contains("String(ss)"),
                "the secondary row no longer draws its DSSP codes")
        // Only when there is room, or a long chain is a smear.
        #expect(app.contains("if w >= 6 {"),
                "the letters are drawn at any cell width, so a long chain overprints")
    }

    /// **AUTHOR NUMBERING, NOT SEQUENTIAL POSITION.** §9.1 makes the author
    /// number the frame: it is what a paper cites and what `residue 170 of
    /// chain E` resolves against. A panel numbering by position while the
    /// grammar numbers by author would be a trap.
    @Test("the ruler uses the author number")
    func rulerUsesAuthorNumbering() throws {
        let app = try Self.appSource()
        guard let r = app.range(of: "static func drawRuler") else {
            Issue.record("the ruler is gone")
            return
        }
        // **THE WHOLE FUNCTION, NOT ITS FIRST 1400 CHARACTERS.** The
        // window was the test: on 2026-12-26 the ruler's doc comment grew
        // past it when the ticks came out, and this failed while the
        // numbers it checks were still author numbers and still correct.
        // A character count is not a unit of code -- see
        // `tests-that-measure-the-source`.
        let after = String(app[r.lowerBound...].dropFirst(
            "static func drawRuler".count))
        let body = after.components(separatedBy: "static func").first ?? ""
        #expect(body.contains("authorNumber"),
                "the ruler numbers by position, which is not what the grammar resolves")
        #expect(!body.contains("i + 1"),
                "the ruler looks like it is numbering by index")
    }

    /// And it is its own row. Drawn inside the sequence row, the numbers
    /// landed on top of the letters.
    @Test("the ruler is a track of its own, shown by default")
    func rulerIsItsOwnTrack() {
        #expect(RibbonTrack.allCases.contains(.ruler))
        let r = AnnotationRibbon(columns: [])
        #expect(r.availableTracks.contains(.ruler),
                "the ruler exists but is not shown, so there is still no numbering")
    }
}

@Suite("the confidence band carries a number")
struct ConfidenceBandTests {

    /// **MARC: "Give the coverage band some useful information using text or
    /// colors, if nothing available, remove it."**
    ///
    /// The `observed` track spent a whole row on a boolean — "these residues
    /// have coordinates" — which the sequence row already says by dimming
    /// the letter of one that does not. It now carries the residue's mean
    /// B-factor, or its pLDDT in a predicted model: which parts are ordered,
    /// and how much of the model to believe.
    @Test("the track is confidence, and observed is gone")
    func observedBecameConfidence() {
        #expect(RibbonTrack.allCases.contains(.confidence))
        #expect(!RibbonTrack.allCases.map(\.rawValue).contains("observed"),
                "the boolean coverage row is back")
        #expect(AnnotationRibbon(columns: []).availableTracks
                    .contains(.confidence),
                "the confidence track exists but is not shown")
    }

    /// Nil where there are no coordinates — a gap, not a zero. Zero would
    /// render as the coolest colour and read as "perfectly ordered", which
    /// is the opposite of the truth.
    @Test("a residue with no coordinates has no confidence")
    func unmodelledHasNoValue() {
        let c = RibbonColumn(column: 0, residueIndex: nil, oneLetter: "A",
                             secondary: nil, isObserved: false,
                             authorNumber: 10, confidence: nil)
        #expect(c.confidence == nil,
                "an unmodelled residue carries a confidence value, which would read as ordered")
    }

    /// And the row must draw the VALUE rather than the boolean — and draw it
    /// on the scale belonging to the quantity it is holding.
    ///
    /// **THIS TEST USED TO DEMAND THE DEFECT.** Its first assertion was
    /// `app.contains("Ramps.bFactor.colour(for:")`, a search of
    /// `GAWPApp.swift` for one literal expression. It passed for as long as
    /// the row named the B-factor ramp outright — which is exactly the bug:
    /// a predicted model drew pLDDT ≈ 95 as the warm end of a B-factor
    /// scale under a figure drawing the same 95 as AlphaFold's deep blue.
    /// Fixing the row broke the test, and the test's own message said *"the
    /// confidence row no longer ramps the B-factor"* as though that were
    /// the failure. A test that names an expression holds the expression
    /// still; it does not hold the behaviour.
    ///
    /// What is left is two behavioural checks that need no view, and ONE
    /// narrow search that asserts an ABSENCE. The search is here because
    /// `GAWPApp` is an executable target and no test bundle can import it,
    /// so there is no other reach into the view at all — a stated
    /// compromise rather than an oversight. An absence is the right shape
    /// for it: any correct way of asking the quantity for its ramp passes,
    /// and only going back to a hard-wired one fails.
    @Test("the row renders the value, on the scale the value belongs to")
    func rowRendersTheValue() throws {
        // ── behaviour, no view needed ──────────────────────────────────
        // Two residues the same number apart read as different colours,
        // which is what a band carrying a NUMBER means and what a boolean
        // row could not do.
        let ramp = ConfidenceKind.bFactor.ramp
        #expect(ramp.colour(for: 20) != ramp.colour(for: 90),
                "two residues 70 Å² apart draw the same colour, so the row is carrying a boolean after all")
        // And the quantity chooses the scale rather than the view choosing
        // it. `ConfidenceRampTests` holds the mapping itself.
        #expect(ConfidenceKind.pLDDT.ramp != ConfidenceKind.bFactor.ramp,
                "both quantities draw on one scale, which inverts whichever of them runs the other way")

        // ── the one reach into the view ────────────────────────────────
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let app = try String(contentsOf: url, encoding: .utf8)
        #expect(!app.contains("Ramps.bFactor.colour(for:"),
                "the confidence row names a ramp instead of asking `confidenceKind.ramp` for one, so a predicted model's band reads a confident residue as a mobile one")
        #expect(app.contains("column.confidence"),
                "the confidence row ignores the value it was given")
        #expect(app.contains("CanvasWorkspace.meanB(of: i, in: s)"),
                "nothing populates the confidence, so the row is blank")
    }
}
