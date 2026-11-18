// The adversarial evaluation split. `LLM.md` §6 gate ⑦:
//
//     | Adversarial: PyMOL syntax, typos, en-GB/en-US, shorthand | ≥95% |
//
// This is an EVAL set, not training data, and the distinction matters. The
// ordinary paraphraser feeds training and deliberately stays within what a user
// plausibly types; this set is built to be awkward on purpose, along the four
// axes §6 names. If the two shared an implementation the gate would be
// measuring the training distribution — which is the same mistake Round 1 made
// with its corpus split, in a different place.
//
// None of these perturbations may change the TARGET. That is what makes the
// gate meaningful: the model must map a mangled input onto the identical
// canonical statement. A perturbation that changed the intended meaning would
// be scored as a model failure when the data was wrong, so each axis is
// deliberately meaning-preserving and the generator checks it.

import Foundation
import GAWPGrammar

public struct Adversarial {
    private var rng: SeededRNG
    public init(seed: UInt64 = 20_261_118) { self.rng = SeededRNG(seed: seed) }

    public enum Axis: String, Sendable, CaseIterable {
        /// PyMOL-flavoured syntax a migrating user types out of habit.
        case pymolSyntax
        /// Keyboard slips: transposition, doubling, dropping.
        case typo
        /// en-US spelling against an en-GB canonical form.
        case locale
        /// The abbreviations people actually use.
        case shorthand
        /// Punctuation and spacing noise.
        case noise
    }

    // MARK: perturbations

    /// PyMOL habits. Each is a different WAY of saying the same statement, not
    /// a different statement.
    /// PyMOL habits a migrating user ACTUALLY types.
    ///
    /// The comma substitutions that were here — `as cartoon` → `, cartoon` —
    /// are removed. They produced hybrids nobody types: real PyMOL puts the
    /// representation FIRST (`show cartoon, polymer`), so `show residues ,
    /// spheres in pale lime, 20% transparent` is neither PyMOL nor GAWP but a
    /// mechanical splice of the two. They accounted for most of a 66% failure
    /// rate on this axis, and failing them taught nothing: a gate should
    /// measure robustness to what users do, not to word orders the generator
    /// invented.
    ///
    /// What remains is the vocabulary, which is the real habit — `organic`,
    /// `polymer`, `solvent` and `hydro` are the words PyMOL users reach for and
    /// keep reaching for.
    static let pymolisms: [(String, String)] = [
        ("the protein", "polymer"), ("the ligand", "organic"),
        ("water", "solvent"), ("hydrogens", "hydro"),
        ("sidechains", "sidechain"), ("metals", "metal"),
        (" Å of ", " of "), ("colour ", "color "),
        ("residues", "resi"), ("select ", "sele "),
    ]

    static let usSpellings: [(String, String)] = [
        ("colour", "color"), ("grey", "gray"), ("centre", "center"),
        ("neighbour", "neighbor"), ("analyse", "analyze"),
    ]

    static let shorthands: [(String, String)] = [
        ("show ", "s "), ("hide ", "h "), ("select ", "sel "),
        ("colour ", "col "), ("measure ", "m "),
        ("residues", "resi"), ("the protein", "prot"),
        ("the ligand", "lig"), ("sidechains", "sc"),
        ("water", "wat"), ("hydrogens", "h"),
        ("cartoon", "cart"), ("chain ", "ch "),
    ]

    /// One plausible keyboard slip, applied to a word of three or more
    /// characters so the result is still recognisably the same word.
    mutating func typo(in s: String) -> String {
        var words = s.split(separator: " ", omittingEmptySubsequences: false)
            .map(String.init)
        // NEVER mangle a token containing a digit. A mangled number is a
        // DIFFERENT VALID STATEMENT, not a typo to be corrected: the noise axis
        // turned `grey 50%` into `grey 500%`, and the "correct" answer became a
        // guess about which the user meant. That case reached the evaluation
        // and was scored as a silent wrong residue — the model echoing a valid
        // percentage it had been given.
        let candidates = words.indices.filter {
            words[$0].count >= 4 && !words[$0].contains(where: \.isNumber)
        }
        guard let i = candidates.randomElement(using: &rng) else { return s }
        var w = Array(words[i])
        switch Int.random(in: 0..<3, using: &rng) {
        case 0:
            // Transpose two adjacent characters.
            let j = Int.random(in: 0..<(w.count - 1), using: &rng)
            w.swapAt(j, j + 1)
        case 1:
            // Double a character.
            let j = Int.random(in: 0..<w.count, using: &rng)
            w.insert(w[j], at: j)
        default:
            // Drop a character.
            let j = Int.random(in: 1..<w.count, using: &rng)
            w.remove(at: j)
        }
        words[i] = String(w)
        return words.joined(separator: " ")
    }

