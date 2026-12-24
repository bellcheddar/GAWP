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
    /// MEMOISED, because the random walk asks the same questions constantly.
    ///
    /// `allowed(after:)` calls this once per VOCABULARY WORD per position, so
    /// a 200-statement sample is hundreds of thousands of parses — and the
    /// prefixes recur: every walk that starts `show` asks about `show the`,
    /// `show the protein`, and so on. `gawp-cli constrain 200` took **29.7 s**,
    /// which was 63% of the entire Phase 1–3 audit.
    ///
    /// Safe to cache because this is a pure function of its input: the
    /// grammar is static and `Canon.parse` keeps no state across calls. The
    /// cache is therefore a memo, not a mutable model.
    ///
    /// LOCKED, because swift-testing runs tests in PARALLEL. A static
    /// mutable dictionary without a lock is the same defect as the static
    /// counter that raced in the blend tests earlier in this build — and a
    /// data race here would corrupt the grammar's own answers.
    private final class ViabilityCache: @unchecked Sendable {
        private var store: [String: Viability] = [:]
        private let lock = NSLock()
        func value(for key: String, compute: () -> Viability) -> Viability {
            lock.lock()
            if let hit = store[key] { lock.unlock(); return hit }
            lock.unlock()
            // Computed OUTSIDE the lock: `Canon.parse` is the expensive part
            // and holding a global lock across it would serialise every
            // parallel test in the suite.
            let v = compute()
            lock.lock()
            store[key] = v
            lock.unlock()
            return v
        }
    }
    private static let viabilityCache = ViabilityCache()

    public static func viability(of words: [String]) -> Viability {
        guard !words.isEmpty else { return .viablePrefix }
        let text = words.joined(separator: " ")
        return viabilityCache.value(for: text) {
            uncachedViability(text)
        }
    }

    private static func uncachedViability(_ text: String) -> Viability {
        do {
            _ = try Canon.parse(text)
            return .complete
        } catch let e as GrammarError {
            switch e {
            case .unexpectedEnd:
                return .viablePrefix
            // **A RELATIVE CAMERA MOVE IS DEAD, NOT A PREFIX.** `zoom in`
            // is not the start of a longer sentence that works: GAWP's
            // camera sentences are absolute and no continuation rescues it.
            // Saying `.dead` keeps the token out of the decoder's mask, so
            // the fine-tuned model cannot emit a sentence the parser will
            // refuse.
            case .relativeCameraMove:
                return .dead
            // **TWO STATEMENTS IS DEAD TOO.** `show only the ligand` is not
            // the start of a longer sentence that works — it is a complete
            // request the command layer answers with two lines — so the
            // decoder's mask must not offer the model a prefix it would
            // then have to finish as one statement.
            case .meansTwoStatements:
                return .dead
            // **AND A REFUSAL THAT CARRIES ITS OWN ADVICE IS DEAD.** `extend
            // the selection to whole residues` and `split the chains` are
            // complete requests, not prefixes: the first asks for something
            // GAWP's `residues` already does and the second for a thing GAWP
            // does not have, so no continuation of either rescues it. Saying
            // `.dead` keeps the words out of the decoder's mask, which is
            // the whole reason this switch is exhaustive — a prefix offered
            // here is a sentence the model would emit and the parser would
            // then refuse.
            case .refusedWithAdvice:
                return .dead
            // **AND A MEASUREMENT WITHOUT ITS TWO THINGS IS DEAD.** `show
            // hydrogen bonds` is a complete request that GAWP answers by
            // naming the `measure … between … and …` form; no continuation
            // of THAT verb rescues it, because the fix is a different verb.
            // Offering the model a prefix it would have to finish as a
            // `show` is how a masked decoder emits a sentence the parser
            // then refuses.
            // **NOT A COLOURING IS DEAD — UNLESS IT IS THE FIRST WORD OF
            // ONE.** `colour the protein by bananas` is dead: no
            // continuation rescues it. But `colour the protein by local`
            // is the start of `local resolution`, and `by secondary` of
            // `by secondary structure`. The parser cannot match a two-word
            // spelling against one token, so it falls to the open slot and
            // the new refusal fires on a prefix that is perfectly alive.
            //
            // Calling those dead would keep the decoder from ever reaching
            // `local resolution`, `secondary structure` or `temperature
            // factor` — the guard would quietly remove three colourings
            // from the list it exists to protect. This is the whole reason
            // the case is not a plain `return .dead`.
            case .notAColouring(_, let said):
                return ColourProperty.beginsAColouring(said)
                    ? .viablePrefix : .dead
            // **AND A SENTENCE WITH TOO MANY `and`s IS DEAD.** Adding words
            // to it only adds conjuncts, so no continuation rescues it; the
            // shorter spelling is a different sentence. Keeping it out of
            // the decoder's mask also keeps the model from being led down a
            // chain it cannot finish.
            case .tooManyConjuncts:
                return .dead
            case .nothingMayFollow:
                return .dead
            // **CANNOT REACH HERE**, and said rather than defaulted.
            // `Script.parse` wraps a line's error to say which line it was
            // on; `Canon.parse` above is given ONE statement and never
            // wraps. A `default` would have swallowed it silently and
            // called a viable prefix dead if that ever changed.
            case .onLine(_, _, let inner):
                return uncachedViability(inner.description)
            case .expected(_, let got):
                // "end" is the sentinel the parser uses when it ran out of
                // input — and it is spelled more than one way, which is itself
                // a trap: the `between` clause reports "end of statement"
                // rather than "end", so `measure hydrogen bonds between` was
                // classified DEAD while the full statement parses.
                if got.hasPrefix("end") { return .viablePrefix }
                // A TRAILING CLAUSE KEYWORD always awaits an operand, so the
                // statement is incomplete rather than wrong.
                //
                // `colour the protein in` was dead while `colour the protein in
                // light grey` is complete: with nothing after `in` the parser
                // does not recognise it as a modifier head at all and reports
                // the leftover token. Every keyword that opens a clause has the
                // same shape of failure, so they are handled as a class rather
                // than one sentinel at a time.
                // The asymmetry that decides how to classify a doubtful
                // prefix: a false `viablePrefix` costs only exploration, since
                // the finished statement is still validated by a full parse,
                // while a false `dead` permanently removes part of the
                // language from what the decoder can reach. So doubt resolves
                // to viable.
                // The extracted function takes the joined TEXT, so the last
                // word comes from splitting it rather than from the array the
                // caller used to hold.
                if let last = text.split(separator: " ").last?.lowercased(),
                   Self.clauseOpeners.contains(String(last)) {
                    return .viablePrefix
                }
                // A clause opener the parser could not consume means that
                // clause is unfinished, wherever it sits. `colour atoms by
                // B-factor from 0` reports the leftover `from`, because
                // `from N to M` needs all four tokens — the statement is
                // incomplete, not wrong.
                if Self.clauseOpeners.contains(got.lowercased()) {
                    return .viablePrefix
                }
                // A real token in the wrong place USUALLY cannot be repaired —
                // but it can be the first word of a MULTI-WORD TERMINAL, and
                // treating that as dead made the mask unsound in the other
                // direction: sound, in that it never emits an invalid
                // statement, but INCOMPLETE, because it could never reach one.
                //
                // `show atoms as ball` was dead while `show atoms as ball and
                // stick` is complete, so under constrained decoding the model
                // could not generate that style at all — nor `hydrogen bonds`,
                // `radius of gyration`, `centre of mass`, `buried area`,
                // `local resolution`, or any stepped colour. Task 3.1's 100%
                // validity was therefore partly achieved by making a large
                // part of the language unreachable, which is the opposite of
                // what the mask is for.
                //
                // Found by replaying the evaluation's invalid predictions
                // through the mask token by token and noticing it claimed it
                // would have blocked a LEGAL word.
                let words = text.split(separator: " ").map(String.init)
                return beginsMultiWordTerminal(words) ? .viablePrefix : .dead
            case .unknownWord, .unknownVerb, .nestedBoolean,
                 .danglingReference, .malformedBinding:
                return .dead
            }
        } catch {
            return .dead
        }
    }

    /// Words that open a clause and therefore cannot legally end a statement.
    ///
    /// A statement ending in one of these is an incomplete PREFIX, never a
    /// dead end — the operand simply has not been generated yet. Without this
    /// the mask blocked `in`, `between`, `of`, `within` and the rest, making
    /// every clause that uses them unreachable under constrained decoding.
    static let clauseOpeners: Set<String> = [
        "in", "of", "as", "by", "with", "to", "over", "about", "for", "from",
        "between", "within", "than", "and", "or", "named", "touching", "that",
        "mutated", "present", "missing", "more", "at", "without",
        "the", "their",
    ]
    // `above` and `below` are deliberately ABSENT. They are comparators that
    // need a property BEFORE them, not clause openers awaiting an operand:
    // `hide water above` can never become legal, while `select residues with
    // B-factor above` is already viable through the end-of-input branch, since
    // the parser reports a missing NUMBER rather than a misplaced token. Adding
    // them made a genuinely dead prefix look viable, which an existing test
    // caught.

    /// Multi-word terminals the grammar accepts, longest first.
    ///
    /// Read from the live vocabulary tables rather than listed here, for the
    /// same reason the corpus generator reads them: a copy drifts the moment a
    /// style or measurement kind is added, and the drift would silently shrink
    /// the reachable language again.
    public static let multiWordTerminals: [String] = {
        var out = Set<String>()
        for p in Vocab.stylePhrases where p.contains(" ") { out.insert(p) }
        for p in Vocab.measureKinds where p.contains(" ") { out.insert(p) }
        for p in Vocab.entityPhrases.map(\.0) where p.contains(" ") { out.insert(p) }
        for p in Vocab.properties where p.contains(" ") { out.insert(p) }
        for p in Vocab.materials where p.contains(" ") { out.insert(p) }
        // Stepped colours: `light grey`, `pale cyan`, `deep blue`, …
        for step in Vocab.steps {
            for hue in Vocab.hues { out.insert("\(step) \(hue)") }
            for n in Vocab.neutrals { out.insert("\(step) \(n)") }
        }
        // Verb phrases and other fixed multi-word forms.
        for p in Vocab.verbPhrases.map(\.0) where p.contains(" ") { out.insert(p) }
        out.insert("call that")
        out.insert("call those")
        out.insert(Parser.callTheSelection)
        return out.sorted { $0.count > $1.count }
    }()

    /// Whether the TAIL of `words` is a proper prefix of a multi-word terminal,
    /// so some continuation could still complete it.
    static func beginsMultiWordTerminal(_ words: [String]) -> Bool {
        let lower = words.map { $0.lowercased() }
        // Try progressively longer tails: the offending token may be the first
        // word of the terminal, or the second of three, and so on.
        let maxTail = min(lower.count, 4)
        for tailLength in 1...maxTail {
            let tail = lower.suffix(tailLength).joined(separator: " ")
            for terminal in multiWordTerminals
            where terminal.count > tail.count && terminal.hasPrefix(tail + " ") {
                return true
            }
        }
        return false
    }

    /// Every word that may legally follow `prefix`.
    ///
    /// Returned as the full set per step rather than tested per candidate, so a
    /// decoder makes one call per token position instead of one per vocabulary
    /// entry.
    /// The trace flag is read ONCE, not per call.
    ///
    /// `ProcessInfo.processInfo.environment` builds a dictionary of the whole
    /// environment, and this read sat inside a function the random walk calls
    /// thousands of times per run. Free to fix and it was never the point of
    /// the function.
    private static let traceContinuations =
        ProcessInfo.processInfo.environment["GAWP_TRACE_CONTINUATIONS"] != nil

    public static func allowed(after prefix: [String]) -> Set<String> {
        var out = Set<String>()
        let trace = traceContinuations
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
        set.formUnion(Vocab.referents)
        set.formUnion(Vocab.articles)
        // **THE RELATIVE ZOOM WORDS, 2026-12-19.** Without these the mask
        // could not emit `zoom out` even though the parser accepts it — the
        // same defect the eight PLIP measurement kinds had on the same day,
        // and found the same way: by asking `gawp-cli allowed zoom` what it
        // offers rather than by asking whether the sentence parses.
        set.formUnion(Vocab.zoomCloser)
        set.formUnion(Vocab.zoomFurther)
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
        // 16, measured rather than assumed. When the mask became complete,
        // abandonment rose from 3% to 26%, and the obvious explanation was
        // that longer statements had become reachable and the walk was running
        // out of room. Raising this to 24 was tried and made NO difference
        // (7,470 produced against 7,410) while being several times slower, so
        // the explanation was wrong.
        //
        // The real cause is corner-painting: a permissive mask lets the walk
        // enter a prefix that is viable in isolation but has no legal
        // continuation in context, and `allowed` then comes back empty. That is
        // the exploration cost of resolving doubt to viable, and it is a
        // property of this uniform random-walk HARNESS rather than of
        // inference — a model's distribution does not wander into corners the
        // way a uniform sampler does, and the mask is applied to its top-k
        // tokens rather than the whole vocabulary.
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
