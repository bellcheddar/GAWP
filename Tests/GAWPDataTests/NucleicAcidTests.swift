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
