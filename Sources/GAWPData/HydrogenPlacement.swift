import Foundation

/// **Riding hydrogens, placed where geometry determines them.**
///
/// `compute hydrogens` parsed from the first day and ran in neither binary:
/// both refused it by name, which was honest. Marc asked for it on
/// 2026-11-23.
///
/// **THE WHOLE DESIGN IS THE DISTINCTION BETWEEN TWO KINDS OF HYDROGEN.**
/// A hydrogen on an atom with enough heavy neighbours is DETERMINED — the
/// remaining tetrahedral or trigonal direction is arithmetic, and there is
/// one answer. A hydrogen on a hydroxyl, a thiol, a methyl or a terminal
/// amine is NOT: it rotates about its bond, and its position is a torsion
/// nobody has measured. Placing both and reporting neither distinction is
/// how a viewer hands a crystallographer an O–H vector they might believe.
///
/// So this places the determined ones, places the rotatable ones at a stated
/// default, and COUNTS THEM SEPARATELY. The caller reports both. A reader
/// doing hydrogen-bond geometry needs to know which is which, and no amount
/// of care in the arithmetic substitutes for saying so.
///
/// It is NOT a replacement for `phenix.reduce` or `Reduce`: there is no
/// flip optimisation for Asn/Gln/His, no hydrogen-bond network scoring, and
/// no protonation-state decision. `basis` says exactly that, and the app and
/// the CLI print it beside the counts.
public enum HydrogenPlacement {

    /// §9 model honesty, in one line a figure caption can carry.
    public static let basis =
        "riding hydrogens at idealised geometry; rotatable H placed at a "
        + "staggered default, not optimised — no Asn/Gln/His flips and no "
        + "protonation-state decision"

    /// Standard X–H bond lengths, Å. Neutron/library values, which is what
    /// riding-hydrogen refinement uses.
    public static func bondLength(z: UInt8) -> Float {
        switch z {
        case 6: return 1.09   // C–H
        case 7: return 1.01   // N–H
        case 8: return 0.96   // O–H
        case 16: return 1.34  // S–H
        default: return 1.00
        }
    }

    /// Why a hydrogen's position is what it is.
    public enum Basis: String, Sendable, Equatable {
        /// Enough heavy neighbours to fix the direction: one answer.
        case determined
        /// Free to rotate about its bond; placed at a staggered default.
        case defaultTorsion
    }

    public struct Placed: Sendable, Equatable {
        /// The heavy atom it rides on.
        public let parent: Int
        public let x: Float, y: Float, z: Float
        public let basis: Basis
    }

    public struct Result: Sendable {
        public let hydrogens: [Placed]
        /// Heavy atoms skipped, with the reason — never silently.
        public let skipped: [String]
        public var determined: Int {
            hydrogens.filter { $0.basis == .determined }.count
        }
        public var rotatable: Int {
            hydrogens.filter { $0.basis == .defaultTorsion }.count
        }
    }

    /// How many hydrogens a heavy atom should carry, from its element and
    /// how many heavy neighbours it already has.
    ///
    /// **sp2 AND sp3 CARBON ARE TOLD APART BY ANGLE**, not assumed. An
    /// aromatic CH has two heavy neighbours at about 120° and takes ONE
    /// hydrogen; a CH2 has two at about 109° and takes TWO. Assuming sp3
    /// would put a second hydrogen through the ring plane of every aromatic
    /// carbon in the structure — a figure that looks busy and is wrong.
    /// **THREE HEAVY NEIGHBOURS IS NOT ALWAYS sp3.** A backbone carbonyl
    /// carbon is bonded to CA, O and N — three neighbours — and takes NO
    /// hydrogen. Returning one for every three-coordinate carbon puts an
    /// H on every carbonyl in the structure, pointing out of the peptide
    /// plane. Caught by the tetrahedral-angle test, which measured the
    /// angles instead of trusting the count.
    ///
    /// `pyramidality` is the length of the summed unit bond vectors: about
    /// 0 when the neighbours are coplanar with the atom (sp2, they cancel)
    /// and about 1 when they are pyramidal (sp3). It is the same quantity
    /// the placement direction is derived from, so a carbon this calls
    /// planar is one whose H direction would have been ill-conditioned
    /// anyway.
    /// Below this, a C–O bond is a double bond and the oxygen takes no
    /// hydrogen. Carbonyl C=O is about 1.23 Å, hydroxyl C–O about 1.43 Å.
    public static let carbonylCutoff: Float = 1.33

