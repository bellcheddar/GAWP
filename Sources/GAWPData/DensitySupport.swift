// Task 4.6 — per-residue real-space correlation → density support.
// `SYMMETRY_MAPS.md` §2.4, `ANNOTATION.md` §7.
//
// §2.4: "Per-residue real-space correlation is computed from map plus model and
// **feeds the density-support annotation layer**. That is what makes
//
//     select residues not well supported by density
//
// work. Maps stop being a separate feature and become **the evidence base for
// model honesty**."
//
// RSCC is the correlation between the observed map and a map calculated from
// the model, over the envelope of one residue's atoms. It is the standard
// measure and it has a standard failure mode worth guarding: computed over too
// few points, or over a region where one map is flat, it produces a confident
// number from nothing. Both are checked rather than assumed.
//
// §2.2 decision 3's discipline applies here too — a threshold that decides
// whether a residue is "well supported" changes which residues a reader
// doubts, so the threshold and its basis travel with the result instead of
// being buried in a comparison.

import Foundation
import simd

public struct ResidueDensitySupport: Sendable, Equatable {
    /// Index into the structure's residue table.
    public let residueIndex: Int
    /// Real-space correlation coefficient, −1…1.
    public let rscc: Float
    /// How many map points the correlation was computed over.
    public let sampleCount: Int
    /// Whether the number is trustworthy at all.
    public let isReliable: Bool

    public init(residueIndex: Int, rscc: Float, sampleCount: Int,
                isReliable: Bool) {
        self.residueIndex = residueIndex
        self.rscc = rscc
        self.sampleCount = sampleCount
        self.isReliable = isReliable
    }
}

public struct DensitySupportCriteria: Sendable, Equatable {
    /// RSCC at or above which a residue counts as well supported.
    ///
    /// 0.8 is the conventional line in validation reports. It is a convention
    /// rather than a fact, which is exactly why it is a named, frozen value
    /// and not a literal in a comparison.
    public var wellSupportedThreshold: Float = 0.8
    /// Radius around each atom the correlation is computed over, in Å.
    public var envelopeRadius: Float = 2.5
    /// Below this many map points the correlation is not reported as reliable.
    ///
    /// A correlation over a handful of points is a confident number computed
    /// from nothing — the standard way RSCC misleads.
    public var minimumSamples: Int = 30

    public init() {}

    /// The frozen record line. `ANNOTATION.md` §7's whole premise is that
    /// trust claims must be auditable, and a threshold nobody can see is not.
    public var describe: String {
        String(format: "RSCC ≥ %.2f over a %.1f Å envelope, ≥%d points",
               wellSupportedThreshold, envelopeRadius, minimumSamples)
    }
}

public enum DensitySupport {

    /// Correlates observed density against a model-calculated map, per residue.
    ///
    /// `calculated` is supplied rather than computed here: generating it needs
    /// scattering factors and an FFT, which belong with the MTZ path, and
    /// taking it as a parameter keeps this function testable with fields whose
    /// correlation is known by construction.
    public static func perResidue(
        structure: Structure,
        observed: (SIMD3<Float>) -> Float?,
        calculated: (SIMD3<Float>) -> Float?,
        criteria: DensitySupportCriteria = DensitySupportCriteria(),
        step: Float = 0.5
    ) -> [ResidueDensitySupport] {
        var out: [ResidueDensitySupport] = []
        out.reserveCapacity(structure.residues.count)

        for (i, residue) in structure.residues.enumerated() {
            var obs: [Float] = []
            var calc: [Float] = []

            // Sample a grid over the residue's envelope. Points are visited
            // once each: overlapping atom envelopes would otherwise weight
            // dense regions twice and quietly bias the correlation.
            var seen = Set<SIMD3<Int32>>()
            for atomIndex in residue.atoms {
                // SoA layout: positions are three parallel arrays.
                let a = structure.atoms
                let centre = SIMD3<Float>(a.x[atomIndex],
                                          a.y[atomIndex],
                                          a.z[atomIndex])
                let r = criteria.envelopeRadius
                var d = -r
                while d <= r {
                    var e = -r
                    while e <= r {
                        var f = -r
                        while f <= r {
                            let p = centre + SIMD3(d, e, f)
                            if simd_length(p - centre) <= r {
                                let q = p / step
                                let key = SIMD3<Int32>(
                                    Int32(q.x.rounded()),
                                    Int32(q.y.rounded()),
                                    Int32(q.z.rounded()))
                                if seen.insert(key).inserted,
                                   let o = observed(p), let c = calculated(p) {
                                    obs.append(o)
                                    calc.append(c)
                                }
                            }
                            f += step
                        }
                        e += step
                    }
                    d += step
                }
            }

            let n = obs.count
            let rscc = correlation(obs, calc)
            // A correlation is unreliable when it rests on too few points, or
            // when either map is flat over the envelope — a flat map has no
            // variance to correlate and the formula returns 0, which would
            // otherwise read as "badly supported" rather than "unmeasurable".
            let reliable = n >= criteria.minimumSamples && rscc != nil
            out.append(ResidueDensitySupport(
                residueIndex: i, rscc: rscc ?? 0, sampleCount: n,
                isReliable: reliable))
        }
        return out
    }

    /// Pearson correlation, or nil when either series has no variance.
    ///
    /// Returning nil rather than 0 is the point: zero correlation and
    /// undefined correlation mean different things, and collapsing them would
    /// mark an unmeasurable residue as unsupported.
    static func correlation(_ a: [Float], _ b: [Float]) -> Float? {
        guard a.count == b.count, a.count > 1 else { return nil }
        let n = Float(a.count)
        let ma = a.reduce(0, +) / n
        let mb = b.reduce(0, +) / n
        var cov: Float = 0, va: Float = 0, vb: Float = 0
        for i in 0..<a.count {
            let da = a[i] - ma, db = b[i] - mb
            cov += da * db
            va += da * da
            vb += db * db
        }
        guard va > 1e-12, vb > 1e-12 else { return nil }
        return cov / (va * vb).squareRoot()
    }

    /// The flag `ANNOTATION.md` §7 and `SYMMETRY_MAPS.md` §2.4 expose as
    /// `well supported by density`.
    ///
    /// An UNRELIABLE measurement is not "well supported" and not "badly
    /// supported" either — it is unknown, and the selection says so rather
    /// than guessing. Folding unknown into either answer is how a model-honesty
    /// layer starts telling comfortable lies.
    public static func wellSupported(_ s: ResidueDensitySupport,
                                     _ criteria: DensitySupportCriteria)
        -> Bool? {
        guard s.isReliable else { return nil }
        return s.rscc >= criteria.wellSupportedThreshold
    }
}
