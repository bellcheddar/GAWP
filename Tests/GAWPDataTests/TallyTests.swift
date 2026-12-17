import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **THE ANSWER TO `count the waters`, IN THE UNIT THE NOUN ASKED ABOUT.**
///
/// The design decision this suite exists to pin: "how many waters" is not a
/// question about atoms. A water is one oxygen in most files and three atoms
/// in a neutron structure, so answering in atoms would be arithmetically
/// correct and useless. `count the waters` counts waters, `count the chains`
/// counts chains, `count the atoms` counts atoms.
@Suite("count answers in the right unit")
struct TallyTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    private func count(_ sentence: String, _ s: Structure)
        throws -> (Tally, Entity) {
        let st = try Canon.parse(sentence)
        let object = try #require(st.object)
        let sel = try SelectionEngine(structure: s).resolve(object)
        let entity = object.nounPhrase?.entity ?? .atoms
        return (s.tally(sel, as: Tally.unit(for: entity)), entity)
    }

    /// 1ATP is the kinase: two polymer chains, a nucleotide, two metals and
    /// a hundred-odd waters. Every number below is read off the file.
    @Test("the unit follows the noun, on the kinase")
    func onTheKinase() throws {
        let s = try cif("1atp.cif")

        let (waters, we) = try count("count the waters", s)
        #expect(waters.unit == .residues, "waters counted as \(waters.unit)")
        // One oxygen each in this file, which is what makes the point: the
        // water count and the atom count are the same number HERE and would
        // not be in a neutron structure.
        #expect(waters.answer == waters.atoms,
                "\(waters.answer) waters, \(waters.atoms) atoms")
        #expect(Tally.noun(for: we) == "waters")

        let (chains, _) = try count("count the chains", s)
        #expect(chains.unit == .chains)
        #expect(chains.answer == s.chains.count,
                "\(chains.answer) chains, the file has \(s.chains.count)")

        let (atoms, _) = try count("count the atoms", s)
        #expect(atoms.unit == .atoms)
        #expect(atoms.answer == s.atomCount,
                "\(atoms.answer) atoms, the file has \(s.atomCount)")

        // **`the protein` IS COUNTED IN RESIDUES**, which is the case the
        // obvious derivation — "does the word end in s" — gets wrong, and
        // it is the commonest thing anyone counts.
        let (protein, pe) = try count("count the protein", s)
        #expect(protein.unit == .residues)
        #expect(protein.answer > 300, "\(protein.answer) residues")
        #expect(protein.atoms > protein.answer,
                "a protein with no more atoms than residues")
        // No countable noun for it, so the unit names itself: "656
        // residues", never "656 proteins".
        #expect(Tally.noun(for: pe) == nil)
    }

    /// **ZERO IS AN ANSWER.** 1ATP has no disulphides, and "0 cysteines in
    /// disulphides" is both correct and the reason somebody asked. It is why
    /// `UnappliedStatements` and the app's `explainEmptyResult` both make an
    /// exception for `count`: reporting it as "changed nothing" would be
    /// true of every count ever typed.
    @Test("none is a number")
    func noneIsANumber() throws {
        let s = try cif("1atp.cif")
        let (t, e) = try count("count the disulfides", s)
        #expect(t.answer == 0)
        #expect(t.sentence(noun: Tally.noun(for: e))
                    == "0 cysteines in disulphides (0 atoms)",
                "got \(t.sentence(noun: Tally.noun(for: e)))")
    }

    /// The sentence a person reads, with the numbers they did not ask for in
    /// brackets. Singular when there is one of it: "1 chains" is the tell of
    /// a program that does not read its own output.
    @Test("the sentence reads like English")
    func theSentence() {
        #expect(Tally(unit: .residues, atoms: 138, residues: 138, chains: 1)
                    .sentence(noun: "waters") == "138 waters (138 atoms)")
        #expect(Tally(unit: .chains, atoms: 3914, residues: 656, chains: 2)
                    .sentence(noun: "chains")
                    == "2 chains (656 residues, 3914 atoms)")
        #expect(Tally(unit: .atoms, atoms: 5072, residues: 656, chains: 2)
                    .sentence() == "5072 atoms in 2 chains (656 residues)")
        #expect(Tally(unit: .residues, atoms: 2934, residues: 356, chains: 2)
                    .sentence() == "356 residues in 2 chains (2934 atoms)")
        // One of it.
        #expect(Tally(unit: .chains, atoms: 31, residues: 1, chains: 1)
                    .sentence(noun: "chains") == "1 chain (1 residue, 31 atoms)")
        #expect(Tally(unit: .residues, atoms: 31, residues: 1, chains: 1)
                    .sentence(noun: "waters") == "1 water (31 atoms)")
        #expect(Tally(unit: .residues, atoms: 0, residues: 0, chains: 0)
                    .sentence(noun: "helices") == "0 helices (0 atoms)")
    }

    /// **AN ENSEMBLE IS COUNTED PER MODEL, and the sentence says so.**
    ///
    /// Found by asking what `count` does to 1D3Z, which is the question that
    /// also found `mutate` changing one model of ten. `count the residues`
    /// answered **760 residues in 10 chains** for ubiquitin: arithmetically
    /// correct, and it reads as a decamer. It is 76 residues in one chain,
    /// modelled ten times.
    @Test("an NMR ensemble counts per model")
    func perModel() throws {
        let s = try cif("1d3z.cif")
        #expect(s.modelNumbers.count == 10)
        let (residues, re) = try count("count the residues", s)
        #expect(residues.models == 10)
        #expect(residues.answer == 76,
                "\(residues.answer) residues, ubiquitin has 76")
        let said = residues.sentence(noun: Tally.noun(for: re))
        #expect(said.contains("in each of 10 models"), "got \(said)")
        #expect(said.hasPrefix("76 residues"), "got \(said)")

        let (chains, ce) = try count("count the chains", s)
        #expect(chains.answer == 1,
                "\(chains.answer) chains; one chain, ten models")
        #expect(chains.sentence(noun: Tally.noun(for: ce))
                    .contains("in each of 10 models"))

        // A single-model structure says nothing about models at all.
        let one = try cif("1atp.cif")
        let (w, we) = try count("count the waters", one)
        #expect(w.models == 1)
        #expect(!w.sentence(noun: Tally.noun(for: we)).contains("models"))
    }

    /// A filtered count resolves the filter, which is the half that makes
    /// the verb worth having: "how many waters are near the ligand" is a
    /// question nobody can answer by eye.
    @Test("a filter narrows the count")
    func aFilterNarrows() throws {
        let s = try cif("1atp.cif")
        let (all, _) = try count("count the waters", s)
        let (near, _) = try count("count the waters near the ligand", s)
        #expect(near.answer > 0, "no waters near the ligand at all")
        #expect(near.answer < all.answer,
                "\(near.answer) near the ligand of \(all.answer) in total")
    }
}