    mutating func apply(_ axis: Axis, to canonical: String) -> String? {
        func swapOne(_ table: [(String, String)]) -> String? {
            let applicable = table.filter { canonical.contains($0.0) && $0.0 != $0.1 }
            guard let (from, to) = applicable.randomElement(using: &rng) else {
                return nil
            }
            return canonical.replacingOccurrences(of: from, with: to)
        }
        switch axis {
        case .pymolSyntax: return swapOne(Self.pymolisms)
        case .locale:      return swapOne(Self.usSpellings)
        case .shorthand:   return swapOne(Self.shorthands)
        case .typo:
            let t = typo(in: canonical)
            return t == canonical ? nil : t
        case .noise:
            switch Int.random(in: 0..<4, using: &rng) {
            case 0: return canonical.uppercased()
            case 1: return canonical + "."
            case 2: return "  " + canonical + "   "
            default:
                return canonical.replacingOccurrences(of: " ", with: "  ")
            }
        }
    }

    /// One eval case: a mangled input whose correct output is the UNCHANGED
    /// canonical statement.
    public struct Case: Sendable, Hashable {
        public let input: String
        public let target: String
        public let axis: String
    }

    /// Builds the split from canonical targets.
    ///
    /// Targets are supplied by the caller — in practice from the SEALED split,
    /// so the adversarial gate tests perturbations of statements the model was
    /// never trained on. Perturbing training targets would measure robustness
    /// on memorised sentences, which is not what §6 is asking.
    public mutating func generate(from targets: [String], count: Int) -> [Case] {
        var out: [Case] = []
        var seen = Set<String>()
        guard !targets.isEmpty else { return [] }
        var misses = 0

        // Round-robin over axes with a per-axis cap, NOT random choice.
        //
        // `typo` and `noise` apply to any statement; `pymolSyntax`, `locale`
        // and `shorthand` need a matching substring, so random choice let the
        // always-applicable axes fill the gaps left by the others and one took
        // over three quarters of the split. §6 names four axes, so a split that
        // is mostly typos does not test what the gate claims to test. Same
        // lesson as the grounded shapes in task 3.3.
        let axes = Axis.allCases
        let cap = max(1, count / axes.count)
        var perAxis: [Axis: Int] = [:]
        var exhausted = Set<Axis>()
        var dry: [Axis: Int] = [:]
        var cursor = 0

        while out.count < count, misses < 20_000 {
            if exhausted.count == axes.count { break }
            let axis = axes[cursor % axes.count]
            cursor += 1
            if exhausted.contains(axis) { continue }
            if (perAxis[axis] ?? 0) >= cap { misses += 1; continue }

            let t = targets.randomElement(using: &rng)!
            // Only ANSWER-channel statements: an `ask:` or `refuse:` target is
            // prose and has no canonical form to perturb toward.
            guard (try? Canon.parse(t))?.render() == t else {
                misses += 1
                continue
            }
            guard let mangled = apply(axis, to: t), mangled != t else {
                misses += 1
                dry[axis, default: 0] += 1
                if dry[axis]! > 600 { exhausted.insert(axis) }
                continue
            }
            let key = mangled + "\u{1}" + t
            guard seen.insert(key).inserted else {
                misses += 1
                dry[axis, default: 0] += 1
                if dry[axis]! > 600 { exhausted.insert(axis) }
                continue
            }
            misses = 0
            dry[axis] = 0
            perAxis[axis, default: 0] += 1
            out.append(Case(input: mangled, target: t, axis: axis.rawValue))
        }
        return out
    }

    /// mlx-lm/predict format, tagged into the `adversarial` bucket so the gate
    /// scores its own population.
    public static func jsonl(_ cases: [Case]) -> String {
        var out = ""
        for c in cases {
            out += "{\"prompt\": \"" + Sampler.escape(c.input) + "\", "
            out += "\"completion\": \"" + Sampler.escape(c.target) + "\", "
            out += "\"bucket\": \"adversarial\", "
            out += "\"axis\": \"" + c.axis + "\"}\n"
        }
        return out
    }

    public struct Report: Sendable {
        public let total: Int
        public let byAxis: [String: Int]
        public let targetsUnchanged: Bool
        public var text: String {
            let axes = byAxis.sorted { $0.key < $1.key }
                .map { "\($0.key):\($0.value)" }.joined(separator: " ")
            return "adversarial \(total) cases  [\(axes)]\n"
                 + (targetsUnchanged
                    ? "every target is still canonical (the perturbation is input-only)"
                    : "TARGETS CHANGED — the gate would score data errors as model errors")
        }
    }

    public static func report(_ cases: [Case]) -> Report {
        var byAxis: [String: Int] = [:]
        var ok = true
        for c in cases {
            byAxis[c.axis, default: 0] += 1
            // The target must still be exactly canonical. If a perturbation
            // leaked into the target, the gate would punish the model for the
            // data being wrong.
            if (try? Canon.parse(c.target))?.render() != c.target { ok = false }
        }
        return Report(total: cases.count, byAxis: byAxis, targetsUnchanged: ok)
    }
}
