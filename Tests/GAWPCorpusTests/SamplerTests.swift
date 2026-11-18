import Testing
import Foundation
@testable import GAWPCorpus

@Suite("Sampler · splits and leakage")
struct SamplerTests {

    /// A pool with deliberate structure: several sources, overlapping targets,
    /// paraphrases per target, and two families.
    /// The target carries the source index, so distinct sources produce
    /// distinct targets. An earlier version did not, which made every even
    /// source emit byte-identical pairs — the deduplication then correctly
    /// collapsed them to one source and left `valid` empty. The fixture was
    /// degenerate, not the sampler, but a degenerate fixture proves nothing,
    /// so it is worth the comment.
    static func pool() -> [Sampler.Item] {
        var out: [Sampler.Item] = []
        for s in 0..<20 {
            let acc = s % 2 == 0 ? "1ubq" : "2rh1"
            for t in 0..<30 {
                let target = "show chain A of \(acc) as cartoon s\(s)t\(t)"
                for p in 0..<4 {
                    out.append(Sampler.Item(
                        input: "paraphrase \(p) of \(target)",
                        target: target, source: "src\(s)", generator: 1,
                        family: Sampler.family(of: target)))
                }
            }
        }
        return out
    }

    /// THE ROUND 1 BUG, as a regression test.
    ///
    /// Round 1 split by PAIR. Because every target appears under several
    /// paraphrased inputs, that put paraphrases of the SAME target on both
    /// sides: 99.7% of held-out "valid" targets had been trained on, so the
    /// evaluation measured memorisation and reported it as generalisation.
    @Test("valid is target-disjoint, not merely pair-disjoint")
    func validIsTargetDisjoint() {
        let s = Sampler.split(Self.pool(), trainCount: 1000, validCount: 200)
        let trainTargets = Set(s.train.map(\.target))
        #expect(!s.valid.isEmpty)
        for i in s.valid {
            #expect(!trainTargets.contains(i.target),
                    "\(i.target) is in both valid and train")
        }
        // And it really does hold out whole paraphrase groups.
        #expect(Set(s.valid.map(\.target)).count < s.valid.count,
                "valid has no paraphrase groups, so the split proves nothing")
    }

    /// Template-disjoint is NOT target-disjoint, and assuming it was is a
    /// quieter version of the same bug. Two templates can produce the same
    /// target — the G1 redundancy templates do so BY DESIGN, since giving a
    /// vocabulary item a second home means a second template that can say the
    /// same thing. The first run of the real corpus found 330 sealed targets
    /// sitting in train with the sealed SOURCES all clean.
    @Test("sealed is disjoint by target as well as by source")
    func sealedIsDoublyDisjoint() {
        // Two sources that generate identical targets, as redundancy templates do.
        // `srcDuplicate` re-emits targets that src0 also produces, with
        // DIFFERENT inputs — exactly what a G1 redundancy template does.
        var p = Self.pool()
        for t in 0..<30 {
            let target = "show chain A of 1ubq as cartoon s0t\(t)"
            p.append(Sampler.Item(input: "alt phrasing \(t)", target: target,
                                  source: "srcDuplicate", generator: 1,
                                  family: Sampler.family(of: target)))
        }
        let s = Sampler.split(p, trainCount: 1500, validCount: 100)
        let trainTargets = Set(s.train.map { Sampler.targetDigest($0.target) })
        let trainSources = Set(s.train.map(\.source))
        for i in s.sealed {
            #expect(!trainSources.contains(i.source), "source \(i.source) leaked")
            #expect(!trainTargets.contains(Sampler.targetDigest(i.target)),
                    "target \"\(i.target)\" leaked into train")
        }
    }

    /// LLM.md §6: "train kinase/GPCR, test unseen family — ≥95%, proves grammar
    /// learned, not vocabulary." A family split that leaks its accessions is
    /// not a family split, so the check looks for the IDENTIFIERS, not just
    /// the targets.
    @Test("the held-out family leaks no identifier into train")
    func familyHoldout() {
        let s = Sampler.split(Self.pool(), trainCount: 1000,
                              heldOutFamily: "gpcr")
        #expect(!s.heldOutFamily.isEmpty)
        // Everything in the holdout really is that family.
        for i in s.heldOutFamily {
            #expect(Sampler.family(of: i.target) == "gpcr", "\(i.target)")
        }
        // And no GPCR accession appears anywhere in train.
        let gpcrAccessions = Sampler.families.filter { $0.value == "gpcr" }.keys
        for i in s.train {
            for a in gpcrAccessions {
                #expect(!i.target.lowercased().contains(a),
                        "\(a) leaked into train: \(i.target)")
            }
        }
    }

    /// The leakage check must be able to FAIL. A check that passes on a
    /// deliberately broken split is worthless, and this is the one test that
    /// proves the others mean something.
    @Test("the leakage check detects a leak that has been planted")
    func checkCatchesPlantedLeak() {
        var s = Sampler.split(Self.pool(), trainCount: 800, validCount: 100)
        #expect(Sampler.checkLeakage(s).clean)

        // Plant a valid target in train.
        if let v = s.valid.first {
            s.train.append(v)
            let leak = Sampler.checkLeakage(s)
            #expect(!leak.clean, "a planted valid-target leak went undetected")
            #expect(!leak.validTargetsSeenInTrain.isEmpty)
        }
        // Plant a held-out-family identifier in train.
        var s2 = Sampler.split(Self.pool(), trainCount: 800, validCount: 100)
        s2.train.append(Sampler.Item(input: "x", target: "show 2rh1 as cartoon",
                                     source: "planted", generator: 1))
        let leak2 = Sampler.checkLeakage(s2)
        #expect(!leak2.clean, "a planted family leak went undetected")
        #expect(!leak2.familyLeakedIdentifiers.isEmpty)
    }

    /// Uniform sampling of a pool that is nine-tenths one sentence shape gives
    /// a training set that is nine-tenths one sentence shape.
    @Test("sampling is diversity-aware, not uniform")
    func samplingIsStratified() {
        var p: [Sampler.Item] = []
        // One source dominates 50:1.
        for i in 0..<5000 {
            p.append(Sampler.Item(input: "in \(i)", target: "t\(i)",
                                  source: "dominant", generator: 1))
        }
        for s in 0..<10 {
            for i in 0..<100 {
                p.append(Sampler.Item(input: "in \(s)-\(i)", target: "u\(s)-\(i)",
                                      source: "rare\(s)", generator: 1))
            }
        }
        let got = Sampler.sample(p, count: 1100)
        let counts = Dictionary(grouping: got, by: \.source).mapValues(\.count)
        // Every rare source survives into the sample.
        for s in 0..<10 {
            #expect((counts["rare\(s)"] ?? 0) > 50,
                    "rare\(s) got \(counts["rare\(s)"] ?? 0)")
        }
        // And the dominant one does not take the lot.
        #expect((counts["dominant"] ?? 0) < 400,
                "dominant took \(counts["dominant"] ?? 0)")
    }

    /// A split has to be reproducible, or the training set is unauditable and
    /// the leakage check unrepeatable.
    @Test("the same seed gives the same split")
    func reproducible() {
        let a = Sampler.split(Self.pool(), trainCount: 500, validCount: 80, seed: 99)
        let b = Sampler.split(Self.pool(), trainCount: 500, validCount: 80, seed: 99)
        let c = Sampler.split(Self.pool(), trainCount: 500, validCount: 80, seed: 100)
        #expect(!a.train.isEmpty, "an empty train split proves nothing")
        #expect(a.train.map(\.input) == b.train.map(\.input))
        #expect(a.train.map(\.input) != c.train.map(\.input),
                "a different seed gave an identical split")
    }

    /// A validation set larger than the pool can support must be clamped, not
    /// honoured: called with the default 10,000 against ~1,000 trainable pairs,
    /// valid took everything and train came back EMPTY — which makes every
    /// leakage check pass trivially.
    @Test("valid cannot swallow the pool")
    func validIsClamped() {
        let s = Sampler.split(Self.pool(), trainCount: 500, validCount: 1_000_000)
        #expect(!s.train.isEmpty, "valid swallowed the whole pool")
        #expect(s.valid.count < s.train.count + s.valid.count,
                "valid is not a holdout, it is the corpus")
        #expect(Sampler.checkLeakage(s).clean)
    }

    @Test("duplicate pairs are removed before splitting")
    func dedup() {
        var p = Self.pool()
        p += Self.pool()          // every pair twice
        let s = Sampler.split(p, trainCount: 1000, validCount: 100)
        let leak = Sampler.checkLeakage(s)
        #expect(leak.duplicatePairs == 0, "\(leak.duplicatePairs) duplicates survived")
        #expect(leak.clean)
    }

    @Test("families are declared, never inferred from an accession")
    func familiesAreExplicit() {
        #expect(Sampler.family(of: "show 1ubq as cartoon") == "ubiquitin")
        #expect(Sampler.family(of: "show 2rh1 as cartoon") == "gpcr")
        #expect(Sampler.family(of: "show 1atp as cartoon") == "kinase")
        // An accession nobody declared returns nil rather than a guess.
        #expect(Sampler.family(of: "show 9xyz as cartoon") == nil)
        #expect(Sampler.family(of: "show the protein as cartoon") == nil)
    }
}
