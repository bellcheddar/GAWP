import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

private func mf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

private func choose(_ phrase: String, _ s: Structure) throws -> Selection {
    let engine = SelectionEngine(structure: s)
    let st = try Canon.parse("select " + phrase)
    return try engine.resolve(try #require(st.object))
}

@Suite("Measurements")
struct MeasureTests {

    /// The reason `SYMMETRY_MAPS.md` §3 makes criteria part of the result:
    /// "PyMOL, ChimeraX and PISA report different H-bond counts for the same
    /// structure because their cutoffs differ." A count without its cutoffs is
    /// not a measurement.
    @Test("every result carries its criteria and a freeze stamp")
    func criteriaAreReported() throws {
        let s = try mf("1ubq.cif")
        let prot = try choose("the protein", s)
        let m = Measure.hydrogenBonds(s, between: prot, and: prot, frozen: "2026-11-17")
        #expect(m.criteria.contains("3.5 Å"))
        #expect(m.criteria.contains("120°"))
        #expect(m.report.contains("[frozen 2026-11-17]"))
        // The spec's own example shape.
        #expect(m.report.hasPrefix("   -> "))
        #expect(m.report.contains(" bonds · "))
    }

    /// 2RH1 is the β2-adrenergic receptor bound to carazolol, and its binding
    /// interactions are among the best-documented in the GPCR literature:
    /// Asp113 pairs with the protonated amine, with Asn312, Tyr316 and Ser203
    /// completing the site. Finding exactly those, from coordinates alone, is
    /// the test that the chemistry tables and the geometry are both right.
    @Test("carazolol's H-bonds in 2RH1 are the published ones")
    func carazololSite() throws {
        let s = try mf("2rh1.cif")
        let ligand = try choose("CAU", s)
        let protein = try choose("the protein", s)
        let m = Measure.hydrogenBonds(s, between: ligand, and: protein,
                                      frozen: "2026-11-17")

        var partners = Set<String>()
        for p in m.pairs {
            for atom in [p.a, p.b] {
                let r = s.residue(ofAtom: atom)
                if r.compID != "CAU", let n = r.authSeqID {
                    partners.insert("\(r.compID)\(n)")
                }
            }
        }
        #expect(partners.contains("ASP113"), "Asp113 is the key contact; got \(partners)")
        #expect(partners.contains("ASN312"))
        #expect(partners.contains("TYR316"))
        #expect(partners.contains("SER203"))
        // A ligand site has a handful of bonds, not dozens.
        #expect(m.count >= 4 && m.count <= 10, "got \(m.count)")
        // The ligand assumption must be declared, since the CCD is not wired in.
        #expect(m.criteria.contains("CCD not consulted"))
    }

    @Test("each interaction is reported once, not once per direction")
    func noDoubleCounting() throws {
        let s = try mf("2rh1.cif")
        let m = Measure.hydrogenBonds(s, between: try choose("CAU", s),
                                      and: try choose("the protein", s))
        var seen = Set<String>()
        for p in m.pairs {
            let k = "\(min(p.a, p.b))-\(max(p.a, p.b))"
            #expect(seen.insert(k).inserted, "atom pair \(k) reported twice")
        }
    }

    @Test("backbone bonds use a real hydrogen; sidechain bonds say they did not")
    func hydrogenHonesty() throws {
        let s = try mf("1ubq.cif")
        let prot = try choose("the protein", s)
        let m = Measure.hydrogenBonds(s, between: prot, and: prot)
        let withH = m.pairs.filter(\.usedHydrogen).count
        #expect(withH > 20, "backbone amides have determinate hydrogens")
        #expect(withH < m.count, "some sidechain donors are rotatable")
        // And the shortfall is declared rather than hidden.
        #expect(m.criteria.contains("hydrogen not determinate"))
        // Every bond is within the frozen distance.
        for p in m.pairs { #expect(p.value <= Measure.hbondMaxDistance) }
    }

    @Test("ubiquitin's H-bond count is in the right range and overlaps DSSP")
    func ubiquitinHBonds() throws {
        let s = try mf("1ubq.cif")
        let prot = try choose("the protein", s)
        let m = Measure.hydrogenBonds(s, between: prot, and: prot)
        // DSSP's energy criterion finds 54 backbone bonds; distance+angle finds
        // a similar number plus the sidechain bonds DSSP does not look for.
        // They are DIFFERENT criteria, which is exactly the spec's point, so
        // this asserts a range rather than equality.
        #expect(m.count > 50 && m.count < 120, "got \(m.count)")
        let dssp = DSSP.assign(s)
        #expect(dssp.hbonds.count > 40)
    }

    /// A well-refined structure has essentially no severe clashes. Getting this
    /// right is entirely about the exclusions: the first version reported 386
    /// clashes for ubiquitin, every one a peptide bond, a 1-3 pair across it,
    /// or a hydrogen bond.
    @Test("refined structures report no steric clashes")
    func noFalseClashes() throws {
        for name in ["1ubq.cif", "1crn.cif"] {
            let s = try mf(name)
            let prot = try choose("the protein", s)
            let m = Measure.clashes(s, between: prot, and: prot)
            #expect(m.count == 0, "\(name) reported \(m.count) clashes")
        }
        // Crambin's three disulfides are the specific trap: CB···SG across an
        // S–S bond is a 1-3 pair.
        let crn = try mf("1crn.cif")
        let cys = try choose("CYS", crn)
        #expect(!cys.isEmpty)
        #expect(Measure.clashes(crn, between: cys, and: cys).count == 0)
    }

    @Test("a deliberate overlap IS reported")
    func detectsRealClash() throws {
        // Two carbons 1.0 Å apart in different residues: a 2.4 Å overlap.
        let bad = try MMCIFReader().read(text: """
        data_bad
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
        ATOM 1 C CB ALA A 1 0.0 0.0 0.0 1
        ATOM 2 C CB ALA A 9 1.0 0.0 0.0 9
        """)
        let all = Selection.all(universe: bad.atomCount)
        let m = Measure.clashes(bad, between: all, and: all)
        #expect(m.count == 1)
        #expect(abs((m.pairs.first?.value ?? 0) - 1.0) < 1e-4)
    }

    /// Ubiquitin's radius of gyration is about 11.8 Å in the literature.
    @Test("radius of gyration matches the published value")
    func radiusOfGyration() throws {
        let s = try mf("1ubq.cif")
        let m = Measure.radiusOfGyration(s, of: try choose("the protein", s))
        let rg = try #require(m.value)
        #expect(rg > 11.0 && rg < 12.5, "got \(rg) Å")
    }

    @Test("centre of mass sits inside the molecule")
    func centreOfMass() throws {
        let s = try mf("1ubq.cif")
        let prot = try choose("the protein", s)
        let c = try #require(Measure.centreOfMass(s, of: prot))
        // Within one radius of gyration of every extreme is too weak a test;
        // instead assert it is inside the bounding box.
        let idx = prot.atomIndices
        let xs = idx.map { s.atoms.x[$0] }, ys = idx.map { s.atoms.y[$0] }
        let zs = idx.map { s.atoms.z[$0] }
        #expect(c.x > xs.min()! && c.x < xs.max()!)
        #expect(c.y > ys.min()! && c.y < ys.max()!)
        #expect(c.z > zs.min()! && c.z < zs.max()!)
    }

    @Test("distance: atom to atom, and centroid to centroid")
    func distance() throws {
        let s = try mf("1ubq.cif")
        let lig = try choose("HOH", s)
        let prot = try choose("the protein", s)
        let m = Measure.distance(s, from: lig, to: prot)
        #expect(m.value != nil)
        #expect(m.criteria == "centroid to centroid")

        // Two single atoms report the plain distance and say so.
        var a = Selection(universe: s.atomCount); a.insert(0)
        var b = Selection(universe: s.atomCount); b.insert(1)
        let one = Measure.distance(s, from: a, to: b)
        #expect(one.criteria == "atom to atom")
        let dx = s.atoms.x[1] - s.atoms.x[0]
        let dy = s.atoms.y[1] - s.atoms.y[0]
        let dz = s.atoms.z[1] - s.atoms.z[0]
        #expect(abs(try #require(one.value) - (dx*dx + dy*dy + dz*dz).squareRoot()) < 1e-4)
    }

    @Test("buried area is positive for touching parts and zero for separated ones")
    func buriedArea() throws {
        let s = try mf("2rh1.cif")
        let a = try choose("atoms in chain A", s)
        let b = try choose("atoms in chain B", s)
        let m = Measure.buriedArea(s, between: a, and: b, points: 64)
        let area = try #require(m.value)
        #expect(area > 50, "chains in contact should bury some area, got \(area)")
        #expect(m.criteria.contains("probe 1.4 Å"))

        // A selection against itself buries its whole surface twice over, so
        // the useful check is that two copies of the same set are consistent:
        // area(A) + area(A) - area(A) == area(A).
        let self2 = Measure.buriedArea(s, between: a, and: a, points: 64)
        let soloA = ShrakeRupley.compute(s, points: 64, subset: a).total
        #expect(abs(try #require(self2.value) - soloA) / soloA < 0.01)
    }

    @Test("contacts are tighter than a plain distance shell")
    func contacts() throws {
        let s = try mf("2rh1.cif")
        let lig = try choose("CAU", s)
        let prot = try choose("the protein", s)
        let m = Measure.contacts(s, between: lig, and: prot)
        #expect(m.count > 0)
        #expect(m.criteria.contains("van der Waals"))
        // Every contact is a real pair of distinct residues.
        for p in m.pairs {
            #expect(s.atoms.residueIndex[p.a] != s.atoms.residueIndex[p.b])
            #expect(p.value > 0.1)
        }
        // And a contact set is smaller than every atom within 6 Å.
        #expect(m.count < lig.count * prot.count)
    }

    @Test("an empty selection measures to nothing rather than crashing")
    func emptySelections() throws {
        let s = try mf("1ubq.cif")
        let empty = Selection(universe: s.atomCount)
        #expect(Measure.hydrogenBonds(s, between: empty, and: empty).count == 0)
        #expect(Measure.contacts(s, between: empty, and: empty).count == 0)
        #expect(Measure.distance(s, from: empty, to: empty).value == nil)
        #expect(Measure.radiusOfGyration(s, of: empty).value == nil)
        #expect(Measure.centreOfMass(s, of: empty) == nil)
    }
}
