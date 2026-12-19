import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **A NOTICE THAT CONTRADICTED THE LINE BESIDE IT · 2026-12-18**
///
/// `gawp-cli run` printed *"nothing in this structure is called 'the
/// site'"* directly above *"colour the site red → 31 atoms"*. The colouring
/// was right; the notice was false. Execution binds `call that <name>` as
/// the script runs, while the static walk that produces notices resolved
/// the name against the structure alone.
@Suite("what a script's call-that lines bind")
struct ScriptNamesTests {

    private func parse(_ lines: [String]) throws -> [Statement] {
        try lines.map { try Canon.parse($0) }
    }

    @Test("a name stands for the phrase selected before it")
    func bindsTheLastSelection() throws {
        let names = ScriptNames.bound(in: try parse([
            "select the ligand", "call that the site"]))
        #expect(names["the site"] == "the ligand",
                "the site should stand for the ligand: \(names)")
    }

    /// **THE CONTROL.** A `call that` with nothing selected before it binds
    /// nothing, which is what keeps the real refusal reachable — the CLI
    /// still reports an unbound name, verified on the binary.
    @Test("a call with nothing selected binds nothing")
    func nothingSelectedBindsNothing() throws {
        let names = ScriptNames.bound(in: try parse(["call that the site"]))
        #expect(names.isEmpty, "something was bound from nothing: \(names)")
    }

    /// A pronoun is not a selection to name. `select the ligand` then
    /// `colour it red` then `call that the site` must bind the LIGAND, not
    /// the word "it".
    @Test("a pronoun does not become the thing named")
    func pronounsAreNotNamed() throws {
        let names = ScriptNames.bound(in: try parse([
            "select the ligand", "colour it red", "call that the site"]))
        #expect(names["the site"] == "the ligand",
                "the pronoun was named instead of what it referred to: \(names)")
    }

    /// **NOT EVERY VERB WITH AN OBJECT LEAVES SOMETHING SELECTED.** A
    /// measurement names two things and selects neither, so it must not
    /// become what a following `call that` binds.
    @Test("a measurement does not change what is named")
    func measurementDoesNotSelect() throws {
        let names = ScriptNames.bound(in: try parse([
            "select the ligand",
            "measure the distance between residue 45 and residue 184",
            "call that the site"]))
        #expect(names["the site"] == "the ligand",
                "a measurement became the selection: \(names)")
    }

    @Test("a name may stand for another name")
    func chainsResolve() throws {
        let names = ScriptNames.bound(in: try parse([
            "select the ligand", "call that the site",
            "select the site", "call that the pocket"]))
        #expect(ScriptNames.phrase(for: "the pocket", in: names)
                    == "the ligand",
                "a chain of names did not reach a real phrase: \(names)")
    }

    /// A script is a file somebody can write, so a name that stands for
    /// itself must stop rather than spin.
    @Test("a cycle does not spin")
    func cyclesStop() {
        let names = ["the site": "the pocket", "the pocket": "the site"]
        #expect(ScriptNames.phrase(for: "the site", in: names) == nil,
                "a cycle resolved to something")
    }

    @Test("a name nothing bound stands for nothing")
    func unboundIsNil() {
        #expect(ScriptNames.phrase(for: "the widget", in: [:]) == nil,
                "an unbound name resolved")
    }
}
