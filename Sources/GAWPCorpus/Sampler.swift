// Task 3.6 — the sampler, the splits, and the leakage check.
//
// THIS IS THE TASK ROUND 1 GOT WRONG, and it is worth stating the failure
// precisely because the fix is structural rather than a matter of care.
//
// Round 1 split the corpus BY PAIR. Because every target appears under several
// paraphrased inputs, splitting by pair put paraphrases of the SAME target on
// both sides: 99.7% of held-out "valid" targets had been trained on. The
// evaluation was therefore measuring memorisation and reporting it as
// generalisation, and it looked excellent right up to the point where it meant
// nothing.
//
// The fix is three splits with three different disjointness guarantees, each
// answering a different question:
//
//   train          what the model sees.
//   valid          TARGET-disjoint. Answers "can it produce a canonical
//                  statement it has never been trained to produce?" — the
//                  paraphrase question.
//   sealed         TEMPLATE-disjoint. Answers "has it learned the grammar, or
//                  only the sentence shapes?" No target in it comes from any
//                  template that contributed to train.
//   heldOutFamily  STRUCTURE-FAMILY-disjoint. LLM.md §6: "train kinase/GPCR,
//                  test unseen family — ≥95%, proves grammar learned, not
//                  vocabulary." Every identifier in it belongs to a protein
//                  family absent from train.
//
// A split that is merely shuffled differently is not a split. Each guarantee is
// asserted by digest after the fact, not assumed from the construction.

import Foundation
import CryptoKit
import GAWPGrammar

public struct Sampler {

    /// One example, whatever generator produced it.
    public struct Item: Sendable, Hashable {
        public let input: String
        public let target: String
        /// Template or shape id, which the template-disjoint split needs.
        public let source: String
        /// Which generator: 1 templates, 2 grounded, 3 pymol, 4 ambiguity.
        public let generator: Int
        public let kind: PairKind
        public let context: [String]
        /// The protein family this example's identifiers belong to, if any.
        public let family: String?

        public init(input: String, target: String, source: String,
                    generator: Int, kind: PairKind = .answer,
                    context: [String] = [], family: String? = nil) {
            self.input = input
            self.target = target
            self.source = source
            self.generator = generator
            self.kind = kind
            self.context = context
            self.family = family
        }
    }

    public struct Splits: Sendable {
        public var train: [Item] = []
        public var valid: [Item] = []
        public var sealed: [Item] = []
        public var heldOutFamily: [Item] = []
    }

    /// Fixture accession → protein family, for the held-out-family split.
    /// Deliberately explicit: inferring family from an accession is exactly the
    /// kind of guess BUILD.md R2 forbids.
    public static let families: [String: String] = [
        "1ubq": "ubiquitin", "1ubi": "ubiquitin",
        "1crn": "plant-defensin",
        "2rh1": "gpcr",
        // Accessions used as literals by generators ① and ③.
        "3eml": "gpcr", "1hhp": "retroviral-protease", "4hhb": "globin",
        "1ake": "kinase", "2lyz": "lysozyme", "6lu7": "viral-protease",
        "1atp": "kinase",
    ]

    public static func family(of target: String) -> String? {
        let words = target.lowercased().split(separator: " ").map(String.init)
        for w in words {
            let clean = w.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:"))
            if let f = families[clean] { return f }
        }
        return nil
    }

    // MARK: digests

    /// A stable digest of the LABEL, which is what must not cross splits.
    public static func targetDigest(_ s: String) -> String {
        let norm = s.lowercased().split(separator: " ").joined(separator: " ")
        return SHA256.hash(data: Data(norm.utf8))
            .compactMap { String(format: "%02x", $0) }.joined()
    }

    public static func pairDigest(_ i: Item) -> String {
        let norm = (i.context + [i.input, i.target])
            .joined(separator: "\u{1}").lowercased()
        return SHA256.hash(data: Data(norm.utf8))
            .compactMap { String(format: "%02x", $0) }.joined()
    }

    // MARK: sampling

