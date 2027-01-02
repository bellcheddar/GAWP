import Foundation

// GRAMMAR.md §5.1 filters and §3 modifiers.
extension Parser {

    // MARK: head detection (non-consuming)

    /// **WHETHER A MULTI-WORD FLAG STARTS AT THE CURSOR**, without
    /// consuming it.
    ///
    /// This test was written out longhand in THREE places — the `not`
    /// branch above, the `well`/`a` arm below, and the adjective loop in
    /// `Parser.swift` — and the fourth caller is what made `at a crystal
    /// contact` unparseable: `filterHead()`'s `at` arm answered only for
    /// `at frame 3`, so a phrase `Vocab.multiWordFlags` already listed
    /// reached no filter at all and the statement died on *Expected end of
    /// statement, found "crystal"*. One function, so a fifth spelling is
    /// recognised everywhere at once.
    func multiWordFlagHere(offset: Int = 0) -> String? {
        for phrase in Vocab.multiWordFlags.sorted(by: {
            $0.split(separator: " ").count > $1.split(separator: " ").count
        }) {
            let words = phrase.split(separator: " ").map(String.init)
            var ok = true
            for (k, w) in words.enumerated() {
                guard let t = peek(k + offset), t.lower == w else {
                    ok = false; break
                }
            }
            if ok { return phrase }
        }
        return nil
    }

    func filterHead() -> String? {
        guard let c = cur else { return nil }
        if c.lower == "not", let n = peek(1) {
            if Vocab.flagFilters.contains(n.lower)
                || isFilterKeyword(n.lower) { return "not" }
            // A MULTI-WORD flag after `not`. Without this,
            // `not well supported by density` — the example SYMMETRY_MAPS.md
            // §2.4 names as the thing that must work — reached no code at all:
            // this early return runs BEFORE the switch, so a `case "not"`
            // added further down was dead code behind it.
            if multiWordFlagHere(offset: 1) != nil { return "not" }
            return nil
        }
        // "mutated from", "that moved", "present in", "missing from" outrank the
        // same-named flag filters.
        if let n = peek(1) {
            if c.lower == "mutated" && n.lower == "from" { return "mutated" }
            if c.lower == "present" && n.lower == "in" { return "present" }
            if c.lower == "missing" && n.lower == "from" { return "missing" }
        }
        if Vocab.flagFilters.contains(c.lower) { return c.lower }

        switch c.lower {
        case "in":
            // **`in contact with X` IS `touching X`**, and it has to be
            // recognised HERE as well as in the clause below, or the clause
            // is dead code behind this detector — which is precisely what
            // the comment on `the` forty lines down records happening
            // twice before in this same function.
            //
            // Marc asked for the phrase on 2026-11-26. Three tokens, so it
            // is tested before the bare `in` can claim the word and scope
            // the statement to a structure called "contact".
            if peek(1)?.lower == "contact", peek(2)?.lower == "with" {
                return "in contact with"
            }
            // `in chain A` is a filter; `in light grey` is a modifier.
            guard let n = peek(1) else { return nil }
            if n.lower == "chain" || n.lower == "chains" { return "in" }
            return colourAhead(1) == nil ? "in" : nil
        case "contacting":
            return "contacting"
        case "with":
            // `with ipTM below 0.7` is a filter; `with cyan carbons` is a modifier.
            if let c2 = peek(2), Vocab.comparators.contains(c2.lower) { return "with" }
            if let c2 = peek(2), c2.lower == "above" || c2.lower == "below" { return "with" }
            // **`with atom count above 9`: A PROPERTY OF TWO WORDS**,
            // 2026-12-31. The comparator is one token further on, so the
            // clause was not a filter and — the failure described below —
            // became a decoration: `select residues with atom count above
            // 9` selected all 3,070 atoms, and so did `above 9000`.
            //
            // ANY two words, not only those two. `with banana count above
            // 9` selected everything as well, and a property nobody has
            // is for the engine to refuse by name (“this structure
            // carries no banana count values”), not for the grammar to
            // wave through as a decoration.
            if let a = peek(1), a.kind == .word,
               !Vocab.articles.contains(a.lower),
               let b = peek(2), b.kind == .word,
               let c3 = peek(3),
               Vocab.comparators.contains(c3.lower) || c3.lower == "between" {
                return "with"
            }
            // **AND THE SAME SENTENCE WITH AN ARTICLE IN IT — 2026-12-25.**
            //
            // The comparator sits at `peek(2)` only when the property is
            // one token. `with a B-factor above 50` puts "a" there and
            // the comparator at `peek(3)`, so this returned nil, the
            // clause was not a filter, and the statement-level `with`
            // took it as a DECORATION.
            //
            // The cost was silent and total: `select residues with a
            // B-factor above 50` selected ALL 3,070 atoms of 1ATP, while
            // `select residues with B-factor above 50` selected 643. A
            // decoration on `select` narrows nothing and says nothing,
            // so the sentence read as the bare noun. **A filter that
            // fails OPEN is worse than one that refuses** — a reader
            // seeing the whole protein highlighted concludes every
            // residue is above 50.
            //
            // Found by the control rather than the case: `above 10000`
            // returned the same 3,070 as `above 1.5`.
            //
            // `with a label` is unharmed: nothing follows "label", so
            // neither branch here fires and it stays a decoration.
            if let a = peek(1), Vocab.articles.contains(a.lower),
               let c3 = peek(3),
               Vocab.comparators.contains(c3.lower)
                || c3.lower == "above" || c3.lower == "below"
                || c3.lower == "between" {
                return "with"
            }
            // The same clause without an article: the comparator sits one
            // token earlier. `between` has to be named in BOTH places or
            // the range form falls through to the decoration branch and
            // fails open, which is the defect it was added to fix.
            if let c2 = peek(2), c2.lower == "between" { return "with" }
            return nil
        case "at":
            guard let n = peek(1) else { return nil }
            // Members only. `at 3 sigma` is a CONTOUR LEVEL and belongs to
            // modifierHead — claiming it here made `show the difference map at
            // 3 sigma` unparseable, because modifierHead defers to filterHead
            // and so never saw it.
            if ["frame", "model", "seed", "class", "state"].contains(n.lower) {
                return "at"
            }
            // **AND THE PREPOSITIONAL SPELLING OF A MULTI-WORD FLAG**:
            // `residues at a crystal contact`, which is how
            // `SYMMETRY_MAPS.md` §1.5 writes it. Tested after the members
            // so `at frame 3` keeps its meaning.
            return multiWordFlagHere() != nil ? "at" : nil
        case "well", "a":
            // Heads of the multi-word flags in ANNOTATION.md §7's list.
            if multiWordFlagHere() != nil { return c.lower }
            return nil
        case "without":
            // GRAMMAR.md §5.4: "Unary negation on a single filter is legal —
            // `not buried`, `without hydrogens`." The second form was
            // specified and did not parse; found while driving the PyMOL
            // translator, where `sidechain and not hydro` is the single
            // commonest idiom it could not render and was 316 of 3,000 scripts.
            guard let n = peek(1) else { return nil }
            return Vocab.entityPhrases.contains(where: { $0.0 == n.lower })
                || Vocab.entitySynonyms[n.lower] != nil ? "without" : nil
        case "the":
            // §5.1's `"the equivalent" entity "of" structure-ref`, and ONLY
            // that: `the` is otherwise an article, and claiming it here
            // unconditionally would make `show the protein` a filter head
            // and break every statement in the language.
            //
            // Two tables had to change for this filter to be reachable —
            // this one and the clause switch — and the clause alone was dead
            // code behind this `default: return nil`. The comment forty
            // lines above records the identical thing happening to
            // `not well supported by density`, in this same function.
            return peek(1)?.lower == "equivalent" ? "the" : nil
        case "equivalent":
            // Without the article, for a user who drops it.
            return "equivalent"
        case "from":
            // THE SAME DISCRIMINATION, ON BOTH SIDES. `from` heads a
            // distance filter — `more than 6 Å from the ligand` — and also
            // §4's `look at ATP from the front`. `modifierHead` declines it
            // unless a direction follows; this must decline it when one
            // does, or the noun-phrase parser claims `from` first and
            // `look at the ligand from top` fails with "expected a residue
            // number, found top".
            //
            // Measured: `from the front` parsed before this and `from top`
            // did not, because a bare name backtracked out of the filter and
            // an entity did not. Half-working is the worst state for a
            // discrimination like this — it looks built.
            if peek(1)?.lower == "the", let d = peek(2)?.lower,
               Vocab.directions.contains(d) { return nil }
            if let n = peek(1)?.lower, Vocab.directions.contains(n) {
                return nil
            }
            return isFilterKeyword("from") ? "from" : nil
        case "of", "within", "touching", "named", "when", "that", "mutated",
             "present", "missing", "more", "near", "coordinating",
             "coordinated", "surrounding":
            return isFilterKeyword(c.lower) ? c.lower : nil
        case "bound":
            // Only as `bound to`; the bare participle is an adjective in
            // `bound water` and must not be taken from it.
            return peek(1)?.lower == "to" ? "bound" : nil
        case "interacting":
            // Only as `interacting with`; the bare participle is not a
            // filter head and claiming it would take the word from
            // anything else — the rule `close` follows two cases down.
            return peek(1)?.lower == "with" ? "interacting" : nil
        case "close":
            // Only as `close to`; `close` alone is not a filter head and
            // claiming it would take the word from anything else.
            return peek(1)?.lower == "to" ? "close" : nil
        default:
            return nil
        }
    }

    private func isFilterKeyword(_ w: String) -> Bool {
        // `the`/`equivalent` ARE FILTER HEADS. §5.1 lists
        // `"the equivalent" entity "of" structure-ref` among the filters,
        // and this gate decides whether a filter is even attempted — so the
        // clause I had just written was dead code behind it, exactly as the
        // comment eighty lines above records happening to `not well
        // supported by density`.
        //
        // The same file, the same shape of mistake, and the note explaining
        // it was already there. A keyword table and a clause table have to
        // be changed together, and nothing makes that true but remembering.
        ["in", "of", "within", "touching", "named", "when", "from", "that",
         "mutated", "present", "missing", "more", "with", "at",
         "without", "through", "the", "equivalent",
         "in contact with", "contacting", "surrounding", "interacting", "bound",
         "near", "close", "coordinating", "coordinated"].contains(w)
    }

    /// A target preposition the canonical grammar spells `to`.
    ///
    /// Separate from `modifierHead()` because that function is verb-blind
    /// and these words mean other things elsewhere: `with` is a decoration
    /// in `show … with shadows` and a property in `label … with residue
    /// name`. Only `align` and `compare` reach this.
    func targetSynonymHead(verb: Verb?) -> String? {
        guard let verb, Vocab.takesTarget.contains(verb), let c = cur,
              Vocab.targetSynonyms.contains(c.lower) else { return nil }
        return c.lower
    }

    /// True when a STYLE begins at `offset`.
    ///
    /// A prefix match, not an equality one: `ball and stick` is a style
    /// whose first word is `ball`, and a single-token check missed it --
    /// `show the ligand in ball and stick` came back "Nested boolean logic
    /// is not permitted" because `and` was read as a conjunction.
    func styleAhead(_ offset: Int) -> Bool {
        guard let n = peek(offset) else { return false }
        if Vocab.styleSynonyms[n.lower] != nil { return true }
        // The multi-word synonyms need the same prefix treatment the
        // multi-word style PHRASES have always had, or `show the protein in
        // ball & stick` reads `&` as a conjunction.
        if Vocab.styleSynonyms.keys.contains(where: {
            $0.hasPrefix(n.lower + " ")
        }) { return true }
        return Vocab.stylePhrases.contains {
            $0 == n.lower || $0.hasPrefix(n.lower + " ")
        }
    }

