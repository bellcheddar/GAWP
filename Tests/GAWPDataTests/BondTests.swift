import Testing
import Foundation
@testable import GAWPData

private func bf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Bond inference")
struct BondTests {

    /// Chemistry is the test. Peptide-bond counts and disulfide counts are
    /// known exactly for these structures, so inference either reproduces them
    /// or it is wrong — no eyeballing required.
    @Test("1UBQ: 75 peptide bonds for 76 residues, no disulfides")
    func ubiquitin() throws {
        let s = try bf("1ubq.cif")
        let b = s.inferBonds()
        // 76 residues in one chain means exactly 75 backbone links, and
        // ubiquitin has no cysteines so there is nothing else between residues.
        #expect(b.bonds.filter(\.interResidue).count == 75)
        // Every inter-residue bond is a C–N peptide bond.
        for bond in b.bonds where bond.interResidue {
            let names = Set([s.atomName(Int(bond.a)), s.atomName(Int(bond.b))])
            #expect(names == ["C", "N"], "unexpected inter-residue bond \(names)")
        }
        let sulfurs = b.bonds.filter {
            s.atoms.elementZ[Int($0.a)] == 16 && s.atoms.elementZ[Int($0.b)] == 16
        }
        #expect(sulfurs.isEmpty, "ubiquitin has no cysteines")
    }

    @Test("1CRN: 45 peptide bonds plus crambin's three disulfides")
    func crambin() throws {
        let s = try bf("1crn.cif")
        let b = s.inferBonds()
        let inter = b.bonds.filter(\.interResidue)
        let disulfides = inter.filter {
            s.atoms.elementZ[Int($0.a)] == 16 && s.atoms.elementZ[Int($0.b)] == 16
        }
        // Crambin: Cys3–Cys40, Cys4–Cys32, Cys16–Cys26.
        #expect(disulfides.count == 3)
        // 46 residues → 45 backbone links, plus the three disulfides.
        #expect(inter.count == 45 + 3)

        // And the partners are the published pairs.
        var pairs = Set<Set<Int>>()
        for d in disulfides {
            pairs.insert([s.residue(ofAtom: Int(d.a)).authSeqID ?? -1,
                          s.residue(ofAtom: Int(d.b)).authSeqID ?? -1])
        }
        #expect(pairs == [[3, 40], [4, 32], [16, 26]], "got \(pairs)")
    }

    /// An over-valent atom is the signature of a tolerance that is too loose,
    /// and it is the failure that makes a figure full of fictitious chemistry.
    @Test("no atom exceeds its valence, in any fixture")
    func valences() throws {
        // Sulfur is NOT limited to 2. Thiols, thioethers and disulfides are
        // divalent, but sulfate and sulfonate are not — the SO4 ions in 2RH1
        // have four S–O bonds and that is correct chemistry, not bad inference.
        let limits: [UInt8: Int] = [1: 1, 6: 4, 7: 4, 8: 2, 16: 6]
        for name in ["1ubq.cif", "1crn.cif", "1ubi.cif", "2rh1.cif"] {
            let s = try bf(name)
            let b = s.inferBonds()
            for i in 0..<s.atomCount {
                guard let limit = limits[s.atoms.elementZ[i]] else { continue }
                let v = b.valence(of: i)
                let r = s.residue(ofAtom: i)
                let where_ = "\(name): \(r.compID)\(r.authSeqID ?? -1) \(s.atomName(i))"
                #expect(v <= limit, "\(where_) has valence \(v) > \(limit)")
            }
        }
    }

    /// An HOH oxygen 2.7 Å from a protein oxygen is a HYDROGEN bond. Drawing it
    /// as covalent is a common default and it produces a figure full of
    /// chemistry that does not exist.
    @Test("water bonds to nothing")
    func waterUnbonded() throws {
        for name in ["1ubq.cif", "1ubi.cif", "2rh1.cif"] {
            let s = try bf(name)
            let b = s.inferBonds()
            var waters = 0
            for i in 0..<s.atomCount
            where ["HOH", "DOD", "WAT"].contains(s.residue(ofAtom: i).compID) {
                #expect(b.valence(of: i) == 0, "\(name): a water is bonded")
                waters += 1
            }
            #expect(waters > 0, "\(name) has no waters to check")
        }
    }