    /// Diversity-aware, NOT uniform.
    ///
    /// Uniform sampling of a pool that is nine-tenths one sentence shape
    /// produces a training set that is nine-tenths one sentence shape. The
    /// quota below is per SOURCE (template or shape), so a template with 10^5
    /// available targets and one with three both contribute, and the rare
    /// shapes survive into training — which is the same concern the G1 guard
    /// addresses at the vocabulary level.
    public static func sample(_ pool: [Item], count: Int,
                              seed: UInt64 = 20_261_118) -> [Item] {
        var rng = SeededRNG(seed: seed)
        var bySource: [String: [Item]] = [:]
        for i in pool { bySource[i.source, default: []].append(i) }

        var out: [Item] = []
        var exhausted = Set<String>()
        var cursors: [String: Int] = [:]
        // Shuffle within each source once, so the quota takes a random subset
        // rather than whatever order generation happened to produce.
        //
        // In SORTED key order, not `bySource.keys` order. Swift randomises a
        // Dictionary's iteration order per process, so shuffling in key order
        // consumed the seeded generator in a different sequence on every run
        // and the SAME seed produced different splits — which would have made
        // the training set unauditable and the leakage check unrepeatable,
        // while looking perfectly reproducible in any single session.
        let sources = bySource.keys.sorted()
        for k in sources { bySource[k]!.shuffle(using: &rng) }

        // Round-robin one at a time: every source contributes its first example
        // before any source contributes its second.
        while out.count < count, exhausted.count < sources.count {
            for s in sources where !exhausted.contains(s) {
                let c = cursors[s] ?? 0
                guard c < bySource[s]!.count else {
                    exhausted.insert(s)
                    continue
                }
                out.append(bySource[s]![c])
                cursors[s] = c + 1
                if out.count >= count { break }
            }
        }
        return out
    }