    /// True when the parser is reading a `measure` and a `to` follows,
    /// which makes a `from` the first of two operands rather than a
    /// direction or the start of a range.
    var measureOperandsAhead: Bool {
        guard verbIsMeasure else { return false }
        return (i..<t.count).contains { t[$0].lower == "to" }
    }

    /// Whether the token ahead begins a modifier clause.
    ///
    /// **`afterObject` IS NOT A CONVENIENCE.** A modifier modifies
    /// something, so before the object has been read there is nothing for
    /// one to attach to — and the bare-colour shorthand below would
    /// otherwise swallow the object itself. `load blue` parsed as an
    /// `inColour` modifier with NO OBJECT and rendered `load in blue`,
    /// which means nothing and does nothing; `select blue`, `show blue`
    /// and `hide blue` did the same. Nothing refused and nothing warned,
    /// which is the silent wrong answer R2 forbids.
    ///
    /// Recorded in `GRAMMAR.md`'s log on 2026-11-24 and left for the
    /// author, because the obvious fix — requiring `load` to take an
    /// object before a colour clause is allowed — touches §4, §5 and the
    /// canonical forms. This one does not: the shorthand still works
    /// wherever it meant anything (`colour them red` becomes
    /// `colour them in red`), and no valid sentence can need a colour
    /// clause with nothing to colour.
    func modifierHead(afterObject: Bool = true) -> String? {
        guard let c = cur else { return nil }
        if c.kind == .comma { return "," }
        if c.kind == .percent { return "%" }
        switch c.lower {
        case "as", "to", "over", "between", "about", "for", "by": return c.lower
        // `spin around y` is `spin about y`. It parsed bare only by
        // accident -- "around y" became the OBJECT, which `Spin.axis` did
        // not recognise as `nothing` so it fell through to the default y --
        // and `spin the protein around y` was refused outright. One spelling
        // worked by luck and the other did not work at all.
        //
        // **SPIN ONLY.** The first version claimed `around` for every verb
        // and broke `show the protein as surface with 6 Å carve AROUND the
        // ligand` -- §3's "most common surface idiom in med-chem figures" --
        // which came back "Expected end of statement, found ligand". Caught
        // by the Phase 4 acceptance suite, not by any unit test: I applied
        // the per-verb discipline to `with` and `from` and then took a word
        // globally two edits later.
        case "around": return verbIsSpin ? "about" : nil
        // `slice the map through ATP` (SYMMETRY_MAPS.md §2.3).
        case "through": return "through"
        // `look at ATP from the front` (GRAMMAR.md §4). `from` already
        // belongs to `filterHead` — `more than 6 Å from the ligand` — so it
        // is claimed here ONLY when a direction follows, the same
        // discrimination `at` needs for `at 3 sigma`. Claiming it
        // unconditionally would break every distance filter in the corpus.
        case "from":
            let next = peek(1)?.lower
            if next == "the", let d = peek(2)?.lower,
               Vocab.directions.contains(d) { return "from-direction" }
            if let next, Vocab.directions.contains(next) {
                return "from-direction"
            }
            // `measure the distance from A to B` -- a second operand follows
            // a `to` later in the statement. Checked by looking for that
            // `to`, so a `from` with no `to` after it is left alone and
            // still reaches the filter that wants it.
            if measureOperandsAhead { return "from-operand" }
            return nil
        case "in":
            // `show the protein in cartoon` means `as cartoon`. Returning
            // "as" sends it to the style branch, which skips the preposition
            // and matches the style -- so it RENDERS as `as cartoon` and the
            // script stays in §4's canonical form.
            if styleAhead(1) { return "as" }
            return colourAhead(1) != nil ? "in" : nil
        case "with": return filterHead() == nil ? "with" : nil
        // `without arrows` IS IN `STYLE.md` §3 AND DID NOT PARSE.
        //
        // §3's decoration list ends `with labels · with flat sheets ·
        // without arrows`, and the grammar had no `without` modifier at all:
        // the word was claimed only by `filterHead` for `without hydrogens`
        // (GRAMMAR.md §5.4), so `show the protein as cartoon without arrows`
        // came back *Expected end of statement, found "without"*. The
        // decoration existed in `Style.swift`, was mapped in
        // `Scene.decorations`, and named a phrase nobody could say.
        //
        // The discrimination is the one `with` already uses on the line
        // above, and the one `from` needs for `from the front`: the FILTER
        // claims the word first, because `without hydrogens` selecting atoms
        // is the older and more load-bearing reading, and the decoration
        // takes it only when no filter wants it.
        // AND THE WORD AFTER IT HAS TO BE A DECORATION, exactly as the
        // filter's own `without` requires an entity after it. Claiming the
        // word unconditionally made `select sidechains without bananas`
        // PARSE — a typo quietly becoming a modifier, which is the defect
        // `isKnownDecoration` was written to stop on `show` and which `select`
        // has no `with` clause to catch at all.
        // **AND THE PRECEDENCE RULE ABOVE HAD NEVER ONCE FIRED, until a word
        // was both — 2026-12-18.**
        //
        // The guard read `filterHead() == nil`: the filter claims `without`
        // first, the decoration takes it only when no filter wants it. That
        // was a rule about a collision that did not exist, because no
        // decoration name was also an entity name. Marc's ruling of
        // 2026-12-18 added `the bases`, whose bare spelling `bases` is a
        // nucleic-acid cartoon decoration listed in `STYLE.md` §3 — and
        // `show the nucleic acid as cartoon without bases`, a sentence in
        // GAWP'S OWN MENU, came back *Expected end of statement, found
        // "without"*.
        //
        // **PRECEDENCE BETWEEN TWO READINGS IS ONLY MEANINGFUL WHERE BOTH
        // ARE AVAILABLE.** This function is consulted in MODIFIER position,
        // after the noun phrase's own `parseFilters` has run and declined —
        // `as cartoon` stopped it. A filter cannot attach here at all, so
        // "the filter wins" did not hand the sentence to the filter; it
        // threw the sentence away. The decoration takes the word when a
        // filter cannot have it.
        //
        // Both readings stay reachable, each in its own position:
        // `show the nucleic acid without bases` excludes the base ATOMS,
        // because `parseFilters` runs first and claims it; the same words
        // after a style name the cartoon OPTION. A word that is not a
        // decoration is still declined here, which is what keeps
        // `select sidechains without bananas` a syntax error.
        case "without":
            guard let n = peek(1) else { return nil }
            return Vocab.decorations.contains(where: {
                $0 == n.lower || $0.hasPrefix(n.lower + " ")
            }) ? "without-decoration" : nil
        case "at":
            // `show the difference map at 3 sigma` (SYMMETRY_MAPS.md §2.2):
            // a number followed by `sigma` is a contour level.
            if let n = peek(1), n.kind == .number,
               let u = peek(2), u.lower == "sigma" {
                return "at-sigma"
            }
            // **`export the figure at 300 dpi`.** The same discrimination,
            // one word along. Without it the `at` branch took `300` as a
            // SIZE and left `dpi` behind, so the statement came back
            // *Expected end of statement, found "dpi"* — while `at
            // 1200x900` worked, which is how this looked built.
            if let n = peek(1), n.kind == .number,
               let u = peek(2), u.lower == "dpi" {
                return "at-resolution"
            }
            return filterHead() == nil ? "at" : nil
        default:
            // Bare colour shorthand: `colour them red` -> `colour them in red`.
            // Only once there is a `them` for it to apply to.
            guard afterObject else { return nil }
            return colourAhead(0) != nil ? "bare-colour" : nil
        }
    }

    // MARK: filters

    mutating func parseFilters() throws -> [Filter] {
        var out: [Filter] = []
        while filterHead() != nil {
            var negated = false
            if isWord("not") { negated = true; i += 1 }
            guard let f = try parseOneFilter(negated: negated) else { break }
            out.append(f)
        }
        // GRAMMAR.md §5.2 — `and`/`or` never joins FILTERS. Unchanged.
        //
        // Since 2026-11-23 `and` may join NOUN PHRASES, so an `and` that
        // begins one is left for `conjoin` rather than refused here. The two
        // are told apart by trying to parse what follows; see
        // `andBeginsNounPhrase`.
        if !out.isEmpty, let c = cur, c.lower == "and" || c.lower == "or" {
            if !(c.lower == "and" && andBeginsNounPhrase()) {
                throw GrammarError.nestedBoolean("\(c.raw) joining filters")
            }
        }
        return out
    }

