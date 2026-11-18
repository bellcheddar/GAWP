// Task 4.7's missing piece — Ramachandran. `ANNOTATION.md` §1 layer ①.
//
// Layer ① is "the coordinates alone", always available, computed offline. DSSP,
// SASA, contacts, H-bonds and clashes were built in Phase 1; this completes the
// set.
//
// φ and ψ are exact geometry and are computed exactly. CLASSIFICATION is not,
// and the distinction matters enough to state plainly:
//
//     MolProbity classifies a residue by looking up smoothed probability
//     contours derived from a large curated reference set. GAWP does not ship
//     those contours, so the regions below are the published broad φ/ψ
//     regions — right about the α, β and left-handed-α basins, and
//     approximate at their edges.
//
// So `RamachandranRegion` reports `.favoured`, `.allowed` or `.outlier` with a
// documented basis, and `isMolProbityEquivalent` is `false`. Claiming
// equivalence would be the kind of quiet overstatement `ANNOTATION.md` §7 is
// written against — a trust annotation that is itself untrustworthy is worse
// than none, because a reader cannot tell.

import Foundation
import simd

public struct RamachandranPoint: Sendable, Equatable {
    public let residueIndex: Int
    /// Degrees, −180…180.
    public let phi: Float
    public let psi: Float
    public let region: RamachandranRegion
    /// Proline and glycine have their own distributions; pre-proline residues
    /// are restricted by the following ring. Carried because a classifier that
    /// ignored them would call ordinary glycine an outlier constantly.
    public let category: ResidueCategory

    public init(residueIndex: Int, phi: Float, psi: Float,
                region: RamachandranRegion, category: ResidueCategory) {
        self.residueIndex = residueIndex
        self.phi = phi
        self.psi = psi
        self.region = region
        self.category = category
    }
}

public enum RamachandranRegion: String, Sendable, Equatable {
    case favoured, allowed, outlier
}

public enum ResidueCategory: String, Sendable, Equatable {
    case general, glycine, proline, prePproline = "pre-proline"
}

public enum Ramachandran {

    /// Whether this classification matches MolProbity's contours.
    ///
    /// **It does not.** Stated as a value rather than buried in a comment so
    /// a caller — or a figure legend — can say so, and so nobody can read the
    /// region names as a MolProbity claim they are not.
    public static let isMolProbityEquivalent = false

    /// What the classification actually rests on.
    public static let basis =
        "published broad φ/ψ regions, not MolProbity smoothed contours"

    /// Signed dihedral through four points, in degrees.
    ///
    /// The standard formulation via two cross products. Worth writing out
    /// rather than reusing a distance helper: the SIGN is the whole content of
    /// a torsion, and an unsigned version would collapse the left- and
    /// right-handed basins onto each other.
    public static func dihedral(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                                _ p2: SIMD3<Float>, _ p3: SIMD3<Float>)
        -> Float {
        // NOTE THE NEGATION. `b0` runs from p1 BACK to p0, and omitting that
        // inverts the sign of every torsion — which is not a small error: a
        // negated φ/ψ puts ubiquitin's β-sheet at (+120, −140) instead of
        // (−120, +135), so a correct classifier calls two thirds of a
        // well-refined structure an outlier.
        //
        // Worth recording that the synthetic cis/trans/±90 tests could NOT
        // catch this. cis and trans are sign-symmetric, and the ±90 test only
        // asserts the two senses differ — a global inversion satisfies both.
        // Only real coordinates with known conformations found it.
        let b0 = p0 - p1
        let b1 = simd_normalize(p2 - p1)
        let b2 = p3 - p2
        // Project b0 and b2 onto the plane perpendicular to b1.
        let v = b0 - simd_dot(b0, b1) * b1
        let w = b2 - simd_dot(b2, b1) * b1
        let x = simd_dot(v, w)
        let y = simd_dot(simd_cross(b1, v), w)
        return atan2(y, x) * 180 / .pi
    }

