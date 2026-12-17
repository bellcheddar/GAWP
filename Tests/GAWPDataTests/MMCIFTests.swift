import Testing
import Foundation
@testable import GAWPData

private func fixture(_ name: String) throws -> Data {
    // Fixtures are committed (BUILD.md R7) so tests never touch the network.
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent()           // GAWPDataTests
    dir.deleteLastPathComponent()           // Tests
    dir.deleteLastPathComponent()           // repo root
    let url = dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
    return try Data(contentsOf: url)
}

@Suite("CIF tokenizer")
struct CIFTokenizerTests {

    @Test("key/value and loop categories read the same way")
    func keyValueAndLoop() throws {
        let doc = try CIFDocument.parse("""
        data_test
        _cell.length_a 50.840
        _cell.length_b 42.770
        loop_
        _atom_site.id
        _atom_site.type_symbol
        1 N
        2 C
        """)
        let b = doc.first
        #expect(b.name == "test")
        #expect(b["cell"]?.rowCount == 1)
        #expect(b["cell"]?.float("length_a", 0) == 50.840)
        #expect(b["atom_site"]?.rowCount == 2)
        #expect(b["atom_site"]?.string("type_symbol", 1) == "C")
    }

    @Test("the two null markers stay distinguishable")
    func nulls() throws {
        let doc = try CIFDocument.parse("""
        data_t
        loop_
        _x.a
        _x.b
        . ?
        """)
        #expect(doc.first["x"]?.value("a", 0) == .inapplicable)
        #expect(doc.first["x"]?.value("b", 0) == .unknown)
        // Neither must read as the empty string.
        #expect(doc.first["x"]?.string("a", 0) == nil)
    }

    @Test("quoting: spaces, apostrophes inside words, semicolon text fields")
    func quoting() throws {
        let doc = try CIFDocument.parse("""
        data_t
        _a.title 'UBIQUITIN, 1.8 A'
        _a.ligand "5'-ATP"
        _a.note
        ;first line
        second line
        ;
        _a.after plain
        """)
        let a = try #require(doc.first["a"])
        #expect(a.string("title", 0) == "UBIQUITIN, 1.8 A")
        // An apostrophe mid-token must not terminate a double-quoted value.
        #expect(a.string("ligand", 0) == "5'-ATP")
        #expect(a.string("note", 0) == "first line\nsecond line")
        // The tag after a text field must still be read.
        #expect(a.string("after", 0) == "plain")
    }

    @Test("comments are stripped outside values but kept inside them")
    func comments() throws {
        let doc = try CIFDocument.parse("""
        data_t
        # a leading comment
        _a.b value   # trailing comment
        _a.c 'has # inside'
        """)
        #expect(doc.first["a"]?.string("b", 0) == "value")
        #expect(doc.first["a"]?.string("c", 0) == "has # inside")
    }

    @Test("a ragged loop is an error, not a silent truncation")
    func ragged() {
        #expect(throws: CIFError.self) {
            _ = try CIFDocument.parse("""
            data_t
            loop_
            _x.a
            _x.b
            1 2
            3
            """)
        }
    }
}

@Suite("mmCIF reader")
struct MMCIFReaderTests {

    @Test("1ubq: counts, chains, entities, components")
    func ubiquitin() throws {
        let s = try MMCIFReader().read(try fixture("1ubq.cif"))
        #expect(s.id == "1UBQ")
        #expect(s.atomCount == 660)   // 602 protein + 58 water, counted from the fixture
        // 76 ubiquitin residues plus the ordered waters.
        #expect(s.residueCount == 76 + 58)
        #expect(s.chains(authAsymID: "A").count >= 1)
        #expect(s.entities["1"]?.type == .polymer)
        #expect(s.components["HOH"] != nil)
        #expect(s.modelNumbers == [1])
    }

    @Test("author numbering is the default frame (GRAMMAR.md §9.1)")
    func authorNumberingDefault() throws {
        let s = try MMCIFReader().read(try fixture("1ubq.cif"))
        let first = try #require(s.residues.first)
        #expect(first.compID == "MET")
        #expect(first.authSeqID == 1)
        // Both frames are retained, never one or the other.
        #expect(first.labelSeqID == 1)
        // Ubiquitin's last modelled residue is 76 in author numbering.
        let poly = s.residues.filter { $0.compID != "HOH" }
        #expect(poly.last?.authSeqID == 76)
        #expect(poly.count == 76)
    }