    mutating func parseOneFilter(negated: Bool) throws -> Filter? {
        guard let c = cur else { return nil }

        // MULTI-WORD FLAGS first, longest-first, because `well supported by
        // density` would otherwise be read as the word `well` followed by a
        // `by` clause — and `not well supported by density` is the example
        // SYMMETRY_MAPS.md §2.4 names as the thing that must work.
        if let phrase = matchPhrase(Vocab.multiWordFlags) {
            // A phrase that spells its own negation carries it, rather than
            // being double-negated by an outer `not`.
            let spellsNegation = phrase.hasPrefix("not ")
            var canonical = spellsNegation
                ? String(phrase.dropFirst(4)) : phrase
            // **`at the interface` IS THE BIOLOGICAL ONE — Marc's ruling of
            // 2026-12-18.** Both readings are built and have been since
            // 4c.1 on 2026-12-05: a biological interface is a contact with
            // a mate the deposited assembly also generates, a crystal
            // contact is one with a mate it does not. The bare word is
            // ambiguous between them in the field, so this is a DEFAULT and
            // not a synonym — and the canonical form records it, which is
            // what the `default-not-refusal` ruling says makes a default
            // safe. The crystallographer who means the lattice still says
            // so, and `touching a symmetry mate` is the union.
            if canonical == "at the interface" {
                canonical = "at a biological interface"
            }
            return Filter(kind: .flag, negated: negated || spellsNegation,
                          canonical: canonical, operands: [canonical])
        }

        // `without <entity>`: excludes that entity from the selection. It is
        // already a negation, so `not without hydrogens` is not a form.
        if c.lower == "without" {
            // `without` IS the negation (GRAMMAR.md §5.4 lists it beside `not
            // buried` as the unary-negation forms), so `not without hydrogens`
            // is a double negative the spec does not define. Rejecting it is
            // the only safe answer: the first version ignored `negated` here
            // and silently parsed it as plain `without hydrogens`, dropping
            // the user's `not` and changing what the statement selected.
            if negated {
                throw GrammarError.expected(
                    "a filter after \"not\" — \"without\" is already a negation",
                    got: c.raw)
            }
            i += 1
            guard let e = cur else {
                throw GrammarError.unexpectedEnd("an entity after \"without\"")
            }
            let name = matchPhrase(Vocab.entityPhrases.map(\.0))
                ?? Vocab.entitySynonyms[e.lower].map { syn -> String in
                    i += 1
                    return syn
                }
            guard let name else {
                throw GrammarError.expected("an entity", got: e.raw)
            }
            return Filter(kind: .without, negated: false,
                          canonical: "without \(name)", operands: [name])
        }

        // Multi-word heads first (see filterHead).
        if let n = peek(1) {
            if c.lower == "mutated" && n.lower == "from" {
                i += 2
                let s = try consumeName()
                return Filter(kind: .mutatedFrom, negated: negated,
                              canonical: "mutated from \(s)", operands: [s])
            }
            if c.lower == "present" && n.lower == "in" {
                i += 2
                let s = try consumeName()
                return Filter(kind: .presentIn, negated: negated,
                              canonical: "present in \(s)", operands: [s])
            }
            if c.lower == "missing" && n.lower == "from" {
                i += 2
                let s = try consumeName()
                return Filter(kind: .missingFrom, negated: negated,
                              canonical: "missing from \(s)", operands: [s])
            }
        }
        if Vocab.flagFilters.contains(c.lower) {
            let w = try advance().lower
            return Filter(kind: .flag, negated: negated, canonical: w, operands: [w])
        }

        switch c.lower {
        case "in":
            // **`in contact with X` IS `touching X`.** Marc, 2026-11-26.
            // Here rather than in a case of its own because this switch
            // reads the FIRST token, and the first token is `in` — the
            // same reason the head detector has to agree with it, which is
            // the trap this file records twice already.
            if peek(1)?.lower == "contact", peek(2)?.lower == "with" {
                i += 3
                return try contactFilter(negated: negated)
            }
            // **`in cartoon` IS A STYLE, NOT A SCOPE.**
            //
            // `show the protein in cartoon` parsed as the filter
            // `inScope in cartoon` -- "the protein inside a structure called
            // cartoon" -- which selects nothing and draws nothing. The
            // statement was accepted, rendered back unchanged, and produced
            // an empty figure: a plausible wrong answer, which R2 forbids,
            // reached by typing a preposition most people would consider
            // interchangeable with `as`.
            //
            // A style name is never a structure name, so the discrimination
            // is exact rather than a guess. `in red` stays a colour and
            // `in chain A` stays a scope; only a word in §3's style list is
            // claimed, and `parseModifiers` renders it as `as <style>`.
            if styleAhead(1) {
                return nil          // let modifierHead claim it as a style
            }
            i += 1
            let scope = try consumeName()
            return Filter(kind: .inScope, negated: negated,
                          canonical: "in \(scope)", operands: [scope])

        case "of":
            i += 1
            // **`of element C` IS THE ELEMENT FILTER, NOT A SCOPE.**
            //
            // `select the carbons` renders as `select atoms of element C`,
            // and re-parsing that line produced an `ofStructure` filter —
            // "atoms of a structure called 'element C'" — which resolves to
            // nothing. So a script saved from a working sentence came back
            // empty, which is the one thing §1's "the script is the state"
            // cannot survive.
            //
            // Found by the coverage harness, from `colour the carbons
            // green`: the surface form resolved and its own canonical form
            // did not. Nothing else in the suite compared the two, because
            // the RENDER round-tripped perfectly — it was the AST that
            // differed, and only resolution could see it.
            // The symbols are the values of the grammar's own element
            // table, so a symbol the renderer can WRITE is one this can
            // READ — the asymmetry that caused the defect in the first
            // place cannot come back by someone adding an element.
            if isWord("element"), let sym = peek(1),
               Set(Vocab.elementWords.values).contains(sym.lower.uppercased()) {
                i += 2
                let symbol = sym.lower.uppercased()
                return Filter(kind: .ofElement, negated: negated,
                              canonical: "of element \(symbol)",
                              operands: [symbol])
            }
            var s = try consumeName()
            if !s.hasPrefix("the "), !s.contains(" "),
               s.allSatisfy({ $0.isLowercase || $0 == "-" }) {
                s = "the " + s
            }
            return Filter(kind: .ofStructure, negated: negated,
                          canonical: "of \(s)", operands: [s])

        case "named":
            i += 1
            var n = try consumeName()
            // **A FULL RESIDUE NAME IS A RESIDUE NAME.**
            //
            // `select residues named PHENYLALANINE` parsed, canonicalised
            // to itself, and then matched nothing — because a PDB file
            // spells it `PHE` and this took the word as typed.
            // `Vocab.residueNameWords` has held `phenylalanine → PHE`
            // all along; it was `select the phenylalanines` that read it
            // and `named` that did not, so the same residue was reachable
            // by one spelling and not the other.
            //
            // Mapped HERE rather than in a rewrite pass, because this is
            // where the operand becomes a claim about the file: the
            // canonical form now says `named PHE`, which is the string a
            // reader can check against the coordinates.
            if let code = Vocab.residueNameWords[n.lowercased()] {
                n = code
            }
            return Filter(kind: .named, negated: negated,
                          canonical: "named \(n)", operands: [n])

        case "coordinating", "coordinated":
            // **`coordinating the metal` IS `within 2.8 Å of` it.**
            //
            // Fable's E.4 #16. A first-shell metal–donor bond is 1.9–2.6 Å
            // (Zn–N 2.0–2.2, Mg–O 2.0–2.1, Ca–O 2.3–2.5), and 2.8 Å is the
            // cutoff CheckMyMetal and MetalPDB use for the first
            // coordination shell. Canonicalised to the explicit filter, so
            // a figure records the distance rather than a word whose
            // meaning a later release could change.
            i += 1
            if isWord("by") || isWord("to") { i += 1 }   // `coordinated by X`
            return try proximityFilter(Self.coordinationDistance,
                                       negated: negated)

        case "near":
            // **`near X` IS `within 5 Å of X`.** Marc's ruling of
            // 2026-11-26, with the other tools' numbers in front of him:
            // PyMOL's ligand-site preset uses 5 Å and Mol*'s "Surrounding
            // Residues" menu item is 5 Å, while ChimeraX's examples run 4
            // to 4.8. Agreeing with two of three beats inventing a fourth.
            //
            //
            // **`around` IS NOT ONE OF THE SPELLINGS, and the suite said so
            // within the minute.** It already means two other things:
            // `spin the protein around x` names an AXIS, and `with carve 2
            // Å around the ligand` is a decoration's own operand. Adding it
            // here turned the first into `spin the protein within 5 Å of x`
            // — which PARSES, and is nonsense — and refused the second.
            // Fable listed this exact failure mode: a word another part of
            // the language already claims needs a rule, not a table line.
            // `near` and `close to` are unclaimed, so they are what this
            // takes.
            // It canonicalises to the explicit form, so a script never
            // carries a word whose meaning could be changed later by a
            // release note: what you typed was `near`, what the figure
            // records is `within 5 Å of`.
            i += 1
            if isWord("to") { i += 1 }   // `close to X`
            return try proximityFilter(Self.nearDistance, negated: negated)
        case "surrounding":
            // **`surrounding X` IS `within 5 Å of X`**, which is not a new
            // number: the `near` clause above cites *Mol*'s "Surrounding
            // Residues" menu item is 5 Å* among the sources Marc ruled
            // from on 2026-11-26. The word this spelling comes from is the
            // one that menu uses.
            //
            // Unclaimed elsewhere, unlike `around` — checked before adding
            // it, which is the lesson the `near` clause records paying for.
            i += 1
            if isWord("the") { i += 1 }
            return try proximityFilter(Self.nearDistance, negated: negated)

        case "bound":
            // **`bound to X` IS `touching X` — Marc's ruling of 2026-12-18,
            // and he was asked rather than guessed at.** The word has two
            // chemistries: for a metal it is the coordination shell, which
            // GAWP spells `coordinating` at 2.8 Å, and for a ligand it is
            // contact at the van der Waals shell. A reading that varied
            // with the target would make ONE sentence canonicalise two ways
            // depending on what the file turned out to contain, which §1
            // cannot have — so it is always contact, and a user who wants
            // the tighter shell says `coordinating`, which already says so.
            i += 1
            try expect("to")
            return try contactFilter(negated: negated)

        case "interacting":
            // **`interacting with X` IS `touching X`.** An interaction is a
            // contact, and `touching` is the van der Waals shell the
            // contact table already uses — so this is a spelling of an
            // existing filter, not a new kind.
            //
            // `bound to X` is NOT added beside it, deliberately: for a
            // metal it means the coordination shell, which GAWP spells
            // `coordinating` at 2.8 Å, and for a ligand it means contact at
            // the vdW shell. One word, two chemistries, and choosing the
            // wrong one yields a selection that is quietly wrong rather
            // than refused. A question for Marc.
            i += 1
            try expect("with")
            return try contactFilter(negated: negated)

        case "close":
            guard peek(1)?.lower == "to" else {
                throw GrammarError.expected("\"close to\"",
                                            got: peek(1)?.raw ?? "end")
            }
            i += 2
            return try proximityFilter(Self.nearDistance, negated: negated)

        case "within":
            i += 1
            let m = try consumeMeasure()
            // **THE BARE RADIUS** — `within 5 Å` with no target, which is
            // `SYMMETRY_MAPS.md` §1.3's own spelling for the crystal
            // copies. Taken only when no `of` follows, so every existing
            // sentence parses exactly as it did.
            if !isWord("of") {
                return Filter(kind: .withinRadius, negated: negated,
                              canonical: "within \(m)", operands: [m])
            }
            try expect("of")
            // **A PHRASE OR A NAME.** `within 4 Å of the ligand` names a
            // thing and `within 4 Å of hydrophobic residues` describes one;
            // the second used to be handed to the resolver's NAME lookup
            // and refused. Tried phrase-first and backtracked, so a bare
            // name — which is also a legal phrase start — still reads as a
            // name: only a phrase carrying adjectives or filters of its own
            // is taken as one.
            if let (phrase, text) = try? describedTarget() {
                var f = Filter(kind: .within, negated: negated,
                               canonical: "within \(m) of \(text)",
                               operands: [m, text])
                f.targetPhrase = phrase
                return f
            }
            let obj = try consumeName()
            return Filter(kind: .within, negated: negated,
                          canonical: "within \(m) of \(obj)", operands: [m, obj])

        case "more":
            try expect("more"); try expect("than")
            let m = try consumeMeasure()
            // `>5 of lig` shorthand uses `of` where canonical English uses `from`.
            if isWord("of") { i += 1 } else { try expect("from") }
            let obj = try consumeName()
            return Filter(kind: .beyond, negated: negated,
                          canonical: "more than \(m) from \(obj)", operands: [m, obj])

        case "touching", "contacting":
            // **ONE MEANING, ONE SPELLING ON OUTPUT.** `touching X`,
            // `contacting X` and `in contact with X` all read back as
            // `touching X`, so a script says the same thing however it was
            // typed — §2's rule, and the reason these are synonyms in the
            // clause rather than a second filter kind. The three-word form
            // is taken in the `in` branch above, where its first token is.
            i += 1
            return try contactFilter(negated: negated)

        case "from":
            i += 1
            guard let a = cur, a.kind == .number else {
                throw GrammarError.expected("a residue number", got: cur?.raw ?? "end")
            }
            i += 1
            try expect("to")
            guard let b = cur, b.kind == .number else {
                throw GrammarError.expected("a residue number", got: cur?.raw ?? "end")
            }
            i += 1
            return Filter(kind: .range, negated: negated,
                          canonical: "from \(a.raw) to \(b.raw)", operands: [a.raw, b.raw])

        case "with":
            i += 1
            // **AN ARTICLE HERE COST THE WHOLE STRUCTURE — 2026-12-25.**
            //
            // `select residues with a B-factor above 50` selected ALL
            // 3,070 atoms of 1ATP, silently. `select residues with
            // B-factor above 50` selected 643, correctly. One indefinite
            // article was the whole difference, and nothing said so.
            //
            // Why it was silent rather than refused: `consumeProperty`
            // falls through to `if c.kind == .word { return c.raw }`, so
            // it took "a" ITSELF as the property name. The next token was
            // `B-factor`, not a comparator, so this branch threw — and
            // the statement-level `with` clause caught the sentence and
            // made `a B-factor above 50` a `withDecoration`. Decorations
            // GAWP cannot act on are recorded so they can SAY so, but a
            // decoration on `select` says nothing and narrows nothing, so
            // the selection stayed the unfiltered noun.
            //
            // **A filter that fails open is worse than one that refuses.**
            // A reader seeing the whole protein highlighted concludes
            // every residue is above 50.
            //
            // Found by the control, not the case: `above 10000` returned
            // the same 3,070 as `above 1.5`, and a number that does not
            // move when its cause moves is measuring something else.
            //
            // Skipped only HERE, where a comparator must follow. `show
            // the ligand with a label` still reaches the decoration
            // branch: `label` is not followed by `above` or `below`, so
            // this throws exactly as it did before and the fallback
            // takes it.
            if let a = cur, Vocab.articles.contains(a.lower),
               let next = peek(1), next.kind == .word || next.kind == .number {
                i += 1
            }
            let prop = try consumeProperty()

            // **A RANGE, BECAUSE A BAND IS NOT TWO HALVES — 2026-12-25.**
            //
            // `with a B-factor between 20 and 30` PARSED and selected all
            // 3,070 atoms of 1ATP: the same fail-open path the article bug
            // took, found the same way, by comparing the count against the
            // whole structure. `between` was in the continuation tables
            // for `measure`, so the sentence looked accepted.
            //
            // It is what a legend ROW means. A continuous ramp's key is a
            // set of bands -- 20 to 30 is one colour -- and a row that
            // selected `above 20` would hand back every warmer band too.
            // The hydrophobicity key's `neutral` row had no phrase at all
            // for exactly this reason, and now has one.
            //
            // Bounds are sorted, so `between 30 and 20` means what a
            // reader intends rather than nothing. The interval is
            // INCLUSIVE at both ends: a reader clicking the 20 row expects
            // the residues drawn in that colour, and the ramp puts 20
            // itself in it.
            if let b = cur, b.lower == "between" {
                i += 1
                guard let lo = cur, lo.kind == .number || lo.kind == .measure
                else {
                    throw GrammarError.expected("a value", got: cur?.raw ?? "end")
                }
                i += 1
                try expect("and")
                guard let hi = cur, hi.kind == .number || hi.kind == .measure
                else {
                    throw GrammarError.expected("a value", got: cur?.raw ?? "end")
                }
                i += 1
                return Filter(kind: .withProperty, negated: negated,
                              canonical: "with \(prop) between \(lo.raw) and \(hi.raw)",
                              operands: [prop, "between", lo.raw, hi.raw])
            }

            guard let cmp = cur, Vocab.comparators.contains(cmp.lower) else {
                throw GrammarError.expected("above, below or between",
                                            got: cur?.raw ?? "end")
            }
            i += 1
            guard let v = cur, v.kind == .number || v.kind == .measure else {
                throw GrammarError.expected("a value", got: cur?.raw ?? "end")
            }
            i += 1
            return Filter(kind: .withProperty, negated: negated,
                          canonical: "with \(prop) \(cmp.lower) \(v.raw)",
                          operands: [prop, cmp.lower, v.raw])

        case "that":
            // **A RELATIVE CLAUSE FOR THE CONTACT FILTER**, because `that`
            // only ever meant `that moved` and the refusal said so:
            // *Expected "moved", found "contact"*. Honest, and still a
            // refusal for a sentence whose meaning was never in doubt —
            // `residues that contact the ligand` is `touching the ligand`,
            // which GAWP has spelled four ways since 2026-11-26.
            //
            // Both numbers of both verbs, per Marc's plural sweep: a
            // reader writes `residues that contact` and `a residue that
            // contacts` without thinking about which.
            if ["contact", "contacts", "touch", "touches"]
                .contains(peek(1)?.lower ?? "") {
                i += 2
                return try contactFilter(negated: negated)
            }
            try expect("that"); try expect("moved")
            var text = "that moved"
            var ops: [String] = []
            if isWord("more") {
                try expect("more"); try expect("than")
                let m = try consumeMeasure()
                text += " more than \(m)"; ops.append(m)
            }
            if isWord("from") {
                i += 1
                let s = try consumeName()
                ops.append(s)
                text += " from \(s)"
            }
            return Filter(kind: .thatMoved, negated: negated,
                          canonical: text, operands: ops)

        case "mutated":
            try expect("mutated"); try expect("from")
            let s = try consumeName()
            return Filter(kind: .mutatedFrom, negated: negated,
                          canonical: "mutated from \(s)", operands: [s])

        // §5.1: `"the equivalent" entity "of" structure-ref`.
        //
        // `Filter.Kind.equivalent` has been in the AST since Phase 1 and
        // `"the equivalent"` has been in the filter keyword table just as
        // long. **No clause ever read either**, so the one filter §5.1 lists
        // that nothing implements was also the one §9 builds its
        // cross-structure example on — "Cross-structure equivalence only ever
        // goes through a frozen alignment", and the only phrase for saying so
        // did not parse.
        //
        // The entity is kept as written rather than canonicalised to the
        // plural: `the equivalent residue` reads as one residue because it IS
        // one, and §9's example says exactly that.
        case "the":
            guard peek(1)?.lower == "equivalent" else {
                throw GrammarError.expected("a filter", got: cur?.raw ?? "end")
            }
            i += 2
            let what = try consumeName()
            try expect("of")
            let ref = try consumeName()
            return Filter(kind: .equivalent, negated: negated,
                          canonical: "the equivalent \(what) of \(ref)",
                          operands: [what, ref])

        case "equivalent":
            // Without the article, for a user who drops it. Same filter.
            i += 1
            let what = try consumeName()
            try expect("of")
            let ref = try consumeName()
            return Filter(kind: .equivalent, negated: negated,
                          canonical: "the equivalent \(what) of \(ref)",
                          operands: [what, ref])

        case "present":
            try expect("present"); try expect("in")
            let s = try consumeName()
            return Filter(kind: .presentIn, negated: negated,
                          canonical: "present in \(s)", operands: [s])

        case "missing":
            try expect("missing"); try expect("from")
            let s = try consumeName()
            return Filter(kind: .missingFrom, negated: negated,
                          canonical: "missing from \(s)", operands: [s])

        case "at":
            i += 1
            let kindWord = try advance().lower
            guard let n = cur, n.kind == .number else {
                throw GrammarError.expected("a member index", got: cur?.raw ?? "end")
            }
            i += 1
            return Filter(kind: .atMember, negated: negated,
                          canonical: "at \(kindWord) \(n.raw)", operands: [kindWord, n.raw])

        case "when":
            i += 1
            // STOPS AT A MODIFIER, rather than eating the statement.
            //
            // `while !done { words.append(…) }` consumed everything to the
            // end, so `show residues when the pocket is open AS STICKS` put
            // `as sticks` inside the condition. The statement then had no
            // style, drew nothing, and said nothing — the one combination R2
            // forbids outright.
            //
            // §12's example is `select frames when the pocket is open`, with
            // nothing after it, which is why greedy consumption looked
            // correct for as long as nobody wrote a style on the same line.
            //
            // The condition is free text — it names a classifier GAWP does
            // not have — so it cannot be parsed, only delimited. These five
            // words are the ones that can follow a noun phrase.
            let stops: Set<String> = ["as", "in", "with", "at", "by"]
            var words: [String] = []
            while !done, let c = cur, !stops.contains(c.lower) {
                words.append(try advance().raw)
            }
            guard !words.isEmpty else {
                throw GrammarError.expected("a condition after \"when\"",
                                            got: cur?.raw ?? "end")
            }
            let cond = words.joined(separator: " ")
            return Filter(kind: .when, negated: negated,
                          canonical: "when \(cond)", operands: [cond])

        default:
            return nil
        }
    }

