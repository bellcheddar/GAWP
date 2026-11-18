import Testing
import Foundation
import simd
@testable import GAWPData

@Suite("Density support · SYMMETRY_MAPS.md §2.4 · ANNOTATION.md §7")
struct DensitySupportTests {

    static func fixtureURL(_ rel: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif").appendingPathComponent(rel)
    }

    static func ubiquitin() throws -> Structure {
        try MMCIFReader().read(contentsOf: fixtureURL("1ubq.cif"))
    }

    /// Correlation returns NIL, not zero, when a series has no variance.
    ///
    /// The distinction is the whole reliability story: zero correlation and
    /// undefined correlation mean different things, and collapsing them would
    /// mark an UNMEASURABLE residue as unsupported — a model-honesty layer
    /// telling a comfortable lie.
    @Test("a flat series gives no correlation rather than zero")
    func flatSeriesIsUndefined() {
        #expect(DensitySupport.correlation([1, 1, 1, 1], [1, 2, 3, 4]) == nil)
        #expect(DensitySupport.correlation([1, 2, 3, 4], [5, 5, 5, 5]) == nil)
        #expect(DensitySupport.correlation([1], [1]) == nil)
        #expect(DensitySupport.correlation([], []) == nil)
    }

    @Test("correlation is right on series whose answer is known")
    func correlationIsCorrect() throws {
        // Identical: +1.
        let same = try #require(DensitySupport.correlation([1, 2, 3, 4],
                                                          [1, 2, 3, 4]))
        #expect(abs(same - 1) < 1e-5)
        // Exactly inverted: −1.
        let inverse = try #require(DensitySupport.correlation([1, 2, 3, 4],
                                                             [4, 3, 2, 1]))
        #expect(abs(inverse + 1) < 1e-5)
        // A positive scaling is still +1 — correlation ignores scale, which is
        // why it is the right measure for maps on different absolute scales.
        let scaled = try #require(DensitySupport.correlation([1, 2, 3, 4],
                                                             [10, 20, 30, 40]))
        #expect(abs(scaled - 1) < 1e-5)
    }

    /// A map that matches the model gives high RSCC; one that does not gives
    /// low. Built so the answer is known by construction rather than inherited
    /// from a fixture nobody can see into.
    @Test("a matching map scores high and a mismatched map scores low")
    func rsccTracksAgreement() throws {
        let s = try Self.ubiquitin()
        let a = s.atoms
        // A model map: a sum of Gaussians at the real atom positions.
        func model(_ p: SIMD3<Float>) -> Float? {
            var acc: Float = 0
            for i in 0..<min(a.x.count, 400) {
                let d = simd_length(p - SIMD3(a.x[i], a.y[i], a.z[i]))
                if d < 4 { acc += expf(-d * d / 2) }
            }
            return acc
        }
        // A wrong map: the same field shifted well off the model.
        func shifted(_ p: SIMD3<Float>) -> Float? {
            model(p + SIMD3(6, 6, 6))
        }

        var crit = DensitySupportCriteria()
        crit.envelopeRadius = 2.0
        let agreeing = DensitySupport.perResidue(
            structure: s, observed: model, calculated: model,
            criteria: crit, step: 0.7)
        let reliableAgreeing = agreeing.filter(\.isReliable)
        #expect(!reliableAgreeing.isEmpty, "nothing was measurable")
        // A map correlated with itself is +1 everywhere.
        for r in reliableAgreeing.prefix(12) {
            #expect(r.rscc > 0.99, "self-correlation was \(r.rscc)")
        }

        let disagreeing = DensitySupport.perResidue(
            structure: s, observed: shifted, calculated: model,
            criteria: crit, step: 0.7)
        let reliableDisagreeing = disagreeing.filter(\.isReliable)
        #expect(!reliableDisagreeing.isEmpty)
        let meanWrong = reliableDisagreeing.map(\.rscc).reduce(0, +)
                      / Float(reliableDisagreeing.count)
        let meanRight = reliableAgreeing.map(\.rscc).reduce(0, +)
                      / Float(reliableAgreeing.count)
        #expect(meanWrong < meanRight - 0.3,
                "a shifted map scored \(meanWrong) against \(meanRight)")
    }

    /// RSCC's standard failure mode: a confident number from too few points.
    @Test("too few points is reported as unreliable, not as a low score")
    func tooFewPointsIsUnreliable() throws {
        let s = try Self.ubiquitin()
        var crit = DensitySupportCriteria()
        crit.minimumSamples = 10_000      // unreachable on purpose
        let support = DensitySupport.perResidue(
            structure: s,
            observed: { _ in 1 }, calculated: { _ in 2 },
            criteria: crit, step: 1.0)
        #expect(!support.isEmpty)
        #expect(support.allSatisfy { !$0.isReliable },
                "an unreachable sample floor still produced reliable numbers")
        // And unreliable is UNKNOWN, not "badly supported".
        for r in support.prefix(5) {
            #expect(DensitySupport.wellSupported(r, crit) == nil)
        }
    }

    /// `ANNOTATION.md` §7's premise is that trust claims must be auditable, so
    /// the threshold and its basis travel with the result. A threshold nobody
    /// can see decides which residues a reader doubts.
    @Test("the criteria state themselves for the frozen record")
    func criteriaAreStateable() {
        let c = DensitySupportCriteria()
        #expect(c.wellSupportedThreshold == 0.8,
                "0.8 is the conventional validation-report line")
        let line = c.describe
        #expect(line.contains("0.80"), "\(line)")
        #expect(line.contains("Å"))
        #expect(line.contains("points"))
    }

    /// The flag has THREE outcomes, not two. Folding unknown into either
    /// answer is how a model-honesty layer starts telling comfortable lies.
    @Test("well-supported is true, false, or unknown")
    func threeOutcomes() {
        let c = DensitySupportCriteria()
        let good = ResidueDensitySupport(residueIndex: 0, rscc: 0.95,
                                         sampleCount: 500, isReliable: true)
        let bad = ResidueDensitySupport(residueIndex: 1, rscc: 0.42,
                                        sampleCount: 500, isReliable: true)
        let unknown = ResidueDensitySupport(residueIndex: 2, rscc: 0.0,
                                            sampleCount: 3, isReliable: false)
        #expect(DensitySupport.wellSupported(good, c) == true)
        #expect(DensitySupport.wellSupported(bad, c) == false)
        #expect(DensitySupport.wellSupported(unknown, c) == nil)
    }

    /// Overlapping atom envelopes must not weight dense regions twice — that
    /// would quietly bias the correlation toward whatever the backbone does.
    @Test("each map point is counted once per residue")
    func pointsAreNotDoubleCounted() throws {
        let s = try Self.ubiquitin()
        var crit = DensitySupportCriteria()
        crit.envelopeRadius = 3.0        // large, so envelopes overlap heavily
        crit.minimumSamples = 1
        let support = DensitySupport.perResidue(
            structure: s, observed: { _ in 1.0 }, calculated: { p in p.x },
            criteria: crit, step: 1.0)
        let first = try #require(support.first)
        // A 3 Å sphere on a 1 Å grid holds about 113 points. One residue's
        // handful of atoms, de-duplicated, must come to far less than the
        // naive per-atom total.
        let residue = s.residues[0]
        let naive = residue.atoms.count * 113
        let why = "\(first.sampleCount) points for \(residue.atoms.count) "
                + "atoms suggests overlapping envelopes were counted twice"
        #expect(first.sampleCount < naive, "\(why)")
    }
}
