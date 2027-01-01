// Coulomb.swift — `colour the surface by electrostatics`.
//
// **WHAT THIS IS, AND WHAT IT IS NOT.** It is Coulomb's law over the formal
// charges a coordinate file lets anyone count, with a distance-dependent
// dielectric, sampled just outside each atom. It is NOT a Poisson–Boltzmann
// solve: no solvent boundary, no ionic strength, no partial charges. The
// sentence was refused until 2026-12-31 for wanting that solve; the other
// viewers answer the same words with this calculation, and the legend and
// the report both carry the method so nobody reads it as more.
//
//   φ(p) = 332.06 · Σ q_j / (ε(d_j) · d_j),   ε(d) = 4d   → kcal/(mol·e)
//
// The charges come from GEOMETRY, not from residue names, so that a
// phosphoserine, an ATP, a sulfate and a C-terminus are charged by the one
// rule that charges an aspartate:
//
//  · a phosphorus with t ≥ 2 terminal oxygens carries −(t − 1), shared by
//    them: a diester −1, a monoester −2, free phosphate −3, ATP −4;
//  · a sulfur with t ≥ 3 terminal oxygens carries −(t − 2): sulfate −2,
//    a sulfonate −1, a sulfone nothing;
//  · a carbon with exactly two terminal oxygens and one other neighbour is
//    a carboxylate, −1: Asp, Glu, a modelled C-terminus, a ligand's acid;
//  · Lys NZ +1, the three guanidinium nitrogens of Arg +⅓ each, and the
//    amide nitrogen of a chain's first residue +1 — only when that residue
//    is position 1 of the declared sequence, so a chain whose start was not
//    observed is not given a terminus it does not have;
//  · a one-atom residue of a metal or a halide carries its common charge.
//
// Left neutral, and said so wherever this is described: histidine (mostly
// neutral at pH 7), a ligand's amines, and anything whose charge needs
// hydrogens or a pKa to decide. A terminal oxygen is one whose only heavy
// neighbour is the atom it is counted on, which a hydroxyl also is — the
// file has no hydrogens to tell an acid from its anion, and pH 7 is
// assumed.

import Foundation

public enum Coulomb {

    /// kcal·Å/(mol·e²).
    public static let constant: Float = 332.0637
    /// ε = 4d.
    public static let dielectricSlope: Float = 4
    /// How far outside an atom's own radius its sample sits: a water.
    public static let probe: Float = 1.4
    /// The nearest a sample is allowed to count a charge. A point on a
    /// probe-rolled surface is never closer to an atom centre than that
    /// atom's radius plus the probe, which is about this; a sample that
    /// lands nearer is inside the molecule and would otherwise diverge.
    public static let nearest: Float = 3.0
    /// The scale's ends, kcal/(mol·e). Fixed, so two figures compare.
    public static let limit: Float = 10

    /// One formal charge per atom, zero for most.
    public static func charges(_ s: Structure) -> [Float] {
        let n = s.atomCount
        var q = [Float](repeating: 0, count: n)
        guard n > 0 else { return q }
        let z = s.atoms.elementZ
        let heavy = (0..<n).filter { z[$0] > 1 }
        guard !heavy.isEmpty else { return q }
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: heavy, cellSize: 2.4)

        /// Covalently bonded, by distance. Metals bond to nothing here: a
        /// phosphate oxygen that coordinates a magnesium is still terminal.
        func bonded(_ a: Int) -> [Int] {
            guard !isMetal(z[a]) else { return [] }
            var out: [Int] = []
            let reach: Float = 2.2
            for b in grid.neighbours(ofX: s.atoms.x[a], s.atoms.y[a],
                                     s.atoms.z[a], radius: reach)
            where b != a && !isMetal(z[b]) {
                let la = s.atoms.altLoc[a], lb = s.atoms.altLoc[b]
                if la != 0, lb != 0, la != lb { continue }
                let dx = s.atoms.x[b] - s.atoms.x[a]
                let dy = s.atoms.y[b] - s.atoms.y[a]
                let dz = s.atoms.z[b] - s.atoms.z[a]
                let d = (dx * dx + dy * dy + dz * dz).squareRoot()
                // **1.70 Å BETWEEN TWO LIGHT ATOMS, NOT 1.85.** The longest
                // real bond there is C–C at 1.54. 1ATP's phosphoserine 338
                // has two phosphate oxygens 1.78 Å apart — a 1993
                // refinement — and at 1.85 they were bonded to each other,
                // so neither was terminal and the group carried no charge.
                // Found because the expected −2 was asked for by name.
                let third = z[a] > 10 || z[b] > 10
                if d > 0.4, d < (third ? 2.15 : 1.70) { out.append(b) }
            }
            return out
        }
        func terminalOxygens(of centre: Int) -> [Int] {
            bonded(centre).filter { o in
                z[o] == 8 && bonded(o) == [centre]
            }
        }