    // MARK: modifiers

    /// `verb` is needed to disambiguate `as`. GRAMMAR.md §4 gives `as <name>`
    /// to `load` alone (`load mutant.cif as the mutant`); every other `as` in
    /// the spec introduces a style. Without the verb, the `as` clause fell back
    /// to consuming a bare name for ANY verb, so `show the protein as
    /// nonsense-style` parsed and round-tripped — and because constrained
    /// decoding derives its mask from this parser, the mask would have called
    /// `show the protein as banana` valid too. A corpus test asserting that a
    /// deliberately broken template is refused is what caught it.
    mutating func parseModifiers(verb: Verb? = nil) throws -> [Modifier] {
        var out: [Modifier] = []
        while var head = modifierHead() ?? targetSynonymHead(verb: verb) {
            // **`compare A with B` IS `compare A to B`.**
            //
            // Synonymous prepositions canonicalise to the one §4 gives, the
            // same way `5A` becomes `5 Å` and `color` becomes `colour`. The
            // grammar is not widened: one form comes out, so the script
            // stays deterministic. See `Vocab.targetSynonyms`.
            if let verb, let canonical = Vocab.prepositionSynonyms[verb]?[head] {
                head = canonical
            }
            switch head {
            // **THE COMMA IS HOW §4 PRINTS IT, NOT HOW PEOPLE TYPE IT.**
            //
            // `modifierHead` has returned "%" for a percent token since it
            // was written and nothing matched it, so `show the protein as
            // surface 50% transparent` — the sentence a PyMOL or ChimeraX
            // user writes, and the one `language-coverage.sh` lists among
            // the refused — fell through to the default, left the token
            // unconsumed, and came back "Expected end of statement, found
            // 50%". The capability was complete: `show the protein as
            // surface, 50% transparent` has worked all along, and the only
            // thing missing was the comma.
            //
            // It canonicalises WITH the comma, like every other widened
            // spelling here: one form comes out, so the script stays
            // deterministic and the corpus does not gain a second way to
            // say one thing.
            case "%", ",":
                if head == "," { i += 1 }
                guard let p = cur, p.kind == .percent else {
                    throw GrammarError.expected("a transparency percentage", got: cur?.raw ?? "end")
                }
                i += 1
                try expect("transparent")
                out.append(Modifier(kind: .transparency,
                                    canonical: "\(p.raw) transparent",
                                    operands: [p.raw], commaPrefixed: true))
            case "as":
                i += 1
                // **`label residue 72 as catalytic lysine` — THE AUTHOR'S
                // OWN WORDS.** Everything after `as`, to the end of the
                // statement: a label's text has no grammar of its own.
                // Quotes are taken off, because the lexer splits on
                // spaces and a script line has no use for them; the
                // words keep their case.
                if verb == .label {
                    var words: [String] = []
                    while let c = cur {
                        i += 1
                        if c.kind == .comma {
                            if !words.isEmpty { words[words.count - 1] += "," }
                            continue
                        }
                        words.append(c.raw)
                    }
                    // As they were WRITTEN, when the statement was read
                    // before the vocabulary got to it; see `wordsAfterAs`.
                    let text = (wordsAfterAs ?? words.joined(separator: " "))
                        .trimmingCharacters(in: CharacterSet(
                            charactersIn: "\"'“”‘’ "))
                    guard !text.isEmpty else {
                        throw GrammarError.expected("the label's words",
                                                    got: "end")
                    }
                    out.append(Modifier(kind: .asName,
                                        canonical: "as \(text)",
                                        operands: [text]))
                    return out
                }
                // **`as A cartoon` IS `as cartoon`.**
                //
                // The article was a syntax error — "Expected a style, found
                // 'a'" — and `show the protein as a cartoon` is how most
                // people say it. Worse than the refusal was what the
                // TRANSLATOR did with it: asked for `show the protein as a
                // cartoon`, the model could not express the article and
                // emitted `show the protein`, DROPPING THE STYLE SILENTLY.
                // Same for `as a ribbon` and `as a surface`. The user asks
                // for a cartoon, gets a canonical line without one, and
                // nothing says a word.
                //
                // Marc's standing instruction on this class: "I want gawp
                // to be aware of subtle language changes like this so it is
                // flexible" — said of `compare with` against `compare to`,
                // which is the same shape. The article carries no meaning
                // here, so it is skipped rather than given one, and the
                // canonical form stays `as cartoon`.
                //
                // Not before a JOURNAL PRESET or a FORMAT: `export as a png`
                // is not English anyone writes, and `as an nature-single`
                // would be worse. Only before a style.
                if verb != .export, isWord("a") || isWord("an") {
                    let saved = i
                    i += 1
                    if !styleAhead(0) { i = saved }
                }
                if let style = matchStyle() {
                    out.append(Modifier(kind: .asStyle, canonical: "as \(style)",
                                        operands: [style]))
                } else if verb == .load || verb == .annotate || verb == .save {
                    // `annotate the catalytic triad as the nucleophile elbow`.
                    //
                    // A NAME, not a quoted string: the lexer has no quoted
                    // token, and controlled English reads better without
                    // them — `call that the pocket` already works this way,
                    // so an assertion looks like every other naming in the
                    // language rather than like a string literal smuggled in.
                    let name = try consumeName()
                    out.append(Modifier(kind: .asName, canonical: "as \(name)",
                                        operands: [name]))
                } else if verb == .export, let preset = matchJournalPreset() {
                    // `export as a Nature single column` — STYLE.md §8 writes
                    // FOUR of these in a fenced block and NONE of them
                    // parsed: "Expected a format, found a".
                    //
                    // The presets existed the whole time. All twelve are in
                    // `ExportPreset`, with raw values spelled exactly as §8
                    // spells them, and `gawp-cli --export nature-single-column`
                    // has used them since Phase 4. Reachable from a command
                    // line FLAG and from no script — the seventh time today
                    // that has been the finding, and the first where it cost
                    // four spec examples at once.
                    // `a` OR `an`, BY THE PRESET'S OWN FIRST SOUND.
                    //
                    // `export as an eLife single column` canonicalised to
                    // "as a eLife single column", which is wrong English in
                    // the one artefact §1 calls the record. The vowel rule
                    // happens to be right for all twelve: an eLife, an ACS,
                    // an IUCr; a Nature, a Cell, a PNAS, a Science, a slide,
                    // a poster, a thesis.
                    let vowel = "aeiouAEIOU".contains(preset.first ?? "x")
                    out.append(Modifier(
                        kind: .asName,
                        canonical: "as \(vowel ? "an" : "a") \(preset)",
                        operands: [preset]))
                } else if verb == .export, let f = matchFormat() {
                    // §4: `export [at WxH] [as FORMAT]`. The clause was
                    // specified and unparsed — `as` always meant a style, so
                    // `export as png` failed with "Expected a style, found
                    // png". FORMAT is nowhere defined in GRAMMAR.md, which is
                    // why it was never built; the vocabulary is recorded in
                    // the §14 decision log rather than invented here silently.
                    out.append(Modifier(kind: .asName, canonical: "as \(f)",
                                        operands: [f]))
                } else {
                    throw GrammarError.expected(
                        verb == .export ? "a format" : "a style",
                        got: cur?.raw ?? "end")
                }
            case "in", "bare-colour":
                if head == "in" { i += 1 }
                guard let colour = try matchColour() else {
                    throw GrammarError.expected("a colour", got: cur?.raw ?? "end")
                }
                out.append(Modifier(kind: .inColour, canonical: "in \(colour)", operands: [colour]))
            case "by":
                i += 1
                if isWord("their") {
                    i += 1
                    let what = try consumeName()
                    out.append(Modifier(kind: .byAtoms, canonical: "by their \(what)", operands: [what]))
                } else if let n = cur,
                          n.kind == .number || n.kind == .measure {
                    // `sharpen the map by −50 Å²` (SYMMETRY_MAPS.md §2.3): the
                    // operand is a signed quantity, not a property name.
                    let value = try advance().raw
                    var unit = ""
                    if let u = cur,
                       u.raw.hasPrefix("Å") || u.lower == "a2" || u.kind == .unit {
                        unit = " " + (try advance().raw)
                    }
                    out.append(Modifier(kind: .byProperty,
                                        canonical: "by \(value)\(unit)",
                                        operands: [value + unit]))
                } else {
                    // **A COLOURING VERB'S PROPERTY IS ONE OF FOURTEEN.**
                    // `colour by spectrum`, `by bfactors` and `by Rainbow`
                    // were each written down as typed and then not drawn.
                    // For `colour` and `show` the property is the closed
                    // list in `ColourProperty`, so its other names are
                    // read as the name GAWP writes. Every other verb keeps
                    // the open slot: `compare … by RMSD` and `the top 5 by
                    // ipTM` name data that list does not own.
                    let prop = try (verb == .colour || verb == .show
                        ? consumeColourProperty() : nil) ?? consumeProperty()
                    // An explicit, frozen ramp range (STYLE.md §4 rule ③):
                    // `colour the predictions by PAE from 0 to 30`. Two
                    // structures each auto-scaled to their own range are not
                    // comparable, and they get compared constantly, so the
                    // range has to be sayable.
                    if isWord("from"), let a = peek(1), a.kind == .number,
                       let t = peek(2), t.lower == "to",
                       let b = peek(3), b.kind == .number {
                        i += 4
                        out.append(Modifier(
                            kind: .byProperty,
                            canonical: "by \(prop) from \(a.raw) to \(b.raw)",
                            operands: [prop, a.raw, b.raw]))
                    } else if isWord("from"), colourAhead(1) != nil {
                        // **THE SCALE'S COLOURS, NAMED — 2026-12-31.**
                        // `colour the protein by B-factor from blue to
                        // red`, and PyMOL's `spectrum b, blue_white_red`,
                        // which the PyMOL reader has written as this
                        // sentence since it was built and been refused
                        // for. Two to five colours, low to high; the
                        // property keeps its range and its units, and the
                        // figure's one continuous scale (STYLE.md §4 rule
                        // ③) is drawn in the colours the author named.
                        // `through` and `via` are read as `to`.
                        let save = i
                        i += 1
                        var hues: [String] = []
                        if let c = try matchColour() { hues.append(c) }
                        while hues.count < 5, let w = cur,
                              ["to", "through", "via"].contains(w.lower),
                              colourAhead(1) != nil {
                            i += 1
                            if let c = try matchColour() { hues.append(c) }
                        }
                        if hues.count >= 2 {
                            out.append(Modifier(
                                kind: .byProperty,
                                canonical: "by \(prop) from "
                                    + hues.joined(separator: " to "),
                                operands: [prop] + hues))
                        } else {
                            i = save
                            out.append(Modifier(kind: .byProperty,
                                                canonical: "by \(prop)",
                                                operands: [prop]))
                        }
                    } else {
                        out.append(Modifier(kind: .byProperty,
                                            canonical: "by \(prop)", operands: [prop]))
                    }
                }
            case "with":
                i += 1
                // **`with outlines AND labels`, WHICH NO SPELLING REACHED.**
                //
                // `show the protein with outlines with labels` is the
                // canonical form and has always parsed — repeating the
                // preposition is how GAWP writes two decorations. Nobody
                // types it that way: `with outlines and labels` is the
                // English, and it answered *Expected end of statement, found
                // "and"*. So did `label residues by name and number`, which
                // is one of the corpus's 323 lines, and
                // `with shadows and outlines`.
                //
                // Each item becomes its own `withDecoration`, so the
                // canonical form is the repeated-`with` spelling that
                // already worked and already round-tripped. Nothing
                // downstream learns a new shape.
                var moreWith = true
                while moreWith {
                    moreWith = false
                    if isWord("their") {
                        i += 1
                        let what = try consumeName()
                        out.append(Modifier(kind: .withDecoration,
                                            canonical: "with their \(what)", operands: [what]))
                    } else if let key = matchStatedKey() {
                        out.append(key)
                    } else if let coloured = try matchColouredDecoration() {
                        out.append(coloured)
                    } else if let size = FigureSize.named(cur?.lower,
                                                          peek(1)?.lower) {
                        // **`with stick radius 0.3`, `with sphere scale
                        // 0.5` — A SIZE THE FIGURE HAS, 2026-12-30.** One
                        // number for every stick or every sphere, which
                        // is what the renderer draws and so what the
                        // sentence says: it is written on `atoms`, not on
                        // an object that would be promised its own. The
                        // number is the sentence — without one this fell
                        // through to a decoration nothing reads — and it
                        // is bounded to what is still a stick or a
                        // sphere (`FigureSize`).
                        guard let n = peek(2),
                              n.kind == .number || n.kind == .measure,
                              let value = n.value else {
                            throw GrammarError.expected(
                                size.wants, got: peek(2)?.raw ?? "end")
                        }
                        i += 3
                        if n.kind == .number, let u = cur,
                           (size.ångströms && u.kind == .unit)
                            || size.unitWords.contains(u.lower) {
                            i += 1
                        }
                        guard value >= size.least, value <= size.most else {
                            throw GrammarError.expected(
                                "a \(size.name) between \(size.least) and "
                                + "\(size.most)", got: n.raw)
                        }
                        let r = Parser.oneDecimal2(value)
                        out.append(Modifier(
                            kind: .withDecoration,
                            canonical: "with \(size.name) \(r)",
                            operands: [size.name, r]))
                    } else {
                        let dec = try consumeName()
                        let kind: Modifier.Kind = dec.contains(".") ? .withFile : .withDecoration
                        out.append(Modifier(kind: kind, canonical: "with \(dec)", operands: [dec]))
                    }
                    // **THE SEPARATOR'S FOLLOWER MUST BE A WORD.** `show the
                    // ligand, 50% transparent` is a comma before a
                    // TRANSPARENCY, not a second decoration, and the number
                    // after it is what tells the two apart. Without this the
                    // clause would eat the transparency and refuse the
                    // sentence.
                    if let c = cur, c.lower == "and" || c.kind == .comma,
                       let next = peek(1), next.kind == .word,
                       next.lower != "their" || peek(2) != nil {
                        i += 1
                        moreWith = true
                    }
                }
            case "without-decoration":
                i += 1
                let dec = try consumeName()
                out.append(Modifier(kind: .withDecoration,
                                    canonical: "without \(dec)",
                                    operands: [dec]))
            case "to":
                i += 1
                let target = try consumeName()
                out.append(Modifier(kind: .toTarget, canonical: "to \(target)", operands: [target]))
            case "over":
                i += 1
                let what = try consumeName()
                out.append(Modifier(kind: .overFrames, canonical: "over \(what)", operands: [what]))
            case "at-sigma":
                i += 1
                let level = try advance().raw
                _ = try advance()                 // the word `sigma`
                out.append(Modifier(kind: .atSigma,
                                    canonical: "at \(level) sigma",
                                    operands: [level]))
            case "from-direction":
                i += 1
                // `the` is optional on the way in and present on the way
                // out: §4 writes `from the front`, so that is the canonical
                // form, and `from front` canonicalises to it.
                if cur?.lower == "the" { _ = try advance() }
                let direction = try advance().lower
                out.append(Modifier(kind: .fromDirection,
                                    canonical: "from the \(direction)",
                                    operands: [direction]))
            case "through":
                i += 1
                let what = try consumeName()
                out.append(Modifier(kind: .throughPoint,
                                    canonical: "through \(what)",
                                    operands: [what]))
            // **`measure the distance FROM A TO B`**, which is how most
            // people say it. §4's canonical form is `between A and B`, and
            // `from … to …` was refused outright -- "Expected end of
            // statement, found from". It renders canonically, so the script
            // is unchanged and only the typing is freer.
            //
            // Claimed only for `measure`: `from` is a DIRECTION in `look at
            // ATP from the front` and a RANGE in `colour … by PAE from 0 to
            // 30`, and both must keep it.
            case "from-operand":
                i += 1
                guard let toAt = (i..<t.count).first(where: { t[$0].lower == "to" })
                else {
                    throw GrammarError.unexpectedEnd(
                        "\"to\" and a second operand after \"from\"")
                }
                let fa = try Parser.objectPhrase(Array(t[i..<toAt]))
                let fb = try Parser.objectPhrase(Array(t[(toAt + 1)..<t.count]))
                i = t.count
                out.append(Modifier(kind: .betweenAnd,
                                    canonical: "between \(fa.text) and \(fb.text)",
                                    operands: [fa.text, fb.text]))
            case "between":
                i += 1
                // **AN ANGLE IS AT THE MIDDLE OF THREE AND A DIHEDRAL IS
                // FOUR**, so for those nouns — and only those — what follows
                // `between` is a list: `between A, B and C`. Every other
                // measurement keeps the two-sided reading below, because a
                // distance has two ends. Fewer than three parts falls
                // through to that reading too, so `between A and` is still
                // INCOMPLETE rather than wrong and the constrained decoder
                // can still reach the third operand.
                if t[..<(i - 1)].contains(where: {
                    ["angle", "dihedral", "torsion"].contains($0.lower)
                }) {
                    var parts: [[Token]] = [[]]
                    for token in t[i...] {
                        if token.kind == .comma || token.lower == "and" {
                            if !parts[parts.count - 1].isEmpty { parts.append([]) }
                        } else {
                            parts[parts.count - 1].append(token)
                        }
                    }
                    if parts.last?.isEmpty == true { parts.removeLast() }
                    let dangling = t.last.map {
                        $0.kind == .comma || $0.lower == "and"
                    } ?? false
                    if parts.count >= 3, !dangling {
                        let phrases = try parts.map {
                            try Parser.objectPhrase($0).text
                        }
                        i = t.count
                        out.append(Modifier(
                            kind: .betweenAnd,
                            canonical: "between "
                                + phrases.dropLast().joined(separator: ", ")
                                + " and " + phrases[phrases.count - 1],
                            operands: phrases))
                        break
                    }
                }
                // `and` here is a verb argument separator, never a filter joiner
                // (GRAMMAR.md §5.2), so split on it before parsing either side.
                guard let andAt = (i..<t.count).first(where: { t[$0].lower == "and" }) else {
                    // INCOMPLETE, not wrong: `measure hydrogen bonds between
                    // ATP` is a statement awaiting `and <operand>`, and more
                    // tokens can still supply it. Reporting it as a misplaced
                    // token made constrained decoding treat the prefix as DEAD,
                    // so no `between … and …` statement was reachable under the
                    // mask at all.
                    throw GrammarError.unexpectedEnd(
                        "\"and\" and a second operand after \"between\"")
                }
                let a = try Parser.objectPhrase(Array(t[i..<andAt]))
                let b = try Parser.objectPhrase(Array(t[(andAt + 1)..<t.count]))
                // **THE FIRST OPERAND MAY NOT WRITE AN `and` OF ITS OWN.**
                //
                // `between residues 72, 80 and 91` splits at the first
                // `and`, so the operands are `residues 72, 80` and `91`, and
                // the first renders as `residues 72 and 80`. The line
                // written was `between residues 72 and 80 and 91` — which
                // splits somewhere else when it is read back, and fails. A
                // script line GAWP wrote and cannot read is worse than a
                // refusal, so this is the refusal.
                if a.text.contains(" and ") {
                    throw GrammarError.nothingMayFollow(
                        "one thing on each side of the \"and\" in "
                        + "\"between … and …\" — to measure from a list, "
                        + "select it and `call that` a name first",
                        got: a.text)
                }
                i = t.count
                out.append(Modifier(kind: .betweenAnd,
                                    canonical: "between \(a.text) and \(b.text)",
                                    operands: [a.text, b.text]))
            case "about":          // `around` arrives here too
                i += 1
                // **AN ARBITRARY AXIS, AS THREE NUMBERS.**
                //
                // `about y` is what a person types and covers `spin`
                // entirely. It does NOT cover what decision 2 of 2026-11-25
                // asks for: a camera drag produces an orientation that is a
                // rotation about some axis in general position, and a
                // sentence that can only say x, y or z cannot record it — so
                // the drag would be approximated, and §1's promise that the
                // script regenerates the figure would hold for everything
                // except where the author was standing.
                //
                // Spelled `about the axis 0.31 0.52 0.79`. Not
                // `about (0.31, 0.52, 0.79)`: `Parser.statement` throws
                // `nestedBoolean` on any parenthesis in the input, which is
                // GRAMMAR.md §5.2's rule and not something to carve an
                // exception in for a camera. Three bare numbers after the
                // word `axis` are unambiguous — nothing else in the grammar
                // puts three numbers in a row — and an axis-aligned drag
                // still collapses to `about y`, so the common case reads the
                // way Fable wrote it.
                if isWord("the"), let n = peek(1), n.lower == "axis" {
                    i += 2
                    var comps: [String] = []
                    for _ in 0..<3 {
                        guard let c = cur, c.kind == .number else {
                            throw GrammarError.expected(
                                "three numbers after \"the axis\"",
                                got: cur?.raw ?? "end")
                        }
                        comps.append(c.raw)
                        i += 1
                    }
                    out.append(Modifier(
                        kind: .aboutAxis,
                        canonical: "about the axis " + comps.joined(separator: " "),
                        operands: comps))
                    continue
                }
                let axis = try advance().raw
                // **THE NAME IS CHECKED HERE, because nothing downstream
                // can refuse it.** Found 2026-12-17 while building the
                // twist: this took ANY token as an axis, so
                // `turn the view 22.9 degrees about banana` parsed AND
                // canonicalised to itself — GAWP said it understood the
                // sentence — and then `Camera.axis` returned nil and
                // `ViewStatements`' `.turn` arm hit its `continue`. The
                // line sat in the script, spelled back as accepted, and the
                // figure never moved.
                //
                // A silently dropped statement is the worst of the three
                // outcomes. A parse error tells the writer the word is
                // wrong; a wrong rotation at least shows itself on screen;
                // this showed nothing and claimed everything was fine. §1
                // asks that no state change happen without a statement, and
                // the converse is just as load-bearing for a script you are
                // meant to be able to read back.
                //
                // **AND `-x`, `-y`, `-z` MEAN THE NEGATED AXIS.** Marc's
                // ruling of 2026-12-18, `negative-named`. Refusing them was
                // right while nothing resolved them — `Camera.axis` returned
                // nil, so `about -y` would have been dropped in the same
                // silence as `banana` — and it is wrong now that it does.
                //
                // **FROM THE VOCABULARY, NOT A LIST SPELLED AGAIN HERE.**
                // This read a literal `["x", "y", "z"]` written beside
                // `Vocab.axes`, which already held exactly those three. Two
                // copies of one list is how a vocabulary and its parser
                // drift, and Marc's note on the ruling — *"Grammar should be
                // aware of x y and z"* — is a request for one list, not two.
                guard Vocab.turnAxes.contains(axis.lowercased()) else {
                    throw GrammarError.expected(
                        "an axis: x, y, z, -x, -y, -z, or \"the axis\" and "
                        + "three numbers",
                        got: axis)
                }
                // Lower-cased so the CANONICAL form is canonical: `about Z`
                // came back as `about Z`, which resolved correctly and meant
                // one rotation had two spellings in the record.
                let named = axis.lowercased()
                out.append(Modifier(kind: .aboutAxis, canonical: "about \(named)", operands: [named]))
            case "for":
                i += 1
                // STOPS AT ANOTHER CLAUSE, like `when` now does.
                //
                // `while !done { … }` consumed everything to the end, so
                // `spin for 2 seconds ABOUT Y` put "about y" inside the
                // duration and the axis was silently lost. §4's form is
                // `spin [about AXIS] [for N seconds]`, so the canonical
                // ORDER happens to work and the other order does not — a
                // user who writes the clauses the natural way round loses
                // one of them.
                //
                // I fixed exactly this in the `when` clause an hour ago and
                // did not look for the same shape elsewhere. Two greedy
                // consumers, one search away from each other.
                let durationStops: Set<String> = ["about", "as", "in", "with",
                                                  "at", "by", "to", "from"]
                var words: [String] = []
                while !done, let c = cur,
                      !durationStops.contains(c.lower) {
                    words.append(try advance().raw)
                }
                guard !words.isEmpty else {
                    throw GrammarError.expected("a duration after \"for\"",
                                                got: cur?.raw ?? "end")
                }
                let d = words.joined(separator: " ")
                out.append(Modifier(kind: .forDuration, canonical: "for \(d)", operands: [d]))
            case "at-resolution":
                i += 1
                let n = try advance().raw
                _ = try advance()                 // the word `dpi`
                out.append(Modifier(kind: .atResolution,
                                    canonical: "at \(n) dpi",
                                    operands: [n]))
            case "at":
                i += 1
                var size = try advance().raw
                // `at 1000 by 800`, `at 1000 x 800`: the same size as
                // `at 1000x800`, and until 2026-12-31 a width followed by
                // a `by` clause naming a property called 800.
                if Int(size) != nil, let sep = cur,
                   sep.lower == "by" || sep.lower == "x" || sep.lower == "×",
                   let h = peek(1), Int(h.raw) != nil {
                    i += 2
                    size = "\(size)x\(h.raw)"
                }
                if size.contains("x"), let unit = cur,
                   ["pixels", "pixel", "px"].contains(unit.lower) { i += 1 }
                out.append(Modifier(kind: .atSize, canonical: "at \(size)", operands: [size]))
            default:
                return out
            }
        }
        return out
    }

