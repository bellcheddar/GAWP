// RMSF.swift — root-mean-square fluctuation across models.
//
// `colour by RMSF` refused with "needs a trajectory — GAWP can load one
// (`load model.pdb with run.xtc`), but v1 computes no per-residue
// fluctuation from it". True of a trajectory, and it missed the case already
// in the repository: **`Structure.modelNumbers` is documented as "many for
// NMR ensembles and for a trajectory read as models"**, and
// `fixtures/cif/1d3z.cif` is the ten-model solution-NMR ensemble of
// ubiquitin.
//
// An ensemble IS the sampled conformational distribution. RMSF over its
// models is the same quantity a trajectory gives, computed from a file that
// has been committed since Phase 1 and needed no reader at all.

import Foundation
import simd

public enum RMSF {

    public struct Result: Sendable {
        /// Å, one per residue. `nil` where a residue appears in fewer than
        /// two models — a fluctuation needs something to fluctuate between.
        public let perResidue: [Float?]
        public let modelCount: Int
        /// Residues that could be measured.
        public let measured: Int

        public var range: (min: Float, max: Float)? {
            let v = perResidue.compactMap { $0 }
            guard let lo = v.min(), let hi = v.max() else { return nil }
            return (lo, hi)
        }
    }

    /// Per-residue RMSF over a structure's models.
    ///
    /// Each residue's fluctuation is the RMS distance of its CA (or, lacking
    /// one, its centroid) from that position's mean across models. CA rather
    /// than all atoms, because a sidechain rotamer flip would otherwise
    /// swamp the backbone motion a B-factor-like figure is read for — and
    /// because that is what every RMSF plot in the literature shows.
    ///
    /// **Not superposed here.** An ensemble as deposited is already in a
    /// common frame; superposing would silently change the numbers, and a
    /// figure whose scale depends on an alignment GAWP chose without being
    /// asked is §4 rule ③'s problem exactly.
    public static func perResidue(_ s: Structure) -> Result? {
        let models = s.modelNumbers
        guard models.count >= 2 else { return nil }

        // GROUPED ACROSS MODELS BY RESIDUE IDENTITY, not by residue index.
        //
        // The reader gives each model its OWN residue entries: 1D3Z reports
        // 760 residues and ten chains all labelled A, for 76 residues in ten
        // models. So a residue entry belongs to exactly one model, and my
        // first version — one dictionary per residue INDEX — found a single
        // position in each and returned nil for the whole ensemble.
        //
        // Identity is (auth chain, auth sequence number, insertion code).
        // The compID is deliberately NOT part of the key: an ensemble with a
        // modelled mutation at one position would otherwise split into two
        // half-populated groups and silently drop both.
        struct Key: Hashable {
            let chain: String
            let seq: Int?
            let ins: String?
        }
        var keyOf = [Key](); keyOf.reserveCapacity(s.residues.count)
        var groupOf = [Int](repeating: -1, count: s.residues.count)
        var indexForKey: [Key: Int] = [:]
        for (ri, r) in s.residues.enumerated() {
            // `authAsymID` lives on the CHAIN, not the residue — the
            // residue carries only `chainIndex`.
            let chain = r.chainIndex >= 0 && r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            let k = Key(chain: chain, seq: r.authSeqID, ins: r.insCode)
            if let g = indexForKey[k] {
                groupOf[ri] = g
            } else {
                let g = keyOf.count
                indexForKey[k] = g
                keyOf.append(k)
                groupOf[ri] = g
            }
        }

        // group → model → position
        var byResidue = [[Int32: SIMD3<Float>]](
            repeating: [:], count: keyOf.count)
        let caID = s.atomNames.firstIndex(of: "CA").map { Int32($0) }

        var sumsFor = [[Int32: (SIMD3<Float>, Int)]](
            repeating: [:], count: keyOf.count)
        for (ri, r) in s.residues.enumerated() {
            let g = groupOf[ri]
            var sums = sumsFor[g]
            for a in r.atoms where a < s.atomCount {
                let m = s.atoms.modelNumber[a]
                let p = SIMD3<Float>(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                if let caID, s.atoms.nameID[a] == caID {
                    // A CA is definitive: it replaces any centroid built so
                    // far for this model rather than being averaged into it.
                    sums[m] = (p, -1)
                } else if sums[m]?.1 != -1 {
                    let cur = sums[m] ?? (SIMD3<Float>(repeating: 0), 0)
                    sums[m] = (cur.0 + p, cur.1 + 1)
                }
            }
            sumsFor[g] = sums
        }
        for (g, sums) in sumsFor.enumerated() {
            for (m, acc) in sums {
                byResidue[g][m] = acc.1 == -1 ? acc.0
                    : (acc.1 > 0 ? acc.0 / Float(acc.1) : acc.0)
            }
        }

        // Returned per RESIDUE ENTRY, so a caller can index it the way it
        // indexes `s.residues` — every entry of a group carries its group's
        // value, which is what a per-atom colour ramp needs.
        var byGroup = [Float?](repeating: nil, count: keyOf.count)
        var measured = 0
        for (ri, positions) in byResidue.enumerated() {
            guard positions.count >= 2 else { continue }
            var mean = SIMD3<Float>(repeating: 0)
            for p in positions.values { mean += p }
            mean /= Float(positions.count)
            var sq: Float = 0
            for p in positions.values {
                let d = p - mean
                sq += simd_dot(d, d)
            }
            byGroup[ri] = (sq / Float(positions.count)).squareRoot()
            measured += 1
        }
        guard measured > 0 else { return nil }
        var out = [Float?](repeating: nil, count: s.residues.count)
        for (ri, g) in groupOf.enumerated() where g >= 0 {
            out[ri] = byGroup[g]
        }
        return Result(perResidue: out, modelCount: models.count,
                      measured: measured)
    }
}