    @Test("coordinates and B-factors land in the right columns")
    func coordinates() throws {
        let s = try MMCIFReader().read(try fixture("1ubq.cif"))
        // _atom_site row 1: N of MET 1 at 27.340 24.430 2.614, B 9.67
        #expect(abs(s.atoms.x[0] - 27.340) < 1e-4)
        #expect(abs(s.atoms.y[0] - 24.430) < 1e-4)
        #expect(abs(s.atoms.z[0] - 2.614) < 1e-4)
        #expect(abs(s.atoms.bFactor[0] - 9.67) < 1e-4)
        #expect(s.atoms.occupancy[0] == 1.0)
        #expect(s.atomName(0) == "N")
        #expect(s.atoms.elementZ[0] == 7)      // nitrogen
        #expect(s.atoms.altLoc[0] == 0)        // "." is no altloc, not an altloc named "."
        #expect(s.atoms.isHetatm[0] == false)
    }

    @Test("every atom resolves to its own residue after the unobserved merge")
    func atomResidueConsistency() throws {
        for name in ["1ubq.cif", "1crn.cif"] {
            let s = try MMCIFReader().read(try fixture(name))
            for i in 0..<s.atomCount {
                let ri = Int(s.atoms.residueIndex[i])
                #expect(ri >= 0 && ri < s.residueCount, "\(name) atom \(i) residue out of range")
                // The atom must fall inside its residue's own atom range.
                #expect(s.residues[ri].atoms.contains(i),
                        "\(name) atom \(i) is outside residue \(ri)'s range")
            }
        }
    }

    @Test("1crn parses")
    func crambin() throws {
        let s = try MMCIFReader().read(try fixture("1crn.cif"))
        #expect(s.id == "1CRN")
        #expect(s.atomCount > 300)
        #expect(s.residues.contains { $0.compID == "CYS" })
    }

    @Test("the default assembly is assembly 1 (SYMMETRY_MAPS.md)")
    func assembly() throws {
        let s = try MMCIFReader().read(try fixture("1ubq.cif"))
        let a = try #require(s.defaultAssembly)
        #expect(a.id == "1")
        #expect(a.oligomericCount == 1)
        #expect(s.operations["1"] != nil)
    }

    @Test("an unobserved residue is recorded, not dropped")
    func unobservedResidues() throws {
        // A three-residue entity with the middle residue unmodelled: the scheme
        // declares GLY 2 but pdb_mon_id is `?`, so no atom_site row exists.
        let s = try MMCIFReader().read(text: """
        data_gap
        _entry.id GAP
        loop_
        _entity.id
        _entity.type
        1 polymer
        loop_
        _pdbx_poly_seq_scheme.asym_id
        _pdbx_poly_seq_scheme.entity_id
        _pdbx_poly_seq_scheme.seq_id
        _pdbx_poly_seq_scheme.mon_id
        _pdbx_poly_seq_scheme.pdb_seq_num
        _pdbx_poly_seq_scheme.auth_seq_num
        _pdbx_poly_seq_scheme.pdb_mon_id
        _pdbx_poly_seq_scheme.pdb_strand_id
        A 1 1 ALA 1 1 ALA A
        A 1 2 GLY 2 2 ?   A
        A 1 3 SER 3 3 SER A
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
        ATOM 1 C CA . ALA A 1 1 ? 0.0 0.0 0.0 1.00 10.0 1 A 1
        ATOM 2 C CA . SER A 1 3 ? 3.0 0.0 0.0 1.00 12.0 3 A 1
        """)
        #expect(s.residueCount == 3)
        #expect(s.observedResidueCount == 2)
        #expect(s.unobservedResidueCount == 1)
        // The gap sits between its neighbours in sequence order, not appended.
        #expect(s.residues.map(\.compID) == ["ALA", "GLY", "SER"])
        #expect(s.residues[1].isObserved == false)
        #expect(s.residues[1].atoms.isEmpty)
        #expect(s.residues[1].authSeqID == 2)
        // And the atoms still point at the right residues after renumbering.
        #expect(Int(s.atoms.residueIndex[0]) == 0)
        #expect(Int(s.atoms.residueIndex[1]) == 2)
        #expect(s.atomName(1) == "CA")
    }

    @Test("altlocs are kept per atom")
    func altlocs() throws {
        let s = try MMCIFReader().read(text: """
        data_alt
        loop_
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_alt_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        1 C CA . SER A 1 0.0 0.0 0.0
        2 O OG A SER A 1 1.0 0.0 0.0
        3 O OG B SER A 1 1.1 0.0 0.0
        """)
        #expect(s.atomCount == 3)
        #expect(s.atoms.altLoc[0] == 0)
        #expect(s.atoms.altLoc[1] == UInt8(ascii: "A"))
        #expect(s.atoms.altLoc[2] == UInt8(ascii: "B"))
        // All three belong to one residue.
        #expect(s.residueCount == 1)
    }

    @Test("a file with no coordinates is a clear error")
    func noAtoms() {
        #expect(throws: MMCIFError.noAtomSite) {
            _ = try MMCIFReader().read(text: "data_t\n_entry.id T\n")
        }
    }
}