    // MARK: pieces

    mutating func expect(_ word: String) throws {
        guard let c = cur, c.lower == word else {
            throw GrammarError.expected("\"\(word)\"", got: cur?.raw ?? "end of statement")
        }
        i += 1
    }

    /// **One angle, as a `byAngle` modifier.**
    ///
    /// Accepts `90 degrees`, `90 deg`, `90°` and a bare `90`, and renders
    /// one form: `90 degrees`. The lexer already folds every spelling of the
    /// unit to `°` — `Vocab.units` — so this only has to decide what the
    /// canonical English is, and `turn the view 90 ° about y` is not it.
    ///
    /// A bare number defaults to degrees for the same reason a bare number
    /// in `within 5` defaults to ångströms: nobody means radians.
    mutating func consumeAngle() throws -> Modifier {
        guard let c = cur else { throw GrammarError.unexpectedEnd("an angle") }
        var value: Double
        if c.kind == .measure, c.unit == "°" { value = c.value!; i += 1 }
        else if c.kind == .number {
            value = c.value!
            i += 1
            if let u = cur, u.kind == .unit, u.unit == "°" { i += 1 }
        } else {
            throw GrammarError.expected("an angle in degrees", got: c.raw)
        }
        // Whole degrees lose the point; a dragged view keeps one decimal.
        let n = value == value.rounded() ? String(Int(value)) : String(value)
        return Modifier(kind: .byAngle, canonical: "\(n) degrees",
                        operands: [n])
    }

