import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("ANNOTATION.md §9 — the ribbon links both ways")
struct RibbonGestureTests {

    /// **`RibbonGesture` and `RibbonSpan` have carried the three gestures
    /// since Phase 2** — along with `statement(for:chain:)` to turn a span
    /// into a script line — and **the view had no gestures at all**. The
    /// ribbon drew its tracks and linked to nothing, while §9's whole claim
    /// is bidirectional linking: *"hover highlights; click selects; drag
    /// selects."*
    @Test("the app wires all three gestures")
    func allThreeWired() throws {
        let src = try RibbonGestureTests.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("onGesture(.hover("), "hover is not wired")
        #expect(src.contains("onGesture(.click("), "click is not wired")
        #expect(src.contains("onGesture(.drag("), "drag is not wired")
        // **A CLICK OPENS THE RESIDUE, as a click on the molecule does.**
        // Marc, 2026-11-29. It used to write a bare `select`, so the ruler
        // lit a halo and drew no atoms while the same residue clicked on the
        // structure got its sticks. The two go through one rule now.
        #expect(src.contains("ResidueOpening.after(click:"),
                "a click on the ruler no longer opens the residue it names")
        #expect(src.contains("ResidueOpening.selectStatement(open)"),
                "a gesture never becomes a statement")
    }

    /// **A hover writes nothing.** A hover that wrote a script line would
    /// fill the script with noise as the pointer moved, which is why
    /// `RibbonGesture.mutatesState` exists: the rule lives in one place
    /// rather than in every call site.
    @Test("only selecting gestures mutate state")
    func hoverIsInert() throws {
        let span = RibbonSpan(from: 3, to: 9)
        #expect(!RibbonGesture.hover(span).mutatesState)
        #expect(RibbonGesture.click(4, .sequence).mutatesState)
        #expect(RibbonGesture.drag(span).mutatesState)

        // And the handler guards on it rather than on the case, so a gesture
        // added later cannot slip through by default.
        let src = try RibbonGestureTests.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("guard gesture.mutatesState else { return }"),
                "the handler branches on the case rather than the property")
    }

    /// A click is a one-residue span, so one code path serves all three.
    @Test("a click is a span of one")
    func clickIsASpan() {
        let g = RibbonGesture.click(7, .sequence)
        #expect(g.span.from == 7 && g.span.to == 7, "\(g.span)")
        let d = RibbonGesture.drag(RibbonSpan(from: 2, to: 6))
        #expect(d.span.from == 2 && d.span.to == 6, "\(d.span)")
    }

    /// A selecting gesture produces a statement the grammar accepts —
    /// otherwise §1's "nothing changes without a script line" is satisfied by
    /// a line that will not parse back.
    @Test("a span becomes a legal statement")
    func spanBecomesStatement() throws {
        var entries: [ChainSequence.Entry] = []
        for i in 0..<20 {
            entries.append(.init(residueIndex: i, oneLetter: "A",
                                 secondary: nil, isObserved: true,
                                 authorNumber: i + 1))
        }
        // `AnnotationRibbon.build` returns a non-optional, so `#require`
        // had nothing to unwrap — it reads as a guard that is doing
        // something and the compiler flagged it as redundant.
        let ribbon = AnnotationRibbon.build(
            ChainSequence(chain: "A", residues: entries))
        let line = try #require(ribbon.statement(
            for: RibbonSpan(from: 3, to: 7), chain: "A"))
        let parsed = try Canon.parse(line)
        #expect(parsed.render() == line, "\(line) → \(parsed.render())")

        // A single column gives a single-residue statement, not a range of
        // one, because "residues 4 to 4" is not what a user means by a click.
        let single = try #require(ribbon.statement(
            for: RibbonSpan(from: 3, to: 3), chain: "A"))
        #expect(!single.contains(" to "), "\(single)")
    }

    /// The hover is drawn as an OUTLINE. A filled highlight would hide the
    /// very track it points at — the residue's own secondary structure or
    /// observed state is what the user is hovering to read.
    @Test("the hover does not obscure the track")
    func hoverIsAnOutline() throws {
        let src = try RibbonGestureTests.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("context.stroke(Path(rect)"),
                "the hover is filled rather than outlined")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
