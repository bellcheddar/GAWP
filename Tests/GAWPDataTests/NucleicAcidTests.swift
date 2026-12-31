import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("Protein is not any polymer")
struct NucleicAcidTests {

    /// **`the protein` selected 486 of 566 atoms of a pure B-DNA duplex.**
    ///
    /// `isPolymerAminoAcid` returned `e.type == .polymer` — true for DNA, RNA
    /// and sugars — while being named for amino acids. In a protein–DNA
    /// complex it would have selected both, and a figure captioned "the
    /// protein" would have shown the DNA too.
    @Test("the protein selects nothing in a DNA duplex")
    func proteinIsNotDNA() throws {
        let dna = try NucleicAcidTests.structure("1bna")
        let engine = SelectionEngine(structure: dna)
        let protein = try engine.resolve(
            Canon.parse("show the protein").object!)
        #expect(protein.count == 0,
                "the protein selected \(protein.count) atoms of a DNA duplex")

        let nucleic = try engine.resolve(
            Canon.parse("show the nucleic acid").object!)
        #expect(nucleic.count > 400,
                "the nucleic acid selected only \(nucleic.count) atoms")
    }

    /// And the converse: a protein must still be a protein.
    @Test("the protein still selects protein")
    func proteinIsStillProtein() throws {
        let protein = try NucleicAcidTests.structure("1ubq")
        let engine = SelectionEngine(structure: protein)
        let sel = try engine.resolve(Canon.parse("show the protein").object!)
        #expect(sel.count == 602, "\(sel.count) atoms, expected 602")
        let nucleic = try engine.resolve(
            Canon.parse("show the nucleic acid").object!)
        #expect(nucleic.count == 0,
                "the nucleic acid selected \(nucleic.count) atoms of a protein")
    }

    /// **The file says which, and the reader was throwing it away.**
    /// `entity_poly.type` distinguishes `polypeptide(L)` from
    /// `polydeoxyribonucleotide`, and the row was being parsed for its
    /// sequence with the type discarded.
    @Test("the reader keeps the polymer kind")
    func readerKeepsPolymerKind() throws {
        let dna = try NucleicAcidTests.structure("1bna")
        let kinds = Set(dna.entities.values.compactMap(\.polymerKind))
        #expect(kinds.contains(.dna), "1BNA's entity is not DNA: \(kinds)")

        let protein = try NucleicAcidTests.structure("1ubq")
        let pKinds = Set(protein.entities.values.compactMap(\.polymerKind))
        #expect(pKinds.contains(.polypeptide),
                "1UBQ's entity is not a polypeptide: \(pKinds)")
    }

    /// `PolymerKind` must read the mmCIF spellings, including the hybrid that
    /// names both and would otherwise match whichever test ran first.
    @Test("polymer kinds parse from their CIF spellings")
    func polymerKindsParse() {
        #expect(PolymerKind(cif: "polypeptide(L)") == .polypeptide)
        #expect(PolymerKind(cif: "polypeptide(D)") == .polypeptide)
        #expect(PolymerKind(cif: "polydeoxyribonucleotide") == .dna)
        #expect(PolymerKind(cif: "polyribonucleotide") == .rna)
        // The hybrid names both; order of tests must not decide it.
        #expect(PolymerKind(cif:
            "polydeoxyribonucleotide/polyribonucleotide hybrid") == .hybrid)
        #expect(PolymerKind(cif: nil) == .other)
        for kind in [PolymerKind.dna, .rna, .hybrid] {
            #expect(kind.isNucleicAcid, "\(kind) is a nucleic acid")
        }
        #expect(!PolymerKind.polypeptide.isNucleicAcid)
    }

    /// `the DNA` and `the RNA` canonicalise to one form, because a caption
    /// says DNA while the script keeps a single canonical spelling.
    @Test("DNA and RNA canonicalise to the nucleic acid")
    func synonymsCanonicalise() throws {
        for phrase in ["show the DNA as cartoon", "show the RNA as cartoon"] {
            let rendered = try Canon.parse(phrase).render()
            #expect(rendered == "show the nucleic acid as cartoon",
                    "\(phrase) → \(rendered)")
        }
    }

    /// Residue names decide when a file states no entity type — the twenty
    /// amino acids and the nucleotides are two closed sets, and they were in
    /// ONE set called `standard` that was used as though it meant amino acids.
    @Test("the residue name sets are disjoint")
    func residueSetsAreDisjoint() {
        #expect(ComponentRef.aminoAcids.isDisjoint(with:
            ComponentRef.nucleotides))
        #expect(ComponentRef.aminoAcids.contains("ALA"))
        #expect(ComponentRef.nucleotides.contains("DA"))
        #expect(!ComponentRef.aminoAcids.contains("DA"))
        // And `standard` is still their union, so nothing that relied on it
        // changed meaning.
        #expect(ComponentRef.standard.contains("ALA"))
        #expect(ComponentRef.standard.contains("DA"))
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

/// **`select the backbone` of a DNA duplex selected nothing.** The word
/// was defined for a peptide — N, CA, C, O — and a nucleotide has none of
/// those. Its backbone is the sugar and the phosphate, by the partition
/// `the bases` and `the sugars` already make.
@Suite("a nucleic acid has a backbone")
struct NucleicBackboneTests {

    func count(_ said: String, in name: String) throws -> Int {
        let engine = SelectionEngine(
            structure: try NucleicAcidTests.structure(name))
        return try engine.resolve(Canon.parse(said).object!).count
    }

    @Test("the backbone of DNA is its sugar and phosphate")
    func sugarPhosphate() throws {
        let polymer = try count("select the nucleic acid", in: "1bna")
        let backbone = try count("select the backbone", in: "1bna")
        let bases = try count("select the bases", in: "1bna")
        #expect(backbone > 0)
        // The backbone and the bases are the nucleotide, with nothing in
        // both and nothing left over.
        #expect(backbone + bases == polymer,
                "\(backbone) backbone + \(bases) bases, of \(polymer)")
        // Counted from the file: 24 nucleotides, 22 of them with a
        // phosphate (the two 5′ ends have none). Sugar is C1′…C5′, O3′,
        // O4′, O5′ = 8 atoms of deoxyribose; phosphate is P, OP1, OP2.
        #expect(backbone == 24 * 8 + 22 * 3, "\(backbone)")
    }

    @Test("asked for by its owner, it is the same atoms")
    func byOwner() throws {
        #expect(try count("select the nucleic acid backbone", in: "1bna")
                    == count("select the backbone", in: "1bna"))
    }

    /// And a protein's backbone is what it was: four atoms a residue and
    /// the terminal OXT, counted on ubiquitin.
    @Test("a protein's backbone has not moved")
    func protein() throws {
        #expect(try count("select the backbone", in: "1ubq") == 76 * 4 + 1)
        #expect(try count("select the backbone", in: "1atp") == 1426)
    }
}
