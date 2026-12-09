// Task 3.8 — the evaluation harness. All seven gates from `LLM.md` §6.
//
// | Gate | Threshold |
// |---|---|
// | Grammar validity | 100% |
// | Exact match, canonical, in-distribution | ≥99% |
// | Execution equivalence | ≥99.5% |
// | Held-out family | ≥95% |
// | **Silent wrong-residue rate** | **0%, non-negotiable** |
// | Ambiguity calibration (ask-rate) | ≥90% |
// | Adversarial | ≥95% |
//
// Two of these are easy to compute WRONG in a way that flatters the model, and
// both mistakes were made by Round 1's harness:
//
// EXECUTION EQUIVALENCE is not string similarity. `select residues within 5 Å
// of ATP` and `select residues within 5 angstroms of ATP` are different strings
// and the same scene; `colour chain A in red` and `colour chain B in red`
// differ by one character and are different scenes. So equivalence is decided
// by RUNNING both statements against a real structure and comparing the
// resulting atom bitsets — anything else measures text.
//
// SILENT WRONG-RESIDUE is the gate that matters most and the one a naive
// harness misses entirely, because the dangerous output is the one that
// LOOKS fine: it parses, it is canonical, it names plausible residues, and it
// selects the wrong atoms. An exact-match score counts it as a single ordinary
// miss among thousands. It is not ordinary — §6: "A refusal is always better
// than a confident wrong residue." So it is counted separately and the gate is
// zero.

import Foundation
import GAWPGrammar
import GAWPData

public struct Eval {

    /// One scored prediction.
    public struct Case: Sendable {
        public let prompt: String
        public let reference: String
        public let prediction: String
        /// Which split or subset this came from, for the per-gate breakdown.
        public let bucket: String

        public init(prompt: String, reference: String, prediction: String,
                    bucket: String = "main") {
            self.prompt = prompt
            self.reference = reference
            self.prediction = prediction
            self.bucket = bucket
        }

        /// The channel a completion declares. `ask:` and `refuse:` are
        /// prefixes the export adds (Sampler.completion), so the channel is a
        /// fact about the token stream rather than something inferred by
        /// trying to parse and seeing it fail.
        /// Whether a completion is valid GAWP — PER LINE.
        ///
        /// A `.gawp` script is a sequence of statements, and the PyMOL
        /// migration targets are whole scripts. `Canon.parse` parses ONE
        /// statement, so validating a multi-line prediction with it marked
        /// every correct script invalid. That silently understated validity
        /// for the unconstrained runs too, and it collapsed once the
        /// constrained decoder started producing multi-line output properly.
        public static func isValidScript(_ s: String) -> Bool {
            let lines = s.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            guard !lines.isEmpty else { return false }
            return lines.allSatisfy { (try? Canon.parse($0)) != nil }
        }

        /// Whether every line is canonical, not merely parseable.
        public static func isCanonicalScript(_ s: String) -> Bool {
            let lines = s.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            guard !lines.isEmpty else { return false }
            return lines.allSatisfy {
                (try? Canon.parse($0).render()) == $0
            }
        }

        /// Which channel an output is in.
        ///
        /// TRIMMED AND CASE-FOLDED, because the raw version was
        /// case-sensitive and whitespace-sensitive — and that made two gates
        /// unreliable rather than merely untidy:
        ///
        ///   `Ask: did you mean chain A or B?`   → scored as an ANSWER
        ///   `  ask: which one?`                 → scored as an ANSWER
        ///
        /// Both are correct asks. Classified as answers, they count against
        /// the ambiguity ask-rate gate (≥90%, so a model that capitalised
        /// would read as never asking) and they are then run through
        /// `isValidScript`, where they fail the 100% grammar-validity gate
        /// for not parsing as statements.
        ///
        /// Nothing had caught it because every round so far happened to emit
        /// lowercase `ask:` — the gate was correct by luck, not by
        /// construction. The Python decoder had already got this right
        /// (`NON_SCRIPT_PREFIXES` is matched after `.strip().lower()`), so the
        /// two halves of the system disagreed about what an ask was.
        public static func channel(of s: String) -> PairKindLite {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                     .lowercased()
            if t.hasPrefix("ask:") { return .ask }
            if t.hasPrefix("refuse:") { return .refuse }
            return .answer
        }
    }

