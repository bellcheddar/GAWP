import Foundation
import simd

/// **PLANAR RINGS, found from the bonds rather than asserted.**
///
/// π-stacking and π-cation were the two interactions `Interactions` reported
/// as **not computed**, and the reason was honest: both need to know where
/// the rings are, and a ring is not in a PDB file. The file has atoms and
/// elements; the bonds are already inferred by `BondInference.infer`, and a ring is a
/// cycle in that graph.
///
/// **"PLANAR", NOT "AROMATIC", and the distinction is deliberate.** Aromaticity
/// is a property of the electrons, and deciding it properly needs bond orders
/// that a coordinate file does not carry — GAWP infers connectivity, not
/// order. What stacks is a flat ring of sp² atoms, and flatness is measurable
/// from the coordinates to within a hundredth of an Ångström. So this finds
/// rings of five or six atoms that are planar to 0.1 Å, and the criteria
/// reported beside every count say exactly that.
///
/// A reader can then disagree with the criterion rather than with a number
/// whose origin is unstated, which is §3's whole argument.
/// **INTERNAL, because the rings do not travel.** `Interactions` is the only
/// caller and what leaves this module is a COUNT with its criteria, not a
/// list of rings — which is the right shape: a panel that received rings
/// would be tempted to draw them, and GAWP has not decided what a drawn ring
/// means. `ReachabilityTests` said so within the run.
struct PlanarRing: Sendable, Equatable {
    /// Atom indices, in ring order.
    let atoms: [Int]
    let centroid: SIMD3<Float>
    /// Unit normal to the best-fit plane.
    let normal: SIMD3<Float>
    /// Root-mean-square distance of the ring's atoms from that plane. The
    /// measure of how far the claim "planar" is being stretched.
    let rms: Float

    init(atoms: [Int], centroid: SIMD3<Float>,
                normal: SIMD3<Float>, rms: Float) {
        self.atoms = atoms
        self.centroid = centroid
        self.normal = normal
        self.rms = rms
    }
}

enum Rings {

    /// **MEASURED ON 1ATP, 2026-11-29, because the first guess was wrong.**
    ///
    /// | ring | min | median | max |
    /// |---|---|---|---|
    /// | PHE, TYR, TRP, HIS | 0.000 | 0.004 | **0.012** |
    /// | PRO | **0.004** | 0.054 | 0.112 |
    /// | ATP: adenine | 0.031 | 0.043 | — |
    /// | ATP: ribose | — | — | 0.190 |
    ///
    /// **FLATNESS ALONE CANNOT SEPARATE PROLINE FROM ADENINE.** The flattest
    /// proline in the structure is 0.004 Å and every adenine ring is 0.031 Å
    /// or worse, so no threshold puts the aromatics on one side and the
    /// prolines on the other — a tolerance tight enough to reject proline
    /// rejects the ligand this whole feature exists to measure. I had
    /// assumed a pucker would always show and it does not; refined
    /// side-chain restraints flatten some prolines below the coordinate
    /// error of the ligand.
    ///
    /// So 0.1 Å does the job it CAN do — it separates adenine (0.043) from
    /// ribose (0.190), which is a real and sufficient distinction — and
    /// proline is excluded by chemistry instead. See `closesOntoTheBackbone`.
    static let planarityTolerance: Float = 0.1

    /// Elements that make up the rings worth finding. Carbon, nitrogen,
    /// oxygen and sulphur — the ring atoms of every aromatic in biology.
    static let ringElements: Set<UInt8> = [6, 7, 8, 16]

    /// **EVERY FIVE- AND SIX-MEMBERED PLANAR RING in a selection.**
    ///
    /// Five and six only. Those are the ring sizes that stack; a macrocycle
    /// is a ring and is not a π system, and searching for longer cycles costs
    /// exponentially more for answers nobody wants.
    static func planar(in s: Structure, bonds: BondTable,
                              atoms selection: Selection) -> [PlanarRing] {
        var seen = Set<Set<Int>>()
        var out: [PlanarRing] = []
        let wanted = Set(selection.atomIndices)
        for start in selection.atomIndices.sorted() {
            guard start < s.atoms.count,
                  ringElements.contains(s.atoms.elementZ[start]) else { continue }
            for cycle in cycles(from: start, bonds: bonds, within: wanted, in: s) {
                let key = Set(cycle)
                guard seen.insert(key).inserted else { continue }
                guard !closesOntoTheBackbone(cycle, in: s) else { continue }
                guard let ring = measure(cycle, in: s) else { continue }
                guard ring.rms <= planarityTolerance else { continue }
                out.append(ring)
            }
        }
        return out
    }

