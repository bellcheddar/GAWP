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