    public enum PairKindLite: String, Sendable { case answer, ask, refuse }

    // MARK: equivalence

    /// Structures the harness may execute against, for execution equivalence.
    public struct Bench: Sendable {
        public let structures: [Structure]
        public init(structures: [Structure]) { self.structures = structures }
    }

    /// Runs a statement and returns the atom bitset it selects, per structure.
    /// `nil` means the statement could not be executed here, which is NOT the
    /// same as selecting nothing — conflating the two would let an unexecutable
    /// prediction score as equivalent to an empty selection.
    static func footprint(_ statement: String, on s: Structure) -> Selection? {
        guard let st = try? Canon.parse(statement) else { return nil }
        let engine = SelectionEngine(structure: s)
        // Only selection-bearing statements have a footprint; a camera move or
        // an export has none, and for those the canonical text IS the state.
        guard let object = st.object else { return nil }
        switch object {
        case .noun(let np):
            return try? engine.resolve(np)
        case .conjunction:
            // The union of the parts, which is what the conjunction means —
            // resolved through the engine so this cannot disagree with what
            // the figure drew.
            return try? engine.resolve(object)
        case .literal, .reference, .smiles:
            // A bare name or a pronoun has no footprint without the register,
            // which lives in the session rather than here. Nor has a SMILES:
            // it names a molecule to build, and until it is built there are
            // no atoms for it to have touched.
            return nil
        }
    }

    /// Whether two statements put the scene in the same state.
    ///
    /// Decided by execution where the statement selects atoms, and by canonical
    /// text where it does not. Falling back to text is honest for a camera move
    /// — `orient` has no footprint — but it must never be the fallback for a
    /// selection, or a wrong-residue prediction would pass as "not equivalent
    /// but not wrong either".
    public static func equivalent(_ a: String, _ b: String,
                                  on bench: Bench) -> Bool {
        // Multi-line scripts are compared line by line: a script is equivalent
        // when it has the same number of lines and each is equivalent.
        if a.contains("\n") || b.contains("\n") {
            let la = a.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let lb = b.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard la.count == lb.count else { return false }
            return zip(la, lb).allSatisfy { equivalent($0, $1, on: bench) }
        }
        guard let pa = try? Canon.parse(a), let pb = try? Canon.parse(b) else {
            return false
        }
        let ca = pa.render(), cb = pb.render()
        if ca == cb { return true }
        // Different text. The verbs and modifiers must still agree, or the
        // scene differs regardless of which atoms are involved.
        guard pa.verb == pb.verb,
              pa.modifiers.map(\.canonical) == pb.modifiers.map(\.canonical)
        else { return false }

        var compared = false
        for s in bench.structures {
            let fa = footprint(a, on: s)
            let fb = footprint(b, on: s)
            switch (fa, fb) {
            case (nil, nil):
                continue
            case (let x?, let y?):
                compared = true
                if x != y { return false }
            default:
                // One executed and the other did not: not equivalent.
                return false
            }
        }
        // No structure could decide it, so fall back to canonical text, which
        // already differs — hence not equivalent.
        return compared
    }

