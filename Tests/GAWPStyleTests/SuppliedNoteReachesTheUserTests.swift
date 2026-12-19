import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPGrammar

/// **THE NOTE HAS TO REACH A PERSON · 2026-12-18**
///
/// Marc's `default-not-refusal` ruling has three parts: a default, a
/// canonical form that records it, and the user being TOLD. The third
/// shipped as `Statement.supplied` — **a field that only
/// `SuppliedDefaultsTests` ever read.** Six defaults were supplied on every
/// path and no user could see one: not from `gawp-cli canon`, not from a
/// script run, not in the app's echo, not from an approved plan.
///
/// The tests were green the whole time, because they asked the AST what it
/// recorded rather than asking what a person would be shown. This suite
/// asks the second question, of the type the app actually renders.
@Suite("a supplied default reaches the surface that shows it")
struct SuppliedNoteReachesTheUserTests {

    private func echo(_ said: String) -> CommandLayer.Echo {
        CommandLayer.compile(said, known: [], translate: nil, model: nil)
    }

    @Test("the echo the app renders carries the note", arguments: [
        "rotate 180 degrees",
        "select residues at the interface",
        "make it publication quality",
        "measure interactions with the ligand",
    ])
    func echoCarriesTheNote(_ said: String) {
        let e = echo(said)
        #expect(!e.notes.isEmpty,
                "the app would show \(e.lines) with nothing assumed said")
    }

    /// **THE INVERTED CASE, WHICH IS THE WHOLE REASON TO WRITE THIS.** A
    /// sentence that named everything must carry NO note — otherwise the
    /// assertion above passes for a test that cannot fail.
    @Test("a complete sentence carries none", arguments: [
        "turn the view 90 degrees about y",
        "select residues at a biological interface",
        "measure interactions between the ligand and the protein",
        "show the protein as cartoon",
    ])
    func completeSentencesCarryNone(_ said: String) {
        let e = echo(said)
        #expect(e.notes.isEmpty,
                "a complete sentence was noted: \(e.notes)")
    }

    /// The echo is still runnable: a note is not a problem, and must not be
    /// styled or treated as one.
    @Test("a note does not make the line unrunnable")
    func noteIsNotAProblem() {
        let e = echo("rotate 180 degrees")
        #expect(e.problem == nil, "a supplied default became a problem")
        #expect(e.isRunnable, "a supplied default stopped the line running")
    }

    /// **THE PLAN ROUTE, which is the one that would have been missed.** A
    /// step's line is canonical, and canonical is exactly what a supplied
    /// default produces.
    /// **THE PLAN ROUTE, AND THE REASON THIS TEST IS WRITTEN THIS WAY.**
    ///
    /// The first version of the fix re-parsed the step's `line` — which is
    /// `statement.render()`, already canonical, every default ALREADY
    /// applied. Parsing it back supplies nothing, so the notes were always
    /// empty and the test I first wrote asserted exactly that: a check that
    /// agreed with a no-op. This one hands the planner a statement that DID
    /// take a default and asserts the note comes out the other side.
    @Test("an approved plan carries the note its statement took")
    func planCarriesNotes() throws {
        let supplied = try Canon.parse("rotate 180 degrees")
        #expect(!supplied.supplied.isEmpty,
                "the fixture stopped being a defaulted statement")
        let plan = Planner.Plan(
            request: "turn it round",
            steps: [.init(statement: supplied,
                          rationale: "the ruling's own example")],
            problem: nil,
            authoredWith: "test")
        let echoes = plan.approve()
        #expect(echoes.count == 1, "the plan did not approve: \(echoes.count)")
        #expect(echoes.first?.notes == supplied.supplied,
                "the plan route dropped the note: \(echoes.first?.notes ?? [])")
    }
}
