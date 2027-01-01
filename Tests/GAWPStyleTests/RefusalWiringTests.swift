import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **THE MESSAGE WAS BUILT AND NEVER SEEN — the commonest defect in this
/// project, and this time mine.**
///
/// `extend the selection to whole residues` and `split the chains` are
/// refused by the grammar WITH the reason and the shape that works. Checked
/// through `Canon.parse`, the advice was there. Checked through `parse
/// --as-typed` — the command layer, which is what the app runs — it was
/// *Not understood*: `Canon.parse` threw the message, `try?` discarded it,
/// and the entire point of the unit was lost between the parser and the
/// card.
///
/// These tests ask the question the grammar tests cannot: does the person
/// typing it ever see this?
@Suite("a refusal reaches the person")
struct RefusalWiringTests {

    private func problem(_ said: String) -> String {
        let echo = CommandLayer.compile(said, cameraDistance: 40)
        guard let p = echo.problem else { return "(no problem)" }
        return "\(p)"
    }

    @Test("the reason survives the command layer", arguments: [
        ("expand to whole residues", "already means WHOLE residues"),
        // Was "split the chains", declined as something GAWP does not
        // do; it is a statement since 2027-01-01 (GRAMMAR.md §7.6). A
        // split that is not by chain is still declined, with its reason.
        ("split the file", "into its chains"),
    ])
    func reasonSurvives(_ said: String, _ fragment: String) {
        let got = problem(said)
        #expect(got.contains(fragment),
                "the advice did not reach the card: \(got)")
    }

    /// It must arrive as `refused` — the "Out of scope" card, which carries
    /// its text — and not as `notUnderstood`, whose card shows the sentence
    /// back with no explanation at all.
    @Test("it arrives as refused, not as not-understood", arguments: [
        "expand to whole residues",
        "split the file",
    ])
    func arrivesAsRefused(_ said: String) {
        let got = problem(said)
        #expect(got.hasPrefix("refused"), "\(got)")
        #expect(!got.contains("notUnderstood"), "\(got)")
    }

    /// **AND THE ONE THAT STOPPED BEING REFUSED, 2026-12-29.** `extend the
    /// selection to whole residues` was the first example in this suite.
    /// It names a selection, and a selection can be atoms — one Cα per
    /// residue — so there IS something to extend, and the line that does
    /// it is `select residues in selection`.
    @Test("extending a selection to its residues is a statement")
    func extendingASelectionRuns() {
        let echo = CommandLayer.compile(
            "extend the selection to whole residues", cameraDistance: 40)
        #expect(echo.problem == nil, "\(String(describing: echo.problem))")
        #expect(echo.lines == ["select residues in selection"],
                "\(echo.lines)")
    }

    /// **THE CONTROL.** An ordinary sentence must still compile to a line,
    /// and a genuinely unknown one must still be `notUnderstood` — the new
    /// branch must not swallow every refusal into "Out of scope".
    @Test("an ordinary sentence still runs")
    func ordinaryStillRuns() {
        let echo = CommandLayer.compile("show the protein as cartoon",
                                        cameraDistance: 40)
        #expect(echo.problem == nil, "\(problem("show the protein as cartoon"))")
        #expect(echo.lines == ["show the protein as cartoon"], "\(echo.lines)")
    }

    @Test("a sentence with no advice is still not understood")
    func noAdviceStillNotUnderstood() {
        let got = problem("blorp the wibble")
        #expect(got.contains("notUnderstood"),
                "every refusal became Out of scope: \(got)")
    }
}
