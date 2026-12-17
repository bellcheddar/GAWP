import Testing
import Foundation
@testable import GAWPGrammar
import GAWPCorpus

@Suite("Constrained decoding")
struct ContinuationTests {

    /// Task 3.1's criterion, at a size CI can afford. The full 10,000-decode
    /// run lives in `gawp-cli constrain` and is recorded in BENCHMARKS.md.
    ///
    /// 100% is true BY CONSTRUCTION, because every step consulted the parser
    /// rather than an approximation of it. That is the point: the Phase 1
    /// automaton managed only 35%.
    /// **SEEDED, 2026-11-27.** This used `SystemRandomNumberGenerator`, so
    /// the two thresholds below were dice: the walk's abandonment rate
    /// varies run to run, and the gate failed on `produced > 60` and
    /// `abandoned < produced` for a commit that then passed three standalone
    /// runs in a row. `invalid == 0` — the criterion the test exists for —
    /// held in every one of them, which is how it was clear the failure was
    /// the instrument rather than the grammar.
    ///
    /// A test that fails on a build that is fine is the same defect as one
    /// that passes on a build that is not; it just costs differently. With a
    /// seed the thresholds are facts about the mask rather than about the
    /// afternoon, and a change that genuinely moves them still fails.
    @Test("every constrained sample parses")
    func allSamplesParse() async {
        // **ONE SEED PER WALK, SO THE WALKS CAN RUN AT ONCE.**
        //
        // This was 288 s of GAWPGrammarTests' 359 s — 80% of the bundle in
        // one test — and none of it was waste: `allowed(after:)` asks
        // `viability` once per VOCABULARY WORD per position, the memo on
        // `viability` already removes the repeats, and what is left is
        // roughly 288,000 distinct parses at about a millisecond each.
        //
        // The walks are independent of each other. The only thing
        // chaining them was a single `rng` threaded through all of them, so
        // each walk now derives its own seed from the base. The SET of
        // statements this samples changes — a walk drawing from seed
        // `base + i` is not the walk that drew from the shared stream — but
        // it is still exactly reproducible from the base, which is what the
        // seed is for. 24 cores instead of one.
        let base: UInt64 = 20_261_127
        let place: @Sendable (String) -> String? = { last in
            switch last {
            case "load", "fetch": "1ubq"
            case "chain", "chains": "A"
            case "above", "below", "than": "50"
            case "to": "120"
            default: nil
            }
        }
        // **THE SAMPLE, RAISED FROM 120 TO 360 ON 2026-12-17, with the
        // thresholds below rewritten as the same FRACTIONS of it.**
        //
        // Adding `clip` — the 27th verb — took this from passing to exactly
        // 60 produced of 120, one short of its `> 60` bound, with `invalid
        // == 0`: every sample that completed still parsed. A walk is uniform
        // over the verbs, so each new verb thins the per-verb sample, and a
        // bound of "more than half" measured on 120 walks sits close enough
        // to its own noise that a verb can push it over.
        //
        // **CHECKED BEFORE CHANGING ANYTHING, because the other explanation
        // is a dead end in the new verb** — a prefix the mask lets the walk
        // enter and cannot finish, which would be a real defect and not a
        // statistic. `gawp-cli allowed` gives `clip the view to 12` and
        // `zoom the view to 12` the same 122 continuations and the same
        // "may end here", at every prefix of both. They are the same shape
        // and they behave the same.
        //
        // So the sample was too small, and the BOUND is unchanged: still
        // "more than half complete", still "none may be invalid", still
        // "abandonment does not exceed completion". Tripling the walks
        // sharpens the estimate without weakening a single rule — lowering
        // the bound instead would have silenced the check rather than
        // answered it.
        let walks = 360
        var produced = 0, invalid = 0, abandoned = 0
        let tally = await withTaskGroup(
            of: (produced: Int, invalid: Int).self
        ) { group in
            for i in 0..<walks {
                group.addTask {
                    var rng = SeededRNG(seed: base &+ UInt64(i))
                    guard let words = Continuations.randomStatement(
                        using: &rng, placeholder: place) else {
                        return (0, 0)
                    }
                    let text = words.joined(separator: " ")
                    return (1, (try? Canon.parse(text)) == nil ? 1 : 0)
                }
            }
            var p = 0, bad = 0
            for await r in group { p += r.produced; bad += r.invalid }
            return (produced: p, invalid: bad)
        }
        produced = tally.produced
        invalid = tally.invalid
        abandoned = walks - produced
        #expect(produced > walks / 2,
                "only \(produced) of \(walks) produced")
        #expect(invalid == 0, "\(invalid) of \(produced) samples did not parse")
        // Abandonment is the EXPLORATION cost of a permissive mask, not a
        // validity failure. It rose from 3% to 26% when the mask was made
        // complete, because resolving doubt to `viablePrefix` lets a uniform
        // random walk enter prefixes that are viable in isolation and have no
        // legal continuation in context. Raising the word limit to 24 was tried
        // and changed nothing, which ruled out the length explanation.
        //
        // **26% IS NO LONGER THE FIGURE.** Measured 2026-12-01 at 365b34d,
        // and again after that day's grammar changes: 66 produced and 54
        // abandoned of 120, which is 45%, and six walks above the bound
        // below. The language grew by ten verbs between the two numbers.
        // Nothing here was changed; this is so the next reader does not take
        // a failure of this bound for a sudden one.
        //
        // The threshold is loose on purpose: validity is the gate, and a tight
        // bound here would be a bound on how adventurous the mask is allowed to
        // be — which is backwards, since a false `dead` costs language while a
        // false `viablePrefix` costs only time.
        #expect(abandoned < produced, "\(abandoned) abandoned of \(produced)")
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

@Suite("Constrained decoding · the mask must be complete as well as sound")
struct MaskCompletenessTests {

