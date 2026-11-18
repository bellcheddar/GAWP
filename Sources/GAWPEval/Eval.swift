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
        public static func channel(of s: String) -> PairKindLite {
            if s.hasPrefix("ask:") { return .ask }
            if s.hasPrefix("refuse:") { return .refuse }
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
        case .literal, .reference:
            // A bare name or a pronoun has no footprint without the register,
            // which lives in the session rather than here.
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
    public static func isSilentWrongResidue(_ c: Case, on bench: Bench) -> Bool {
        // A refusal or a question is never a silent wrong residue; that is the
        // whole point of having those channels.
        guard Case.channel(of: c.prediction) == .answer,
              Case.channel(of: c.reference) == .answer else { return false }
        guard let pred = try? Canon.parse(c.prediction) else { return false }
        guard pred.render() == c.prediction else { return false }
        if equivalent(c.prediction, c.reference, on: bench) { return false }
        // It parses, it is canonical, and it is not equivalent. If it touches
        // atoms at all, it is a confident wrong answer.
        for s in bench.structures {
            if let fp = footprint(c.prediction, on: s), fp.count > 0 {
                return true
            }
        }
        return false
    }

    // MARK: the report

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
        public var allPassed: Bool { gates.allSatisfy { $0.n == 0 || $0.passed } }

        public var text: String {
            var l = ["gate                          value     threshold    cases   result",
                     String(repeating: "-", count: 74)]
            l += gates.map(\.line)
            l.append(String(repeating: "-", count: 74))
            l.append(allPassed ? "ALL GATES PASS" : "GATES FAILED")
            if !silentWrongExamples.isEmpty {
                l.append("")
                l.append("SILENT WRONG RESIDUES (§6: must be zero):")
                for e in silentWrongExamples.prefix(10) { l.append("  \(e)") }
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
        let main = cases.filter {
            $0.bucket == "main" || $0.bucket == "valid"
        }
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
            if (try? Canon.parse(c.prediction)) != nil {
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

        // ② Exact match on canonical output, in-distribution.
        let exact = main.filter { $0.prediction == $0.reference }.count

        // ③ Execution equivalence.
        let equiv = main.filter {
            $0.prediction == $0.reference
                || equivalent($0.prediction, $0.reference, on: bench)
        }.count

        // ④ Held-out family.
        let family = inBucket("heldout-family")
        let familyHits = family.filter {
            $0.prediction == $0.reference
                || equivalent($0.prediction, $0.reference, on: bench)
        }.count

        // ⑤ Silent wrong-residue rate.
        var silent = 0
        var silentExamples: [String] = []
        for c in cases where isSilentWrongResidue(c, on: bench) {
            silent += 1
            if silentExamples.count < 20 {
                silentExamples.append(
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

        // ⑦ Adversarial.
        let adv = inBucket("adversarial")
        let advHits = adv.filter {
            $0.prediction == $0.reference
                || equivalent($0.prediction, $0.reference, on: bench)
        }.count

        func rate(_ hit: Int, _ n: Int) -> Double {
            n == 0 ? 0 : Double(hit) / Double(n)
        }

        let gates = [
            Gate(name: "grammar validity", value: rate(valid, answerPreds.count),
                 threshold: 1.0, higherIsBetter: true, n: answerPreds.count),
            Gate(name: "exact match", value: rate(exact, main.count),
                 threshold: 0.99, higherIsBetter: true, n: main.count),
            Gate(name: "execution equivalence", value: rate(equiv, main.count),
                 threshold: 0.995, higherIsBetter: true, n: main.count),
            Gate(name: "held-out family", value: rate(familyHits, family.count),
                 threshold: 0.95, higherIsBetter: true, n: family.count),
            Gate(name: "silent wrong-residue", value: rate(silent, cases.count),
                 threshold: 0.0, higherIsBetter: false, n: cases.count),
            Gate(name: "ambiguity ask-rate", value: rate(asked, ambiguous.count),
                 threshold: 0.90, higherIsBetter: true, n: ambiguous.count),
            Gate(name: "adversarial", value: rate(advHits, adv.count),
                 threshold: 0.95, higherIsBetter: true, n: adv.count),
        ]
        return Report(gates: gates, silentWrongExamples: silentExamples,
                      invalidExamples: invalidExamples, mask: mask)
    }
}
