import Testing
import Foundation
@testable import GAWPData

/// **Hydrogen positions are checked as GEOMETRY, never as counts.**
///
/// A count of hydrogens tells you nothing about whether they are in the
/// right places, and wrong hydrogens look entirely plausible in a figure —
/// which is the failure mode this whole project is built against. So these
/// measure bond lengths and angles against the values a refinement program
/// would use.
@Suite("riding hydrogens")
struct HydrogenPlacementTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func pos(_ s: Structure, _ i: Int) -> SIMD3<Float> {
        SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
    }
    static func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return (d * d).sum().squareRoot()
    }

    // MARK: the hybridisation rule

    /// **sp2 AND sp3 CARBON MUST BE TOLD APART.** Assuming sp3 everywhere
    /// puts a second hydrogen through the ring plane of every aromatic
    /// carbon — a figure that looks busy and is wrong.
    @Test("an aromatic carbon takes one hydrogen and a CH2 takes two")
    func hybridisation() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 6, heavyNeighbours: 2, widestAngle: 120) == 1,
                "a trigonal carbon was given two hydrogens")
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 6, heavyNeighbours: 2, widestAngle: 109.5) == 2,
                "a tetrahedral carbon was given one hydrogen")
    }

    @Test("an ether oxygen takes none and a hydroxyl takes one")
    func oxygen() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 8, heavyNeighbours: 2, widestAngle: 110) == 0,
                "an ether oxygen was protonated")
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 8, heavyNeighbours: 1, widestAngle: nil) == 1,
                "a hydroxyl was left bare")
    }

    /// A tertiary or aromatic nitrogen takes none. Protonating every
    /// nitrogen is the commonest way to get a structure's charge wrong.
    @Test("a three-coordinate nitrogen takes no hydrogen")
    func nitrogen() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 7, heavyNeighbours: 3, widestAngle: 120) == 0,
                "a tertiary nitrogen was protonated")
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 7, heavyNeighbours: 2, widestAngle: 120) == 1,
                "an amide nitrogen was left bare")
    }

    // MARK: the geometry

    /// EVERY HYDROGEN SITS AT THE LIBRARY BOND LENGTH from its parent.
    @Test("bond lengths match the riding-hydrogen library")
    func bondLengths() throws {
        let s = try Self.ubiquitin()
        let r = HydrogenPlacement.place(s)
        #expect(!r.hydrogens.isEmpty, "nothing was placed")
        for h in r.hydrogens {
            let want = HydrogenPlacement.bondLength(z: s.atoms.elementZ[h.parent])
            let got = Self.distance(SIMD3(h.x, h.y, h.z),
                                    Self.pos(s, h.parent))
            #expect(abs(got - want) < 0.001,
                    "an H sits \(got) Å from its parent; the library value is \(want)")
        }
    }

    /// **NO HYDROGEN MAY LAND ON ANOTHER ATOM.** A placement that collides
    /// is worse than none: it reads as a clash in every analysis downstream.
    @Test("no hydrogen collides with a heavy atom")
    func noCollisions() throws {
        let s = try Self.ubiquitin()
        let r = HydrogenPlacement.place(s)
        var worst: Float = .greatestFiniteMagnitude
        for h in r.hydrogens {
            let hp = SIMD3(h.x, h.y, h.z)
            for a in 0..<s.atomCount where a != h.parent {
                worst = min(worst, Self.distance(hp, Self.pos(s, a)))
            }
        }
        // 1.3 Å is below any real H···heavy contact but well above a
        // genuine clash, so this catches a misplaced H without failing on
        // ordinary hydrogen bonds.
        #expect(worst > 1.3,
                "a placed hydrogen is \(worst) Å from a heavy atom, which is a clash")
    }

    /// A DETERMINED HYDROGEN ON A TETRAHEDRAL CARBON sits at about 109.5°
    /// from each heavy neighbour. Measured rather than assumed.
    @Test("a determined hydrogen completes the tetrahedron")
    func tetrahedralAngles() throws {
        let s = try Self.ubiquitin()
        let bonds = BondInference.infer(s)
        let r = HydrogenPlacement.place(s, bonds: bonds)
        var checked = 0
        for h in r.hydrogens where h.basis == .determined {
            let parent = h.parent
            guard s.atoms.elementZ[parent] == 6 else { continue }
            let heavy = bonds.neighbours(of: parent).map(Int.init)
                .filter { s.atoms.elementZ[$0] != 1 }
            guard heavy.count == 3 else { continue }
            let p = Self.pos(s, parent)
            let toH = HydrogenPlacement.normalise(SIMD3(h.x, h.y, h.z) - p)
            for n in heavy {
                let toN = HydrogenPlacement.normalise(Self.pos(s, n) - p)
                let angle = acos(max(-1, min(1, (toH * toN).sum()))) * 180 / .pi
                #expect(abs(angle - 109.5) < 12,
                        "an H–C–heavy angle came out at \(angle)°, not near 109.5°")
            }
            checked += 1
        }
        #expect(checked > 10, "only \(checked) tetrahedral carbons were checked")
    }

    // MARK: honesty

    /// **THE TWO KINDS ARE COUNTED APART.** A hydroxyl hydrogen is a torsion
    /// nobody has measured, and a reader doing hydrogen-bond geometry has to
    /// know which hydrogens are guesses.
    @Test("rotatable hydrogens are counted separately from determined ones")
    func kindsAreSeparate() throws {
        let r = HydrogenPlacement.place(try Self.ubiquitin())
        #expect(r.determined > 0, "nothing was determined")
        #expect(r.rotatable > 0,
                "ubiquitin has methyls, hydroxyls and lysines; none was counted rotatable")
        #expect(r.determined + r.rotatable == r.hydrogens.count,
                "the two counts do not account for every hydrogen")
    }

    /// **A FILE THAT ALREADY HAS HYDROGENS KEEPS THEM.** Overwriting would
    /// discard a placement made by somebody with more information — 1EJG is
    /// crambin at 0.54 Å, where the hydrogens are observed rather than
    /// idealised, and replacing those with library geometry would be
    /// destroying data to tidy it.
    @Test("a structure that already has hydrogens is left alone")
    func existingKept() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ejg.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let observed = (0..<s.atomCount).filter { s.atoms.elementZ[$0] == 1 }
        #expect(observed.count > 100,
                "1EJG should carry observed hydrogens; found \(observed.count)")
        let bonds = BondInference.infer(s)
        let r = HydrogenPlacement.place(s, bonds: bonds)
        // **THE RULE, NOT A RATIO.** My first version of this asserted that
        // fewer than a tenth as many hydrogens were placed as observed, and
        // that threshold was a number I invented: 59 were placed on atoms
        // that genuinely carry none in the deposited model, which is correct
        // and failed the guess. What must hold is that no atom ALREADY
        // carrying a hydrogen is given another.
        for h in r.hydrogens {
            let existing = bonds.neighbours(of: h.parent).map(Int.init)
                .filter { s.atoms.elementZ[$0] == 1 }
            #expect(existing.isEmpty,
                    "a hydrogen was placed on atom \(h.parent), which already has \(existing.count)")
        }
        // And the observed hydrogens are untouched: this returns NEW
        // positions and never edits the structure.
        let after = (0..<s.atomCount).filter { s.atoms.elementZ[$0] == 1 }
        #expect(after.count == observed.count,
                "the structure's own hydrogens changed from \(observed.count) to \(after.count)")
    }

    /// §9: the basis says what this is NOT.
    @Test("the basis disclaims what it does not do")
    func basisIsHonest() {
        let b = HydrogenPlacement.basis
        #expect(b.contains("riding"), "\(b)")
        #expect(b.contains("not optimised") || b.contains("staggered"), "\(b)")
        #expect(b.contains("flip"), "it does not disclaim Asn/Gln/His flips: \(b)")
    }
}