    /// Broad-region classification.
    ///
    /// Glycine is deliberately permissive: it has no side chain, so it
    /// genuinely occupies regions that would be outliers for anything else,
    /// and a classifier that ignored that would flag ordinary glycines
    /// constantly — which is how a validation display trains people to ignore
    /// it.
    public static func classify(phi: Float, psi: Float,
                                category: ResidueCategory)
        -> RamachandranRegion {
        func near(_ v: Float, _ centre: Float, _ halfWidth: Float) -> Bool {
            var d = v - centre
            while d > 180 { d -= 360 }
            while d < -180 { d += 360 }
            return abs(d) <= halfWidth
        }

        switch category {
        case .glycine:
            // Both the right- and left-handed basins, broadly.
            if near(phi, -80, 60), near(psi, 150, 60) { return .favoured }
            if near(phi, 80, 60), near(psi, -170, 60) { return .favoured }
            if near(phi, 80, 60), near(psi, 20, 60) { return .favoured }
            if near(phi, -80, 60), near(psi, -30, 60) { return .favoured }
            if abs(phi) > 20 { return .allowed }
            return .outlier
        case .proline:
            // φ is locked near −60 by the ring.
            guard near(phi, -62, 28) else { return .outlier }
            if near(psi, 145, 45) || near(psi, -35, 35) { return .favoured }
            return .allowed
        case .general, .prePproline:
            // β / extended.
            if near(phi, -120, 55), near(psi, 135, 55) { return .favoured }
            // Right-handed α.
            if near(phi, -63, 35), near(psi, -43, 35) { return .favoured }
            // Left-handed α — real, rarer, and TIGHT. At ±25° in φ this
            // admitted φ=80, which is glycine territory rather than a general
            // residue's.
            if near(phi, 57, 18), near(psi, 42, 22) { return .favoured }
            // The generously-allowed band around the two main basins.
            if phi < 0, near(psi, 135, 90) || near(psi, -40, 70) {
                return .allowed
            }
            if near(phi, 58, 28), near(psi, 42, 40) { return .allowed }
            return .outlier
        }
    }

    /// φ/ψ for every residue with the backbone atoms to define them.
    ///
    /// A residue missing N, CA or C — or at a chain terminus, or with a chain
    /// break beside it — has no φ or ψ and is OMITTED rather than reported
    /// with a placeholder. A zero would plot at the origin, which is an
    /// outlier region, so a placeholder would invent outliers out of missing
    /// data. That is the same failure as reporting an unmeasurable RSCC as a
    /// low score.
    public static func analyse(_ s: Structure) -> [RamachandranPoint] {
        var out: [RamachandranPoint] = []

        func atom(_ residueIndex: Int, _ name: String) -> SIMD3<Float>? {
            guard residueIndex >= 0, residueIndex < s.residues.count else {
                return nil
            }
            let r = s.residues[residueIndex]
            for i in r.atoms where s.atomName(i) == name {
                return SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            }
            return nil
        }

        for i in s.residues.indices {
            let r = s.residues[i]
            guard r.isObserved, Aligner.oneLetter(r.compID) != nil else {
                continue
            }
            // Neighbours must be in the same chain AND sequence-adjacent: a
            // chain break looks like adjacency in the array and is not.
            let prev = i - 1, next = i + 1
            guard prev >= 0, next < s.residues.count else { continue }
            let p = s.residues[prev], n = s.residues[next]
            guard p.chainIndex == r.chainIndex,
                  n.chainIndex == r.chainIndex else { continue }
            if let a = p.authSeqID, let b = r.authSeqID, b != a + 1 { continue }
            if let b = r.authSeqID, let c = n.authSeqID, c != b + 1 { continue }

            guard let cPrev = atom(prev, "C"),
                  let nThis = atom(i, "N"),
                  let caThis = atom(i, "CA"),
                  let cThis = atom(i, "C"),
                  let nNext = atom(next, "N") else { continue }

            let phi = dihedral(cPrev, nThis, caThis, cThis)
            let psi = dihedral(nThis, caThis, cThis, nNext)

            let category: ResidueCategory
            if r.compID == "GLY" { category = .glycine }
            else if r.compID == "PRO" { category = .proline }
            else if n.compID == "PRO" { category = .prePproline }
            else { category = .general }

            out.append(RamachandranPoint(
                residueIndex: i, phi: phi, psi: psi,
                region: classify(phi: phi, psi: psi, category: category),
                category: category))
        }
        return out
    }

    public struct Summary: Sendable {
        public let total: Int
        public let favoured: Int
        public let allowed: Int
        public let outliers: Int
        public var favouredFraction: Double {
            total == 0 ? 0 : Double(favoured) / Double(total)
        }
        public var outlierFraction: Double {
            total == 0 ? 0 : Double(outliers) / Double(total)
        }
        /// Carried so a figure cannot quote the numbers without the caveat.
        public let basis = Ramachandran.basis
    }

    public static func summarise(_ points: [RamachandranPoint]) -> Summary {
        Summary(total: points.count,
                favoured: points.filter { $0.region == .favoured }.count,
                allowed: points.filter { $0.region == .allowed }.count,
                outliers: points.filter { $0.region == .outlier }.count)
    }
}
