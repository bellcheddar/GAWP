import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **Every verb's own example must survive the name check.**
///
/// `CommandLayer.resolves` refuses a statement whose object is a bare NAME
/// that nothing in the session knows — which is right for `show the ligand`
/// on a structure without one, and wrong for every verb whose object is a
/// KIND rather than a reference:
///
///     compute the solvent accessible surface   ← what to compute
///     measure the distance between X and Y     ← what to measure
///
/// Both parsed, both ran in `gawp-cli`, and the app answered "Not
/// understood" because only the app consults this check. `measure` had been
/// refused this way since the check was written, which is also why the Sheet
/// workspace never appeared: `INTERFACE.md` §8 gates that tab on having
/// measurements, and no typed measurement ever reached the dispatch.
///
/// Found by running one script through both binaries and diffing what each
/// said. This suite is the generalisation of that diff.
@Suite("no verb's own example is refused by the name check")
struct ResolvesSweepTests {

    /// One canonical statement per verb, taken from the specs' own examples.
    static let examples: [String] = [
        "load 1ubq",
        "show the protein as cartoon",
        "hide water",
        "colour the protein by chain",
        "select residues from 44 to 50 of chain A",
        "label residue 48 of chain A",
        "measure the distance between residue 10 of chain A and residue 30 of chain A",
        "annotate residue 76 of chain A as the C-terminus",
        "compute the solvent accessible surface",
        "spin the protein about y",
        "look at the ligand from the front",
        "align 1d3z to 1ubq",
        "unalign 1d3z",
        "compare 1d3z to 1ubq",
        "re-resolve the C-terminus",
        "sharpen the map by -50",
        "slice the map through ATP",
        "use the Ink style",
        "show water and the protein",
    ]

    /// WITH NOTHING KNOWN, which is the state a fresh session is in. A check
    /// that only passes once something has been named would still refuse the
    /// first statement anybody types.
    @Test("every example resolves against an empty session")
    func allExamplesResolve() throws {
        var refused: [String] = []
        for line in Self.examples {
            guard let st = try? Canon.parse(line) else {
                refused.append("\(line) — did not parse")
                continue
            }
            if !CommandLayer.resolves(st, known: []) {
                refused.append(line)
            }
        }
        #expect(refused.isEmpty,
                "the app would answer \"Not understood\" to: \(refused)")
    }

    /// AND THE CHECK STILL REFUSES WHAT IT IS FOR. Without this the suite
    /// passes for a `resolves` that returns true unconditionally, which is
    /// the defect being fixed, inverted.
    @Test("an unknown name is still refused")
    func unknownNameStillRefused() throws {
        let st = try Canon.parse("show nosuchthing")
        #expect(!CommandLayer.resolves(st, known: []),
                "a bare unknown name was accepted, so the check does nothing")
        #expect(CommandLayer.resolves(st, known: ["nosuchthing"]),
                "a name the session knows was refused")
    }
}

/// **A name the session created must be usable in the session that made it.**
///
/// `call that the patch` binds a name, and `CommandLayer.resolves` refuses a
/// bare name nothing has bound — which is right for a typo. The app passed
/// an EMPTY known-set, so the very next line, `show the patch`, came back
/// "Not understood": the verb ran, reported success, and the name it made
/// was unusable in the binary that made it. `gawp-cli` passes its own
/// registry and has always worked.
@Suite("a named selection can be used")
struct NamedSelectionTests {

    @Test("an unbound name is refused and a bound one is not")
    func boundNamesResolve() throws {
        let st = try Canon.parse("show the patch as spheres")
        #expect(!CommandLayer.resolves(st, known: []),
                "a name nothing bound was accepted")
        #expect(CommandLayer.resolves(st, known: ["the patch"]),
                "a name the session bound was refused")
    }

    /// AND THE REGISTRY IS WHAT `call` WRITES. Asserted through the scene
    /// rather than by constructing the set by hand, so the test cannot pass
    /// against a `call` that stores its name somewhere else.
    @Test("call that … binds a name the compiler can see")
    func callBindsIt() throws {
        var scene = JournalledScene()
        for line in ["load 1ubq",
                     "select residues from 44 to 50 of chain A",
                     "call that the patch"] {
            if let st = try? Canon.parse(line) { scene.apply(st) }
        }
        #expect(scene.scene.names.keys.contains("the patch"),
                "`call that the patch` bound \(Array(scene.scene.names.keys))")
        let st = try Canon.parse("show the patch as spheres")
        #expect(CommandLayer.resolves(st, known: Set(scene.scene.names.keys)),
                "the name `call` bound is not one the compiler accepts")
    }
}
