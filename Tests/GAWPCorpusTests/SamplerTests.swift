import Testing
import Foundation
import GAWPGrammar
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

@Suite("The template holdout must be stratified by generator")
struct SamplerStratificationTests {

    /// Items spanning four generators, with generator 3 deliberately given FEW
    /// SOURCES for its volume — the shape that broke round 5.
    static func pool() -> [Sampler.Item] {
        var items: [Sampler.Item] = []
        // ① many templates: uniform sampling never empties it.
        for t in 0..<60 {
            for n in 0..<5 {
                items.append(.init(input: "in1-\(t)-\(n)", target: "t1-\(t)-\(n)",
                                   source: "t.tmpl\(t)", generator: 1,
                                   family: "f\(t % 7)"))
            }
        }
        // ② a moderate number of shapes.
        for t in 0..<12 {
            for n in 0..<20 {
                items.append(.init(input: "in2-\(t)-\(n)", target: "t2-\(t)-\(n)",
                                   source: "g.shape\(t)", generator: 2,
                                   family: "f\(t % 5)"))
            }
        }
        // ③ ONE source, high volume — the vulnerable case, and the reason the
        // first version of this test was worthless.
        //
        // I originally gave ③ three sources. With 83 sources in the pool and a
        // 10% share, the chance of a uniform draw taking all three is
        // negligible, so the test PASSED with the bug deliberately
        // reintroduced — which I only discovered by reverting the fix and
        // re-running. A single source makes the draw hit it about a tenth of
        // the time, which is what actually happened in round 5 and what the
        // guard has to detect.
        for n in 0..<600 {
            items.append(.init(input: "in3-\(n)", target: "t3-\(n)",
                               source: "p.pml", generator: 3,
                               family: "f\(n % 3)"))
        }
        for t in 0..<8 {
            for n in 0..<15 {
                items.append(.init(input: "in4-\(t)-\(n)", target: "t4-\(t)-\(n)",
                                   source: "a.amb\(t)", generator: 4,
                                   family: "f\(t % 4)"))
            }
        }
        return items
    }

    /// THE BUG THIS COST A TRAINING ROUND.
    ///
    /// Round 5's shuffle put every generator ③ source in sealed, so the model
    /// trained on ZERO PyMOL-conversion examples and was evaluated on 52,324.
    /// Four gates "regressed", including silent wrong-residue — a hard release
    /// gate — and every failing case was a multi-line `.pml` input. It was not
    /// a regression; the model had never seen the task.
    ///
    /// Swept over many seeds because the original failure was a matter of
    /// luck: one draw in some number of seeds emptied ③, and a single-seed test
    /// would have passed for four rounds exactly as the real sampler did.
    @Test("no generator is ever absent from train")
    func everyGeneratorSurvivesInTrain() {
        let items = Self.pool()
        for seed in UInt64(1)...60 {
            let splits = Sampler.split(items, trainCount: 1200, validCount: 200,
                                        seed: seed)
            let inTrain = Set(splits.train.map(\.generator))
            for g in [1, 2, 3, 4] {
                #expect(inTrain.contains(g),
                        "seed \(seed): generator \(g) is absent from train")
            }
        }
    }

    /// And the holdout must still do its job: sealed has to contain whole
    /// sources that train never saw, or it stops being template-disjoint.
    @Test("sealed is still template-disjoint")
    func sealedStaysDisjoint() {
        let items = Self.pool()
        for seed in UInt64(1)...20 {
            let splits = Sampler.split(items, trainCount: 1200, validCount: 200,
                                        seed: seed)
            #expect(!splits.sealed.isEmpty, "seed \(seed): sealed is empty")
            let trainSources = Set(splits.train.map(\.source))
            let sealedSources = Set(splits.sealed.map(\.source))
            let overlap = trainSources.intersection(sealedSources)
            #expect(overlap.isEmpty,
                    "seed \(seed): \(overlap.count) source(s) in both")
        }
    }

    /// A generator with a single source contributes nothing to sealed rather
    /// than vanishing from train. A template-disjoint split is worth less than
    /// having the modality trained at all.
    @Test("a single-source generator stays wholly in train")
    func singleSourceGeneratorIsNotHeldOut() {
        var items = Self.pool()
        for n in 0..<40 {
            items.append(.init(input: "in5-\(n)", target: "t5-\(n)",
                               source: "s.only", generator: 5, family: "f0"))
        }
        for seed in UInt64(1)...20 {
            let splits = Sampler.split(items, trainCount: 1200, validCount: 200,
                                        seed: seed)
            #expect(splits.train.contains { $0.generator == 5 },
                    "seed \(seed): the single-source generator left train")
            #expect(!splits.sealed.contains { $0.source == "s.only" },
                    "seed \(seed): its only source was held out")
        }
    }
}

@Suite("The jsonl writer's escaping and dedup key")
struct SamplerSerialisationTests {