    @Test("an aromatic ring closes into a six-membered cycle")
    func aromaticRing() throws {
        let s = try bf("1ubq.cif")
        let b = s.inferBonds()
        // Phe4's ring: CG, CD1, CD2, CE1, CE2, CZ, each bonded to two others
        // within the ring.
        let phe = try #require(s.residues.firstIndex {
            $0.compID == "PHE" && $0.authSeqID == 4
        })
        let ringNames: Set<String> = ["CG", "CD1", "CD2", "CE1", "CE2", "CZ"]
        let ring = s.residues[phe].atoms.filter { ringNames.contains(s.atomName($0)) }
        #expect(ring.count == 6)
        for a in ring {
            let inRing = b.neighbours(of: a).filter { ring.contains(Int($0)) }
            #expect(inRing.count == 2,
                    "\(s.atomName(a)) has \(inRing.count) ring neighbours, expected 2")
        }
    }

    /// The real case that made 1-3 rejection necessary. 2RH1's Cys341 is
    /// palmitoylated: its SG is 1.62 Å from the thioester carbon and 1.88 Å
    /// from that carbon's carbonyl oxygen. Covalent radii plus the tolerance
    /// allow 2.16 Å, so distance alone declares SG–O2 a bond and gives the
    /// sulfur three.
    @Test("a 1-3 pair across a thioester is not a bond")
    func thioesterOneThree() throws {
        let s = try bf("2rh1.cif")
        let b = s.inferBonds()
        let sg = try #require((0..<s.atomCount).first {
            let r = s.residue(ofAtom: $0)
            return r.compID == "CYS" && r.authSeqID == 341 && s.atomName($0) == "SG"
        })
        // Exactly two: its own CB, and the palmitate carbon.
        #expect(b.valence(of: sg) == 2, "valence \(b.valence(of: sg))")
        let partners = Set(b.neighbours(of: sg).map { s.atomName(Int($0)) })
        #expect(partners == ["CB", "C1"], "bonded to \(partners)")
    }

    /// A genuine three-membered ring has edges of comparable length and must
    /// survive the 1-3 rejection.
    @Test("a cyclopropane ring survives 1-3 rejection")
    func cyclopropaneSurvives() throws {
        // Equilateral triangle, 1.51 Å a side — cyclopropane's geometry.
        let a: Float = 1.51
        let s = try MMCIFReader().read(text: """
        data_cp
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
        ATOM 1 C C1 CPR A 1 0.0 0.0 0.0 1
        ATOM 2 C C2 CPR A 1 \(a) 0.0 0.0 1
        ATOM 3 C C3 CPR A 1 \(a / 2) \(a * 0.8660254) 0.0 1
        """)
        let b = s.inferBonds()
        #expect(b.count == 3, "the ring lost an edge: \(b.count) bonds")
        for i in 0..<3 { #expect(b.valence(of: i) == 2) }
    }

    @Test("metal ions are not covalently bonded to their coordination sphere")
    func ionsNotBonded() throws {
        // A lone zinc 2.1 Å from four histidine nitrogens is coordinated, not
        // bonded, and drawing four covalent bonds to it misstates the chemistry.
        let s = try MMCIFReader().read(text: """
        data_zn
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
        HETATM 1 ZN ZN ZN A . 0.0 0.0 0.0 500
        ATOM   2 N  NE2 HIS A 1 2.1 0.0 0.0 1
        ATOM   3 C  CD2 HIS A 1 3.4 0.6 0.0 1
        """)
        let b = s.inferBonds()
        #expect(b.valence(of: 0) == 0, "the zinc was bonded")
        // The histidine's own atoms still bond to each other.
        #expect(b.valence(of: 1) >= 1)
    }

    @Test("the tolerances are stated, so a bond count is reproducible")
    func frozenTolerances() {
        // SYMMETRY_MAPS.md §3's principle applied to topology: a count whose
        // cutoffs are not stated cannot be reproduced or disputed.
        #expect(BondInference.tolerance == 0.45)
        // Hydrogen gets a tighter figure of its own, or an H at 1.4 Å from two
        // heavy atoms bonds to both — chemically impossible.
        #expect(BondInference.hydrogenTolerance < BondInference.tolerance)
        #expect(CovalentRadius.of(z: 6) == 0.76)
        // An unknown element still bonds, using carbon's radius, rather than
        // leaving a ligand as disconnected dots.
        #expect(CovalentRadius.of(z: 200) == 0.76)
    }

    @Test("bonds are deterministic and canonically ordered")
    func deterministic() throws {
        let s = try bf("1crn.cif")
        let a = s.inferBonds(), b = s.inferBonds()
        #expect(a.bonds == b.bonds)
        // a < b within each bond, and the list is sorted — so a frozen record
        // of topology is byte-reproducible.
        for bond in a.bonds { #expect(bond.a < bond.b) }
        #expect(a.bonds == a.bonds.sorted { ($0.a, $0.b) < ($1.a, $1.b) })
    }

    @Test("bond count scales and stays sane on a large structure")
    func largeStructure() throws {
        let s = try bf("2rh1.cif")
        let b = s.inferBonds()
        // A protein has slightly more bonds than heavy atoms (rings add one
        // each), and far fewer than twice as many.
        let heavy = (0..<s.atomCount).filter {
            s.atoms.elementZ[$0] != 1
                && !["HOH", "DOD"].contains(s.residue(ofAtom: $0).compID)
        }.count
        #expect(b.count > heavy / 2)
        #expect(b.count < heavy * 2)
    }
}