/// **The pyramidality rule, stated on its own.**
///
/// The tetrahedral-angle test caught this: a backbone carbonyl carbon has
/// THREE heavy neighbours (CA, O, N) and takes no hydrogen. Returning one
/// for every three-coordinate carbon put an H on every carbonyl in the
/// structure, pointing out of the peptide plane — geometry that looks
/// entirely plausible in a figure.
@Suite("three heavy neighbours is not always sp3")
struct PyramidalityTests {

    @Test("a planar three-coordinate carbon takes no hydrogen")
    func carbonylTakesNone() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 6, heavyNeighbours: 3, widestAngle: 120,
            pyramidality: 0.05) == 0,
                "a carbonyl carbon was given a hydrogen")
    }

    @Test("a pyramidal three-coordinate carbon takes one")
    func alphaCarbonTakesOne() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 6, heavyNeighbours: 3, widestAngle: 110,
            pyramidality: 1.0) == 1,
                "an alpha carbon was left bare")
    }
}

/// **A carbonyl oxygen has one heavy neighbour too.**
///
/// Counting neighbours alone put a hydroxyl hydrogen on every backbone C=O
/// in the structure — about one per residue — and on both oxygens of every
/// carboxylate. **Nothing in the suite above caught it.** The hydrogens were
/// the right bond length, sat in free space, and collided with nothing. It
/// showed up only in the TOTAL: 705 for a protein that takes about 630.
///
/// The lesson is the one this project keeps relearning: a test that checks
/// each item can pass while the SET is wrong, and a count is sometimes the
/// only thing that notices.
@Suite("carbonyl and hydroxyl oxygens are told apart")
struct CarbonylTests {

    @Test("a carbonyl oxygen takes no hydrogen")
    func carbonyl() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 8, heavyNeighbours: 1, widestAngle: nil,
            neighbourDistance: 1.23) == 0,
                "a C=O oxygen was protonated")
    }

    @Test("a hydroxyl oxygen takes one")
    func hydroxyl() {
        #expect(HydrogenPlacement.expectedHydrogens(
            z: 8, heavyNeighbours: 1, widestAngle: nil,
            neighbourDistance: 1.43) == 1,
                "a hydroxyl was left bare")
    }

    /// **THE WHOLE-STRUCTURE RATIO.** A protein takes roughly one hydrogen
    /// per heavy atom. This is deliberately a wide band: it exists to catch
    /// a SYSTEMATIC error — protonating every carbonyl, or every nitrogen,
    /// or none — rather than to pin an exact count that would make any
    /// future refinement of the chemistry fail here for being better.
    @Test("the hydrogen count is in the right range for a protein")
    func ratioIsSane() throws {
        let s = try HydrogenPlacementTests.ubiquitin()
        let heavy = (0..<s.atomCount).filter {
            s.atoms.elementZ[$0] != 1 && s.atoms.elementZ[$0] != 8
                || s.atoms.elementZ[$0] == 8
        }.count
        let r = HydrogenPlacement.place(s)
        let ratio = Double(r.hydrogens.count) / Double(heavy)
        #expect(ratio > 0.75 && ratio < 1.15,
                "placed \(r.hydrogens.count) hydrogens on \(heavy) heavy atoms, a ratio of \(ratio); a protein is near 1.0")
    }
}