    mutating func consumeMeasure() throws -> String {
        guard let c = cur else { throw GrammarError.unexpectedEnd("a distance") }
        if c.kind == .measure { i += 1; return renderMeasure(c.value!, c.unit!) }
        if c.kind == .number {
            i += 1
            if let u = cur, u.kind == .unit { i += 1; return renderMeasure(c.value!, u.unit!) }
            return renderMeasure(c.value!, "Å")   // bare number defaults to Å
        }
        throw GrammarError.expected("a distance", got: c.raw)
    }

    /// One of `ColourProperty`'s fourteen under any spelling it accepts,
    /// longest first, or nil with nothing consumed.
    mutating func consumeColourProperty() -> String? {
        for words in ColourProperty.spellingsByLength {
            guard i + words.count <= t.count else { continue }
            // Joined by what was typed, so `b-factor` (one token) and
            // `b factor` (two) both reach the table.
            let ahead = (0..<words.count).map { t[i + $0].lower }
            guard ahead == words,
                  let canonical = ColourProperty.canonical(
                      words.joined(separator: " ")) else { continue }
            i += words.count
            return canonical
        }
        return nil
    }

    mutating func consumeProperty() throws -> String {
        guard let c = cur else { throw GrammarError.unexpectedEnd("a property") }
        // Multi-word properties FIRST, longest match. This consumed a single
        // token before, so `local resolution` — a property the vocabulary
        // lists — took "local" and left "resolution" behind, making a listed
        // property unusable. Same class of bug as the two-word comparators.
        if let phrase = matchPhrase(Vocab.properties.filter { $0.contains(" ") }) {
            return Vocab.propertyDisplay[phrase] ?? phrase
        }
        // How many atoms a residue has. A filter's property and not a
        // colour's, so it is named here and not in `Vocab.properties`,
        // which is the list `colour by` offers.
        if let phrase = matchPhrase(["atom count"]) { return phrase }
        let key = c.lower
        if let display = Vocab.propertyDisplay[key] { i += 1; return display }
        // The VOCABULARY'S spelling, not the typist's: `by Chain` was
        // written into the script with its capital.
        if Vocab.properties.contains(key) { i += 1; return key }
        // Two words and then a comparator: both are the property's name.
        // See the `with` case in `filterAhead`, which is what lets such a
        // clause reach here.
        if c.kind == .word, let b = peek(1), b.kind == .word,
           let cmp = peek(2),
           Vocab.comparators.contains(cmp.lower) || cmp.lower == "between" {
            i += 2
            return c.raw + " " + b.raw
        }
        // Multi-word properties and acronyms keep their author capitalisation.
        if c.kind == .word { i += 1; return c.raw }
        throw GrammarError.expected("a property", got: c.raw)
    }

