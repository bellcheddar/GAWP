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
        let body = String(app[r.lowerBound...].prefix(1400))
        #expect(body.contains("column.authorNumber"),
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

    /// And the view must draw the value rather than the boolean.
    @Test("the row renders the value, not whether it exists")
    func rowRendersTheValue() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let app = try String(contentsOf: url, encoding: .utf8)
        #expect(app.contains("Ramps.bFactor.colour(for:"),
                "the confidence row no longer ramps the B-factor")
        #expect(app.contains("column.confidence"),
                "the confidence row ignores the value it was given")
        #expect(app.contains("CanvasWorkspace.meanB(of: i, in: s)"),
                "nothing populates the confidence, so the row is blank")
    }
}