    /// THE BUG THAT MADE TASK 3.1'S 100% MISLEADING.
    ///
    /// `viability` returned `.dead` for any `expected(_, got: <real token>)`,
    /// and a multi-word terminal's first word throws exactly that. So
    /// `show atoms as ball` was dead while `show atoms as ball and stick`
    /// parses — the mask could never reach that style, nor `hydrogen bonds`,
    /// `radius of gyration`, `centre of mass`, `buried area`, or any stepped
    /// colour. The mask was SOUND (it never emitted an invalid statement) and
    /// INCOMPLETE (it could not reach a large part of the language), so 100%
    /// validity was partly achieved by making the language smaller.
    ///
    /// Found by replaying the evaluation's invalid predictions through the mask
    /// token by token and noticing it claimed it would have blocked a LEGAL
    /// word.
    @Test("no prefix of a legal statement is ever dead")
    func legalStatementsHaveNoDeadPrefix() {
        let statements = [
            "show atoms as ball and stick",
            "measure hydrogen bonds between ATP and chain A",
            "measure contacts between chain A and chain B",
            "measure the buried area between the mutant and wild type",
            "measure the radius of gyration of the protein",
            "measure the centre of mass of the ligand",
            "colour the protein in light grey",
            "show the protein as cartoon in light grey, 60% transparent",
            "show ATP as sticks with yellow carbons",
            "show sidechains without hydrogens as sticks",
            "select residues within 4.5 Å of ATP",
            "align the mutant to wild type by their CA atoms",
            "colour atoms by B-factor from 0 to 35",
        ]
        for s in statements {
            let words = s.split(separator: " ").map(String.init)
            for n in 1..<words.count {
                let prefix = Array(words[0..<n])
                let v = Continuations.viability(of: prefix)
                let shown = prefix.joined(separator: " ")
                let why = "\"\(shown)\" is a prefix of a legal statement but "
                        + "the mask calls it dead"
                #expect(v != .dead, "\(why)")
            }
            // And the whole thing parses.
            #expect(Continuations.viability(of: words) == .complete, "\(s)")
        }
    }

    /// Completeness must not have cost soundness. A genuinely illegal token
    /// still has to be dead, or the mask stops guaranteeing validity — which
    /// is the only thing it is for.
    @Test("a genuinely wrong token is still dead")
    func soundnessRetained() {
        // Note what is NOT in this list. `colour the protein in bananas
        // carbons` and `select residues with banana above 5` both PARSE: the
        // first reads `in bananas carbons` as a structure scope, and the
        // second is accepted because `consumeProperty` falls back to any bare
        // word, so that an mmCIF file's own numeric column can be named. Both
        // are the "parsing is not executability" case the command layer
        // rejects by checking what resolves — not mask failures, and the mask
        // must not pretend otherwise.
        // An invalid STYLE is the reliable dead case, because the style
        // vocabulary is closed. `show the protein as cartoon as surface` is
        // NOT here: two `as` modifiers genuinely parse, contradictory or not,
        // so expecting it to be dead would have been testing my assumption
        // rather than the grammar.
        for s in ["show the protein as banana",
                  "show atoms as tueb",
                  "show metals as emsh",
                  "show (the protein) as cartoon"] {
            let words = s.split(separator: " ").map(String.init)
            #expect(Continuations.viability(of: words) == .dead,
                    "\"\(s)\" should be dead")
        }
    }

    /// A trailing clause keyword awaits an operand, so it is incomplete rather
    /// than wrong. Without this the mask blocked `in`, `between`, `of` and the
    /// rest, making every clause that uses them unreachable.
    @Test("a trailing clause keyword is a viable prefix")
    func trailingKeywords() {
        for s in ["colour the protein in",
                  "measure hydrogen bonds between",
                  "measure hydrogen bonds between ATP",
                  "select residues within",
                  "show the protein as",
                  "align the mutant to",
                  "show sidechains without"] {
            let words = s.split(separator: " ").map(String.init)
            #expect(Continuations.viability(of: words) != .dead,
                    "\"\(s)\" awaits an operand and should not be dead")
        }
    }

    /// The multi-word terminal table is read from the LIVE vocabulary, so it
    /// cannot drift out of step with the parser and silently shrink the
    /// reachable language again.
    @Test("the terminal table comes from the live vocabulary")
    func terminalsAreLive() {
        let t = Continuations.multiWordTerminals
        #expect(t.contains("ball and stick"))
        #expect(t.contains("hydrogen bonds"))
        #expect(t.contains("radius of gyration"))
        #expect(t.contains("centre of mass"))
        #expect(t.contains("light grey"))
        // Every multi-word style the grammar knows is present.
        for style in GrammarVocabulary.styles where style.contains(" ") {
            #expect(t.contains(style), "\(style) is missing from the table")
        }
        // Longest first, so the longest match wins.
        for (a, b) in zip(t, t.dropFirst()) {
            #expect(a.count >= b.count, "table is not sorted longest-first")
        }
    }
}