    /// `with <colour> carbons` and its siblings (STYLE.md §11: the decoration
    /// production is `"with" (carbons | outlines | shadows | carve | probe |
    /// hydrogens | sidechains | labels | arrows | …)`, and §71's own example is
    /// `with yellow carbons`).
    ///
    /// This existed only as `consumeName()`, which stops at a modifier
    /// boundary — and a bare hue IS one, via the `bare-colour` head. So
    /// `with yellow carbons` worked by luck while every STEPPED colour failed:
    /// `with light green carbons`, `with pale cyan carbons`,
    /// `with light grey carbons`. I hit this during task 3.2 and worked around
    /// it by restricting the generator's slot to bare hues, which hid it rather
    /// than fixing it; the PyMOL translator then produced `grey80` →
    /// "light grey" and surfaced it again, properly, as 115 failures in a 3,000
    /// script run.
    /// **A KEY THE AUTHOR STATES**, 2027-01-02: `show the legend with
    /// red at -10, white at 0 and blue at 10`. Colours and the values
    /// they stand for, in the order said. Two at least: one colour at
    /// one value is not a key to anything.
    mutating func matchStatedKey() -> Modifier? {
        let save = i
        var stops: [(colour: String, value: String)] = []
        var good = i
        while true {
            guard let colour = (try? matchColour()) ?? nil,
                  isWord("at"), let n = peek(1), n.kind == .number,
                  let v = n.value else { break }
            i += 2
            stops.append((colour, Parser.oneDecimal2(v)))
            good = i
            guard let sep = cur, sep.kind == .comma || sep.lower == "and"
            else { break }
            i += 1
            if sep.kind == .comma, cur?.lower == "and" { i += 1 }
        }
        i = good
        guard stops.count >= 2 else { i = save; return nil }
        let said = stops.map { "\($0.colour) at \($0.value)" }
        let canonical = "with " + said.dropLast().joined(separator: ", ")
            + " and " + (said.last ?? "")
        return Modifier(kind: .withDecoration, canonical: canonical,
                        operands: [Furniture.statedKeyOperand]
                            + stops.flatMap { [$0.colour, $0.value] })
    }

    mutating func matchColouredDecoration() throws -> Modifier? {
        let save = i
        let attempt: String?
        do { attempt = try matchColour() } catch { i = save; return nil }
        guard let colour = attempt else { i = save; return nil }
        guard let n = cur, Vocab.colourableDecorations.contains(n.lower) else {
            i = save
            return nil
        }
        let dec = try advance().lower
        return Modifier(kind: .withDecoration,
                        canonical: "with \(colour) \(dec)",
                        operands: [colour, dec])
    }

    /// A journal preset after `as a`, per STYLE.md §8.
    ///
    /// Longest-first, because "Nature single column" must be tried before
    /// "Nature" would match anything — and because `slide` and `poster` are
    /// single words that must not shadow the two-word forms.
    mutating func matchJournalPreset() -> String? {
        let save = i
        guard isWord("a") || isWord("an") else { return nil }
        i += 1
        // MATCHED IN LOWER CASE, RETURNED IN THE SPEC'S CASE.
        //
        // `matchPhrase` compares `token.lower` against the phrase AS GIVEN,
        // so "Nature single column" could never match — while `slide` and
        // `poster`, being lower case already, worked. Four presets parsed
        // and eight did not, which is exactly the kind of half-working that
        // a single hand-checked example would have missed.
        let canonical = GrammarVocabulary.journalPresets
        var lowerToCanonical: [String: String] = [:]
        for n in canonical { lowerToCanonical[n.lowercased()] = n }
        if let hit = matchPhrase(Array(lowerToCanonical.keys)) {
            // The §8 spelling, not the user's: a canonical form that echoed
            // the input's capitals would make two scripts differ over
            // nothing.
            return lowerToCanonical[hit] ?? hit
        }
        i = save
        return nil
    }

    /// Figure formats for `export [at WxH] [as FORMAT]`.
    ///
    /// GRAMMAR.md §4 specifies the clause and defines no FORMAT production,
    /// which is why it was never implemented. The vocabulary is the figure
    /// formats the specs themselves name — PNG and PDF — plus the two a
    /// journal submission routinely asks for. Which of them the renderer can
    /// actually WRITE is a separate question, answered loudly at export time
    /// rather than by refusing to parse: a format the grammar cannot say is
    /// a format a user cannot ask for, and R2 prefers a clear refusal to a
    /// silent absence.
    mutating func matchFormat() -> String? {
        guard let c = cur, Vocab.formats.contains(c.lower) else { return nil }
        i += 1
        return c.lower
    }

    mutating func matchStyle() -> String? {
        if let s = matchPhrase(Vocab.stylePhrases) { return s }
        // **A SYNONYM MAY BE MORE THAN ONE WORD, 2026-11-27.** The lookup
        // was keyed on a single token, so `secondary structure`, `molecular
        // surface` and `ball & stick` sat in the table and could never
        // match — a synonym that cannot fire, which is the same shape of
        // defect as a guard that cannot fail. The multi-word keys are tried
        // LONGEST FIRST so `solvent accessible surface` wins over
        // `surface`.
        let phrases = Vocab.styleSynonyms.keys
            .filter { $0.contains(" ") }
            .sorted { $0.count > $1.count }
        if let hit = matchPhrase(Array(phrases)) {
            return Vocab.styleSynonyms[hit] ?? hit
        }
        if let c = cur, let syn = Vocab.styleSynonyms[c.lower] { i += 1; return syn }
        return nil
    }

    /// Non-consuming colour lookahead.
    ///
    /// Swallows the error on purpose: a lookahead that runs past the end of
    /// the statement has simply found no colour, which is a nil rather than a
    /// failure. The caller is deciding whether a colour is there, not parsing
    /// one.
    func colourAhead(_ k: Int) -> String? {
        var p = self; p.i += k
        return try? p.matchColour()
    }

    mutating func matchColour() throws -> String? {
        guard let c = cur else { return nil }
        if let legacy = Vocab.legacyColours[c.lower] { i += 1; return legacy }
        if c.raw.hasPrefix("#") { i += 1; return c.raw }

        // A named material may prefix the colour: `in waxy deep blue`
        // (STYLE.md §6). Materials are named rather than set by slider, so the
        // material travels with the colour phrase instead of needing its own
        // modifier, and the canonical form keeps the word order the user typed.
        if Vocab.materials.contains(c.lower) {
            let save = i
            let material = try advance().lower
            if let rest = try matchColour() { return "\(material) \(rest)" }
            // **A MATERIAL ON ITS OWN, at the end of the statement.**
            // `colour the protein in glossy` is a sentence about how the
            // protein takes the light, and the scene has always kept
            // material and colour apart (`SceneState.splitMaterial`). The
            // parser demanded a colour after it, so the word fell through
            // to the scope filter and the run said *nothing in this
            // structure is called 'glossy'*. Only at the end: mid-sentence
            // a material word followed by something else is not this.
            if cur == nil { return material }
            i = save
            return nil
        }

        if Vocab.steps.contains(c.lower), let n = peek(1),
           let hue = Vocab.hueSynonyms[n.lower]
               ?? (Vocab.hues.contains(n.lower)
                   || Vocab.neutrals.contains(n.lower) ? n.lower : nil) {
            let step = try advance().lower
            i += 1
            return "\(step) \(hue)"
        }
        if Vocab.hues.contains(c.lower) { i += 1; return c.lower }
        if let hue = Vocab.hueSynonyms[c.lower] { i += 1; return hue }
        // **A STEP AND A HUE RUN TOGETHER**, the way PyMOL and CSS write
        // them: `darkred`, `lightgreen`, `palegrey`. The table above holds
        // the handful somebody remembered; this reads the rest as the two
        // words they are.
        for step in Vocab.steps where c.lower.hasPrefix(step) {
            let rest = String(c.lower.dropFirst(step.count))
            let hue = Vocab.hueSynonyms[rest] ?? (rest == "gray" ? "grey" : rest)
            if Vocab.hues.contains(hue) || hue == "grey" {
                i += 1
                return "\(step) \(hue)"
            }
        }
        if Vocab.neutrals.contains(c.lower) {
            let n = try advance().lower
            if let p = cur, p.kind == .percent { i += 1; return "\(n) \(p.raw)" }
            return n
        }
        return nil
    }
}

