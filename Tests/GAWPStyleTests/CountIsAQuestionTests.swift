import Testing
@testable import GAWPGrammar
@testable import GAWPStyle

/// **A COUNT IS A QUESTION ABOUT THE FIGURE, NOT PART OF IT.**
///
/// The one design decision in `count`, added 2026-11-27 on Marc's pick from
/// fable's E.7 list. §1 forbids a visible state change without a statement;
/// a count changes nothing, and a figure's script is a recipe for the
/// figure. Twenty questions would otherwise leave twenty lines that redraw
/// nothing on reload.
@Suite("a count answers and changes nothing")
struct CountIsAQuestionTests {

    @Test("the answer is the card's body and the script is untouched")
    func theScriptIsUntouched() throws {
        var scene = JournalledScene()
        let before = scene.scene.effects.count
        let card = try CommandLayer.run(
            CommandLayer.compile("count the waters"),
            on: &scene,
            atomsIn: { _ in 103 },
            tallyOf: { _ in "103 waters (103 atoms)" })
        // **A LABEL FOR THE TITLE AND THE ANSWER FOR THE BODY**, which is
        // the convention every other card here keeps: "Applied", "Out of
        // scope", "Not understood".
        #expect(card.title == "Count", "got \(card.title)")
        guard case .note(let answer) = card.body else {
            Issue.record("the card body was \(card.body)")
            return
        }
        #expect(answer == "103 waters (103 atoms)", "got \(answer)")
        let wrote = scene.scene.effects.count - before
        #expect(wrote == 0, "a count wrote \(wrote) effect(s) into the script")
    }

    /// **NIL IS NOT ZERO, and here it matters more than anywhere else.**
    /// Zero is a real answer to "how many waters"; "there is nothing
    /// loaded" is a different statement, and answering 0 for it would be
    /// the plausible wrong answer R2 forbids.
    @Test("nothing loaded is not an answer of zero")
    func nothingLoadedIsNotZero() throws {
        var scene = JournalledScene()
        let card = try CommandLayer.run(
            CommandLayer.compile("count the waters"), on: &scene)
        #expect(card.title == "Nothing to count", "got \(card.title)")
        guard case .note(let text) = card.body else {
            Issue.record("the card body was \(card.body)")
            return
        }
        #expect(text.contains("no structure loaded"), "got \(text)")
        #expect(scene.scene.effects.isEmpty)
    }

    /// Every other verb still goes into the script. The exception is for
    /// `count` and nothing else, and a check that cannot tell them apart
    /// would pass with the exception applied to all of them.
    @Test("a show still writes its line")
    func everythingElseStillApplies() throws {
        var scene = JournalledScene()
        _ = try CommandLayer.run(
            CommandLayer.compile("show the protein as cartoon"),
            on: &scene, atomsIn: { _ in 602 },
            tallyOf: { _ in "this must not be consulted" })
        #expect(scene.scene.effects.count == 1,
                "a show wrote \(scene.scene.effects.count) effects")
    }

    /// **A COUNT OF ZERO IS NOT A DEAD END.** `count the disulfides` on a
    /// structure with none answers 0, which is correct and is why somebody
    /// asked. The dead-end reporter has to make an exception, or it would
    /// report every count ever written.
    @Test("the dead-end reporter leaves a count alone")
    func notADeadEnd() throws {
        let count = try Canon.parse("count the disulfides")
        let show = try Canon.parse("show the disulfides")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [count, show], resolve: { _, _, _ in .count(0) })
        #expect(notices.count == 1,
                "got \(notices.map(\.reason))")
        #expect(notices.first?.verb == "hide" || notices.first?.verb == "show",
                "the surviving notice was about \(notices.first?.verb ?? "?")")
    }

    /// A REFUSAL still reports, though. "Nothing is called 'chain Q'" is a
    /// different thing from "there are none of them", and a count that was
    /// never resolved has not been answered.
    @Test("a count that could not resolve at all still reports")
    func aRefusalStillReports() throws {
        let count = try Canon.parse("count the residues in chain Q")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [count],
            resolve: { _, _, _ in .refused("nothing is called 'chain Q'") })
        #expect(notices.count == 1, "a refused count said nothing")
        #expect(notices.first?.reason.contains("chain Q") == true,
                "got \(notices.first?.reason ?? "nothing)")")
    }
}
