import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

private func load(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

/// A one-chain structure with a given sequence, so a mutation can be tested
/// precisely rather than hunting for a real mutant pair.
private func synthetic(_ seq: [String], jitter: Float = 0, id: String) throws -> Structure {
    var rows = ""
    for (k, comp) in seq.enumerated() {
        let d = (k % 3 == 0) ? jitter : 0
        rows += "ATOM \(k + 1) C CA . \(comp) A 1 \(k + 1) ? "
              + "\(Float(k) * 3.8) \(d) 0.0 1.00 20.0 \(k + 1) A 1\n"
    }
    return try MMCIFReader().read(text: """
    data_\(id)
    _entry.id \(id)
    loop_
    _entity.id
    _entity.type
    1 polymer
    loop_
    _atom_site.group_PDB
    _atom_site.id
    _atom_site.type_symbol
    _atom_site.label_atom_id
    _atom_site.label_alt_id
    _atom_site.label_comp_id
    _atom_site.label_asym_id
    _atom_site.label_entity_id
    _atom_site.label_seq_id
    _atom_site.pdbx_PDB_ins_code
    _atom_site.Cartn_x
    _atom_site.Cartn_y
    _atom_site.Cartn_z
    _atom_site.occupancy
    _atom_site.B_iso_or_equiv
    _atom_site.auth_seq_id
    _atom_site.auth_asym_id
    _atom_site.pdbx_PDB_model_num
    \(rows)
    """)
}

private func sel(_ text: String, _ engine: SelectionEngine) throws -> Selection {
    let st = try Canon.parse(text)
    guard let o = st.object else {
        throw SelectionError.unresolvedReference("no object")
    }
    return try engine.resolve(o)
}

@Suite("Cross-structure comparison")
struct CompareTests {

    /// The most important behaviour in this file. GRAMMAR.md §9.1 routes every
    /// cross-structure claim through a frozen alignment, so comparing two
    /// structures that have not been aligned must REFUSE rather than fall back
    /// on matching residue numbers. The fallback is the tempting behaviour and
    /// it is exactly the bug: two constructs at different offsets would compare
    /// residue 238 to residue 238 and be confidently wrong.
    @Test("comparing unaligned structures is refused, with the remedy named")
    func refusesUnaligned() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "the mutant")
        let engine = SelectionEngine(structure: try load("1ubi.cif"),
                                     peers: set, selfName: "the mutant")

        let err = #expect(throws: CompareError.self) {
            _ = try sel("select residues that moved more than 1 Å from wild type", engine)
        }
        #expect(err?.description.contains("have not been aligned") == true)
        // The message must say what to do next.
        #expect(err?.description.contains("align") == true)
    }

    @Test("with one structure loaded, a comparison filter says so")
    func noContext() throws {
        let engine = SelectionEngine(structure: try load("1ubq.cif"))
        #expect(throws: CompareError.self) {
            _ = try sel("select residues mutated from wild type", engine)
        }
    }

    @Test("that moved: real displacement between two ubiquitin crystals")
    func thatMoved() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "second crystal")
        let a = try set.align("second crystal", to: "wild type", frozen: "2026-11-17")
        #expect(a.rmsd < 0.5)

        let ubi = try load("1ubi.cif")
        let engine = SelectionEngine(structure: ubi, peers: set, selfName: "second crystal")

        // At 0.1 Å some residues move; at 5 Å none should, because the two are
        // the same protein superposed to 0.09 Å.
        let small = try sel("select residues that moved more than 0.1 Å from wild type", engine)
        let large = try sel("select residues that moved more than 5 Å from wild type", engine)
        #expect(!small.isEmpty)
        #expect(large.isEmpty, "the same protein cannot have residues 5 Å apart after alignment")
        // Monotonic: a tighter threshold selects a superset.
        let mid = try sel("select residues that moved more than 0.5 Å from wild type", engine)
        #expect(mid.subtracting(small).isEmpty)

        // Negation gives the complement among residues, per §5.2.
        let notMoved = try sel(
            "select residues not that moved more than 0.1 Å from wild type", engine)
        #expect(small.intersection(notMoved).isEmpty)
    }

    @Test("mutated from: a single substitution is found, and only that one")
    func mutatedFrom() throws {
        let wt  = ["MET","GLN","ILE","PHE","VAL","LYS","THR","LEU","THR","GLY"]
        var mut = wt
        mut[4] = "ALA"                       // V5A
        var set = StructureSet()
        set.add(try synthetic(wt, id: "WT"), as: "wild type")
        set.add(try synthetic(mut, id: "MUT"), as: "the mutant")
        try set.align("the mutant", to: "wild type", frozen: "2026-11-17")

        let engine = SelectionEngine(structure: try synthetic(mut, id: "MUT"),
                                     peers: set, selfName: "the mutant")
        let changed = try sel("select residues mutated from wild type", engine)
        let residues = try synthetic(mut, id: "MUT").residueIndices(of: changed)
        #expect(residues == [4], "expected only position 5 to differ")

        // And the complement is everything else.
        let same = try sel("select residues not mutated from wild type", engine)
        #expect(same.intersection(changed).isEmpty)
        #expect(try synthetic(mut, id: "MUT").residueIndices(of: same).count == 9)
    }

    /// Waters are not in a sequence alignment, so "the same water" can only
    /// mean the one that sits in the same place after superposition. 1UBQ has
    /// 58 ordered waters and 1UBI has 81, so the two sets genuinely differ —
    /// which is what GRAMMAR.md §9.2's example is about.
    @Test("present in / missing from, on waters")
    func watersPresentAndMissing() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "second crystal")
        try set.align("second crystal", to: "wild type", frozen: "2026-11-17")

        let ubi = try load("1ubi.cif")
        let engine = SelectionEngine(structure: ubi, peers: set, selfName: "second crystal")

        let present = try sel("select water present in wild type", engine)
        let missing = try sel("select water missing from wild type", engine)
        let allWater = try sel("select water", engine)

        // The two partition the waters exactly: no water is both, none neither.
        #expect(present.intersection(missing).isEmpty)
        #expect(present.union(missing) == allWater)
        // Both sets are non-trivial: some waters are conserved, some are not.
        #expect(!present.isEmpty, "no conserved waters between two ubiquitin crystals")
        #expect(!missing.isEmpty)
        let nPresent = ubi.residueIndices(of: present).count
        let nMissing = ubi.residueIndices(of: missing).count
        #expect(nPresent + nMissing == 81)   // 1UBI's ordered waters
    }

    @Test("of X scopes to a session member")
    func ofStructure() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "the mutant")
        let ubi = try load("1ubi.cif")
        let engine = SelectionEngine(structure: ubi, peers: set, selfName: "the mutant")

        // Naming this structure selects all of it.
        let mine = try sel("select residues of the mutant", engine)
        #expect(mine.count == ubi.atomCount)
        // Naming another selects none of THIS one, which composes correctly.
        let theirs = try sel("select residues of wild type", engine)
        #expect(theirs.isEmpty)
    }

    @Test("unalign drops the relation, so comparisons refuse again")
    func unalignRevokes() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "second crystal")
        try set.align("second crystal", to: "wild type", frozen: "2026-11-17")
        #expect(set.relation("second crystal", "wild type") != nil)

        let ubi = try load("1ubi.cif")
        _ = try sel("select residues that moved more than 1 Å from wild type",
                    SelectionEngine(structure: ubi, peers: set, selfName: "second crystal"))

        set.unalign("second crystal")
        #expect(set.relation("second crystal", "wild type") == nil)
        // And the coordinates were never touched in the first place.
        #expect(set.structure("second crystal")?.structure.atoms.x == ubi.atoms.x)
        #expect(set.structure("second crystal")?.isAligned == false)

        #expect(throws: CompareError.self) {
            _ = try sel("select residues that moved more than 1 Å from wild type",
                        SelectionEngine(structure: ubi, peers: set,
                                        selfName: "second crystal"))
        }
    }

    @Test("the comparison works in either alignment direction")
    func eitherDirection() throws {
        var set = StructureSet()
        set.add(try load("1ubq.cif"), as: "wild type")
        set.add(try load("1ubi.cif"), as: "second crystal")
        // Align the OTHER way round from how the query reads.
        try set.align("second crystal", to: "wild type", frozen: "2026-11-17")

        let ubq = try load("1ubq.cif")
        let engine = SelectionEngine(structure: ubq, peers: set, selfName: "wild type")
        // Querying from wild type against second crystal uses the inverse.
        let moved = try sel(
            "select residues that moved more than 5 Å from second crystal", engine)
        #expect(moved.isEmpty)
        let any = try sel(
            "select residues that moved more than 0.05 Å from second crystal", engine)
        #expect(!any.isEmpty)
    }
}