@Suite("MessagePack")
struct MessagePackTests {

    @Test("the scalar forms BinaryCIF uses")
    func scalars() throws {
        // fixmap{1}: "a" -> positive fixint 5
        #expect(try MessagePack.decode([0x81, 0xA1, 0x61, 0x05])["a"]?.intValue == 5)
        // negative fixint
        #expect(try MessagePack.decode([0xFF]).intValue == -1)
        // uint16 big-endian, int32 negative, float64
        #expect(try MessagePack.decode([0xCD, 0x01, 0x00]).intValue == 256)
        #expect(try MessagePack.decode([0xD2, 0xFF, 0xFF, 0xFF, 0xFE]).intValue == -2)
        #expect(try MessagePack.decode([0xCB, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0]).doubleValue == 1.0)
        #expect(try MessagePack.decode([0xC0]).intValue == nil)
        // bin 8
        #expect(try MessagePack.decode([0xC4, 0x02, 0xAA, 0xBB]).binaryValue == [0xAA, 0xBB])
    }

    @Test("truncated input is an error, not a crash")
    func truncated() {
        #expect(throws: MessagePackError.self) {
            _ = try MessagePack.decode([0xCD, 0x01])   // uint16 missing a byte
        }
    }
}

@Suite("BinaryCIF")
struct BinaryCIFTests {

    @Test("1ubq.bcif decodes to the same structure as 1ubq.cif")
    func matchesMMCIF() throws {
        let a = try MMCIFReader().read(try fixture("1ubq.cif"))
        let b = try BinaryCIFReader().read(try fixture("1ubq.bcif"))

        #expect(a.id == b.id)
        #expect(a.atomCount == b.atomCount)
        #expect(a.residueCount == b.residueCount)
        #expect(a.chains.count == b.chains.count)
        #expect(a.modelNumbers == b.modelNumbers)

        // Coordinates must agree to the precision mmCIF writes (3 decimals).
        for i in 0..<a.atomCount {
            #expect(abs(a.atoms.x[i] - b.atoms.x[i]) < 5e-4, "atom \(i) x")
            #expect(abs(a.atoms.y[i] - b.atoms.y[i]) < 5e-4, "atom \(i) y")
            #expect(abs(a.atoms.z[i] - b.atoms.z[i]) < 5e-4, "atom \(i) z")
            #expect(abs(a.atoms.bFactor[i] - b.atoms.bFactor[i]) < 5e-3, "atom \(i) B")
            #expect(a.atoms.elementZ[i] == b.atoms.elementZ[i], "atom \(i) element")
            #expect(a.atomName(i) == b.atomName(i), "atom \(i) name")
            #expect(a.atoms.altLoc[i] == b.atoms.altLoc[i], "atom \(i) altloc")
        }
        // And the residue identities, in both numbering frames.
        for i in 0..<a.residueCount {
            #expect(a.residues[i].compID == b.residues[i].compID, "residue \(i) comp")
            #expect(a.residues[i].authSeqID == b.residues[i].authSeqID, "residue \(i) auth")
            #expect(a.residues[i].labelSeqID == b.residues[i].labelSeqID, "residue \(i) label")
            #expect(a.residues[i].isObserved == b.residues[i].isObserved, "residue \(i) observed")
        }
    }