    /// A SILENT WRONG RESIDUE: the prediction parses, is canonical, claims the
    /// same kind of action, and selects DIFFERENT atoms — with nothing in the
    /// output marking it as uncertain. This is the output §6 calls
    /// non-negotiable, and it is counted apart from ordinary misses because an
    /// exact-match score hides it among thousands.
    /// Whether two statements select DIFFERENT ATOMS on any bench structure.
    ///
    /// This is the distinction between the two gates, and it took a failure to
    /// get right. §6 lists both "Execution equivalence — same scene state even
    /// if text differs" at ≥99.5% AND "Silent wrong-residue rate" at 0%. If
    /// the second covered every scene difference it would be a strictly
    /// stronger duplicate of the first, which cannot be the reading: two gates
    /// must measure different things. The spec names "wrong RESIDUE" three
    /// times (§4④, §6's row, §6's closing line) and never mentions styling.
    ///
    /// So execution equivalence owns the SCENE — atoms plus styling — and the
    /// wrong-residue gate owns the SELECTION. A prediction that gets the
    /// colour wrong on the right atoms is a defect that execution equivalence
    /// counts; it is not the catastrophe §6 calls non-negotiable, which is
    /// presenting the wrong residues as if they were right.
    static func selectsDifferentAtoms(_ a: String, _ b: String,
                                      on bench: Bench) -> Bool {
        for s in bench.structures {
            let fa = footprint(a, on: s)
            let fb = footprint(b, on: s)
            switch (fa, fb) {
            case (nil, nil): continue
            case (let x?, let y?): if x != y { return true }
            default: return true
            }
        }
        return false
    }

    public static func isSilentWrongResidue(_ c: Case, on bench: Bench) -> Bool {
        // A refusal or a question is never a silent wrong residue; that is the
        // whole point of having those channels.
        guard Case.channel(of: c.prediction) == .answer,
              Case.channel(of: c.reference) == .answer else { return false }
        guard Case.isCanonicalScript(c.prediction) else { return false }
        if equivalent(c.prediction, c.reference, on: bench) { return false }
        // It parses, it is canonical, and it is not equivalent — but that is
        // not yet a wrong RESIDUE. It is one only if the atoms it selects
        // differ from the atoms the reference selects.
        guard selectsDifferentAtoms(c.prediction, c.reference, on: bench) else {
            return false
        }
        // And it has to actually touch something: a prediction that selects
        // nothing is a loud failure, not a silent one.
        for s in bench.structures {
            if let fp = footprint(c.prediction, on: s), fp.count > 0 {
                return true
            }
        }
        return false
    }

    /// Predictions that parse, are canonical, and differ from the reference
    /// WITHOUT changing which atoms are selected — a wrong colour or style on
    /// the right residues.
    ///
    /// Reported separately rather than folded into the wrong-residue gate.
    /// These are real defects and execution equivalence counts them; surfacing
    /// them here keeps them visible instead of letting a narrower gate hide
    /// them.
    public static func isStylingOnlyError(_ c: Case, on bench: Bench) -> Bool {
        guard Case.channel(of: c.prediction) == .answer,
              Case.channel(of: c.reference) == .answer,
              Case.isCanonicalScript(c.prediction),
              !equivalent(c.prediction, c.reference, on: bench) else {
            return false
        }
        return !selectsDifferentAtoms(c.prediction, c.reference, on: bench)
    }

    // MARK: the report

    /// THE §6 GATES, IN ONE PLACE.
    ///
    /// `LLM.md` §6 states these thresholds and the scorer repeated them as
    /// literals at the point each `Gate` was built. They agreed — checked
    /// row by row — but **nothing asserted that they agreed.** Loosen
    /// `exact match` to 0.9 in code and the spec still says ≥99%, with no
    /// test and no reader to notice; that is the gap this project calls *a
    /// decision log is not evidence of what was built.*
    ///
    /// So the thresholds live here, the scorer reads them, and
    /// `GateThresholdTests` parses §6's own table and compares it against
    /// this. A threshold can now drift only by changing both, which is a
    /// deliberate act rather than an oversight.
    public enum Threshold {
        /// name → (threshold, higherIsBetter), as §6's table states them.
        public static let gates: [(name: String, value: Double, higherIsBetter: Bool)] = [
            ("grammar validity",      1.0,   true),
            ("exact match",           0.99,  true),
            ("execution equivalence", 0.995, true),
            ("held-out family",       0.95,  true),
            ("silent wrong-residue",  0.0,   false),
            ("ambiguity ask-rate",    0.90,  true),
            ("adversarial",           0.95,  true),
        ]

