import Testing
import Foundation
@testable import GAWPStyle

/// A NAMED, VERSIONED, SHAREABLE LOOK.
///
/// `STYLE.md` §10: every figure in a paper matches, and a lab gets a visual
/// identity without copy-pasting `.pml` fragments between students.
///
/// The sheet is a list of GAWP statements rather than a schema of palette and
/// material fields, because §1 allows no state change without a script line. A
/// sheet that expanded into private settings would change a figure in ways its
/// script could not account for — the same failure as opening a file without a
/// `load`, with a whole paper's worth of look behind it.
@Suite("A style sheet is a look, not a licence")
struct StyleSheetTests {

    /// Stands in for `Canon.parse`, which `GAWPStyle` cannot import.
    static func verb(_ line: String) -> String? {
        let first = line.split(separator: " ").first.map(String.init)
        // Deliberately permissive about everything but the verb: this suite
        // is about what a sheet is ALLOWED to contain, not about parsing.
        let known = ["show", "colour", "hide", "load", "select", "label",
                     "export", "spin", "measure"]
        guard let f = first, known.contains(f) else { return nil }
        return f
    }

    static func sheet(_ statements: [String]) -> StyleSheet {
        StyleSheet(id: "test.sheet", name: "Test", version: "1.0",
                   publisher: "a lab", statements: statements)
    }

    @Test("a sheet of appearance statements is accepted")
    func appearanceIsFine() throws {
        let s = Self.sheet([
            "show the protein as cartoon",
            "colour the protein by chain",
        ])
        try s.validate(verbOf: Self.verb)
    }

    /// A SHEET MAY NOT LOAD A STRUCTURE.
    ///
    /// The obvious one, and the least dangerous, because a figure that
    /// suddenly contains a different protein is noticed immediately.
    @Test("a sheet cannot load a structure")
    func cannotLoad() {
        let s = Self.sheet(["load 1ubq", "show the protein as cartoon"])
        #expect(throws: StyleSheet.Problem.self) {
            try s.validate(verbOf: Self.verb)
        }
    }

    /// AND MAY NOT HIDE ANYTHING, which is the one that matters.
    ///
    /// A lab's house style that quietly hid waters, or narrowed a selection,
    /// would remove content from **every figure in a paper** while looking
    /// like a choice about appearance. The author would see their figure
    /// change and have one line to blame it on, naming no part of what it did.
    ///
    /// This is the failure a style sheet is uniquely able to cause: one line,
    /// applied everywhere, that nobody re-reads.
    @Test("a sheet cannot hide or select")
    func cannotRemoveContent() {
        for bad in ["hide water", "select the ligand"] {
            let s = Self.sheet(["show the protein as cartoon", bad])
            #expect(throws: StyleSheet.Problem.self,
                    "a sheet containing `\(bad)` was accepted") {
                try s.validate(verbOf: Self.verb)
            }
        }
    }

    /// An unparsable line is refused rather than skipped.
    ///
    /// Skipping would make a sheet that half-applies, and a figure that is
    /// half in the lab's style is worse than one that is not: it looks
    /// intentional.
    @Test("a line GAWP cannot parse refuses the whole sheet")
    func unparsableRefuses() {
        let s = Self.sheet(["show the protein as cartoon", "make it nice"])
        #expect(throws: StyleSheet.Problem.self) {
            try s.validate(verbOf: Self.verb)
        }
    }

    @Test("an empty sheet is refused")
    func emptyRefused() {
        #expect(throws: StyleSheet.Problem.self) {
            try Self.sheet([]).validate(verbOf: Self.verb)
        }
    }

    /// THE PROVENANCE CARRIES THE VERSION, not just the name.
    ///
    /// Two panels made six months apart under "the Elora style" are not
    /// necessarily the same look, and a reader comparing them has no other way
    /// to find out. A name alone would make a revised sheet invisible.
    @Test("provenance names the sheet and its version")
    func provenanceIsSpecific() {
        let line = Self.sheet(["show the protein as cartoon"]).provenanceLine
        #expect(line.contains("Test"), "\(line)")
        #expect(line.contains("1.0"), "the version is missing from \(line)")
    }

    /// A sheet survives the round trip it will make between labs.
    @Test("a sheet round-trips through JSON")
    func roundTrips() throws {
        let original = Self.sheet([
            "show the protein as cartoon",
            "colour the protein by chain",
        ])
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(StyleSheet.self, from: data)
        #expect(back == original, "a sheet changed in transit")
    }
}