    @Test("the encoding chain undoes delta, run-length and integer packing")
    func encodings() throws {
        // A column written as Delta then IntegerPacking then ByteArray must come
        // back as the original run: this is the combination the PDB uses for
        // atom ids and sequence numbers.
        let doc = try BinaryCIFReader().document(from: try fixture("1ubq.bcif"))
        let site = try #require(doc.first["atom_site"])
        #expect(site.rowCount == 660)
        // Serial numbers are 1..660 consecutively.
        #expect(site.int("id", 0) == 1)
        #expect(site.int("id", 659) == 660)
        // A run-length-encoded column: every row of 1ubq is model 1.
        #expect(site.int("pdbx_PDB_model_num", 0) == 1)
        #expect(site.int("pdbx_PDB_model_num", 659) == 1)
        // A StringArray column.
        #expect(site.string("type_symbol", 0) == "N")
        // A masked column: label_alt_id is `.` throughout 1ubq.
        #expect(site.value("label_alt_id", 0) == .inapplicable)
    }

    @Test("entities, components and assemblies survive the binary container")
    func metadata() throws {
        let s = try BinaryCIFReader().read(try fixture("1ubq.bcif"))
        #expect(s.entities["1"]?.type == .polymer)
        #expect(s.components["HOH"] != nil)
        #expect(s.defaultAssembly?.id == "1")
        #expect(s.residues.first?.compID == "MET")
        #expect(s.residues.first?.authSeqID == 1)
    }

    @Test("a non-BinaryCIF blob is a clear error")
    func notBinaryCIF() {
        #expect(throws: (any Error).self) {
            _ = try BinaryCIFReader().read(Data("data_t\n_entry.id T\n".utf8))
        }
    }
}

@Suite("real-world mmCIF edge cases")
struct RealWorldTests {

    /// 2RH1, the beta-2 adrenergic receptor: a GPCR with disordered loops, a
    /// T4-lysozyme fusion, negative author numbering from the construct, and
    /// many label chains behind two author chains. Every one of those is a
    /// thing a viewer gets wrong if it keeps only one numbering frame.
    @Test("unobserved residues are detected in a real structure")
    func unobservedInRealFile() throws {
        let s = try MMCIFReader().read(try fixture("2rh1.cif"))
        #expect(s.id == "2RH1")
        #expect(s.unobservedResidueCount == 58)
        #expect(s.observedResidueCount == 507)
        #expect(s.residueCount == 565)
        // Unobserved residues carry no atoms but keep their identity.
        let gaps = s.residues.filter { !$0.isObserved }
        #expect(gaps.allSatisfy { $0.atoms.isEmpty })
        #expect(gaps.allSatisfy { $0.compID != "UNK" || $0.labelSeqID != nil })
    }

    @Test("author numbering may be negative and is still the default frame")
    func negativeAuthorNumbering() throws {
        let s = try MMCIFReader().read(try fixture("2rh1.cif"))
        // The construct numbers its leading residues below 1.
        #expect(s.residues.contains { ($0.authSeqID ?? 0) < 0 })
        #expect(s.residues.first?.authSeqID == -6)
    }

    @Test("many label chains can sit behind one author chain")
    func labelVersusAuthorChains() throws {
        let s = try MMCIFReader().read(try fixture("2rh1.cif"))
        let authors = Set(s.chains.map(\.authAsymID))
        #expect(authors == ["A", "B"])
        // Label chains split by entity, so there are far more of them.
        #expect(s.chains.count > authors.count)
        #expect(Set(s.chains.map(\.labelAsymID)).count == s.chains.count)
        // Asking by author id returns every label chain under it.
        #expect(s.chains(authAsymID: "A").count > 1)
    }

    @Test("every atom still maps to its own residue in a file with gaps")
    func atomResidueConsistencyWithGaps() throws {
        let s = try MMCIFReader().read(try fixture("2rh1.cif"))
        for i in 0..<s.atomCount {
            let ri = Int(s.atoms.residueIndex[i])
            #expect(ri >= 0 && ri < s.residueCount)
            #expect(s.residues[ri].atoms.contains(i), "atom \(i) outside residue \(ri)")
            #expect(s.residues[ri].isObserved, "atom \(i) maps to an unobserved residue")
        }
    }
}
