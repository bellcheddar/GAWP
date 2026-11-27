// MarginTokensTests.swift — what the margin marks, and what it leaves alone.
import Testing
import Foundation
import GAWPGrammar
import GAWPCore
import GAWPData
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

    /// **THE BARE HUE IS NO LONGER SWALLOWED.**
    ///
    /// This test used to assert the defect: `load blue` parsed as an
    /// `inColour` modifier with no object and rendered `load in blue`,
    /// which means nothing and does nothing. It was pinned here so that
    /// fixing the grammar would fail and send someone to the note.
    ///
    /// Fixed 2026-11-25. A modifier modifies something, so the bare-colour
    /// shorthand only applies once an object has been read; before that a
    /// hue is the object. `colour them red` still becomes
    /// `colour them in red`, and `load blue` loads a file called blue.
    @Test("a bare hue before the object is the object, not a colour")
    func bareHueIsTheObject() {
        #expect(MarginTokens.swatch(for: "load blue") == nil,
                "`load blue` is being read as a colour again")
        #expect(MarginTokens.swatch(for: "select blue") == nil,
                "`select blue` is being read as a colour again")
        // And the shorthand still works where it means something.
        #expect(MarginTokens.swatch(for: "colour them red") != nil,
                "the bare-colour shorthand was lost with the defect")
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

    /// **THE HOVER CANNOT REACH THE SCRIPT**, which is the whole reason it
    /// is a separate channel.
    ///
    /// `CommandLayer.selected` is `private(set)` and written only by the
    /// `select` verb — §5's way of saying "this is my selection". If a
    /// hover could write it, moving the pointer down a ten-line script
    /// would rewrite the user's selection ten times and journal a line for
    /// each. So `Engine.previewHover` writes the GPU bitmask and nothing
    /// else, and this asserts the three things it must not do.
    @Test("hovering the margin cannot change the script or the selection")
    func hoverCannotReachTheScript() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let app = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        guard let r = app.range(of: "func previewHover(") else {
            Issue.record("previewHover is gone; the margin's hover is unwired")
            return
        }
        // To the end of that method.
        let after = app[r.upperBound...]
        let end = after.range(of: "\n        }")?.upperBound ?? after.endIndex
        let body = String(after[..<end])

        #expect(!body.contains("apply("),
                "the hover submits a statement, so it writes a script line")
        #expect(!body.contains("selected ="),
                "the hover assigns the selection it is supposed to leave alone")
        #expect(!body.contains("journal"),
                "the hover reaches the journal")
        // And it DOES do its one job.
        #expect(body.contains("write(selectedIndices:"),
                "the hover no longer writes the halo, so it does nothing")

        // The margin end: hovering a line hands over that line's SUBJECT,
        // and leaving hands over nil, which restores the real selection.
        let view = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/MarginView.swift"), encoding: .utf8)
        #expect(view.contains("previewHover("),
                "the margin stopped driving the hover")
        #expect(view.contains("inside ? MarginTokens.subject(of: line) : nil"),
                "the margin no longer clears the hover on exit, so it sticks")
    }

    /// **THE PHRASE THE MARGIN HANDS OVER HAS TO RESOLVE.**
    ///
    /// Everything else about the hover is asserted by reading source, which
    /// proves the wiring exists and not that it does anything. This runs the
    /// phrase through the SAME `SelectionEngine` the halo uses, on a real
    /// structure. A subject that parsed but selected nothing would light
    /// nothing, and every source test above would still pass.
    @Test("a hovered line's subject resolves to atoms on a real structure")
    func subjectResolves() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let engine = SelectionEngine(structure: s)

        for line in ["show the protein as cartoon in deep blue",
                     "colour the protein by chain",
                     "hide water"] {
            let subject = try #require(MarginTokens.subject(of: line),
                                       "no subject for '\(line)'")
            guard let object = try? Canon.parse("show \(subject)").object,
                  let sel = try? engine.resolve(object) else {
                Issue.record("'\(subject)' from '\(line)' did not resolve")
                continue
            }
            let n = (0..<s.atomCount).reduce(0) { $0 + (sel.contains($1) ? 1 : 0) }
            #expect(n > 0,
                    "'\(subject)' resolved to 0 atoms, so hovering '\(line)' lights nothing")
        }

        // And `load` hands over nothing, so hovering it lights nothing
        // rather than lighting the wrong thing.
        #expect(MarginTokens.subject(of: "load 1ubq") == nil)
    }

    /// **TIER 2 HAS AN INSTRUMENT NOW, AND IT MUST STAY WIRED.**
    ///
    /// The translator is reachable only from the command bar, because it
    /// OFFERS a sentence and a script cannot accept an offer. That left the
    /// app's only on-device model exercisable solely by a human typing —
    /// which is exactly how `CommandLayer.compile`'s `translate:` seam went
    /// unfilled for three phases while the CLI had it.
    ///
    /// Measured through this flag on 2026-11-24, on this machine:
    ///
    ///     make the protein look like a cartoon -> show the protein as cartoon
    ///     hide the solvent                     -> hide water
    ///     show water as spheres in red         -> show water as spheres in red
    ///     colour everything by b factor        -> colour atoms by B-factor
    ///     make it look nice                    -> ask: …
    ///
    /// The fourth is the one the prompt was changed for last week: it used
    /// to answer `colour the nucleic acid by B-factor`, inventing a noun,
    /// and the result PARSED so no validator could have caught it. One run
    /// in five or so still returns nothing usable, which is the safe
    /// failure — the command bar then says what the parser said and offers
    /// nothing.
    @Test("the app can be asked to translate, so Tier 2 is testable at all")
    func translateFlagIsWired() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let app = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        #expect(app.contains("\"--translate\""),
                "the only instrument for the on-device translator is gone")
        // It must call the SAME function the command bar calls, or it
        // measures something the user never gets.
        let calls = app.components(separatedBy: "OnDeviceTranslator.suggestion").count - 1
        #expect(calls >= 2,
                "--translate no longer goes through OnDeviceTranslator.suggestion, so it tests a different path from the command bar")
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
        // **THIS ASSERTED `.clear` GLASS, WHICH WAS THE BUG.**
        //
        // Written this morning on the belief that `.clear` was a safe
        // fallback for a rasterised pass. It is not: `.glassEffect` loses
        // everything INSIDE it when `ImageRenderer` draws a store shot, so
        // the column rendered its background and none of its text, and this
        // test guarded the defect in place. The margin must apply no glass
        // at all while a snapshot is drawn; `GlassSurfaceTests` asserts the
        // mechanism, and this asserts that a fallback still exists.
        // **THE RULING WENT BOTH WAYS AND THE INVARIANT DID NOT.** The
        // margin passed `glass: !snapshot`, then `false` from 2026-11-24
        // when Marc ruled for a stable background, then `!snapshot` again
        // on 2026-11-27: *"Ruler box panel and margin, are all supposed to
        // be glass so the structure is visible through them"*.
        //
        // The claim this guard protects is the same under all three: the
        // column must not apply `glassEffect` while a snapshot is being
        // rasterised, because that erased ALL of its content and not merely
        // its background. So the assertion is that the fallback EXISTS and
        // depends on the snapshot, which is what a store shot needs,
        // instead of pinning whichever way the design went last.
        #expect(view.contains("glass: !snapshot")
                    || view.contains("glass: false"),
                "the snapshot no longer falls back, so store screenshots lose the margin")
    }
}
