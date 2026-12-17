import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

private func fx(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("SASA")
struct SASATests {

    /// The one case with a closed-form answer: a lone atom's accessible surface
    /// is the sphere of its van der Waals radius plus the probe. If this is
    /// wrong, every other number is wrong by the same factor and no amount of
    /// agreement with a reference would reveal it.
    @Test("an isolated atom gives exactly 4πr², with r = vdW + probe")
    func isolatedAtom() throws {
        let one = try MMCIFReader().read(text: """
        data_one
        loop_
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        1 C CA ALA A 1 0.0 0.0 0.0
        """)
        let a = ShrakeRupley.compute(one, points: 960)
        // Carbon 1.70 + probe 1.40 = 3.10 Å.
        let expected = 4 * Float.pi * 3.10 * 3.10
        #expect(abs(a.total - expected) / expected < 0.01,
                "got \(a.total), expected \(expected)")
    }

    /// Partial occlusion has a closed form too, which tests the neighbour
    /// logic rather than just the sphere area. For two equal spheres of radius
    /// r with centres d apart, a surface point of A is occluded when
    /// cos θ > d/2r, so the accessible fraction of each is (1 + d/2r)/2 and the
    /// union's area is 4πr² + 2πrd. The signs are worth checking against the
    /// limits: d → 2r gives two separate spheres, d → 0 gives one. Exactly
    /// coincident atoms are deliberately NOT tested — a sample point then lies
    /// exactly on the other sphere's surface and the answer is decided by
    /// floating-point rounding, which is a property of the input, not the code.
    @Test("two overlapping atoms give the area of their union")
    func partialOcclusion() throws {
        let d: Float = 0.5
        let two = try MMCIFReader().read(text: """
        data_two
        loop_
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        1 C CA ALA A 1 0.0 0.0 0.0
        2 C CB ALA A 1 \(d) 0.0 0.0
        """)
        let a = ShrakeRupley.compute(two, points: 960)
        let r: Float = 1.70 + 1.40
        let expected = 4 * Float.pi * r * r + 2 * Float.pi * r * d
        #expect(abs(a.total - expected) / expected < 0.02,
                "got \(a.total), expected \(expected)")
        // And strictly less than two separate spheres: they do occlude.
        #expect(a.total < 2 * 4 * Float.pi * r * r)
    }

    /// Monomeric ubiquitin's accessible surface is about 4,800 Å² in the
    /// literature. Hitting that from scratch is the check that the probe
    /// radius, the radii table and the sampling weight are all right together.
    @Test("1UBQ total SASA matches the published value")
    func ubiquitinTotal() throws {
        let s = try fx("1ubq.cif")
        let a = ShrakeRupley.compute(s, points: 960)
        #expect(a.total > 4400 && a.total < 5300, "got \(a.total) Å²")
    }

    @Test("ordered waters are excluded by default, and their effect is large")
    func solventExcluded() throws {
        let s = try fx("1ubq.cif")
        let dry = ShrakeRupley.compute(s, points: 256)
        let wet = ShrakeRupley.compute(s, points: 256, includeSolvent: true)
        // 1UBQ's 58 ordered waters add roughly 850 Å² — enough to put the
        // number outside the published range, which is why the default strips
        // them.
        #expect(wet.total > dry.total + 500)
        #expect(dry.total < 5300)
        #expect(wet.total > 5300)
    }

    @Test("the estimate converges with sample count")
    func convergence() throws {
        let s = try fx("1ubq.cif")
        let coarse = ShrakeRupley.compute(s, points: 64).total
        let fine = ShrakeRupley.compute(s, points: 256).total
        let finest = ShrakeRupley.compute(s, points: 960).total
        // 256 is the shipped default, so it must be close to the reference.
        #expect(abs(fine - finest) / finest < 0.02)
        #expect(abs(coarse - finest) / finest < 0.05)
    }

    /// Relative accessibility, not absolute area, is what answers the question:
    /// 30 Å² is buried for tryptophan and fully exposed for glycine.
    @Test("ubiquitin's buried set is its known hydrophobic core")
    func hydrophobicCore() throws {
        let s = try fx("1ubq.cif")
        let a = ShrakeRupley.compute(s, points: 960)
        func rel(_ author: Int) -> Float? {
            for (i, r) in s.residues.enumerated() where r.authSeqID == author
                && Aligner.oneLetter(r.compID) != nil {
                return a.relative[i]
            }
            return nil
        }
        // Textbook ubiquitin core residues.
        for n in [3, 5, 23, 43, 61, 67] {
            let v = try #require(rel(n))
            #expect(v < SASA.buriedBelow, "residue \(n) should be buried, got \(v)")
        }
        // The flexible C-terminal tail is the opposite.
        for n in [74, 75, 76] {
            if let v = rel(n) { #expect(v > SASA.buriedBelow, "residue \(n) rel \(v)") }
        }
    }

    @Test("a residue with no reference maximum has no relative accessibility")
    func noFabricatedDenominator() throws {
        let s = try fx("1ubq.cif")
        let a = ShrakeRupley.compute(s)
        for (i, r) in s.residues.enumerated() where r.compID == "HOH" {
            // A fraction of an unknown maximum is not a number.
            #expect(a.relative[i] == nil)
            #expect(a.isBuried(residue: i) == nil)
        }
        #expect(ShrakeRupley.maxASA["HOH"] == nil)
        #expect(ShrakeRupley.maxASA["TRP"] == 285)
    }

    @Test("buried and exposed now resolve from real accessibility")
    func selectionFlags() throws {
        let s = try fx("1ubq.cif")
        let engine = SelectionEngine(structure: s, sasa: ShrakeRupley.compute(s, points: 256))
        func pick(_ t: String) throws -> Selection {
            try engine.resolve(try #require(Canon.parse(t).object))
        }
        let buried = try pick("select buried residues")
        let exposed = try pick("select exposed residues")
        #expect(!buried.isEmpty)
        #expect(!exposed.isEmpty)
        #expect(buried.intersection(exposed).isEmpty)
        // Waters are neither, because they have no reference maximum.
        let water = try pick("select water")
        #expect(buried.intersection(water).isEmpty)
        #expect(exposed.intersection(water).isEmpty)
        // Together they cover the scored residues: the protein.
        let protein = try pick("select the protein")
        #expect(buried.union(exposed) == protein)

        // And a buried residue is more likely hydrophobic than not — the
        // reason the question is asked at all.
        let hydrophobic = try pick("select hydrophobic residues")
        let buriedResidues = s.residueIndices(of: buried)
        let buriedHydrophobic = s.residueIndices(of: buried.intersection(hydrophobic))
        let fraction = Double(buriedHydrophobic.count) / Double(buriedResidues.count)
        #expect(fraction > 0.6,
                "only \(buriedHydrophobic.count) of \(buriedResidues.count) buried residues are hydrophobic")
    }

    @Test("composes with other filters")
    func composes() throws {
        let s = try fx("1ubq.cif")
        let engine = SelectionEngine(structure: s, secondary: DSSP.assign(s),
                                     sasa: ShrakeRupley.compute(s, points: 256))
        func pick(_ t: String) throws -> Selection {
            try engine.resolve(try #require(Canon.parse(t).object))
        }
        // The hydrophobic core of the helix.
        let both = try pick("select buried hydrophobic residues in chain A")
        #expect(!both.isEmpty)
        #expect(both.subtracting(try pick("select buried residues")).isEmpty)
        #expect(both.subtracting(try pick("select hydrophobic residues")).isEmpty)
    }
}

@Suite("Interface")
struct InterfaceTests {

    private func pick(_ t: String, _ s: Structure, _ a: SASA) throws -> Selection {
        let engine = SelectionEngine(structure: s, sasa: a)
        return try engine.resolve(try #require(Canon.parse(t).object))
    }

    /// An interface is defined by lost solvent accessibility, not by a distance
    /// shell. A shell includes residues that face the partner across a gap and
    /// never touch it; burial is the thing being asked about.
    @Test("the interface is symmetric — both sides are in it")
    func symmetric() throws {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/2rh1.cif"))
        let area = ShrakeRupley.compute(s)
        let iface = try pick("select the interface", s, area)
        #expect(!iface.isEmpty)

        // Every chain that contributes must be represented: an interface with
        // only one side is a bug, not an interface.
        let chains = Set(s.residueIndices(of: iface).map {
            s.chains[s.residues[$0].chainIndex].authAsymID
        })
        #expect(chains.count >= 2, "only chains \(chains) in the interface")
        #expect(chains.contains("A"))
        #expect(chains.contains("B"))

        // Each interface residue must genuinely lose area to the rest. The
        // per-chain SASA is computed ONCE per chain rather than once per
        // residue — the first version of this test recomputed it inside the
        // loop and took 40 seconds on its own.
        var aloneByChain: [String: SASA] = [:]
        for id in chains {
            let own = s.selection { a in
                s.chains[s.residue(ofAtom: a).chainIndex].authAsymID == id
            }
            // Same point count the engine used, because the 1 Å² threshold is
            // above 256-point noise but below 64-point noise — verifying at a
            // coarser sampling than the decision was made at fails spuriously.
            aloneByChain[id] = ShrakeRupley.compute(s, subset: own)
        }
        for i in s.residueIndices(of: iface) {
            let id = s.chains[s.residues[i].chainIndex].authAsymID
            let alone = try #require(aloneByChain[id])
            #expect(alone.perResidue[i] > area.perResidue[i],
                    "residue \(i) does not lose area")
        }
    }

    @Test("a single-chain structure has no interface, and says so")
    func singleChainRefuses() throws {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/1ubq.cif"))
        // An empty selection here would look like "no interface residues"
        // rather than "the question does not apply".
        let err = #expect(throws: SelectionError.self) {
            _ = try self.pick("select the interface", s, ShrakeRupley.compute(s))
        }
        #expect(err?.description.contains("one chain") == true)
    }
}
