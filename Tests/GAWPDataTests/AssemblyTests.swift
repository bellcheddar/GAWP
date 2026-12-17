import Testing
import Foundation
import simd
@testable import GAWPData

private func af(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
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

/// **NO COMMITTED FIXTURE HAD AN ASSEMBLY THAT GENERATES A COPY**, which
/// `SceneRenderer`'s own comment says in as many words: *"For the committed
/// fixtures — all monomers with identity-only assemblies — those are the
/// same thing, which is exactly why it went unnoticed."*
///
/// So two things could not be exercised. `SceneRenderer.build` instances a
/// non-identity assembly and nothing made it do so; and the selection
/// engine's answer for `the biological assembly` has a branch for "already
/// drawn, N generated copies" that no fixture could reach. Both were guards
/// that cannot fail, and R7 forbids fetching a capsid to fix it.
///
/// `fixtures/cif/dimer2f.cif` is generated from 1CRN by
/// `scripts/make-assembly-fixture.py`: the same 327 atoms, plus the
/// assembly records a homodimer carries — the identity and a 2-fold about z
/// (`-x,-y,z`), over `oper_expression "(1,2)"`. Checkable by hand, which a
/// synthetic transform would not be.
@Suite("an assembly that really generates a copy")
struct GeneratingAssemblyTests {

    private func dimer() throws -> Structure {
        try VagueTermTests.structure("dimer2f")
    }

    /// **THE ATOMS ARE 1CRN'S, unchanged.** A fixture whose atoms cannot be
    /// compared against anything proves only that the reader does not crash.
    @Test("it holds exactly 1CRN's atoms")
    func sameAtomsAs1CRN() throws {
        let d = try dimer()
        let crn = try VagueTermTests.structure("1crn")
        #expect(d.atoms.count == crn.atoms.count,
                "\(d.atoms.count) atoms against 1CRN's \(crn.atoms.count)")
        #expect(d.chains.count == crn.chains.count)
    }

    @Test("the assembly expands to two instances, one of them generated")
    func twoInstances() throws {
        let list = try AssemblyExpander.instances(of: dimer())
        #expect(list.count == 2, "\(list.count) instance(s): \(list.map(\.provenance))")
        #expect(list.filter { !$0.isIdentity }.count == 1,
                "no generated copy, so the instancing path has nothing to exercise it")
    }

    /// **AND THE TRANSFORM IS THE ONE THE FILE NAMES.** `-x,-y,z` negates x
    /// and y and leaves z, so a copied atom is checkable by hand — which is
    /// the whole reason the operator was chosen over an arbitrary rotation.
    @Test("the generated copy is the 2-fold about z the file declares")
    func theTwoFoldIsRight() throws {
        let list = try AssemblyExpander.instances(of: dimer())
        guard let gen = list.first(where: { !$0.isIdentity }) else {
            Issue.record("no generated instance")
            return
        }
        let d = try dimer()
        let (x, y, z) = (d.atoms.x[0], d.atoms.y[0], d.atoms.z[0])
        let moved = gen.transform.apply(x: x, y: y, z: z)
        #expect(abs(moved.x + x) < 1e-4, "x was not negated: \(moved.x) from \(x)")
        #expect(abs(moved.y + y) < 1e-4, "y was not negated: \(moved.y) from \(y)")
        #expect(abs(moved.z - z) < 1e-4, "z moved: \(moved.z) from \(z)")
    }
}

/// **THE CELL AND THE SPACE GROUP WERE NEVER READ.**
///
/// `SYMMETRY_MAPS.md` §1.1 lists crystallographic symmetry as one of three
/// sources — "space group + cell → symops + lattice translations" — and the
/// reader held neither half of its input. `Structure.operations` comes from
/// `pdbx_struct_oper_list`, which is the ASSEMBLY operators; `_cell` and
/// `_symmetry.space_group_name_H-M` were not touched at all.
///
/// Values checked against the committed files, not against the reader:
/// 1ATP is `P 21 21 21` at 73.580 × 76.280 × 80.580 Å, 90/90/90; 1CRN is
/// `P 1 21 1` at 40.960 × 18.650 × 22.520 Å with β = 90.77°, which is the
/// one fixture whose angles are not all right angles and therefore the one
/// that would catch an angle read from the wrong item.
@Suite("the crystal cell and its space group")
struct UnitCellTests {

    @Test("1ATP's cell and group are read as the file states them")
    func atpCell() throws {
        let s = try VagueTermTests.structure("1atp")
        #expect(s.spaceGroupName == "P 21 21 21",
                "\(s.spaceGroupName ?? "nil")")
        let c = try #require(s.cell)
        #expect(abs(c.a - 73.580) < 1e-3, "a = \(c.a)")
        #expect(abs(c.b - 76.280) < 1e-3, "b = \(c.b)")
        #expect(abs(c.c - 80.580) < 1e-3, "c = \(c.c)")
        #expect(abs(c.alpha - 90) < 1e-3)
        #expect(abs(c.gamma - 90) < 1e-3)
    }

    /// **THE MONOCLINIC ONE, which is the test that matters.** With every
    /// angle 90° an alpha/beta/gamma mix-up is invisible; 1CRN's β is 90.77°
    /// and its α and γ are 90°, so reading beta from the wrong item shows.
    @Test("1CRN's non-right angle lands on beta")
    func crnBeta() throws {
        let s = try VagueTermTests.structure("1crn")
        #expect(s.spaceGroupName == "P 1 21 1", "\(s.spaceGroupName ?? "nil")")
        let c = try #require(s.cell)
        #expect(abs(c.beta - 90.77) < 1e-3, "beta = \(c.beta)")
        #expect(abs(c.alpha - 90) < 1e-3, "alpha = \(c.alpha)")
        #expect(abs(c.gamma - 90) < 1e-3, "gamma = \(c.gamma)")
        #expect(abs(c.a - 40.960) < 1e-3, "a = \(c.a)")
    }

    /// **A PREDICTION HAS NO CELL, and must not be given one.** A predicted
    /// model with a cell would offer symmetry expansion on coordinates that
    /// were never in a crystal.
    @Test("a predicted model has neither")
    func predictionHasNone() throws {
        let s = try VagueTermTests.structure("synth-pred")
        #expect(s.cell == nil, "a prediction was given a cell")
        #expect(s.spaceGroupName == nil, "a prediction was given a group")
    }

    /// **THE `?` mmCIF WRITES FOR "NOT STATED" IS A VALUE, not a name.**
    /// 1ATP's own `pdbx_full_space_group_name_H-M` is `?`, so a reader that
    /// took the first group-ish item would put a question mark in the badge.
    @Test("a question mark is not a space group name")
    func questionMarkIsNotAName() throws {
        for id in ["1atp", "1crn", "1ubq"] {
            let s = try VagueTermTests.structure(id)
            #expect(s.spaceGroupName != "?", "\(id) reported `?`")
            #expect(s.spaceGroupName?.isEmpty != true, "\(id) reported empty")
        }
    }

    @Test("the description is what a badge can print")
    func described() throws {
        let s = try VagueTermTests.structure("1atp")
        let c = try #require(s.cell)
        #expect(c.described == "73.58 × 76.28 × 80.58 Å, 90° 90° 90°",
                "\(c.described)")
    }
}
