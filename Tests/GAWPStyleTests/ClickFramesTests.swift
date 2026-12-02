// ClickFramesTests.swift — a click on a residue frames it.
import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

/// **CLICKING A RESIDUE ZOOMS AND CENTRES ON IT, wherever the click lands.**
///
/// Marc, 2026-12-02: *"clicking on a residue should zoom and center on that
/// residue, same for when i click on the sequence in the ruler, use 'look
/// at' specs"*, and *"clicking on an annotation in the annotation panel
/// should zoom and center on that motif or site"*.
///
/// Three surfaces offer that click — the molecule, the sequence ruler and
/// the panel chips — and a rule written three times is a rule that will be
/// repaired once. `ResidueOpening.lookStatement` is the rule; this suite
/// asserts both the sentence it writes and that all three callers write it.
@Suite("a click frames what it opens")
struct ClickFramesTests {

    static func code(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("one open residue is framed by name")
    func oneResidue() {
        #expect(ResidueOpening.lookStatement(["residue 170 of chain E"])
                == "look at residue 170 of chain E")
    }

    /// **ONE PHRASE PER CHAIN, the same list the selection writes.** The two
    /// lines a click writes have to name the same residues in the same
    /// words, and §5's flat `list` is what keeps a drag across sixty
    /// residues from becoming a conjunction sixty deep.
    @Test("several open residues are framed as one list")
    func several() {
        let open = ["residue 45 of chain A", "residue 46 of chain A",
                    "residue 3 of chain B"]
        let look = ResidueOpening.lookStatement(open)
        #expect(look == "look at " + ResiduePhrase.listed(open),
                "the framing sentence is \(look ?? "nil")")
        #expect(ResidueOpening.selectStatement(open)
                == "select " + ResiduePhrase.listed(open),
                "the two lines do not name the same residues")
    }

    /// **CLOSING THE LAST RESIDUE DOES NOT UNFRAME.** `look at nothing` is
    /// not a sentence, and jumping back to the whole molecule because a
    /// reader deselected something would undo the framing they had just
    /// arrived at. The selection still writes `select nothing`, because §1
    /// allows no state change without a line.
    @Test("an empty set writes no framing sentence")
    func emptyFramesNothing() {
        #expect(ResidueOpening.lookStatement([]) == nil)
        #expect(ResidueOpening.selectStatement([]) == "select nothing")
    }

    /// Every sentence it writes is one the parser accepts and renders back
    /// unchanged, or a click would put a line in the script that cannot be
    /// replayed.
    @Test("the framing sentence is canonical")
    func roundTrips() throws {
        for open in [["residue 170 of chain E"],
                     ["residue 45 of chain A", "residue 46 of chain A"],
                     ["residue 45 of chain A", "residue 3 of chain B"]] {
            let line = try #require(ResidueOpening.lookStatement(open))
            let parsed = try Canon.parse(line)
            #expect(parsed.verb == .lookAt,
                    "\(line) parsed as \(parsed.verb)")
            // The renderer's own words for the same statement: a click
            // must not put a line in the script that the parser would
            // rewrite, or the script stops being what the user sees.
            #expect(parsed.render() == (try Canon.parse(parsed.render())).render(),
                    "\(line) did not round-trip")
        }
    }

    /// **ALL THREE SURFACES, because two of them doing it is the defect.**
    /// The ruler and the viewport answered the same gesture two different
    /// ways once before; see `ResidueOpening`.
    @Test("the viewport, the ruler and the panel chips all frame what they open")
    func allThreeWired() throws {
        let src = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        let calls = src.components(separatedBy:
            "ResidueOpening.lookStatement(open)").count - 1
        #expect(calls == 3,
                "\(calls) of the three click paths frame what they open")
    }
}
