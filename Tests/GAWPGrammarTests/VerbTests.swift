import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §4 — the closed verb set of 16.
@Suite("Verbs · the closed set")
struct VerbTests {

    @Test("all 16 verbs are recognised")
    func sixteenVerbs() {
        #expect(Verb.allCases.count == 16)
    }

    @Test("verb shapes from §4 parse", arguments: [
        "load 1abc",
        "load mutant.cif as the mutant",
        "load petase.pdb with petase_md.xtc as the simulation",
        "show chain A as cartoon in red",
        "hide water",
        "colour water in red",
        "colour residues by pLDDT",
        "select water",
        "measure hydrogen bonds between ATP and the site",
        "align the mutant to wild type by their CA atoms",
        "unalign the mutant",
        "compare the open state to frame 1 by RMSD",
        "label them with their names",
        "look at ATP",
        "spin about Y for 5 seconds",
        "compute the average structure over the open frames",
        "export at 1200x900",
        "re-resolve the binding site",
    ])
    func verbShapes(_ input: String) throws {
        _ = try Canon.statement(input)
    }

    @Test("`work on` is input-only and never appears in canonical output — §7.3")
    func workOnExpandedAway() throws {
        var s = Session()
        _ = try s.canonicalise("load 7xyz as the mutant")
        _ = try s.canonicalise("work on the mutant")
        let out = try s.canonicalise("show chain A as cartoon")
        #expect(out == "show chain A of the mutant as cartoon")
        #expect(!out.contains("work on"))
    }

    @Test("an unknown verb is rejected")
    func unknownVerb() {
        #expect(throws: GrammarError.self) { _ = try Canon.statement("frobnicate water") }
    }

    @Test("every statement is self-contained after canonicalisation — §7.3")
    func selfContained() throws {
        var s = Session()
        _ = try s.canonicalise("load 7xyz as the mutant")
        _ = try s.canonicalise("load 1abc as wild type")
        _ = try s.canonicalise("work on the mutant")
        let a = try s.canonicalise("show chain A as cartoon")
        // Reordering must not change meaning: the structure is named explicitly.
        #expect(a.contains("of the mutant"))
    }
}
