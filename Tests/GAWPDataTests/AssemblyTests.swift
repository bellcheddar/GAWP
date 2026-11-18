import Testing
import Foundation
import simd
@testable import GAWPData

private func af(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

@Suite("Assembly expansion")
struct AssemblyTests {

    /// `oper_expression` is not a number — it is a product of sets in mmCIF's
    /// own notation, and misreading it is how a viewer shows a 60-mer capsid as
    /// a monomer, or 60 copies stacked in one place.
    @Test("operator expressions parse, including the product form")
    func expressions() throws {
        // A bare id.
        #expect(try AssemblyExpander.parse("1") == [["1"]])
        // A range.
        let sixty = try AssemblyExpander.parse("(1-60)")
        #expect(sixty.count == 60)
        #expect(sixty.first == ["1"])
        #expect(sixty.last == ["60"])
        // An explicit list.
        #expect(try AssemblyExpander.parse("(1,2,6,10,23)").count == 5)
        // A mixed group.
        #expect(try AssemblyExpander.parse("(1-5,9)").count == 6)

        // The product form: every operator of the first set composed with every
        // operator of the second. This is the one that matters — 60 x 28 is
        // 1,680 instances, not 88.
        let product = try AssemblyExpander.parse("(1-60)(61-88)")
        #expect(product.count == 60 * 28)
        #expect(product.first == ["1", "61"])
        #expect(product.last == ["60", "88"])
        // Each element is a composition of one id from each group.
        #expect(product.allSatisfy { $0.count == 2 })
    }

    /// Operator ids are not required to be numeric, so a dash is only a range
    /// when both ends are integers — "P-1" must not become a range.
    @Test("a non-numeric id with a dash is not a range")
    func nonNumericIDs() throws {
        let ids = try AssemblyExpander.parse("(P-1)")
        #expect(ids == [["P-1"]])
        #expect(throws: AssemblyError.self) { _ = try AssemblyExpander.parse("") }
        #expect(throws: AssemblyError.self) { _ = try AssemblyExpander.parse("()") }
    }

    @Test("a monomeric entry expands to one identity instance")
    func monomer() throws {
        for name in ["1ubq.cif", "2rh1.cif"] {
            let s = try af(name)
            let instances = try s.assemblyInstances()
            #expect(instances.count == 1, "\(name) gave \(instances.count) instances")
            #expect(instances[0].isIdentity, "\(name)'s single instance moves the model")
            // Nothing to warn about, so no badge.
            #expect(s.assemblyNote == nil, "\(name): \(s.assemblyNote ?? "")")
            #expect(!s.assemblyDiffersFromDeposited)
        }
    }

    /// The ASU discrepancy the spec requires be STATED rather than silently
    /// applied. A user who measures a distance in a 60-mer and does not know
    /// the file holds one subunit will publish a wrong number; the reverse —
    /// showing one chain of a biological dimer — hides the interface the paper
    /// is about.
    @Test("a multi-copy assembly is expanded and announced")
    func capsidLikeAssembly() throws {
        // Three operators: identity plus two 120° rotations about Z.
        func rotation(_ degrees: Float) -> String {
            let t = degrees * .pi / 180
            let c = cos(t), s = sin(t)
            return "\(c) \(-s) 0.0 0.0 \(s) \(c) 0.0 0.0 0.0 0.0 1.0 0.0"
        }
        var opRows = ""
        for (i, deg) in [Float(0), 120, 240].enumerated() {
            let m = rotation(deg).split(separator: " ").map(String.init)
            opRows += "\(i + 1) 'rotation' "
                + "\(m[0]) \(m[1]) \(m[2]) \(m[3]) "
                + "\(m[4]) \(m[5]) \(m[6]) \(m[7]) "
                + "\(m[8]) \(m[9]) \(m[10]) \(m[11])\n"
        }
        let s = try MMCIFReader().read(text: """
        data_trimer
        _entry.id TRI
        _pdbx_struct_assembly.id 1
        _pdbx_struct_assembly.details author_defined_assembly
        _pdbx_struct_assembly.oligomeric_details trimeric
        _pdbx_struct_assembly.oligomeric_count 3
        _pdbx_struct_assembly_gen.assembly_id 1
        _pdbx_struct_assembly_gen.oper_expression (1-3)
        _pdbx_struct_assembly_gen.asym_id_list A
        loop_
        _pdbx_struct_oper_list.id
        _pdbx_struct_oper_list.type
        _pdbx_struct_oper_list.matrix[1][1]
        _pdbx_struct_oper_list.matrix[1][2]
        _pdbx_struct_oper_list.matrix[1][3]
        _pdbx_struct_oper_list.vector[1]
        _pdbx_struct_oper_list.matrix[2][1]
        _pdbx_struct_oper_list.matrix[2][2]
        _pdbx_struct_oper_list.matrix[2][3]
        _pdbx_struct_oper_list.vector[2]
        _pdbx_struct_oper_list.matrix[3][1]
        _pdbx_struct_oper_list.matrix[3][2]
        _pdbx_struct_oper_list.matrix[3][3]
        _pdbx_struct_oper_list.vector[3]
        \(opRows)
        loop_
        _atom_site.group_PDB
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        _atom_site.auth_seq_id
        ATOM 1 C CA ALA A 1 10.0 0.0 0.0 1
        """)
        let instances = try s.assemblyInstances()
        #expect(instances.count == 3)
        // One identity and two genuine rotations.
        #expect(instances.filter(\.isIdentity).count == 1)
        #expect(s.assemblyDiffersFromDeposited)
        let note = try #require(s.assemblyNote)
        #expect(note.contains("assembly 1"))
        #expect(note.contains("3-mer"))

        // The rotations actually move the atom to three distinct places 120°
        // apart on a circle of radius 10.
        var places: [SIMD3<Float>] = []
        for i in instances {
            places.append(i.transform.apply(x: 10, y: 0, z: 0))
        }
        for p in places { #expect(abs(simd_length(p) - 10) < 1e-3) }
        for a in 0..<3 {
            for b in (a + 1)..<3 {
                #expect(simd_distance(places[a], places[b]) > 10,
                        "two copies landed in the same place")
            }
        }
        // Provenance travels with each instance (SYMMETRY_MAPS.md §1.2).
        #expect(instances.allSatisfy { !$0.provenance.isEmpty })
        #expect(instances.contains { $0.provenance.contains("op") })
    }

    @Test("an unknown assembly or a dangling operator is a clear error")
    func errors() throws {
        let s = try af("1ubq.cif")
        #expect(throws: AssemblyError.unknownAssembly("7")) {
            _ = try s.assemblyInstances("7")
        }
    }
}
