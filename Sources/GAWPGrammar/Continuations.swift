// Parser-derived continuations for constrained decoding (`LLM.md` §2, task 3.1).
//
// Task 3.1 asks for an FSM logit mask and 100% grammar validity, "measured
// before training". The measurement came first and it was decisive: random
// walks accepted by the Phase 1 automaton parse only **35%** of the time
// (1,299 of 2,000 failed). That automaton was built to ACCEPT the §12 corpus,
// which is a necessary condition and nowhere near a sufficient one — an 8-state
// FSM cannot track filter arity, verb-specific expectations or modifier order,
// so it admits a great deal the grammar rejects.
//
// So the mask is derived from the PARSER rather than from a hand-built FSM.
// That makes validity true by construction instead of approximated, and it
// applies the same rule the automaton export already follows: anything derived
// from the live grammar cannot drift from it. There is no second description of
// the language to keep in step.
//
// The mechanism relies on one property of the existing errors: a parse that
// fails at end-of-input is an INCOMPLETE statement, while a parse that fails on
// a real token is a WRONG one. `GrammarError` already distinguishes them, so a
// prefix is viable exactly when parsing it fails for want of more input.

import Foundation

public enum Continuations {

    /// What a prefix can still become.
    public enum Viability: Equatable {
        /// Parses as a complete canonical statement.
        case complete
        /// Not yet a statement, but nothing is wrong with it.
        case viablePrefix
        /// Cannot become a statement whatever follows.
        case dead
    }

    /// Classifies a word sequence.
    public static func viability(of words: [String]) -> Viability {
        guard !words.isEmpty else { return .viablePrefix }
        let text = words.joined(separator: " ")
        do {
            _ = try Canon.parse(text)
            return .complete
        } catch let e as GrammarError {
            switch e {
            case .unexpectedEnd:
                return .viablePrefix
            case .expected(_, let got):
                // "end" is the sentinel the parser uses when it ran out of
                // input. Anything else means a real token was in the wrong
                // place, which no continuation can repair.
                return got == "end" ? .viablePrefix : .dead
            case .unknownWord, .unknownVerb, .nestedBoolean,
                 .danglingReference, .malformedBinding:
                return .dead
            }
        } catch {
            return .dead
        }
    }

    /// Every word that may legally follow `prefix`.
    ///
    /// Returned as the full set per step rather than tested per candidate, so a
    /// decoder makes one call per token position instead of one per vocabulary
    /// entry.
    public static func allowed(after prefix: [String]) -> Set<String> {
        var out = Set<String>()
        let trace = ProcessInfo.processInfo.environment["GAWP_TRACE_CONTINUATIONS"] != nil
        for word in vocabulary {
            if trace {
                FileHandle.standardError.write(
                    Data("try: \((prefix + [word]).joined(separator: " "))\n".utf8))
            }
            switch viability(of: prefix + [word]) {
            case .complete, .viablePrefix: out.insert(word)
            case .dead: continue
            }
        }
        return out
    }

    /// Whether the prefix may end here.
    public static func mayEnd(_ prefix: [String]) -> Bool {
        viability(of: prefix) == .complete
    }

    /// The decodable vocabulary: every multi-word phrase and single word the
    /// canonical form can contain.
    ///
    /// Built from the same tables the parser uses, so adding a verb or a style
    /// extends the decoder automatically. Longest phrases first, because a
    /// decoder matching greedily must see `call that` before `call`.
    public static let vocabulary: [String] = {
        var set = Set<String>()
        for v in Verb.allCases { set.insert(v.canonical) }
        set.formUnion(Vocab.verbPhrases.map(\.0))
        for e in Entity.allCases {
            set.insert(e.canonical)
            set.insert(e.singular)
        }
        set.formUnion(Vocab.entityPhrases.map(\.0))
        set.formUnion(Vocab.flagFilters)
        set.formUnion(Vocab.filterHeads)
        set.formUnion(Vocab.comparators)
        set.formUnion(Vocab.stylePhrases)
        set.formUnion(Vocab.hues)
        set.formUnion(Vocab.steps)
        set.formUnion(Vocab.neutrals)
        set.formUnion(Vocab.materials)
        set.formUnion(Vocab.properties)
        set.formUnion(Vocab.decorationHeads)
        set.formUnion(Vocab.measureKinds)
        set.formUnion(Vocab.pronouns)
        set.formUnion(Vocab.articles)
        set.formUnion(Vocab.units.values)
        // Structural words the grammar needs that are not in a category table.
        set.formUnion(["and", "or", "not", "of", "from", "to", "than", "more",
                       "within", "touching", "between", "by", "with", "without",
                       "in", "at", "as", "about", "over", "for", "their",
                       "that", "those", "moved", "mutated", "present",
                       "missing", "transparent", "carbons", "names"])
        set.remove("")
        return set.sorted { a, b in
            let (ca, cb) = (a.split(separator: " ").count,
                            b.split(separator: " ").count)
            return ca != cb ? ca > cb : a < b
        }
    }()

    /// A sample statement, chosen uniformly from the legal continuations at
    /// each step. Used by task 3.1's validity measurement: every statement this
    /// produces must parse, because every step consulted the parser.
    ///
    /// `placeholder` supplies values for the open classes — accessions, numbers,
    /// names — which the grammar accepts freely and the automaton cannot
    /// enumerate.
    public static func randomStatement(
        maxWords: Int = 16,
        stopProbability: Double = 0.4,
        using generator: inout some RandomNumberGenerator,
        placeholder: (String) -> String? = { _ in nil }) -> [String]? {
        var prefix: [String] = []
        for _ in 0..<maxWords {
            if prefix.count >= 2, mayEnd(prefix),
               Double.random(in: 0..<1, using: &generator) < stopProbability {
                return prefix
            }
            var options = Array(allowed(after: prefix)).sorted()
            if let extra = placeholder(prefix.last ?? "") {
                options.append(extra)
            }
            guard let word = options.randomElement(using: &generator) else {
                return mayEnd(prefix) ? prefix : nil
            }
            prefix.append(word)
        }
        return mayEnd(prefix) ? prefix : nil
    }
}
