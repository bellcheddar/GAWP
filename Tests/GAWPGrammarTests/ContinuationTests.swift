import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Constrained decoding")
struct ContinuationTests {

    /// Task 3.1's criterion, at a size CI can afford. The full 10,000-decode
    /// run lives in `gawp-cli constrain` and is recorded in BENCHMARKS.md.
    ///
    /// 100% is true BY CONSTRUCTION, because every step consulted the parser
    /// rather than an approximation of it. That is the point: the Phase 1
    /// automaton managed only 35%.
    @Test("every constrained sample parses")
    func allSamplesParse() {
        var rng = SystemRandomNumberGenerator()
        var produced = 0, invalid = 0, abandoned = 0
        for _ in 0..<120 {
            guard let words = Continuations.randomStatement(
                using: &rng,
                placeholder: { last in
                    switch last {
                    case "load", "fetch": "1ubq"
                    case "chain", "chains": "A"
                    case "above", "below", "than": "50"
                    case "to": "120"
                    default: nil
                    }
                }) else { abandoned += 1; continue }
            produced += 1
            if (try? Canon.parse(words.joined(separator: " "))) == nil {
                invalid += 1
            }
        }
        #expect(produced > 90, "only \(produced) produced")
        #expect(invalid == 0, "\(invalid) of \(produced) samples did not parse")
        // Abandoned walks are a mask imperfection, not a validity failure: the
        // prefix looked viable but had no legal continuation and could not end.
        #expect(abandoned < produced / 4, "\(abandoned) abandoned")
    }

    /// The measurement that decided the design. An 8-state FSM built to ACCEPT
    /// the §12 corpus cannot track filter arity, verb-specific expectations or
    /// modifier order, so it admits far more than the grammar does.
    @Test("the Phase 1 automaton is far looser than the grammar")
    func automatonIsLoose() {
        let a = Automaton.build()
        var accepted = 0, parses = 0
        var rng = SystemRandomNumberGenerator()
        // Walk the automaton and see how often its verdict matches the parser's.
        for _ in 0..<300 {
            var words: [String] = []
            var state = a.states.first { $0.name == a.start } ?? a.states[0]
            for _ in 0..<8 {
                guard let t = state.transitions.randomElement(using: &rng)
                else { break }
                words.append(t.symbol)
                guard let next = a.states.first(where: { $0.name == t.to })
                else { break }
                state = next
                if state.accepting, Bool.random(using: &rng) { break }
            }
            guard words.count >= 2, state.accepting else { continue }
            accepted += 1
            if (try? Canon.parse(words.joined(separator: " "))) != nil { parses += 1 }
        }
        #expect(accepted > 50, "only \(accepted) accepted walks to compare")
        // The automaton accepts a great deal the parser rejects. If this ever
        // approaches 1.0 the automaton has been tightened and could serve as
        // the mask directly — until then, the parser is the authority.
        let agreement = Double(parses) / Double(max(accepted, 1))
        #expect(agreement < 0.9,
                "automaton now agrees \(agreement) of the time — revisit task 3.1")
    }

    @Test("viability distinguishes incomplete from wrong")
    func viabilityClassification() {
        // A complete statement.
        #expect(Continuations.viability(of: ["hide", "water"]) == .complete)
        // Incomplete: `show at` is a prefix of `show at residue 5`, not an
        // error. This is the case whose unguarded `advance()` used to CRASH the
        // parser rather than throw.
        #expect(Continuations.viability(of: ["show", "at"]) == .viablePrefix)
        #expect(Continuations.viability(of: ["colour", "the", "protein", "by"])
                == .viablePrefix)
        // Wrong: a real token in a place no continuation can repair.
        #expect(Continuations.viability(of: ["hide", "water", "above"]) == .dead)
        // An empty prefix is viable, since any verb may follow.
        #expect(Continuations.viability(of: []) == .viablePrefix)
    }

    @Test("the first word must be a verb")
    func opensWithAVerb() {
        let first = Continuations.allowed(after: [])
        #expect(!first.isEmpty)
        // Every opening word is a verb phrase, not an entity or a filter.
        for word in first {
            #expect(Continuations.viability(of: [word]) != .dead)
        }
        #expect(first.contains("show"))
        #expect(first.contains("hide"))
        #expect(first.contains("select"))
        #expect(first.contains("look at"))
        // And nothing can end before a verb.
        #expect(!Continuations.mayEnd([]))
    }

    /// Arbitrary word sequences must throw, never trap. The constrained decoder
    /// fuzzes the parser by construction, and `show at` was enough to crash it.
    @Test("no prefix traps the parser")
    func noPrefixTraps() {
        // Every single word, and every verb followed by every vocabulary word:
        // the shapes that found the crash.
        for word in Continuations.vocabulary {
            _ = Continuations.viability(of: [word])
        }
        for verb in ["show", "hide", "select", "colour", "measure", "align"] {
            for word in Continuations.vocabulary {
                _ = Continuations.viability(of: [verb, word])
            }
        }
        // Reaching here without a crash is the assertion.
        #expect(Bool(true))
    }

    @Test("the vocabulary is derived from the live tables, longest phrase first")
    func vocabularyIsDerived() {
        let v = Continuations.vocabulary
        #expect(v.count > 150, "only \(v.count) words")
        // Adding a verb or a style must extend the decoder automatically, so
        // every canonical verb has to be present.
        for verb in Verb.allCases { #expect(v.contains(verb.canonical)) }
        // Multi-word phrases sort before single words, because a decoder
        // matching greedily must see `call that` before `call`.
        let firstSingle = v.firstIndex { !$0.contains(" ") } ?? 0
        let lastMulti = v.lastIndex { $0.contains(" ") } ?? 0
        #expect(lastMulti < firstSingle, "phrases are not sorted first")
        #expect(!v.contains(""))
    }
}