    /// `escape` is LOAD-BEARING AND WAS UNTESTED. The whole corpus is written
    /// as one JSON object per line, so a bad escape does not fail loudly — it
    /// produces a line the loader either rejects or silently misreads, and
    /// 250,000 lines in nobody is reading them by eye.
    ///
    /// Verified by parsing the result as real JSON rather than by comparing to
    /// an expected string: the question is whether a loader can read it back,
    /// not whether it matches what I thought the escape should be.
    @Test("every escaped string round-trips through a real JSON parser")
    func escapeProducesValidJSON() throws {
        let nasty = [
            #"a "quoted" phrase"#,
            #"back\slash"#,
            #"both \" together"#,
            "a\nnewline",
            "a\ttab",
            "a\rcarriage return",
            "\u{0}\u{1}\u{1f}",            // control characters
            "select residues within 4.5 Å of ATP",   // the Å GAWP uses everywhere
            "°",                            // the degree sign, for angles
            "émigré ünïcode 中文",
            "",
            "\\\"\\\"",
        ]
        for s in nasty {
            let line = "{\"prompt\":\"\(Sampler.escape(s))\"}"
            guard let data = line.data(using: .utf8) else {
                Issue.record("not utf8: \(s.debugDescription)"); continue
            }
            let obj = try JSONSerialization.jsonObject(with: data)
                        as? [String: Any]
            let back = obj?["prompt"] as? String
            let why = "\(s.debugDescription) came back as "
                    + "\(String(describing: back).debugDescription)"
            #expect(back == s, "\(why)")
        }
    }

    /// Å is the case worth naming: it is in distances throughout the grammar,
    /// so an escape that mangled it would corrupt a large fraction of the
    /// corpus rather than an edge case.
    @Test("the angstrom sign survives, unescaped")
    func angstromSurvives() throws {
        let s = "hide water more than 5 Å from the ligand"
        let escaped = Sampler.escape(s)
        #expect(escaped == s, "Å was altered: \(escaped)")
        let line = "{\"t\":\"\(escaped)\"}"
        let obj = try JSONSerialization.jsonObject(
            with: Data(line.utf8)) as? [String: Any]
        #expect(obj?["t"] as? String == s)
    }

    /// A whole written split must parse, line by line. The unit test above
    /// proves the function; this proves the writer that uses it.
    @Test("a written split is valid jsonl throughout")
    func writtenSplitIsValid() throws {
        let items = [
            Sampler.Item(input: #"show "ATP" as sticks"#,
                         target: "show ATP as sticks",
                         source: "t.1", generator: 1, family: "f"),
            Sampler.Item(input: "select within 4.5 Å of ATP\nand colour it",
                         target: "select residues within 4.5 Å of ATP",
                         source: "t.2", generator: 1, family: "f"),
            Sampler.Item(input: "a\\backslash\tand tab",
                         target: "hide water", source: "t.3",
                         generator: 1, family: "f"),
        ]
        let text = Sampler.jsonl(items)
        var parsed = 0
        for line in text.split(separator: "\n") where !line.isEmpty {
            let obj = try JSONSerialization.jsonObject(
                with: Data(line.utf8)) as? [String: Any]
            #expect(obj?["prompt"] != nil, "no prompt in \(line)")
            #expect(obj?["completion"] != nil, "no completion in \(line)")
            parsed += 1
        }
        #expect(parsed == items.count, "\(parsed) of \(items.count) lines")
    }

    /// `pairDigest` is the dedup key the leakage check rests on. If it
    /// collided, duplicates would survive and "duplicate pairs 0" would be a
    /// false reassurance; if it were over-sensitive, the same pair in different
    /// case would count twice.
    @Test("the dedup digest is case-insensitive and context-aware")
    func digestBehaviour() {
        func item(_ input: String, _ target: String,
                  context: [String] = []) -> Sampler.Item {
            Sampler.Item(input: input, target: target, source: "s",
                         generator: 1, context: context, family: "f")
        }
        // Same pair, different case: one pair.
        #expect(Sampler.pairDigest(item("Hide Water", "hide water"))
                == Sampler.pairDigest(item("hide water", "hide water")))
        // Different target: different pair, even with the same input.
        #expect(Sampler.pairDigest(item("hide it", "hide water"))
                != Sampler.pairDigest(item("hide it", "hide the ligand")))
        // CONTEXT IS PART OF THE PAIR: the same utterance after different
        // prior turns is a different training example, and collapsing them
        // would silently drop multi-turn data.
        #expect(Sampler.pairDigest(item("hide it", "hide water",
                                        context: ["show water"]))
                != Sampler.pairDigest(item("hide it", "hide water")))
        // Deterministic.
        #expect(Sampler.pairDigest(item("hide water", "hide water"))
                == Sampler.pairDigest(item("hide water", "hide water")))
    }
}

@Suite("The character budget is the enforcement point for sequence length")
struct CharacterBudgetTests {