    public static func expectedHydrogens(z: UInt8, heavyNeighbours: Int,
                                         widestAngle: Float?,
                                         pyramidality: Float? = nil,
                                         neighbourDistance: Float? = nil) -> Int {
        switch z {
        case 6:
            switch heavyNeighbours {
            case 1: return 3                       // methyl
            case 2:
                // > 115° reads as trigonal; the midpoint between 109.5 and
                // 120 would split borderline cases arbitrarily, so the
                // threshold sits nearer sp2 and a distorted sp3 stays sp3.
                if let a = widestAngle, a > 115 { return 1 }
                return 2
            case 3:
                // Planar: a carbonyl, a carboxylate, an aromatic junction.
                if let p = pyramidality, p < 0.35 { return 0 }
                return 1
            default: return 0
            }
        case 7:
            switch heavyNeighbours {
            case 1: return 2                       // terminal amine
            case 2: return 1                       // amide, or secondary N
            default: return 0                      // tertiary or aromatic N
            }
        case 8:
            // **A CARBONYL OXYGEN HAS ONE HEAVY NEIGHBOUR TOO.** Counting
            // neighbours alone put a hydroxyl hydrogen on every backbone
            // C=O in the structure — about one per residue — and on both
            // oxygens of every carboxylate. Nothing in the test suite caught
            // it: the hydrogens were the right bond length, in free space,
            // and collided with nothing. It showed up only in the TOTAL,
            // which came out 705 for a protein that takes about 630.
            //
            // The discriminator is the bond LENGTH, which is what tells a
            // double bond from a single one: C=O is about 1.23 Å and C–O(H)
            // about 1.43 Å. Below the midpoint is a carbonyl and takes none.
            guard heavyNeighbours == 1 else { return 0 }   // ether, or bridging
            if let d = neighbourDistance, d < carbonylCutoff { return 0 }
            return 1
        case 16:
            return heavyNeighbours == 1 ? 1 : 0    // thiol
        default:
            return 0
        }
    }