    /// Builds the splits with the three disjointness guarantees.
    ///
    /// Order matters: the family and template holdouts are carved out FIRST,
    /// because a target removed afterwards would already have leaked.
    public static func split(_ pool: [Item], trainCount: Int,
                             validCount: Int = 10_000,
                             sealedTemplateShare: Double = 0.1,
                             heldOutFamily family: String = "gpcr",
                             seed: UInt64 = 20_261_118) -> Splits {
        var rng = SeededRNG(seed: seed)
        var out = Splits()

        // Dedup first. Four generators over one grammar produce the same pair
        // by different routes — the first run counted 8,986 duplicates across
        // splits — and a duplicate that lands on both sides of a boundary is a
        // leak however the boundary was drawn.
        var deduped: [Item] = []
        var seenPairs = Set<String>()
        for i in pool where seenPairs.insert(pairDigest(i)).inserted {
            deduped.append(i)
        }
        let pool = deduped

        // ① Family holdout. Everything naming the held-out family leaves the
        // pool entirely, including generator ①'s literal uses of its
        // accessions — otherwise "unseen family" is only unseen in ② .
        var remaining: [Item] = []
        for i in pool {
            if (i.family ?? Self.family(of: i.target)) == family {
                out.heldOutFamily.append(i)
            } else {
                remaining.append(i)
            }
        }

        // ② Template holdout, by SOURCE — STRATIFIED BY GENERATOR.
        //
        // Whole sources go to sealed, so no sentence shape in it was ever
        // trained on. But the share must be taken WITHIN each generator, not
        // across all sources at once.
        //
        // THE BUG THIS FIXES COST A WHOLE TRAINING ROUND. Drawing 10% of
        // sources uniformly, round 5's shuffle put every generator ③ source in
        // sealed — so the model trained on ZERO PyMOL-conversion examples and
        // was then evaluated on 52,324 of them. Four gates "regressed",
        // including silent wrong-residue, which is a hard release gate; every
        // failing case was a multi-line `.pml` input. It was not a regression.
        // The model had never seen the task.
        //
        // Generator ③ was vulnerable because it contributes FEW SOURCE IDS for
        // its volume: one unlucky draw removes the entire generator. ① has
        // hundreds of templates, so uniform sampling never empties it, which is
        // exactly why the flaw stayed hidden for four rounds.
        //
        // The holdout is meant to test generalisation to unseen PHRASINGS.
        // Holding out a whole generator holds out an entire INPUT MODALITY,
        // which is not a generalisation test — it is an untrained task, and it
        // makes the resulting numbers uninterpretable rather than merely bad.
        var sealedSources = Set<String>()
        let byGenerator = Dictionary(grouping: remaining, by: \.generator)
        for generator in byGenerator.keys.sorted() {
            let items = byGenerator[generator] ?? []
            let gSources = Set(items.map(\.source)).sorted()
            guard gSources.count >= 2 else {
                // A generator with a single source cannot give one up without
                // vanishing from train. It contributes nothing to sealed, and
                // that is the right trade: a template-disjoint split is worth
                // less than having the modality trained at all.
                continue
            }
            var shuffled = gSources
            shuffled.shuffle(using: &rng)
            let take = max(1, Int(Double(gSources.count) * sealedTemplateShare))
            // Never take them all, whatever the share is set to.
            sealedSources.formUnion(shuffled.prefix(min(take, gSources.count - 1)))
        }

        var trainable: [Item] = []
        for i in remaining {
            if sealedSources.contains(i.source) {
                out.sealed.append(i)
            } else {
                trainable.append(i)
            }
        }

        // TEMPLATE-disjoint is NOT target-disjoint, and assuming it was is a
        // quieter version of the Round 1 bug. Two templates can produce the
        // same target — the redundancy templates added for the G1 guard do so
        // by design, since giving a vocabulary item a second home means a
        // second template that can say the same thing. So holding out a
        // template does not hold out its targets, and the first run of this
        // check found 330 sealed targets sitting in train with the sealed
        // SOURCES all clean.
        //
        // Sealed is the stricter test, so the overlap is removed from the
        // TRAINABLE pool rather than from sealed.
        let sealedTargets = Set(out.sealed.map { targetDigest($0.target) })
        trainable = trainable.filter {
            !sealedTargets.contains(targetDigest($0.target))
        }

        // ③ Target holdout for valid. By TARGET, never by pair — this is the
        // Round 1 bug. Every paraphrase of a held-out target is held out with
        // it, so a valid target has genuinely never been a training label.
        var byTarget: [String: [Item]] = [:]
        for i in trainable { byTarget[i.target, default: []].append(i) }
        var targets = byTarget.keys.sorted()
        targets.shuffle(using: &rng)

        // Cap the holdout so it cannot swallow the pool. Called with the
        // default 10,000 against a pool of about 1,000, valid took everything
        // and train came back EMPTY — and an empty train split makes every
        // leakage check trivially pass, which is the worst possible way to
        // fail. A validation set larger than a fifth of what is trainable is a
        // misconfiguration, so it is clamped rather than honoured.
        let cap = max(1, trainable.count / 5)
        let wanted = min(validCount, cap)
        var validTargets = Set<String>()
        var n = 0
        for t in targets {
            if n >= wanted { break }
            validTargets.insert(t)
            n += byTarget[t]!.count
        }
        var trainPool: [Item] = []
        for i in trainable {
            if validTargets.contains(i.target) {
                out.valid.append(i)
            } else {
                trainPool.append(i)
            }
        }

        out.train = sample(trainPool, count: trainCount, seed: seed)
        return out
    }

    // MARK: the leakage check

    public struct Leakage: Sendable {
        public var trainTargets = 0
        public var validTargetsSeenInTrain: [String] = []
        public var sealedTargetsSeenInTrain: [String] = []
        public var familyTargetsSeenInTrain: [String] = []
        public var sealedSourcesSeenInTrain: [String] = []
        public var duplicatePairs = 0
        public var familyLeakedIdentifiers: [String] = []

        public var clean: Bool {
            validTargetsSeenInTrain.isEmpty
                && sealedTargetsSeenInTrain.isEmpty
                && familyTargetsSeenInTrain.isEmpty
                && sealedSourcesSeenInTrain.isEmpty
                && familyLeakedIdentifiers.isEmpty
        }