        for a in heavy {
            switch z[a] {
            case 15:
                let t = terminalOxygens(of: a)
                guard t.count >= 2 else { continue }
                for o in t { q[o] = -Float(t.count - 1) / Float(t.count) }
            case 16:
                let t = terminalOxygens(of: a)
                guard t.count >= 3 else { continue }
                for o in t { q[o] = -Float(t.count - 2) / Float(t.count) }
            case 6:
                let near = bonded(a)
                guard near.count == 3 else { continue }
                let t = near.filter { z[$0] == 8 && bonded($0) == [a] }
                guard t.count == 2 else { continue }
                for o in t { q[o] = -0.5 }
            default:
                continue
            }
        }

        var firstOfChain = Set<Int>()
        for (ri, r) in s.residues.enumerated() where r.isObserved {
            if r.atoms.count == 1, let a = r.atoms.first,
               let ion = ionCharge[z[a]] {
                q[a] = ion
                continue
            }
            var names: [String: Int] = [:]
            for a in r.atoms { names[s.atomName(a)] = a }
            switch r.compID {
            case "LYS":
                if let nz = names["NZ"] { q[nz] = 1 }
            case "ARG":
                let three = ["NE", "NH1", "NH2"].compactMap { names[$0] }
                for a in three { q[a] = 1 / Float(three.count) }
            default:
                break
            }
            // The first amino acid of a chain, and only at position 1.
            guard names["CA"] != nil, let nitrogen = names["N"],
                  firstOfChain.insert(r.chainIndex).inserted else { continue }
            _ = ri
            if r.labelSeqID == nil || r.labelSeqID == 1 {
                // An acetylated or otherwise capped nitrogen has two
                // carbons on it and is an amide, not an ammonium.
                if bonded(nitrogen).count <= 1 { q[nitrogen] = 1 }
            }
        }
        return q
    }

    /// The potential just outside each atom, kcal/(mol·e). Nil when the
    /// structure has no charge at all to make one from.
    public static func perAtom(_ s: Structure) -> [Float]? {
        let n = s.atomCount
        guard n > 0 else { return nil }
        let q = charges(s)
        let charged = (0..<n).filter { q[$0] != 0 }
        guard !charged.isEmpty else { return nil }

        // Outward is away from the atoms around it.
        let heavy = (0..<n).filter { s.atoms.elementZ[$0] > 1 }
        let around: Float = 10
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: heavy, cellSize: around)
        let scale = constant / dielectricSlope
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let x = s.atoms.x[i], y = s.atoms.y[i], zc = s.atoms.z[i]
            var cx: Float = 0, cy: Float = 0, cz: Float = 0, count: Float = 0
            for j in grid.neighbours(ofX: x, y, zc, radius: around) {
                cx += s.atoms.x[j]; cy += s.atoms.y[j]; cz += s.atoms.z[j]
                count += 1
            }
            var px = x, py = y, pz = zc
            if count > 0 {
                var dx = x - cx / count, dy = y - cy / count
                var dz = zc - cz / count
                let len = (dx * dx + dy * dy + dz * dz).squareRoot()
                if len > 1e-3 {
                    let out = Element.radius(z: s.atoms.elementZ[i]) + probe
                    dx /= len; dy /= len; dz /= len
                    px += dx * out; py += dy * out; pz += dz * out
                }
            }
            var sum: Float = 0
            for j in charged {
                let dx = s.atoms.x[j] - px, dy = s.atoms.y[j] - py
                let dz = s.atoms.z[j] - pz
                let d2 = max(dx * dx + dy * dy + dz * dz, nearest * nearest)
                sum += q[j] / d2
            }
            out[i] = scale * sum
        }
        return out
    }

    /// What was counted, for the report and the legend: how many atoms
    /// carry a charge and what they add up to.
    public static func census(_ s: Structure) -> (atoms: Int, net: Float) {
        let q = charges(s)
        return (q.filter { $0 != 0 }.count, q.reduce(0, +))
    }

    static func isMetal(_ z: UInt8) -> Bool {
        switch z {
        case 3, 4, 11, 12, 13, 19...31, 37...50, 55...83: return true
        default: return false
        }
    }

    /// The common charge of an ion that is a residue of its own. Iron is
    /// counted as 2+ and copper as 2+; a file does not say which.
    static let ionCharge: [UInt8: Float] = [
        3: 1, 11: 1, 19: 1, 37: 1, 55: 1,
        12: 2, 20: 2, 38: 2, 56: 2,
        25: 2, 26: 2, 27: 2, 28: 2, 29: 2, 30: 2, 48: 2, 80: 2,
        13: 3,
        9: -1, 17: -1, 35: -1, 53: -1,
    ]
}