    /// Cycles of length 5 or 6 through `start`, by depth-limited search.
    ///
    /// **ONLY CYCLES WHOSE SMALLEST INDEX IS `start`**, so each ring is found
    /// once rather than once per atom in it. The deduplication above is still
    /// there because a fused system can reach the same set two ways.
    static func cycles(from start: Int, bonds: BondTable,
                       within wanted: Set<Int>, in s: Structure) -> [[Int]] {
        var found: [[Int]] = []
        var path: [Int] = [start]
        var onPath: Set<Int> = [start]

        func step(_ atom: Int) {
            guard path.count <= 6 else { return }
            for next32 in bonds.perAtom[atom] {
                let next = Int(next32)
                guard wanted.contains(next), next >= start,
                      ringElements.contains(s.atoms.elementZ[next]) else { continue }
                if next == start {
                    if path.count == 5 || path.count == 6 { found.append(path) }
                    continue
                }
                guard !onPath.contains(next), path.count < 6 else { continue }
                path.append(next); onPath.insert(next)
                step(next)
                path.removeLast(); onPath.remove(next)
            }
        }
        guard start < bonds.perAtom.count else { return [] }
        step(start)
        return found
    }

    /// **PROLINE, AND ONLY PROLINE.**
    ///
    /// It is the one amino acid whose side chain closes back onto its own
    /// backbone, so it is the one ring in a protein that contains a backbone
    /// atom. Nothing else does: a disulphide macrocycle is far larger than
    /// six, and a ligand is not the polymer.
    ///
    /// That makes "does this ring contain a backbone atom of a polymer
    /// residue" an exact test for proline rather than a heuristic, and it
    /// succeeds where flatness cannot — see `planarityTolerance` for the
    /// measurement that forced this.
    ///
    /// A pyrrolidine in a LIGAND is still found, correctly: it is not the
    /// polymer's backbone, it is judged on its flatness like everything
    /// else, and a flat one is a π system.
    static func closesOntoTheBackbone(_ cycle: [Int], in s: Structure) -> Bool {
        for a in cycle {
            let residue = s.residues[Int(s.atoms.residueIndex[a])]
            guard s.entities[residue.entityID]?.type == .polymer else { continue }
            // **`atomName(_:)`, NOT `atomNames[a]`.** `atomNames` is a NAME
            // TABLE and the atom indexes into it through `atoms.nameID`, so
            // subscripting it with an atom index reads some other atom's
            // name. It compiles, it never crashes, and every answer is
            // wrong — this rejected nothing and the prolines sailed through.
            if ["N", "CA", "C", "O"].contains(s.atomName(a)) { return true }
        }
        return false
    }

    /// The centroid, the best-fit normal and how far the ring is from flat.
    ///
    /// Newell's method for the normal, which is stable for a nearly planar
    /// polygon and needs no eigen decomposition.
    static func measure(_ cycle: [Int], in s: Structure) -> PlanarRing? {
        guard cycle.count >= 5 else { return nil }
        var points: [SIMD3<Float>] = []
        points.reserveCapacity(cycle.count)
        for a in cycle {
            guard a < s.atoms.count else { return nil }
            points.append(SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]))
        }
        var centre = SIMD3<Float>.zero
        for p in points { centre += p }
        centre /= Float(points.count)

        var normal = SIMD3<Float>.zero
        for i in points.indices {
            let p = points[i], q = points[(i + 1) % points.count]
            normal.x += (p.y - q.y) * (p.z + q.z)
            normal.y += (p.z - q.z) * (p.x + q.x)
            normal.z += (p.x - q.x) * (p.y + q.y)
        }
        let length = simd_length(normal)
        guard length > 1e-6 else { return nil }
        normal /= length

        var sum: Float = 0
        for p in points {
            let d = simd_dot(p - centre, normal)
            sum += d * d
        }
        return PlanarRing(atoms: cycle, centroid: centre, normal: normal,
                          rms: (sum / Float(points.count)).squareRoot())
    }

    /// The angle between two ring planes, 0–90°.
    ///
    /// Folded into the first quadrant because a normal's SIGN is arbitrary —
    /// two parallel rings can report 180° as easily as 0°, and a criterion
    /// written against the raw angle would classify half of them as neither
    /// parallel nor T-shaped.
    static func planeAngle(_ a: PlanarRing, _ b: PlanarRing) -> Float {
        let cosine = min(1, max(-1, abs(simd_dot(a.normal, b.normal))))
        return acos(cosine) * 180 / .pi
    }

    /// **THE OFFSET: how far one centroid is from the other's ring axis.**
    ///
    /// Two rings 4 Å apart and side by side are not stacked, and a distance
    /// test alone cannot tell that from a sandwich. PLIP's criterion is the
    /// projection of the centroid-to-centroid vector onto each ring's plane,
    /// and the smaller of the two is used — being on the axis of either ring
    /// is enough.
    static func offset(_ a: PlanarRing, _ b: PlanarRing) -> Float {
        let d = b.centroid - a.centroid
        func inPlane(_ n: SIMD3<Float>) -> Float {
            simd_length(d - n * simd_dot(d, n))
        }
        return min(inPlane(a.normal), inPlane(b.normal))
    }

    /// The offset of a point from a ring's axis — the π-cation form.
    static func offset(_ ring: PlanarRing, to point: SIMD3<Float>) -> Float {
        let d = point - ring.centroid
        return simd_length(d - ring.normal * simd_dot(d, ring.normal))
    }
}