        public var text: String {
            var l: [String] = []
            l.append("train targets \(trainTargets)  duplicate pairs \(duplicatePairs)")
            func report(_ label: String, _ xs: [String]) {
                if xs.isEmpty {
                    l.append("  \(label): clean")
                } else {
                    l.append("  \(label): \(xs.count) LEAKED — "
                             + xs.prefix(5).joined(separator: " | "))
                }
            }
            report("valid targets in train", validTargetsSeenInTrain)
            report("sealed targets in train", sealedTargetsSeenInTrain)
            report("family targets in train", familyTargetsSeenInTrain)
            report("sealed sources in train", sealedSourcesSeenInTrain)
            report("family identifiers in train", familyLeakedIdentifiers)
            l.append(clean ? "LEAKAGE CHECK: clean" : "LEAKAGE CHECK: FAILED")
            return l.joined(separator: "\n")
        }
    }

    /// Checks the guarantees by DIGEST rather than trusting the construction.
    /// Round 1's splits were built by code that looked right.
    public static func checkLeakage(_ s: Splits,
                                    heldOutFamily family: String = "gpcr")
        -> Leakage {
        var out = Leakage()
        let trainTargets = Set(s.train.map { targetDigest($0.target) })
        let trainSources = Set(s.train.map(\.source))
        out.trainTargets = trainTargets.count

        for i in s.valid where trainTargets.contains(targetDigest(i.target)) {
            out.validTargetsSeenInTrain.append(i.target)
        }
        for i in s.sealed where trainTargets.contains(targetDigest(i.target)) {
            out.sealedTargetsSeenInTrain.append(i.target)
        }
        for i in s.heldOutFamily where trainTargets.contains(targetDigest(i.target)) {
            out.familyTargetsSeenInTrain.append(i.target)
        }
        for i in s.sealed where trainSources.contains(i.source) {
            out.sealedSourcesSeenInTrain.append(i.source)
        }
        // No identifier belonging to the held-out family may appear anywhere in
        // train — a family split that leaks its accessions is not a family
        // split.
        let bad = Set(families.filter { $0.value == family }.keys)
        for i in s.train {
            for w in i.target.lowercased().split(separator: " ") {
                let clean = String(w).trimmingCharacters(
                    in: CharacterSet(charactersIn: ",.;:"))
                if bad.contains(clean) {
                    out.familyLeakedIdentifiers.append(i.target)
                    break
                }
            }
        }
        var seen = Set<String>()
        for i in s.train + s.valid + s.sealed + s.heldOutFamily {
            if !seen.insert(pairDigest(i)).inserted { out.duplicatePairs += 1 }
        }
        out.validTargetsSeenInTrain = Array(Set(out.validTargetsSeenInTrain))
        out.sealedTargetsSeenInTrain = Array(Set(out.sealedTargetsSeenInTrain))
        out.familyTargetsSeenInTrain = Array(Set(out.familyTargetsSeenInTrain))
        out.sealedSourcesSeenInTrain = Array(Set(out.sealedSourcesSeenInTrain))
        out.familyLeakedIdentifiers = Array(Set(out.familyLeakedIdentifiers))
        return out
    }

    // MARK: export

    /// The output channel marker.
    ///
    /// A `.answer` completion is a script; `.ask` and `.refuse` completions are
    /// prose. The tests assert that the prose does not PARSE as GAWP, which
    /// makes the channels distinguishable but only by attempting a parse and
    /// seeing it fail — inference by exception. An explicit prefix makes the
    /// channel a fact about the token stream instead, so the command layer can
    /// route the output before trying to run it, and constrained decoding can
    /// be switched on or off on the first token rather than retroactively.
    ///
    /// `ask` and `refuse` are not grammar verbs, so a marked completion still
    /// cannot be mistaken for a statement.
    public static func completion(for i: Item) -> String {
        switch i.kind {
        case .answer: return i.target
        case .ask:    return "ask: " + i.target
        case .refuse: return "refuse: " + i.target
        }
    }

