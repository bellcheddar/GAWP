import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **THE FOUR NOUNS MARC ADDED ON 2026-12-18**, and what each of them can
/// and cannot promise.
///
/// The ruling (`nouns: all-four`) was chosen on one condition — that each
/// resolves MECHANICALLY, so none needs a judgement call at resolution and
/// none is a §6 vague term. This suite is where that condition is checked
/// rather than asserted:
///
///   * `the bases` and `the sugars` are tested as a PARTITION. Not "the
///     bases select something" — anything selects something — but that
///     bases, sugars and the phosphate together are exactly the nucleic
///     acid and never overlap. A partition is falsifiable in a way a count
///     is not: get the prime rule wrong in either direction and the three
///     sets stop covering the residue or start sharing atoms.
///   * `the glycans` is tested against the PDB's own marking, on a fixture
///     whose file says `D-saccharide, beta linking` in so many words.
///   * `the lipids` is tested by NAME, because it is the one of the four
///     with no marking in the file: 2RH1 calls CLR cholesterol and PLM
///     palmitic acid in its own `_chem_comp` loop, so the test asserts the
///     noun finds exactly the two components the entry names.
///
/// And the loud refusal is tested too. `the sugars` means the ribose to a
/// crystallographer and the glycan to a glycobiologist; on a structure with
/// no nucleic acid in it, an empty selection would be a true statement about
/// the ribose and the wrong answer to the question that was asked.
@Suite("bases, sugars, glycans and lipids")
struct FourNounsTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/"
            + fixtureSubdirectory(name) + "/" + name))
    }

    private func select(_ sentence: String, _ s: Structure) throws -> Selection {
        let st = try Canon.parse(sentence)
        return try SelectionEngine(structure: s).resolve(st.object!)
    }

    private func atoms(_ sel: Selection) -> Set<Int> {
        Set(sel.atomIndices)
    }

    /// **THE PARTITION, ON THE DREW–DICKERSON DODECAMER.**
    ///
    /// 1BNA is pure B-DNA, so every atom in it belongs to exactly one of
    /// the three parts and the arithmetic has nowhere to hide.
    @Test("bases, sugars and the phosphate partition the nucleotide")
    func partition() throws {
        let s = try cif("1bna.cif")
        let nucleic = atoms(try select("select the nucleic acid", s))
        let bases = atoms(try select("select the bases", s))
        let sugars = atoms(try select("select the sugars", s))

        try #require(!nucleic.isEmpty,
                     "1BNA has no nucleic acid: this suite asserted NOTHING")
        try #require(!bases.isEmpty, "no base atom was found in 1BNA")
        try #require(!sugars.isEmpty, "no sugar atom was found in 1BNA")

        #expect(bases.intersection(sugars).isEmpty,
                "\(bases.intersection(sugars).count) atom(s) are counted as both base and sugar")
        #expect(bases.isSubset(of: nucleic),
                "\(bases.subtracting(nucleic).count) base atom(s) are outside the nucleic acid")
        #expect(sugars.isSubset(of: nucleic),
                "\(sugars.subtracting(nucleic).count) sugar atom(s) are outside the nucleic acid")

        // The remainder has to be the phosphate, and nothing else.
        let rest = nucleic.subtracting(bases).subtracting(sugars)
        let names = Set(rest.map { s.atomName($0) })
        #expect(names.subtracting(SelectionEngine.nucleotidePhosphate).isEmpty,
                "the atoms that are neither base nor sugar should be the phosphate, and these are not: \(names.subtracting(SelectionEngine.nucleotidePhosphate).sorted())")
        #expect(!rest.isEmpty,
                "1BNA has 24 nucleotides and should have phosphate atoms; none was left over, so the split is taking them")
    }

    /// The sugar is the primed half. Spelled out as atom names, because this
    /// is the rule the whole partition rests on.
    @Test("the sugar is the primed atoms and the base is not")
    func theRule() throws {
        let s = try cif("1bna.cif")
        let bases = atoms(try select("select the bases", s))
        let sugars = atoms(try select("select the sugars", s))
        let baseNames = Set(bases.map { s.atomName($0) })
        let sugarNames = Set(sugars.map { s.atomName($0) })
        #expect(sugarNames.allSatisfy { $0.contains("'") || $0.contains("*") },
                "every sugar atom should carry a prime; these do not: \(sugarNames.filter { !$0.contains("'") && !$0.contains("*") }.sorted())")
        #expect(baseNames.allSatisfy { !$0.contains("'") && !$0.contains("*") },
                "no base atom should carry a prime; these do: \(baseNames.filter { $0.contains("'") || $0.contains("*") }.sorted())")
        #expect(baseNames.contains("N1"),
                "N1 is a base atom of every nucleotide and is missing from \(baseNames.sorted())")
    }

    /// **THE AMBIGUOUS WORD, ANSWERED.** `the sugars` on a glycoprotein
    /// names the word this grammar gives a carbohydrate instead of
    /// selecting nothing.
    @Test("the sugars on a structure with no nucleic acid names the glycans")
    func theAmbiguity() throws {
        let s = try cif("1n8z.cif")
        try #require(s.residues.contains { $0.compID == "NAG" },
                     "1N8Z should carry NAG: this test asserted NOTHING")
        do {
            _ = try select("select the sugars", s)
            Issue.record("`select the sugars` resolved on a structure with no nucleic acid in it")
        } catch let e as SelectionError {
            let text = e.description
            #expect(text.contains("the glycans"),
                    "the refusal should name the word that does select the carbohydrate; it said: \(text)")
            #expect(text.contains("NAG"),
                    "the refusal should name the sugar it can see; it said: \(text)")
        }
    }

    /// **THE PDB'S OWN MARKING.** 1N8Z's file says `NAG 'D-saccharide, beta
    /// linking'`; the noun reads that rather than a list of codes.
    @Test("the glycans are the components the file marks as saccharide")
    func glycansFromTheFile() throws {
        let s = try cif("1n8z.cif")
        let glycans = atoms(try select("select the glycans", s))
        try #require(!glycans.isEmpty, "no glycan was found in 1N8Z")
        let comps = Set(glycans.map { s.residue(ofAtom: $0).compID })
        #expect(comps == ["NAG"],
                "1N8Z's only carbohydrate is NAG; the noun selected \(comps.sorted())")
        let nagAtoms = Set((0..<s.atomCount).filter {
            s.residue(ofAtom: $0).compID == "NAG"
        })
        #expect(glycans == nagAtoms,
                "every NAG atom should be in `the glycans`; \(nagAtoms.subtracting(glycans).count) are missing and \(glycans.subtracting(nagAtoms).count) are extra")
    }

    /// A structure with no sugar in it selects none, rather than reaching
    /// for the component-id backstop and finding something.
    @Test("a structure with no carbohydrate selects no glycan")
    func noGlycan() throws {
        let s = try cif("1ubq.cif")
        let glycans = atoms(try select("select the glycans", s))
        #expect(glycans.isEmpty,
                "ubiquitin is not glycosylated and \(glycans.count) atom(s) were selected as glycan")
    }

    /// **THE ONE WITH NO MARKING.** 2RH1 names both of them in its own
    /// `_chem_comp` loop — CHOLESTEROL and PALMITIC ACID — which is why
    /// this fixture is the one the noun is tested on.
    @Test("the lipids are the components the entry names as lipids")
    func lipids() throws {
        let s = try cif("2rh1.cif")
        try #require(s.components["CLR"] != nil && s.components["PLM"] != nil,
                     "2RH1 should carry CLR and PLM: this test asserted NOTHING")
        let lipids = atoms(try select("select the lipids", s))
        try #require(!lipids.isEmpty, "no lipid was found in 2RH1")
        let comps = Set(lipids.map { s.residue(ofAtom: $0).compID })
        #expect(comps == ["CLR", "PLM"],
                "2RH1's lipids are cholesterol and palmitic acid; the noun selected \(comps.sorted())")
    }

    /// **THE DETERGENT AND THE DRUG ARE NOT LIPIDS**, and 2RH1 carries one
    /// of each: `12P` is dodecaethylene glycol, a PEG, and `CAU` is
    /// carazolol, the inverse agonist the structure was solved with. A
    /// figure captioned "lipids" with the drug in it would be wrong in the
    /// way that matters.
    @Test("a PEG and a drug are not lipids")
    func notLipids() throws {
        let s = try cif("2rh1.cif")
        let lipids = atoms(try select("select the lipids", s))
        let comps = Set(lipids.map { s.residue(ofAtom: $0).compID })
        #expect(!comps.contains("12P"),
                "dodecaethylene glycol is a crystallisation additive, and it is in \(comps.sorted())")
        #expect(!comps.contains("CAU"),
                "carazolol is the ligand, and it is in \(comps.sorted())")
        #expect(!comps.contains("GLC"),
                "glucose is a carbohydrate and belongs to `the glycans`, and it is in \(comps.sorted())")
    }

    /// Ubiquitin has no lipid, and says so by selecting none.
    @Test("a soluble protein selects no lipid")
    func noLipid() throws {
        let s = try cif("1ubq.cif")
        let lipids = atoms(try select("select the lipids", s))
        #expect(lipids.isEmpty,
                "ubiquitin carries no lipid and \(lipids.count) atom(s) were selected as one")
    }

    /// **ALL FOUR ARE SAYABLE IN A WHOLE SENTENCE, not merely resolvable.**
    /// A noun that parses and cannot be shown is the half-support this
    /// grammar keeps finding in itself.
    @Test("the four nouns canonicalise as themselves")
    func canonical() throws {
        let pairs = [
            ("show the bases as sticks", "show the bases as sticks"),
            ("show bases as sticks", "show the bases as sticks"),
            ("colour the glycans in green", "colour the glycans in green"),
            ("hide the lipids", "hide the lipids"),
            ("colour the carbohydrates in green", "colour the glycans in green"),
            ("select the sugars", "select the sugars"),
        ]
        for (typed, expected) in pairs {
            let out = try Canon.parse(typed).render()
            #expect(out == expected,
                    "`\(typed)` canonicalised to `\(out)`, not `\(expected)`")
        }
    }
}
