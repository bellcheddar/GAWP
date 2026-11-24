// MarginTokensTests.swift — what the margin marks, and what it leaves alone.
import Testing
import Foundation
@testable import GAWPStyle

@Suite("the margin's tokens come from the parser")
struct MarginTokensTests {

    @Test("a colour clause yields that colour's swatch")
    func swatchFromColourClause() throws {
        let c = try #require(
            MarginTokens.swatch(for: "show the protein as cartoon in deep blue"))
        let named = try ColourParser.parse("deep blue")
        #expect(c == named,
                "the swatch is not the colour the line names")
        // Blue, by the only definition that matters here.
        #expect(c.b > c.r && c.b > c.g,
                "'deep blue' resolved to a colour whose blue is not dominant")
    }

    @Test("a line that sets no colour has no swatch")
    func noColourNoSwatch() {
        #expect(MarginTokens.swatch(for: "hide water") == nil)
        #expect(MarginTokens.swatch(for: "load 1ubq") == nil)
        // A continuation belongs to the statement above and is never a
        // statement of its own.
        #expect(MarginTokens.swatch(for: "    frozen at 3.5 Å") == nil)
        // And a line that will not parse draws nothing rather than guessing.
        #expect(MarginTokens.swatch(for: "qwijibo the frobnicator") == nil)
    }

    /// **THE CASE A WORD LIST GETS WRONG.**
    ///
    /// This is the whole reason the answer comes from a parsed statement: a
    /// scan for hue words would mark the `blue` inside any name. It does
    /// not, because the parser does not.
    @Test("a hue inside a longer name is not a colour")
    func hueInsideANameIsNotAColour() {
        for line in ["load blueprint", "load cyan.pdb", "load 1ubq"] {
            #expect(MarginTokens.swatch(for: line) == nil,
                    "a swatch was drawn for '\(line)', which sets no colour")
            #expect(MarginTokens.emphasised(in: line).isEmpty,
                    "a word in '\(line)' took weight as a colour")
        }
    }

    /// **AND THE CASE THE GRAMMAR ITSELF GETS WRONG, PINNED HERE RATHER
    /// THAN HIDDEN.**
    ///
    /// `load blue` does not load a structure called blue. It parses as a
    /// colour clause with no object and renders `load in blue`, which means
    /// nothing and does nothing — a silent wrong answer of exactly the kind
    /// R2 forbids. `select blue` does the same. Only an EXACT hue is
    /// swallowed, and only by a verb that accepts `in <colour>`:
    /// `load blueprint` and `load cyan.pdb` are both fine.
    ///
    /// The margin is NOT the defect and is not patched around it — it draws
    /// what the parser says, and a view that quietly disagreed with the
    /// parser would be a second grammar. This test asserts today's behaviour
    /// so that FIXING the grammar fails here and someone reads the note.
    /// Recorded for Marc in `GRAMMAR.md`, since the canonical forms are the
    /// author's call rather than a test's.
    @Test("a bare hue after `load` is swallowed as a colour — grammar defect")
    func bareHueIsSwallowed() {
        #expect(MarginTokens.swatch(for: "load blue") != nil,
                "the grammar no longer parses `load blue` as a colour; good, so remove this test and the GRAMMAR.md entry with it")
    }

    @Test("the style and the colour are the words given weight")
    func emphasisedWords() {
        let e = MarginTokens.emphasised(
            in: "show the protein as cartoon in deep blue")
        #expect(e.contains("cartoon"), "the style word is not emphasised")
        #expect(e.contains("deep blue"), "the colour words are not emphasised")
        // And nothing else is: the noun and the verb stay plain, or the
        // whole line is bold and the emphasis says nothing.
        #expect(!e.contains("protein"))
        #expect(!e.contains("show"))
        #expect(e.count == 2, "something beyond style and colour took weight")
    }

    @Test("a style with no colour still takes weight")
    func styleAlone() {
        let e = MarginTokens.emphasised(in: "show the ligand as sticks")
        #expect(e == ["sticks"])
        #expect(MarginTokens.swatch(for: "show the ligand as sticks") == nil)
    }

    /// The margin is only worth having if it is ATTACHED. This project's
    /// commonest defect is a thing built and reachable from nowhere.
    @Test("the margin is wired into the shell, not merely written")
    func wired() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let shell = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        #expect(shell.contains("MarginView("),
                "MarginView exists but the shell never builds one")
        let view = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/MarginView.swift"), encoding: .utf8)
        #expect(view.contains("MarginTokens."),
                "the view stopped asking the library, so these tests no longer cover it")

        // **GLASS IS THE REASON THE DEPLOYMENT TARGET MOVED**, so it is
        // asserted rather than assumed. `.ultraThinMaterial` was the pre-26
        // approximation and shipped for exactly one commit; if it comes back
        // as the LIVE material, the target raise bought nothing and that
        // should fail here.
        #expect(view.contains(".glassEffect("),
                "the margin no longer uses glass, which is what macOS 26 was raised for")
        // And the snapshot still falls back, because `ImageRenderer` cannot
        // draw glass and leaves a placeholder where the column should be.
        #expect(view.contains("snapshot ? .clear : .regular"),
                "the snapshot no longer falls back, so store screenshots will show a placeholder")
    }
}
