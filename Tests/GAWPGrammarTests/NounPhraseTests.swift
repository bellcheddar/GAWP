import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §5 — noun phrases, keyword-led filters, §5.2 booleans.
@Suite("Noun phrases · filters and booleans")
struct NounPhraseTests {

    @Test("the §5.1 example noun phrase parses")
    func exampleNounPhrase() throws {
        #expect(try Canon.statement(
            "select hydrophobic residues buried in chain A within 8 Å of the ligand")
            == "select hydrophobic residues buried in chain A within 8 Å of the ligand")
    }

    @Test("every keyword-led filter parses", arguments: [
        "select residues in chain A",
        "select residues from 45 to 67",
        "select residues named ATP",
        "select residues within 5 Å of ATP",
        "select residues more than 8 Å from ATP",
        "select residues touching chain B",
        "select residues with B-factor above 60",
        "select residues with pLDDT below 70",
        "select residues of the mutant",
        "select residues that moved more than 2 Å from wild type",
        "select residues mutated from wild type",
        "select residues present in wild type",
        "select residues missing from the mutant",
        "select residues at frame 40",
        "select buried residues",
        "select exposed residues",
        "select charged residues",
        "select polar residues",
        "select hydrophobic residues",
        "select aromatic residues",
        "select conserved residues",
        "select variable residues",
        "select flexible residues",
        "select rigid residues",
        "select clashing residues",
        "select mutated residues",
    ])
    func filters(_ input: String) throws {
        let out = try Canon.statement(input)
        #expect(!out.isEmpty)
    }

    @Test("every entity parses", arguments: [
        "atoms", "residues", "chains", "sidechains", "backbone",
        "the protein", "the ligand", "water", "hydrogens", "metals",
        "helices", "sheets", "loops", "the interface", "the pocket",
    ])
    func entities(_ entity: String) throws {
        _ = try Canon.statement("select \(entity)")
    }

    @Test("juxtaposed filters mean AND")
    func implicitAnd() throws {
        let s = try Canon.parse("select charged residues buried in chain A")
        #expect(s.object?.nounPhrase?.filters.count == 3)
    }

    @Test("unary negation on a single filter is legal")
    func unaryNegation() throws {
        _ = try Canon.statement("select charged residues not buried")
        _ = try Canon.statement("select residues not observed")
    }

    @Test("nested booleans are rejected with a clear error", arguments: [
        "select (charged or polar) residues in chain A",
        "select residues in chain A and within 5 Å of ATP or touching chain B",
        "select residues (within 5 Å of ATP)",
    ])
    func nestedBooleanRejected(_ input: String) {
        #expect(throws: GrammarError.self) { _ = try Canon.statement(input) }
    }

    @Test("`and` joins list items, never filters — GRAMMAR.md §5.2")
    func andIsListOnly() throws {
        let s = try Canon.parse("show chains A and B as cartoon")
        #expect(s.object?.nounPhrase?.list == ["A", "B"])
        #expect(s.object?.nounPhrase?.listIsUnion == true)
    }

    @Test("`or` is a flat list, not a boolean")
    func orIsFlatList() throws {
        let s = try Canon.parse("show chains A, B or C as cartoon")
        #expect(s.object?.nounPhrase?.list == ["A", "B", "C"])
    }

    @Test("continuation lines extend a noun phrase — GRAMMAR.md §3")
    func continuationLines() throws {
        let text = """
        select charged residues in chain A
            within 8 Å of the ligand
            not buried
        call that the rim
        """
        let script = try Script.parse(text)
        #expect(script.statements.count == 2)
        #expect(script.statements[0].object?.nounPhrase?.filters.count == 4)
    }

    @Test("structure-level filters reuse the residue filter grammar — §7.4")
    func structureFilters() throws {
        _ = try Canon.statement("hide predictions with ipTM below 0.7")
        _ = try Canon.statement("show the top 5 predictions by ipTM as cartoon")
    }
}