    /// WHY A CHARACTER BUDGET AT ALL. Training truncates at 128 tokens, and a
    /// truncated completion is a WRONG LABEL — it teaches the model to stop
    /// mid-statement. Before the budget, 36 of 250,000 examples exceeded 128
    /// tokens (max 136): tiny, but a wrong label is not the kind of thing to
    /// leave in because it is rare, and the alternative — raising the sequence
    /// length by a quarter for 0.014% of the data — costs memory on every
    /// batch.
    ///
    /// Measured on the written corpus after this change: **max exactly 128
    /// tokens, 0 over, across 250,000 examples.** The longest is a PyMOL
    /// script, exactly as the budget's own note predicted.
    @Test("an over-long pair is rejected and a normal one is not")
    func budgetRejectsOverLongPairs() {
        func item(_ n: Int) -> Sampler.Item {
            Sampler.Item(input: String(repeating: "x", count: n),
                         target: "hide water", source: "s",
                         generator: 1, family: "f")
        }
        #expect(Sampler.fits(item(10)), "a short pair was rejected")
        #expect(!Sampler.fits(item(Sampler.characterBudget + 100)),
                "an over-long pair was accepted")
        #expect(Sampler.characterBudget > 0)
    }

    /// AND THE WRITER MUST ACTUALLY APPLY IT. A budget that exists but is not
    /// enforced at the point of writing is decoration — the over-long pair
    /// would land in `train.jsonl` and be truncated by the tokeniser, which is
    /// the failure the budget exists to prevent.
    @Test("the writer drops over-long pairs rather than writing them")
    func writerEnforcesTheBudget() throws {
        let good = Sampler.Item(input: "hide the water",
                                target: "hide water", source: "s",
                                generator: 1, family: "f")
        let huge = Sampler.Item(
            input: String(repeating: "verbose ", count: 200),
            target: "hide water", source: "s", generator: 1, family: "f")

        let text = Sampler.jsonl([good, huge])
        let lines = text.split(separator: "\n").filter { !$0.isEmpty }
        #expect(lines.count == 1,
                "\(lines.count) lines written; the over-long pair was not dropped")
        // And the one that survived is the short one.
        let obj = try JSONSerialization.jsonObject(
            with: Data(lines[0].utf8)) as? [String: Any]
        #expect((obj?["prompt"] as? String)?.contains("hide the water") == true)
    }

    /// The budget has to leave room for the chat template's own tokens, or the
    /// arithmetic is right and the outcome still wrong. ~3.1 chars/token on
    /// this corpus, so 128 tokens ≈ 400 characters and the budget is 360 —
    /// asserted so a later "optimisation" cannot quietly reclaim the margin.
    @Test("the budget leaves headroom for the chat template")
    func budgetHasHeadroom() {
        #expect(Sampler.characterBudget <= 400,
                "\(Sampler.characterBudget) leaves no room for the template")
        #expect(Sampler.characterBudget >= 300,
                "\(Sampler.characterBudget) is tighter than the data needs")
    }
}

@Suite("Template vocabulary coverage · the diversity guard")
struct VocabularyCoverageTests {

    /// `vocabularyCoverage` was untested, and it is the guard that answers
    /// "does generator ① actually exercise the grammar, or only a corner of
    /// it?" A corpus that drills one sentence shape trains one sentence shape,
    /// which is the failure `BENCHMARKS.md` records from the first 400k run:
    /// `residueRange` took nine tenths of it while `waterOfAccession`
    /// contributed three examples.
    @Test("every canonical verb appears in some template")
    func everyVerbIsCovered() {
        let counts = Templates.vocabularyCoverage()
        #expect(!counts.isEmpty)
        var missing: [String] = []
        for verb in Verb.allCases {
            // Multi-word verbs appear as their separate words in a pattern,
            // so check the head word — the question is whether the verb is
            // exercised at all, not how it is tokenised.
            let head = verb.canonical.split(separator: " ")
                .first.map(String.init) ?? verb.canonical
            if counts[head] == nil { missing.append(verb.canonical) }
        }
        #expect(missing.isEmpty,
                "no template exercises \(missing.sorted())")
    }

    /// Punctuation and bare numerals are pattern syntax, not vocabulary.
    /// Counting them made the guard report noise, which is worse than not
    /// having it — a diversity report nobody trusts gets ignored.
    @Test("pattern syntax is not counted as vocabulary")
    func syntaxIsNotVocabulary() {
        let counts = Templates.vocabularyCoverage()
        for noise in ["", ",", ".", ";", ":", "0", "5", "60", "4.5"] {
            #expect(counts[noise] == nil,
                    "\(noise.debugDescription) was counted as a word")
        }
        // And slot placeholders must not leak in as literal words.
        for slot in Slot.allCases {
            #expect(counts["{\(slot.rawValue)}"] == nil,
                    "the \(slot.rawValue) placeholder was counted")
        }
    }

    /// The report must be a real distribution, not a handful of words — if it
    /// collapsed to a few entries the guard would pass while telling us
    /// nothing.
    @Test("coverage spans a real vocabulary, not a corner of it")
    func coverageIsBroad() {
        let counts = Templates.vocabularyCoverage()
        #expect(counts.count > 30,
                "only \(counts.count) distinct words across all templates")
        // Common structural words should be well represented.
        for word in ["show", "the", "as", "in"] {
            #expect((counts[word] ?? 0) > 1,
                    "\(word) appears in \(counts[word] ?? 0) template(s)")
        }
    }
}