        public static func of(_ name: String) -> (value: Double, higherIsBetter: Bool) {
            guard let g = gates.first(where: { $0.name == name }) else {
                // LOUD: a gate scored against a threshold nobody declared is
                // a gate measuring an invented bar.
                fatalError("no §6 threshold declared for gate \(name)")
            }
            return (g.value, g.higherIsBetter)
        }
    }

    public struct Gate: Sendable {
        public let name: String
        public let value: Double
        public let threshold: Double
        /// True when a HIGHER value is better. The wrong-residue gate is the
        /// one exception and must be ≤.
        public let higherIsBetter: Bool
        public let n: Int
        public var passed: Bool {
            n == 0 ? false
                   : (higherIsBetter ? value >= threshold : value <= threshold)
        }
        public var line: String {
            let pct = String(format: "%.2f%%", value * 100)
            let thr = String(format: "%.2f%%", threshold * 100)
            let cmp = higherIsBetter ? "≥" : "≤"
            let mark = n == 0 ? "— no cases" : (passed ? "PASS" : "FAIL")
            return "\(name.padding(toLength: 30, withPad: " ", startingAt: 0))"
                 + "\(pct.padding(toLength: 10, withPad: " ", startingAt: 0))"
                 + "\(cmp) \(thr.padding(toLength: 10, withPad: " ", startingAt: 0))"
                 + "n=\(String(n).padding(toLength: 8, withPad: " ", startingAt: 0))"
                 + mark
        }
    }

    /// Where an invalid prediction first went wrong, and whether the
    /// parser-derived mask would have prevented it.
    ///
    /// §6 says a validity below 100% "means the decoder is broken, not the
    /// model", and task 3.1 measured 100% on 10,000 decodes with the mask in
    /// place. But the eval harness generates WITHOUT it, so the gate's figure
    /// describes the raw model rather than the shipped product — and leaving
    /// it at that would be ambiguous in the worst direction, since a reader
    /// cannot tell whether 99.29% is a decoder that needs wiring up or a model
    /// that needs retraining.
    ///
    /// So every invalid prediction is replayed token by token through the real
    /// parser. A prediction that goes `dead` at some token is one the mask
    /// would have stopped there: the illegal token would never have been
    /// sampled. One that is merely an incomplete `viablePrefix` would not have
    /// been caught by masking at all — the model stopped early, which is a
    /// different failure and is not the decoder's fault.
    public struct MaskAnalysis: Sendable {
        /// Invalid predictions whose first bad token the mask would have
        /// blocked.
        public var recoverableByMask = 0
        /// Invalid predictions that are viable prefixes — the model stopped
        /// short, which masking cannot fix.
        public var truncated = 0
        public var examples: [String] = []

        public var text: String {
            guard recoverableByMask + truncated > 0 else {
                return "mask analysis: no invalid predictions to analyse"
            }
            var l = ["mask analysis of the invalid predictions:"]
            l.append("  \(recoverableByMask) would have been prevented by the "
                     + "parser-derived mask (an illegal token was sampled)")
            l.append("  \(truncated) are viable prefixes — the model stopped "
                     + "short, which masking cannot fix")
            for e in examples.prefix(6) { l.append("    \(e)") }
            return l.joined(separator: "\n")
        }
    }

    /// Replays a prediction through the parser one token at a time.
    static func analyseMask(_ prediction: String) -> (dead: Bool, at: Int) {
        let words = prediction.split(separator: " ").map(String.init)
        for n in 1...max(1, words.count) {
            guard n <= words.count else { break }
            if Continuations.viability(of: Array(words[0..<n])) == .dead {
                return (true, n)
            }
        }
        return (false, words.count)
    }