    /// The prompt, with any preceding turns included. Multi-turn context is
    /// part of the prompt because the last-result register lives in the PARSER
    /// (GRAMMAR.md §5.3) — the model needs to know a previous statement exists
    /// so it emits a pronoun, but it must never resolve it.
    public static func prompt(for i: Item) -> String {
        i.context.isEmpty
            ? i.input
            : i.context.joined(separator: "\n") + "\n" + i.input
    }

    /// A conservative character budget standing in for the 128-token sequence
    /// limit.
    ///
    /// mlx-lm TRUNCATES anything longer and only warns, and a truncated
    /// completion is a wrong label — it teaches the model to stop mid-statement.
    /// Measured on the real corpus, 36 of 250,000 examples exceeded 128 tokens
    /// (max 136), all of them the longest PyMOL scripts. Tiny, but a wrong
    /// label is not the kind of thing to leave in because it is rare, and the
    /// alternative — raising the sequence length by a quarter for 0.014% of the
    /// data — costs memory on every batch.
    ///
    /// ~3.1 chars/token on this corpus, so 128 tokens ≈ 400 characters; 360 is
    /// the budget, leaving room for the chat template's own tokens.
    public static let characterBudget = 360

    public static func fits(_ i: Item) -> Bool {
        prompt(for: i).count + completion(for: i).count <= characterBudget
    }

    /// mlx-lm `CompletionsDataset` format: one JSON object per line with
    /// `prompt` and `completion`.
    public static func jsonl(_ items: [Item]) -> String {
        var out = ""
        out.reserveCapacity(items.count * 128)
        for i in items where fits(i) {
            let p = escape(prompt(for: i))
            let c = escape(completion(for: i))
            out += "{\"prompt\": \"" + p + "\", \"completion\": \"" + c + "\"}\n"
        }
        return out
    }

    public static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count + 8)
        for ch in s.unicodeScalars {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if ch.value < 0x20 {
                    out += String(format: "\\u%04x", ch.value)
                } else {
                    out.unicodeScalars.append(ch)
                }
            }
        }
        return out
    }

    public static func describe(_ s: Splits) -> String {
        [("train", s.train), ("valid", s.valid), ("sealed", s.sealed),
         ("heldOutFamily", s.heldOutFamily)]
            .map { describeOne(name: $0.0, items: $0.1) }
            .joined(separator: "\n")
    }

    /// Split out of `describe` because the single chained expression was too
    /// much for the type checker — this one really was the blowup I wrongly
    /// blamed for a build hang earlier in Phase 3.
    private static func describeOne(name: String, items: [Item]) -> String {
        let marks = ["①", "②", "③", "④"]
        var genCounts: [Int: Int] = [:]
        var kindCounts: [String: Int] = [:]
        var targets = Set<String>()
        var sources = Set<String>()
        for i in items {
            genCounts[i.generator, default: 0] += 1
            kindCounts[i.kind.rawValue, default: 0] += 1
            targets.insert(i.target)
            sources.insert(i.source)
        }
        let gens: String = genCounts.keys.sorted().map { g -> String in
            let mark = (g >= 1 && g <= 4) ? marks[g - 1] : String(g)
            return mark + ":" + String(genCounts[g] ?? 0)
        }.joined(separator: " ")
        let kinds: String = kindCounts.keys.sorted().map { k -> String in
            k + ":" + String(kindCounts[k] ?? 0)
        }.joined(separator: " ")
        let label = name.padding(toLength: 14, withPad: " ", startingAt: 0)
        return label + String(items.count) + " pairs  "
             + String(targets.count) + " targets  "
             + String(sources.count) + " sources  [" + gens + "]  " + kinds
    }
}

/// A seeded generator, so a split is reproducible. `SystemRandomNumberGenerator`
/// would make the leakage check unrepeatable and the training set unauditable.
public struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    public mutating func next() -> UInt64 {
        // splitmix64
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
