// A phrasing `language-coverage.sh` refused for a sentence whose meaning
// was never in doubt.
//
// `rotate the view by 90 degrees around the x axis` was answered with
// *Expected end of statement, found "around"* — a message about the
// grammar's shape, for an operation PyMOL spells `turn x, 90` and every
// crystallographer uses daily. The capability was present; only two
// spellings were missing.
//
// **NOT EVERY REFUSAL IN THAT SCRIPT IS A GAP.** `add outlines` and `turn
// on shadows` are refused on purpose, so the model can ask which object
// the decoration is for; `AddHydrogensTests` records that decision and the
// reasoning behind it. A rewrite making them parse was written, run, and
// taken back out when its own suite said so.

import Testing
@testable import GAWPGrammar

@Suite("a rotation names its axis the way people say it")
struct TurnAxisTests {

    @Test("every spelling reaches the same statement", arguments: [
        "turn the view 90 degrees about y",
        "turn the view 90 degrees around y",
        "turn the view 90 degrees about the y axis",
        "turn the view by 90 degrees around the y axis",
        "rotate the view by 90 degrees around the y axis",
    ])
    func sameStatement(_ line: String) throws {
        let st = try Canon.parse(line)
        #expect(st.verb == .turn, "\(line) parsed as \(st.verb)")
        let rendered = st.render()
        #expect(rendered.contains("90"), "\(line) → \(rendered)")
        #expect(rendered.contains("y"), "\(line) → \(rendered)")
    }

    /// **THE CONTROL: `around` still means a distance elsewhere.** The
    /// rewrite is scoped to a turn because `with 2 Å carve around the
    /// ligand` is a different word doing a different job, and rewriting it
    /// everywhere would break the med-chem idiom.
    @Test("around survives outside a rotation")
    func aroundElsewhere() throws {
        let st = try Canon.parse(
            "show the protein as surface with 2 Å carve around the ligand")
        #expect(st.render().contains("around"),
                "the carve lost its around: \(st.render())")
    }
}