extension Parser {

    /// **THREE NUMBERS, WHICH IS A POINT.** `pan the view to 12.3 4.5 -6.7`.
    ///
    /// Ångström is the only unit a coordinate has in this language, so it is
    /// not spelled: writing `12.3 Å 4.5 Å -6.7 Å` would be three units in a
    /// row saying nothing a reader did not know. The canonical form keeps
    /// one decimal, which is a tenth of an Ångström — finer than any pan a
    /// hand can make and coarse enough that the same gesture twice does not
    /// write two different lines.
    mutating func consumePoint() throws -> Modifier {
        var parts: [String] = []
        for axis in 0..<3 {
            guard let c = cur, c.kind == .number || c.kind == .measure else {
                throw GrammarError.expected(
                    axis == 0 ? "three coordinates"
                              : "\(3 - axis) more coordinate(s)",
                    got: cur?.raw ?? "end")
            }
            i += 1
            parts.append(Parser.oneDecimal(c.value!))
        }
        // The `to` lives in the modifier's canonical text, because that is
        // what the renderer concatenates: verb, object, modifiers. Without
        // it the line reads `pan the view 12.3 4.5 -6.7`, which does not
        // parse back — and a statement that cannot round-trip is not
        // canonical, whatever it says.
        return Modifier(kind: .toPoint,
                        canonical: "to " + parts.joined(separator: " "),
                        operands: parts)
    }

    /// `by 5 angstroms along x` — a signed distance and a screen axis.
    ///
    /// Signed, because a pan has a direction and `along -x` is not a
    /// thing anyone writes. One decimal, as a coordinate has.
    mutating func consumeAlongAxis() throws -> Modifier {
        guard let c = cur, c.kind == .number || c.kind == .measure,
              let value = c.value else {
            throw GrammarError.expected("a distance in ångströms",
                                        got: cur?.raw ?? "end")
        }
        i += 1
        if c.kind == .number, let u = cur, u.kind == .unit {
            i += 1
        } else if c.kind == .number,
                  isWord("angstroms") || isWord("angstrom") {
            _ = advanceWord()
        }
        guard value != 0, abs(value) <= 10_000 else {
            throw GrammarError.expected(
                "a distance that is not zero, and under 10000 Å",
                got: c.raw)
        }
        try expect("along")
        guard let a = cur, ["x", "y", "z"].contains(a.lower) else {
            throw GrammarError.expected("x, y or z — the screen's axes",
                                        got: cur?.raw ?? "end")
        }
        i += 1
        let n = Parser.oneDecimal(value)
        return Modifier(kind: .byDistanceAlong,
                        canonical: "by \(n) angstroms along \(a.lower)",
                        operands: [n, a.lower])
    }

    /// `zoom the view to 19.8 angstroms` — a distance from the target.
    ///
    /// The unit is written, unlike the point above, because a lone number
    /// after `to` would read as a factor and this is not one: it is where
    /// the camera IS, not how much closer it just came.
    mutating func consumeViewDistance() throws -> Modifier {
        guard let c = cur, c.kind == .number || c.kind == .measure else {
            throw GrammarError.expected("a distance in ångströms",
                                        got: cur?.raw ?? "end")
        }
        var value = c.value!
        i += 1
        if c.kind == .number, let u = cur, u.kind == .unit {
            // `Å`, `angstrom`, `angstroms` — all the lexer's spellings of
            // the one unit this takes.
            i += 1
            _ = u
        } else if c.kind == .number, isWord("angstroms") || isWord("angstrom") {
            _ = advanceWord()
        }
        guard value > 0 else {
            throw GrammarError.expected("a distance greater than zero",
                                        got: c.raw)
        }
        value = min(value, 1_000_000)
        let n = Parser.oneDecimal(value)
        return Modifier(kind: .toDistance, canonical: "to \(n) angstroms",
                        operands: [n])
    }

    /// `zoom the view by 0.8` — a factor on the camera distance.
    ///
    /// Bare, with no unit, which is exactly what `consumeViewDistance`'s
    /// comment says a lone number after `to` would have looked like: "a
    /// lone number after `to` would read as a factor and this is not one".
    /// It is one here. The two cannot be confused because the preposition
    /// chooses: `to` is where the camera is, `by` is how much it moved.
    ///
    /// A unit is REFUSED rather than ignored, because `zoom the view by 5
    /// angstroms` is a sentence somebody will type meaning five closer, and
    /// silently reading it as five TIMES closer would be a wrong figure
    /// rather than an error.
    mutating func consumeViewFactor() throws -> Modifier {
        guard let c = cur, c.kind == .number else {
            throw GrammarError.expected("a factor, such as 0.8",
                                        got: cur?.raw ?? "end")
        }
        let value = c.value!
        i += 1
        if let u = cur, u.kind == .unit {
            throw GrammarError.expected(
                "a bare factor — `by 0.8` is a multiple, `to 20 angstroms` "
                + "is a distance", got: u.raw)
        }
        if isWord("angstroms") || isWord("angstrom") {
            throw GrammarError.expected(
                "a bare factor — `by 0.8` is a multiple, `to 20 angstroms` "
                + "is a distance", got: cur?.raw ?? "angstroms")
        }
        guard value > 0, value <= 1000 else {
            throw GrammarError.expected("a factor between 0 and 1000",
                                        got: c.raw)
        }
        let n = Parser.oneDecimal2(value)
        return Modifier(kind: .byFactor, canonical: "by \(n)", operands: [n])
    }

    /// Up to four decimals, for a factor, with trailing zeros trimmed.
    ///
    /// `oneDecimal` would write 1.25 as 1.3, and 1.25 is the exact inverse
    /// of 0.8 — rounding it is what `ZoomSteps.zoomStep`'s comment calls "a
    /// camera that does not return". Two decimals were enough until `a bit`
    /// arrived: 1/0.9 is 1.1111…, and at two decimals the small step would
    /// drift by the same mechanism at a tenth of the size.
    static func oneDecimal2(_ v: Double) -> String {
        let r = (v * 10_000).rounded() / 10_000
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.4f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    /// Whole numbers keep no point; everything else keeps one decimal.
    static func oneDecimal(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}

extension Parser {
    /// A target that DESCRIBES rather than names: `hydrophobic residues`,
    /// `acidic residues`, `cysteines`.
    ///
    /// Returns nil — by throwing, so the caller's `try?` backtracks — when
    /// what follows is a plain name or an entity with nothing said about
    /// it. `within 4 Å of the ligand` must stay a name lookup: the resolver
    /// knows about the ligand, the pocket and the interface in ways a noun
    /// phrase cannot express, and routing those through here would lose
    /// them.
    mutating func describedTarget() throws -> (NounPhrase, String) {
        let save = i
        let outer = stopAtFilters
        stopAtFilters = true
        defer { stopAtFilters = outer }
        guard var np = try? parseNounPhrase() else {
            i = save
            throw GrammarError.expected("a described target",
                                        got: cur?.raw ?? "end")
        }
        // **TWO FILTERS MAY BELONG TO THE TARGET, 2026-11-28.**
        //
        // `stopAtFilters` is on above, and it has to be: it is what stops
        // `within 4 Å of ATP that moved more than 2 Å` giving `that moved`
        // to ATP rather than to the residues being selected. But it stopped
        // ALL of them, and two kinds are not relations to something else —
        // they say WHICH atoms the target is:
        //
        //     of element MN      every atom of that element
        //     named CB           every atom with that name
        //
        // **THE SAME TEXT WAS PARSING TWO WAYS.** `select residues
        // coordinating the manganese` canonicalises to `within 2.8 Å of
        // atoms of element MN`, and the two routes disagreed about it: the
        // `coordinating` path builds `atoms` + `of element MN` straight
        // from the word "manganese", so the target carried its description;
        // re-reading that CANONICAL TEXT parsed `atoms` as the target and
        // `of element MN` as a second filter on the outer phrase, which
        // resolved to "nothing in this structure is called 'atoms'".
        //
        // So a script saved from the app resolved differently from the
        // session that wrote it — the one failure §1 exists to prevent, and
        // invisible to `canon(canon(x)) == canon(x)` because the TEXT is
        // stable and only the tree differs.
        //
        // Clause-led filters (`that …`, `when …`, `within …`) are NOT in
        // this set, deliberately: those are the ambiguous ones, and the
        // flag goes on keeping them for the outer phrase.
        while let head = filterHead(), ["of", "named"].contains(head) {
            let before = i
            guard let extra = ((try? parseOneFilter(negated: false)) ?? nil),
                  extra.kind == .ofElement || extra.kind == .named else {
                i = before
                break
            }
            np.postFilters.append(extra)
        }
        guard !np.filters.isEmpty else {
            i = save
            throw GrammarError.expected("a described target",
                                        got: cur?.raw ?? "end")
        }
        return (np, Renderer.noun(np))
    }
}

extension Parser {
    /// `touching X`, where X may NAME a thing or DESCRIBE one.
    ///
    /// `touching ATP` is a name; `touching all acidic residues` is a
    /// phrase, and `within` learned the difference earlier today while
    /// `touching` did not — so the same sentence worked at 4 Å and failed
    /// on contact, which is the kind of half-support that reads as a bug
    /// to everyone except the parser.
    mutating func contactFilter(negated: Bool) throws -> Filter {
        if let (phrase, text) = try? describedTarget() {
            var f = Filter(kind: .touching, negated: negated,
                           canonical: "touching \(text)", operands: [text])
            f.targetPhrase = phrase
            return f
        }
        let obj = try consumeName()
        return Filter(kind: .touching, negated: negated,
                      canonical: "touching \(obj)", operands: [obj])
    }
}

extension Parser {
    /// What `near` and `close to` mean, in one place so the two cannot
    /// drift apart. Marc's ruling of 2026-11-26.
    ///
    /// **`around` IS NOT ONE OF THEM, and this comment used to say it was.**
    /// The `near` clause above records the attempt and the revert in
    /// detail: the word is already claimed twice, by `spin the protein
    /// around x` for an AXIS and by `with carve 2 Å around the ligand` for
    /// a decoration's operand, and putting it here turned the first into
    /// `spin the protein within 5 Å of x` — which parses, and is nonsense.
    ///
    /// Naming it here anyway cost a reader fifteen minutes on 2026-12-18:
    /// the constant appeared to promise a spelling the parser refuses, so
    /// `select residues around the ligand` looked like a wiring the ruling
    /// had already authorised. **Two comments a thousand lines apart
    /// disagreed, and only one of them matched the code.**
    static let nearDistance = "5 Å"

    /// The first coordination shell. See the `coordinating` clause above for
    /// the sources.
    static let coordinationDistance = "2.8 Å"

    /// `near X` and its spellings, as the explicit filter they stand for.
    mutating func proximityFilter(_ distance: String,
                                  negated: Bool) throws -> Filter {
        if let (phrase, text) = try? describedTarget() {
            var f = Filter(kind: .within, negated: negated,
                           canonical: "within \(distance) of \(text)",
                           operands: [distance, text])
            f.targetPhrase = phrase
            return f
        }
        let obj = try consumeName()
        return Filter(kind: .within, negated: negated,
                      canonical: "within \(distance) of \(obj)",
                      operands: [distance, obj])
    }
}