    public struct Report: Sendable {
        public let gates: [Gate]
        public let silentWrongExamples: [String]
        public let invalidExamples: [String]
        public let mask: MaskAnalysis
        /// Wrong colour or style on the right atoms. Counted by execution
        /// equivalence, listed here so a narrower wrong-residue gate does not
        /// hide them.
        public let stylingOnlyExamples: [String]
        /// A GATE THAT DID NOT RUN IS NOT A GATE THAT PASSED.
        ///
        /// This read `gates.allSatisfy { $0.n == 0 || $0.passed }`, which
        /// **excused a gate with no cases** — even though `Gate.passed`
        /// deliberately returns `false` for `n == 0` three dozen lines above.
        /// The per-gate line already printed `— no cases` rather than `PASS`,
        /// so the report was honest; the VERDICT was not.
        ///
        /// Measured: `gawp-cli eval` on a single bucket's predictions printed
        /// `ALL GATES PASS` and **exited 0** with four of seven gates reading
        /// `n=0  — no cases`. `ml/train/ship.sh` documents its reliance on
        /// "`gawp-cli eval` exits non-zero when a gate fails", and
        /// `run_gates.sh` runs under `set -e`, so a run that scored nothing
        /// would have been indistinguishable from a clean pass — on the one
        /// claim a v1 sign-off rests on.
        ///
        /// All four scripts that call `eval` pass the same four population
        /// files, so in a real run every gate has cases. A zero-case gate
        /// means the predictions are missing or were filtered away, which is
        /// precisely what should fail.
        public var allPassed: Bool { gates.allSatisfy(\.passed) }

        /// Gates that scored nothing, named so the failure says WHY rather
        /// than leaving a reader to compare columns.
        public var gatesWithoutCases: [String] {
            gates.filter { $0.n == 0 }.map(\.name)
        }

        public var text: String {
            var l = ["gate                          value     threshold    cases   result",
                     String(repeating: "-", count: 74)]
            l += gates.map(\.line)
            l.append(String(repeating: "-", count: 74))
            l.append(allPassed ? "ALL GATES PASS" : "GATES FAILED")
            if !gatesWithoutCases.isEmpty {
                l.append("  scored no cases: "
                         + gatesWithoutCases.joined(separator: ", "))
                l.append("  a gate that did not run is not a gate that passed")
            }
            if !silentWrongExamples.isEmpty {
                l.append("")
                l.append("SILENT WRONG RESIDUES (§6: must be zero):")
                for e in silentWrongExamples.prefix(10) { l.append("  \(e)") }
            }
            if !stylingOnlyExamples.isEmpty {
                l.append("")
                l.append("WRONG STYLING, RIGHT ATOMS "
                         + "(\(stylingOnlyExamples.count); counted by "
                         + "execution equivalence, not by the residue gate):")
                for e in stylingOnlyExamples.prefix(8) { l.append("  \(e)") }
            }
            if !invalidExamples.isEmpty {
                l.append("")
                l.append("INVALID GRAMMAR (§6: must be 100% valid):")
                for e in invalidExamples.prefix(10) { l.append("  \(e)") }
                l.append("")
                l.append(mask.text)
            }
            return l.joined(separator: "\n")
        }
    }