    /// Places hydrogens on every heavy atom that should carry them.
    ///
    /// Existing hydrogens are LEFT ALONE and their parents skipped: a file
    /// that already carries them has had them placed by somebody with more
    /// information than this, and overwriting would discard a measurement.
    public static func place(_ s: Structure,
                             bonds: BondTable? = nil) -> Result {
        let table = bonds ?? BondInference.infer(s)
        var out: [Placed] = []
        var skipped: [String] = []

        for atom in 0..<s.atomCount {
            let z = s.atoms.elementZ[atom]
            guard z == 6 || z == 7 || z == 8 || z == 16 else { continue }
            let neighbours = table.neighbours(of: atom).map(Int.init)
            // AN ATOM THAT ALREADY HAS HYDROGENS KEEPS THEM.
            if neighbours.contains(where: { s.atoms.elementZ[$0] == 1 }) {
                continue
            }
            let heavy = neighbours.filter { s.atoms.elementZ[$0] != 1 }
            let p = position(s, atom)
            let dirs = heavy.map { normalise(position(s, $0) - p) }
            let widest = widestAngleDegrees(dirs)
            // The summed unit vectors, whose LENGTH says how pyramidal the
            // atom is and whose DIRECTION is where a hydrogen would go.
            let summed = dirs.reduce(SIMD3<Float>(0, 0, 0), +)
            let pyramidality = (summed * summed).sum().squareRoot()
            // The single bond's length, for the carbonyl test above.
            var nearest: Float?
            if heavy.count == 1 {
                let d = position(s, heavy[0]) - p
                nearest = (d * d).sum().squareRoot()
            }
            let want = expectedHydrogens(z: z, heavyNeighbours: heavy.count,
                                         widestAngle: widest,
                                         pyramidality: pyramidality,
                                         neighbourDistance: nearest)
            guard want > 0 else { continue }
            let length = bondLength(z: z)

            if heavy.count == 3, want == 1 {
                // DETERMINED: the fourth vertex of the tetrahedron.
                let v = normalise(-(dirs[0] + dirs[1] + dirs[2]))
                out.append(placed(parent: atom, at: p + v * length,
                                  basis: .determined))
            } else if heavy.count == 2, want == 1 {
                // DETERMINED: trigonal, in the plane, opposite the pair.
                let v = normalise(-(dirs[0] + dirs[1]))
                out.append(placed(parent: atom, at: p + v * length,
                                  basis: .determined))
            } else if heavy.count == 2, want == 2 {
                // DETERMINED: both hydrogens of a CH2 lie in the plane that
                // bisects the heavy–heavy angle, perpendicular to it.
                let bisector = normalise(-(dirs[0] + dirs[1]))
                let perp = normalise(cross(dirs[0], dirs[1]))
                // Half the tetrahedral angle either side of the bisector.
                let half = Float(109.47 / 2 * .pi / 180)
                let a = normalise(bisector * cos(half) + perp * sin(half))
                let b = normalise(bisector * cos(half) - perp * sin(half))
                out.append(placed(parent: atom, at: p + a * length,
                                  basis: .determined))
                out.append(placed(parent: atom, at: p + b * length,
                                  basis: .determined))
            } else if heavy.count == 1 {
                // ROTATABLE. One heavy neighbour fixes the cone but not the
                // torsion, so these are placed at a staggered default and
                // counted apart. Everything downstream says so.
                let axis = dirs[0]
                let ref = perpendicular(to: axis)
                let tetra = Float(109.47 * .pi / 180)
                for k in 0..<want {
                    let phi = Float(k) * 2 * .pi / Float(max(want, 1))
                    let radial = normalise(ref * cos(phi)
                                           + cross(axis, ref) * sin(phi))
                    let v = normalise(-axis * cos(.pi - tetra)
                                      + radial * sin(.pi - tetra))
                    out.append(placed(parent: atom, at: p + v * length,
                                      basis: .defaultTorsion))
                }
            } else {
                skipped.append("atom \(atom): \(heavy.count) heavy "
                               + "neighbours is a geometry this does not place")
            }
        }
        return Result(hydrogens: out, skipped: skipped)
    }

    // MARK: - vector helpers

    static func position(_ s: Structure, _ i: Int) -> SIMD3<Float> {
        SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
    }
    static func normalise(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let l = (v * v).sum().squareRoot()
        return l > 1e-6 ? v / l : SIMD3(0, 0, 1)
    }
    static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(a.y * b.z - a.z * b.y,
              a.z * b.x - a.x * b.z,
              a.x * b.y - a.y * b.x)
    }
    /// Any unit vector perpendicular to `v`.
    static func perpendicular(to v: SIMD3<Float>) -> SIMD3<Float> {
        let up: SIMD3<Float> = abs(v.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
        return normalise(cross(up, v))
    }
    static func widestAngleDegrees(_ dirs: [SIMD3<Float>]) -> Float? {
        guard dirs.count >= 2 else { return nil }
        var widest: Float = 0
        for i in 0..<dirs.count {
            for j in (i + 1)..<dirs.count {
                let d = max(-1, min(1, (dirs[i] * dirs[j]).sum()))
                widest = max(widest, acos(d) * 180 / .pi)
            }
        }
        return widest
    }
    static func placed(parent: Int, at p: SIMD3<Float>,
                       basis: Basis) -> Placed {
        Placed(parent: parent, x: p.x, y: p.y, z: p.z, basis: basis)
    }
}