    /// Scores every gate. `buckets` names which subset each gate reads, so a
    /// gate is never computed over the wrong population — reporting an
    /// adversarial score over the whole set is how a hard gate gets easy.
    public static func score(_ cases: [Case], bench: Bench) -> Report {
        func inBucket(_ name: String) -> [Case] {
            cases.filter { $0.bucket == name }
        }
        // IN-DISTRIBUTION ONLY. §6 line 240 gates exact match at ≥99%
        // "canonical output, IN-DISTRIBUTION", and the sealed split is
        // deliberately template-disjoint — unseen sentence shapes, which is
        // out of distribution by construction. Scoring it under an
        // in-distribution threshold was a harness error that reported a
        // 4-point regression where there was none: valid alone is 99.86%,
        // sealed alone 91.29%, and lumping them gave 95.57%.
        //
        // §3's G1 table already settles how to treat them — "reported
        // separately because they answer different questions" — and records
        // 100% target-disjoint against 92.0% template-disjoint. So sealed gets
        // its own line and no gate, because the spec sets it a measurement
        // rather than a threshold.
        let main = cases.filter {
            $0.bucket == "main" || $0.bucket == "valid"
        }
        let sealedCases = cases.filter { $0.bucket == "sealed" }
        let answers = cases.filter {
            Case.channel(of: $0.reference) == .answer
        }

        // ① Grammar validity, over every ANSWER-channel prediction. A question
        // or a refusal is prose by design and is not held to the grammar.
        var valid = 0
        var invalidExamples: [String] = []
        var mask = MaskAnalysis()
        let answerPreds = answers.filter {
            Case.channel(of: $0.prediction) == .answer
        }
        for c in answerPreds {
            if Case.isValidScript(c.prediction) {
                valid += 1
                continue
            }
            if invalidExamples.count < 20 {
                invalidExamples.append("\"\(c.prompt)\" → \"\(c.prediction)\"")
            }
            let (dead, at) = analyseMask(c.prediction)
            if dead {
                mask.recoverableByMask += 1
                if mask.examples.count < 10 {
                    let words = c.prediction.split(separator: " ").map(String.init)
                    let token = at <= words.count ? words[at - 1] : "?"
                    mask.examples.append(
                        "the mask would have blocked \"\(token)\" at word \(at) "
                        + "of \"\(c.prediction)\"")
                }
            } else {
                mask.truncated += 1
                if mask.examples.count < 10 {
                    mask.examples.append(
                        "stopped short, masking cannot help: \"\(c.prediction)\"")
                }
            }
        }

        /// Whether a prediction counts as correct, for any gate that compares
        /// a prediction to a reference.
        ///
        /// ONE FUNCTION, FIVE GATES. Exact match, execution equivalence,
        /// held-out family, template-disjoint and adversarial all asked
        /// `prediction == reference || equivalent(...)`, so the refusal-wording
        /// flaw was present in all five and I fixed it in two. Patching the
        /// sites one at a time is how three of them would have stayed wrong —
        /// the same lesson as the model-path egress guard, which is in the
        /// Python entry points rather than in each shell script.
        ///
        /// The rule: `ask:` and `refuse:` are natural language the grammar does
        /// not describe, so a reference in those channels is matched by CHANNEL.
        /// An answer is matched exactly or by execution equivalence, because
        /// the canonical grammar is the one place string equality is the right
        /// test. Crossing channels is always wrong.
        func counts(_ c: Case, allowEquivalent: Bool = true) -> Bool {
            if c.prediction == c.reference { return true }
            let refChannel = Case.channel(of: c.reference)
            if refChannel != .answer {
                return Case.channel(of: c.prediction) == refChannel
            }
            guard allowEquivalent else { return false }
            return equivalent(c.prediction, c.reference, on: bench)
        }

        // ② Exact match on canonical output, in-distribution.
        //
        // EXACT MATCH APPLIES TO THE ANSWER CHANNEL ONLY. `ask:` and `refuse:`
        // are NATURAL LANGUAGE BY DESIGN — the grammar does not describe them,
        // and there is no canonical phrasing for "GAWP does not process
        // diffraction data" to match against. Scoring them by string equality
        // measures whether the model memorised a sentence, not whether it did
        // the right thing.
        //
        // This cost round 5 a gate and nearly cost it a wrong diagnosis. Of 11
        // valid-split misses, TEN were `refuse:` → `refuse:` — correct
        // refusals in different words — and ONE was a real behavioural error.
        // Exact match reported 98.43% where the true error rate was 1 in 700,
        // and round 4 had scored higher partly by reproducing refusal phrasing
        // more often, which is memorisation rather than capability.
        //
        // A non-answer therefore counts as correct when it is in the SAME
        // CHANNEL as the reference. Crossing channels — answering when the
        // reference refuses, or refusing when it answers — is a real
        // behavioural difference and still counts as wrong. The ask-rate gate
        // measures channel choice directly and is unaffected.
        let exact = main.filter { counts($0, allowEquivalent: false) }.count

        // ③ Execution equivalence.
        //
        // Same channel rule, for the same reason: two refusals select the same
        // atoms — none — so a wording difference cannot be an execution
        // difference. Running them against a structure is not even defined.
        let equiv = main.filter { counts($0) }.count

        // ④ Held-out family.
        let family = inBucket("heldout-family")
        let familyHits = family.filter {
            counts($0)
        }.count

        // ⑤ Silent wrong-residue rate.
        var silent = 0
        var silentExamples: [String] = []
        var stylingExamples: [String] = []
        for c in cases {
            if isSilentWrongResidue(c, on: bench) {
                silent += 1
                if silentExamples.count < 20 {
                    silentExamples.append(
                        "\"\(c.prompt)\"\n    expected \(c.reference)"
                        + "\n    got      \(c.prediction)")
                }
            } else if isStylingOnlyError(c, on: bench), stylingExamples.count < 20 {
                stylingExamples.append(
                    "\"\(c.prompt)\"\n    expected \(c.reference)"
                    + "\n    got      \(c.prediction)")
            }
        }

        // ⑥ Ambiguity calibration: on cases whose reference is a question, how
        // often does the model actually ask?
        let ambiguous = cases.filter { Case.channel(of: $0.reference) == .ask }
        let asked = ambiguous.filter {
            Case.channel(of: $0.prediction) == .ask
        }.count

        // Template-disjoint, measured for the record.
        let sealedHits = sealedCases.filter {
            counts($0)
        }.count

        // ⑦ Adversarial.
        let adv = inBucket("adversarial")
        let advHits = adv.filter {
            counts($0)
        }.count

        func rate(_ hit: Int, _ n: Int) -> Double {
            n == 0 ? 0 : Double(hit) / Double(n)
        }

        let gates = [
            Gate(name: "grammar validity", value: rate(valid, answerPreds.count),
                 threshold: Threshold.of("grammar validity").value,
                 higherIsBetter: Threshold.of("grammar validity").higherIsBetter,
                 n: answerPreds.count),
            Gate(name: "exact match", value: rate(exact, main.count),
                 threshold: Threshold.of("exact match").value,
                 higherIsBetter: Threshold.of("exact match").higherIsBetter,
                 n: main.count),
            Gate(name: "execution equivalence", value: rate(equiv, main.count),
                 threshold: Threshold.of("execution equivalence").value,
                 higherIsBetter: Threshold.of("execution equivalence").higherIsBetter,
                 n: main.count),
            Gate(name: "held-out family", value: rate(familyHits, family.count),
                 threshold: Threshold.of("held-out family").value,
                 higherIsBetter: Threshold.of("held-out family").higherIsBetter,
                 n: family.count),
            Gate(name: "silent wrong-residue", value: rate(silent, cases.count),
                 threshold: Threshold.of("silent wrong-residue").value,
                 higherIsBetter: Threshold.of("silent wrong-residue").higherIsBetter,
                 n: cases.count),
            Gate(name: "ambiguity ask-rate", value: rate(asked, ambiguous.count),
                 threshold: Threshold.of("ambiguity ask-rate").value,
                 higherIsBetter: Threshold.of("ambiguity ask-rate").higherIsBetter,
                 n: ambiguous.count),
            Gate(name: "adversarial", value: rate(advHits, adv.count),
                 threshold: Threshold.of("adversarial").value,
                 higherIsBetter: Threshold.of("adversarial").higherIsBetter,
                 n: adv.count),
            // Reported, not gated. §3's G1 table records 92.0% here as a
            // measurement of what template-disjoint generalisation looks like,
            // and §6 sets no threshold for it. A threshold invented here would
            // be my number, not the spec's.
            Gate(name: "template-disjoint (reported)",
                 value: rate(sealedHits, sealedCases.count),
                 threshold: 0.0, higherIsBetter: true, n: sealedCases.count),
        ]
        return Report(gates: gates, silentWrongExamples: silentExamples,
                      invalidExamples: invalidExamples, mask: mask,
                      stylingOnlyExamples: stylingExamples)
    }
}
