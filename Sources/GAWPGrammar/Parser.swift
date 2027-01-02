import Foundation

/// Recursive-descent parser. GRAMMAR.md §3–§8.
///
/// Every filter is keyword-led, so the grammar parses with no lookahead beyond a
/// longest-match on multi-word terminals.
struct Parser {
    /// See `stopAtFilters`.
    var stopAtFiltersStorage = false

    var t: [Token]
    var i = 0

    /// True while parsing a verb whose canonical form takes `to`.
    ///
    /// `consumeName` has to stop at `against`, `onto` and `versus` the way
    /// it already stops at `to`, or `compare 1ubi against 1ubq` swallows the
    /// preposition and the second structure into ONE NAME and the statement
    /// quietly means something else. `modifierHead()` cannot do it: those
    /// words are names anywhere other than these two verbs.
    var verbTakesTarget = false

    /// True while parsing a `measure`, so `from A to B` can be read as two
    /// operands without `from` losing its other meanings elsewhere.
    var verbIsMeasure = false

    /// True while parsing a `spin`, so `around` can mean `about` without
    /// being taken from `carve around the ligand`.
    var verbIsSpin = false

    /// What `andBeginsNounPhrase` has already answered. See it for why this
    /// is the difference between a parse and a hang.
    var andLookahead: [AndLookahead: Bool] = [:]

    /// **HOW DEEP THE `and` LOOKAHEAD IS NESTED, and the loud end of it.**
    ///
    /// The cache made a long conjunction cheap; it did not make it shallow.
    /// Deciding whether the first `and` begins a noun phrase still means
    /// descending through every `and` after it, one frame per term, and a
    /// test thread's stack went at sixty — SIGBUS, which is a crash and not
    /// a refusal. R2 wants the opposite.
    ///
    /// **EIGHT, MEASURED DOWNWARDS TWICE.** Forty-eight was the first guess
    /// and sixteen the second, and neither is a limit at all: a test thread
    /// died at forty and again at twenty — SIGBUS, the crash the limit
    /// exists to replace. A limit only reachable by overflowing the stack is
    /// not a limit. Each level of this mutual recursion
    /// (`parseFilters → andBeginsNounPhrase → parseNounPhrase`) is three
    /// large debug frames, and a worker thread's 512 KB holds about sixteen
    /// of them.
    ///
    /// Eight is half of what the stack takes and more than anything real
    /// needs. Nobody types eight things joined by `and`; and GAWP writes one
    /// phrase per CHAIN through `ResiduePhrase.listed`, so what the app
    /// emits is two or three conjuncts however many residues are open —
    /// every fixture in the tree has fewer chains than this. Past it is a
    /// hand-written sentence with a shorter spelling, and the error names
    /// the spelling.
    var andDepth = 0

    /// Set for the second reading of a statement the first could not
    /// finish; see `Parser.statement`.
    var residueWordMayBeginAName = false
    /// Whether that second reading actually took a name that way. If it
    /// did not, it is the same parse as the first and is not used.
    var readANameFromAResidueWord = false
    static let conjunctionLimit = 8

    /// **THE SENTENCE AS THE AUTHOR WROTE IT**, kept so a refusal can quote
    /// it back. The rewrites run before the parse, so `t` is no longer what
    /// anybody typed: `extend the selection to whole residues` had already
    /// become `extend THAT to whole residues` by the time the refusal below
    /// echoed it, and quoting the machine's words back at the author is its
    /// own small defect.
    var original = ""

    init(_ tokens: [Token], original: String = "") {
        self.t = tokens
        self.original = original
    }

    // MARK: cursor

    var done: Bool { i >= t.count }
    var cur: Token? { done ? nil : t[i] }
    func peek(_ k: Int = 0) -> Token? { i + k < t.count ? t[i + k] : nil }
    /// Consumes and returns the next token.
    ///
    /// Throwing rather than trapping. The first version returned `t[i]` with no
    /// bounds check, so ANY unguarded call at end-of-input crashed the process
    /// — `show at` was enough. A dozen call sites were unguarded. Making this
    /// throw lets the compiler find all of them, and `unexpectedEnd` is also
    /// the right answer semantically: `show at` is an incomplete statement, not
    /// a wrong one, so constrained decoding treats it as a viable prefix.
    mutating func advance() throws -> Token {
        guard i < t.count else {
            throw GrammarError.unexpectedEnd(
                t.isEmpty ? "the statement is empty"
                          : "the statement ends after \"\(t[t.count - 1].raw)\"")
        }
        defer { i += 1 }
        return t[i]
    }

    func isWord(_ s: String, at k: Int = 0) -> Bool { peek(k)?.lower == s }

    /// Consumes the current token, which the caller has already confirmed
    /// exists with `isWord`. Separate from `advance()` so a checked consume
    /// does not have to be written as a `try` the compiler cannot verify.
    mutating func advanceWord() -> String {
        guard i < t.count else { return "" }
        defer { i += 1 }
        return t[i].lower
    }

    /// **PREPARED ONCE PER TABLE, NOT ONCE PER PARSE.**
    ///
    /// This line was the whole cost of the grammar:
    ///
    ///     let sorted = phrases.sorted {
    ///         $0.split(separator: " ").count > $1.split(separator: " ").count }
    ///
    /// A `sample` of 2,651 stacks through `Canon.parse` put 2,094 in
    /// `matchPhrase` and 2,092 of those inside `Sequence.sorted(by:)`, with
    /// `split(separator:)` called from the COMPARATOR — so every comparison
    /// of a sort performed on every call re-split two strings. Lexing the
    /// same sentence cost 19 µs and rendering it 1.2 µs against a parse of
    /// 2,139 µs: 99% of a parse was sorting static tables.
    ///
    /// The tables are `static let`s. The order never changes, so it is
    /// computed once per distinct table and kept, along with the split
    /// words, which the loop below needed anyway.
    ///
    /// LOCKED for the same reason `Continuations.viabilityCache` is:
    /// swift-testing runs tests in parallel and a static dictionary without
    /// one is a data race in the parser.
    private final class PhraseOrder: @unchecked Sendable {
        private var store: [[String]: [(phrase: String, words: [String])]] = [:]
        private let lock = NSLock()
        func ordered(_ phrases: [String]) -> [(phrase: String, words: [String])] {
            lock.lock()
            if let hit = store[phrases] { lock.unlock(); return hit }
            lock.unlock()
            // The same comparator on the same sequence, so the same order:
            // this is the old line's result, computed once.
            let prepared = phrases
                .map { (phrase: $0, words: $0.split(separator: " ").map(String.init)) }
                .sorted { $0.words.count > $1.words.count }
            lock.lock()
            store[phrases] = prepared
            lock.unlock()
            return prepared
        }
    }
    private static let phraseOrder = PhraseOrder()

    /// Longest-match a multi-word phrase from `phrases` at the cursor.
    /// **THE THIRD `call` PHRASE.** `call that` and `call those` bind the
    /// antecedent; this one binds what `select` set (Marc's ruling,
    /// `GRAMMAR.md` §14). Spelled once, because it is written in the parser,
    /// matched in the automaton and read in the command layer.
    static let callTheSelection = "call the \(Vocab.selectionNoun)"

    mutating func matchPhrase(_ phrases: [String]) -> String? {
        for (phrase, words) in Parser.phraseOrder.ordered(phrases) {
            guard i + words.count <= t.count else { continue }
            var ok = true
            for (n, w) in words.enumerated() where t[i + n].lower != w { ok = false; break }
            if ok { i += words.count; return phrase }
        }
        return nil
    }

    /// Returns true when a definite article was consumed.
    @discardableResult
    mutating func skipArticles() -> Bool {
        var definite = false
        while let c = cur, Vocab.articles.contains(c.lower) {
            if c.lower == "the" { definite = true }
            i += 1
        }
        return definite
    }

    /// **THE ONE PLACE A BRACKET IS NOT BOOLEAN LOGIC.**
    ///
    /// `statement` refuses any line with a bracket in it, because GRAMMAR.md
    /// has no nested logic and `show residues (238 and 240)` should be told
    /// so rather than parsed into something else. A SMILES is full of them —
    /// `CC(=O)Oc1ccccc1C(=O)O` is aspirin — and the refusal fired before the
    /// lexer ran, so every branched molecule was rejected at the door with a
    /// message about boolean logic.
    ///
    /// **NOT A RELAXATION OF THE RULE.** The brackets are allowed in exactly
    /// one chunk: the one immediately after the word `smiles`. Anywhere else
    /// in the same line, including a second bracketed chunk, and the refusal
    /// stands — so `load smiles CC(=O)O and show (x)` is still refused, and
    /// refused for the right reason.
    static func parenthesesBelongToSMILES(_ input: String) -> Bool {
        let chunks = input.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard let word = chunks.firstIndex(where: {
            $0.lowercased() == "smiles"
        }) else { return false }
        let argument = chunks.index(after: word)
        guard argument < chunks.endIndex else { return false }
        for (i, chunk) in chunks.enumerated()
        where chunk.contains("(") || chunk.contains(")") {
            if i != chunks.distance(from: chunks.startIndex, to: argument) {
                return false
            }
        }
        return true
    }

    // MARK: statement

    static func statement(_ input: String) throws -> Statement {
        if input.contains("(") || input.contains(")"),
           !Self.parenthesesBelongToSMILES(input) {
            throw GrammarError.nestedBoolean(input)
        }
        var p = Parser(try Lexer.tokenise(input), original: input)
        // **THE OVERRUN WINS, whether the parse finished or threw.**
        //
        // The lookahead stops descending at the limit and answers "that is
        // not a noun phrase". On its own that makes the sentence mean LESS
        // than it says — and measured, it says so in the wrong words: the
        // `and` falls through to §5.2 and the user is told they joined two
        // FILTERS, which they did not. So the flag is read on both paths
        // and replaces whatever the truncation caused. R2: the loud error
        // has to be the true one.
        do {
            let st = try p.parseStatement(raw: input)
            if p.conjunctionOverrun {
                throw GrammarError.tooManyConjuncts(
                    limit: Parser.conjunctionLimit)
            }
            return st
        } catch {
            if p.conjunctionOverrun {
                throw GrammarError.tooManyConjuncts(
                    limit: Parser.conjunctionLimit)
            }
            // **A NAME THAT BEGINS WITH AN AMINO ACID COULD BE GIVEN AND
            // NEVER USED.** `call the selection the glycine loop` binds
            // the name — a name is whatever follows. `select the glycine
            // loop` then read `the glycine` as the residue and came back
            // *Expected end of statement, found "loop"*: the one sentence
            // the name was made for. Both viewers' own example is this
            // pair (ChimeraX's `name gloop :50-55`, a kinase's glycine
            // loop), which is how it was found — the second corpus
            // scored the first line and refused the second.
            //
            // Read again only when the plain reading FAILED, so a
            // sentence that means the residue still means it, and only
            // with the residue word standing exactly where a name would:
            // see `parseObjectPhrase`. If the second reading fails too,
            // the first error is the true one and is what is thrown.
            var again = Parser(p.t, original: input)
            again.residueWordMayBeginAName = true
            if let st = try? again.parseStatement(raw: input),
               !again.conjunctionOverrun, again.readANameFromAResidueWord {
                return st
            }
            throw error
        }
    }

    /// What followed the first `as`, word for word, before any rewrite.
    /// Read only by `label`, whose `as` clause is the author's own words.
    var wordsAfterAs: String?

    mutating func parseStatement(raw: String) throws -> Statement {
        dropComplaintBeforeTheRequest()
        // Before anything that reads `set` or `change`: three of the
        // rewrites below take those words for a colour or a style.
        rewriteChangeAChainsName()
        rewriteCentreOfRotation()
        // Before anything asks what the first word is. `ParserSymmetry`.
        dropSetBeforeColour()
        // Another viewer's words for things GAWP has, before any rule that
        // expects GAWP's own. See `ParserOtherViewers.swift`.
        // Before the words of other viewers are read: `set X to Y` is
        // theirs for a colour, and a stick radius is not one.
        rewriteFigureSizes()
        rewriteArrow()
        rewriteMarker()
        rewriteFurniture()
        rewriteReports()
        rewriteTitleVerb()
        // **A LABEL'S WORDS, TAKEN BEFORE ANYTHING REWRITES THEM.** `label
        // the ligand as the inhibitor peptide` drew “the ligand peptide”,
        // and `add the text electrostatic potential` a title reading
        // “electrostatics”: the rewrites below fold other viewers' words
        // into GAWP's, which is right for a selection and wrong for a
        // sentence somebody wrote to be printed. Quoted text was spared
        // only because a quoted string is one token — and the canonical
        // line drops the quotes, so the SAME label came back different
        // when its own script was run again. Found 2026-12-30 by reading
        // the title the first figure with one came out with.
        if let j = t[i...].firstIndex(where: { $0.lower == "as" }) {
            var words: [String] = []
            for c in t[(j + 1)...] {
                if c.kind == .comma {
                    if !words.isEmpty { words[words.count - 1] += "," }
                    continue
                }
                words.append(c.raw)
            }
            wordsAfterAs = words.joined(separator: " ")
        }
        try rewriteOtherViewersWords()
        normaliseShorthandVerb()
        guard let first = cur else { throw GrammarError.unexpectedEnd("a verb") }

        // **`zoom the view` IS NOT `look at the view`.**
        //
        // `zoom` is a synonym for `look at`, because that is what the word
        // means in every other viewer: `zoom ATP` frames ATP. Since
        // 2026-11-26 it is also a verb of its own in exactly one shape —
        // `zoom the view to 19.8 angstroms` — which sets the camera's
        // distance. The synonym is expanded before the verb table is
        // consulted, so without this the new sentence would arrive at the
        // `look at` branch as `look at the view to …` and be refused.
        let keepsItsOwnVerb = first.lower == "zoom"
            && peek(1)?.lower == "the" && peek(2)?.lower == "view"
        // **`reset the view` IS `reset`.** PyMOL's and ChimeraX's reset take
        // no object, and the synonym maps the bare word to `look at
        // everything`; the words a person adds after it — "the view", "the
        // camera" — name the thing being reset, not a thing to frame. Left
        // alone the sentence came back *Expected end of statement, found
        // "the"*, which is true and unhelpful about a sentence people type.
        // **`show me X` IS `show X`.** The indirect object is addressed to
        // the program, not to the structure, and leaving it in made `show
        // me the ligand` a sentence about a thing called "me the ligand" —
        // which parsed, resolved to nothing, and said nothing, until this
        // session's reporter. `build me a surface` became `show me as
        // surface` the moment the `make` rule landed, which is how it was
        // found.
        if ["show", "give", "make", "build", "create", "generate", "display",
            "draw", "render", "find", "select", "colour", "color"]
            .contains(first.lower), peek(1)?.lower == "me" {
            t.remove(at: i + 1)
        }
        rewritePublicationQuality()
        rewriteLookNice()
        rewriteSmallEnglish()
        rewriteCorpusEnglish()
        rewriteDistanceWithinOne()
        rewriteEnglishPresets()
        rewriteNucleotideStyles()
        rewriteRunAScript()
        rewriteTheMaterial()
        rewriteAMovie()
        rewriteMakeIntoItsMeaning()
        dropColouredParticiple()
        rewriteStyleFirst()
        // **BEFORE `rewriteBareColourBy`, NOT AFTER.** `color bychain` is
        // one token until this runs, so a later position left it as `colour
        // by chain` with no object: the bare-colour rule had already looked
        // for `colour by …` and not found it. The fourth time this file's
        // rewrite ORDER has been the defect, and each time the rule itself
        // looked right.
        rewriteJoinedModifiers()
        // The asymmetric shorthands the vocabulary matrix found, each one
        // rewritten into a sentence the grammar already had. `ParserSymmetry`.
        rewriteColourClause()
        rewriteThroughRange()
        dropAllBeforeTheArticle()
        rewriteResidueAndIonNames()
        dropRelativeClauseBeforeAFlag()
        rewriteTurnColour()
        rewriteTurnAxis()
        rewriteNToCTerminus()
        rewriteNearbyConjunct()
        rewriteAroundAsWithin()
        rewriteMapCarve()
        rewriteSelectionWords()
        rewriteFlipOver()
        rewriteViewByName()
        rewriteWhatIs()
        rewriteRMSDAsCompare()
        rewriteTransparencySetting()
        rewriteVerblessBackground()
        rewriteBareColourProperty()
        rewriteBareColourBy()
        rewriteResidueCodeAndNumber()
        rewriteBareResidueNumber()
        rewriteSaveAnImage()
        rewriteFormatTail()
        dropTheSourceAfterAnAccession()
        // **`show only X` IS REFUSED HERE, AND EXPANDED IN THE COMMAND
        // LAYER.** One sentence, two statements: `CommandLayer.compile`
        // intercepts it before this point and returns both lines, because
        // `Echo.lines` is an array. A STATEMENT cannot be two statements,
        // so a script file carrying that line used to read it as a thing
        // called "only the ligand" — the app and a hand-written script
        // disagreeing about the same words, which is the divergence this
        // project has had to fix four times.
        if ["show", "display", "draw", "render"].contains(first.lower),
           let n = peek(1), ["only", "just", "solely"].contains(n.lower),
           i + 2 < t.count {
            let object = t[(i + 2)...].map(\.raw).joined(separator: " ")
            throw GrammarError.meansTwoStatements(
                "\(first.raw) \(n.raw) \(object)",
                first: "hide atoms not in \(object)",
                second: "\(first.lower) \(object)")
        }
        // **AND SO IS A PAIRED COLOURING: `colour the helices red and the
        // sheets yellow`.** Same reason, same treatment — `Echo.lines` is an
        // array and a statement is one statement, so `CommandLayer`
        // intercepts this before the parser sees it and returns both lines.
        // Reaching here means a SCRIPT FILE carried the sentence, where
        // there is no command layer, and the honest answer is the error that
        // names the two lines to write rather than *Expected end of
        // statement, found "and"*.
        //
        // The split is found the same way the command layer finds it: each
        // half is parsed, and a half counts as coloured when its rendered
        // form says ` in `. `colour the helices and the sheets red` is ONE
        // statement and leaves this branch alone, because its left half
        // renders without a colour.
        if ["colour", "color"].contains(first.lower), t.count >= 5 {
            let rest = Array(t[(i + 1)...])
            for (n, w) in rest.enumerated() where w.lower == "and" {
                let left = rest[rest.startIndex..<n].map(\.raw)
                    .joined(separator: " ")
                let right = rest[(n + 1)...].map(\.raw).joined(separator: " ")
                guard !left.isEmpty, !right.isEmpty else { continue }
                let lines = ["\(first.lower) \(left)",
                             "\(first.lower) \(right)"]
                let rendered = lines.compactMap {
                    (try? Canon.parse($0))?.render()
                }
                guard rendered.count == 2,
                      rendered.allSatisfy({ $0.contains(" in ") })
                else { continue }
                throw GrammarError.meansTwoStatements(
                    t.map(\.raw).joined(separator: " "),
                    first: rendered[0], second: rendered[1])
            }
        }
        let said = original.isEmpty
            ? t.map(\.raw).joined(separator: " ") : original
        // **TWO REQUESTS GAWP DOES NOT TAKE, AND THE REASON IS WORTH
        // SAYING.** Both answered *"X" is not one of the 27 verbs*, which is
        // true and teaches nothing.
        //
        // **`extend the selection to whole residues` IS ALREADY DONE.**
        // `GAWPMigrate/PymolSelection` says it in its own comment — *"byres
        // ( ... ) — residue expansion; GAWP's residue/sidechain entities
        // imply it"* — and it is measured: on 1ATP, `residues within 5 Å of
        // the ligand` and `atoms within 5 Å of the ligand` differ by 6.82%
        // of the pixels, because the first takes each touched residue
        // ENTIRE. There is nothing to extend, so the sentence is refused
        // with that fact rather than given a statement that does nothing.
        //
        // **`split the chains` HAS NO OBJECT TO SPLIT INTO.** PyMOL's
        // `split_chains` makes one object per chain; GAWP draws ONE
        // structure and says so in §1, selecting chains rather than
        // separating them. The request is not nonsense, it is for a thing
        // the app does not have, and the words that do the job are worth
        // naming.
        // Scoped to a chain, because the advice below is ABOUT chains.
        // `split the file` is a different request and must not be answered
        // with an explanation of chains — which it was, until this guard
        // stopped accepting a bare article.
        //
        // **AND SINCE 2027-01-01 IT HAS.** Marc's decision of that day:
        // separate objects, as the other programs have. The advice that
        // stood here is gone and the sentence is `split atoms by chain`.
        // Still scoped to a chain: `split the file` is not this.
        //
        //   split the chains · split chains · split the chain
        //   split the chains into separate objects
        //   split the model by chain · split the protein by chain
        if first.lower == "split",
           t.contains(where: { ["chain", "chains"].contains($0.lower) }) {
            let low = t[i...].map(\.lower)
            // What is split: the words before `by`, when they name
            // something narrower than the whole of what is loaded.
            let whole: Set<String> = [
                "the", "model", "models", "structure", "molecule",
                "complex", "everything", "all", "it", "atoms", "this"]
            var subject = "atoms"
            if let by = low.firstIndex(of: "by"), by >= 1,
               by + 2 == low.count {
                let named = low[1..<by]
                if !named.allSatisfy(whole.contains) {
                    subject = t[(i + 1)..<(i + by)].map(\.raw)
                        .joined(separator: " ")
                }
            }
            if let said = try? Lexer.tokenise("split \(subject) by chain") {
                t = Array(t[0..<i]) + said
            }
        } else if first.lower == "split" {
            // `split the file`, `split the ligand in two`: a verb now, and
            // one that does a single thing.
            throw GrammarError.refusedWithAdvice(
                said,
                because: "GAWP splits what is loaded into its chains, "
                       + "and into nothing else.",
                instead: "`split atoms by chain` makes an object of each "
                       + "chain.")
        }
        if ["extend", "expand", "byres"].contains(first.lower),
           t.contains(where: { ["residue", "residues"].contains($0.lower) }) {
            throw GrammarError.refusedWithAdvice(
                said,
                because: "GAWP's `residues` already means WHOLE residues — "
                       + "`select residues within 5 Å of the ligand` takes "
                       + "each touched residue entire, so there is nothing "
                       + "to extend.",
                instead: "Say `atoms within 5 Å of …` when you want only the "
                       + "atoms in range instead.")
        }
        // **`colour red` MEANS EVERYTHING.** `colour by chain` already
        // does, and the two shapes are the same sentence with a different
        // complement — so a bare colour was the odd one out: it parsed as
        // `colour` a thing called "red", resolved to nothing, and said so
        // only from this session onwards. `colour everything red` has
        // always worked, which is the form this supplies.
        if ["colour", "color"].contains(first.lower), i + 1 < t.count {
            var probe = self
            probe.i = i + 1
            if let _ = try? probe.matchColour(), probe.i == t.count {
                t.insert(contentsOf: [
                    Token(kind: .word, raw: "atoms", lower: "atoms",
                          value: nil, unit: nil),
                    Token(kind: .word, raw: "in", lower: "in",
                          value: nil, unit: nil),
                ], at: i + 1)
            }
        }
        rewriteHowMany()
        rewriteOnOffSwitches()
        // **`turn on sticks` BECOMES `show sticks` ONE LINE ABOVE, which is
        // after the style-first shorthand has already run.** So it was
        // written `show sticks` — a line that renders differently the second
        // time it is parsed — while `show sticks` typed outright was written
        // `show atoms as sticks`. Run again, they agree; both rewrites do
        // nothing to a sentence already in their canonical shape.
        rewriteStyleFirst()
        rewriteHideStyle()
        rewriteStopSpinning()
        rewriteStartClipping()
        rewriteStopClipping()
        rewriteAddHydrogens()
        // **AFTER `rewriteAddHydrogens`, AND THAT ORDER IS THE RULE.**
        // `hydrogens` is both a decoration and a computation: `with
        // hydrogens` shows the ones a file already has, and `add hydrogens`
        // ASKS FOR ONES THAT ARE NOT THERE — a computation GAWP performs.
        // Called before this line, the decoration rule turned `add
        // hydrogens` into `show atoms with hydrogens` and quietly dropped
        // the request to compute them. A computation wins over a decoration
        // spelled the same way, because only one of the two can invent
        // atoms.
        rewriteAddDecoration()
        rewriteRemoveDecoration()
        rewriteAddDensity()
        rewriteChiNumber()
        rewriteSelectionAlgebra()
        try rewriteCameraLeniency()
        rewriteFamiliarSpellings()
        if first.lower == "reset", peek(1)?.lower == "the",
           ["view", "camera"].contains(peek(2)?.lower ?? "") {
            t.removeSubrange((i + 1)...(i + 2))
        }
        // **AND `reset X` FRAMES X**, which is the other half of the same
        // word. `reset` alone means everything, so the synonym table maps
        // it to `look at everything`; with a noun after it that expansion
        // left `look at everything the protein` and a refusal. A reset of
        // one thing is a framing of that thing.
        var resetNamesSomething = false
        if first.lower == "reset", peek(1) != nil { resetNamesSomething = true }
        // Expand verb abbreviations and legacy synonyms in place.
        //
        // **`first` IS STALE IF A REWRITE ABOVE REPLACED THE VERB**, and
        // this guard is what makes that safe. `first` is captured before
        // the rewrite block; `rewriteCameraLeniency` turns `view from the
        // top` into `look along the y axis` by replacing the whole token
        // range, and without this test the lookup below still asked for
        // `view` — expanding the `look` the rewrite had just written into
        // `look at`, for `look at along the y axis`.
        //
        // Latent until `view` entered the synonym table on 2026-12-18:
        // every earlier synonym was a word no rewrite consumed, so nothing
        // ever re-expanded. `CameraLeniencyTests` caught it on the first
        // run, naming all four directions.
        // **RE-READ, NOT THE CAPTURED FLAG.** `keepsItsOwnVerb` was
        // computed from the tokens as typed, and `rewriteCameraLeniency`
        // now WRITES `zoom the view by 0.8` for `zoom in` — a sentence that
        // keeps its own verb, produced after the flag was taken. Using the
        // stale flag expanded it to `look at the view by 0.8`, which is the
        // same class of bug as the `first` staleness two lines down and was
        // found the same way: by reading the rendered sentence.
        let keepsOwnVerbNow = keepsItsOwnVerb
            || (t[i].lower == "zoom" && i + 2 < t.count
                && t[i + 1].lower == "the" && t[i + 2].lower == "view")
        if !keepsOwnVerbNow, t[i].lower == first.lower,
           let syn0 = Vocab.verbSynonyms[first.lower] {
            let syn = resetNamesSomething ? "look at" : syn0
            let expanded = syn.split(separator: " ").map {
                Token(kind: .word, raw: String($0), lower: String($0), value: nil, unit: nil)
            }
            t.replaceSubrange(i...i, with: expanded)
        }

        // **AFTER THE SYNONYM EXPANSION, AND THAT IS THE WHOLE POINT.**
        //
        // `rewriteShowAMeasurement` changes the VERB — `show the hydrogen
        // bonds between X and Y` becomes a `measure`. Run before the block
        // above, it was undone by it: that expansion keys on `first`, which
        // is the token captured at the top of this function, so for
        // `display hbonds between …` it replaced the `measure` this rewrite
        // had just written with `show`, and the statement came back
        // *Expected end of statement, found "bonds"*. `show hbonds …` worked
        // and `display hbonds …` did not, which is how it was found.
        //
        // The fifth time the ORDER of these rewrites has been the defect
        // rather than the rule, and the first where a later rewrite undid an
        // earlier one's work.
        try rewriteShowAMeasurement()
        rewriteShowAProperty()

        var verbPhrase: String?
        if matchPhrase(["call that"]) != nil { verbPhrase = "call that" }
        else if matchPhrase(["call those"]) != nil { verbPhrase = "call those" }
        // `call the selection <name>` — the third form, and the only one of
        // the three that binds what `select` set rather than the antecedent.
        else if matchPhrase([Self.callTheSelection]) != nil {
            verbPhrase = Self.callTheSelection
        }
        // **`look along the x axis` IS `look at` IN A SECOND PHRASE**, the
        // way `call those` is a second phrase for `call that`, so §4's verb
        // list does not grow for it. The two differ in what follows: `look
        // at` takes a NOUN and frames it, `look along` takes an AXIS and
        // orients without moving the centre.
        else if matchPhrase(["look along"]) != nil { verbPhrase = "look along" }

        var verb: Verb
        // **THE PHRASE DECIDES THE VERB, AND `verbPhrase != nil` DID NOT.**
        //
        // This read `if verbPhrase != nil { verb = .call }`, which was true
        // while `call that` and `call those` were the only two phrases.
        // `look along` made it false and nothing said so: the statement got
        // the verb `.call`, and because `Renderer.statement` writes
        // `verbPhrase ?? verb.canonical` it RENDERED CORRECTLY — `look
        // along the x axis` in, `look along the x axis` out. So the parse
        // looked right, the round-trip test passed, `gawp-cli parse` printed
        // "verb look along" (which is also the phrase, not the verb), and
        // the camera never moved, because the executor switches on the VERB.
        //
        // Found by rendering the figure and looking for the report line,
        // not by reading this. Every instrument above the executor was
        // showing the phrase.
        if let phrase = verbPhrase {
            verb = phrase == "look along" ? .lookAt : .call
        } else {
            guard let name = matchPhrase(Vocab.verbPhrases.map(\.0)),
                  let v = Vocab.verbPhrases.first(where: { $0.0 == name })?.1 else {
                throw GrammarError.unknownVerb(first.raw)
            }
            verb = v
        }

        var st = Statement(verb: verb)
        st.verbPhrase = verbPhrase
        if verb == .rename || verb == .renumber {
            return try parseRenaming(st)
        }
        // Set BEFORE the object is consumed, which is the whole point: the
        // name has to stop at `against` and `onto`, and by the time the
        // modifiers are parsed the preposition has already been eaten.
        verbTakesTarget = Vocab.takesTarget.contains(verb)
        verbIsMeasure = verb == .measure
        verbIsSpin = verb == .spin

        // **A REPORT'S OBJECT IS ITS OWN WORDS.** `show the view matrix`
        // would otherwise be read as `the view` — a noun the grammar has —
        // followed by a word it does not expect. `Report` knows the whole
        // phrase, so it is taken whole, and only when it is the whole of
        // what is left.
        // `tile` and `combine` act on the objects a `split` made, or on
        // the structures loaded, and take no noun: “tile the models” and
        // “combine the two models” name them anyway, and the words are
        // read past. Anything else after the verb is a sentence GAWP does
        // not have — “combine chain E and chain I” picks two of several,
        // and there is no sentence for that.
        if verb == .tile || verb == .combine {
            let theObjects: Set<String> = [
                "the", "all", "two", "both", "models", "objects",
                "structures", "chains", "parts", "them"]
            while let w = cur, theObjects.contains(w.lower) {
                _ = advanceWord()
            }
            guard done else {
                throw GrammarError.nothingMayFollow("end of statement",
                                                    got: cur!.raw)
            }
            return st
        }

        if verb == .show, i < t.count,
           let report = Report.named(
               t[i...].map(\.lower).joined(separator: " ")) {
            i = t.count
            st.object = .literal(report.rawValue)
            return st
        }

        // `call that <name>` / `re-resolve <name>` / `unalign <name>` take a bare name.
        // `use the Elora style` names a SHEET, not a selection. The name is
        // whatever the author called their look, so it is taken literally —
        // the same treatment `re-resolve` and `unalign` give their arguments.
        //
        // **`verbPhrase != nil` WAS THE TEST AND IT WAS ONE PHRASE TOO
        // WIDE.** `look along` is a verb phrase too, and it does not take a
        // name: `look along the x axis` took "the x axis" as a LITERAL
        // object and rendered back unchanged, so it looked built and named a
        // selection no structure has. Named phrases now, so a third phrase
        // added later has to say which it is.
        if verbPhrase == "call that" || verbPhrase == "call those"
            || verbPhrase == Self.callTheSelection
            || verb == .reResolve || verb == .unalign
            || verb == .use {
            // **`use #3366CC as sky`**, 2027-01-02: a colour, named.
            // Only a colour may be used AS something, so every other
            // `use` is read as it was.
            if verb == .use {
                let save = i
                if let colour = (try? matchColour()) ?? nil, isWord("as") {
                    i += 1
                    let name = try consumeName()
                    guard done else {
                        throw GrammarError.nothingMayFollow(
                            "end of statement", got: cur!.raw)
                    }
                    st.object = .literal(colour)
                    st.modifiers.append(Modifier(
                        kind: .asName, canonical: "as \(name)",
                        operands: [name]))
                    return st
                }
                i = save
            }
            st.object = .literal(try consumeName())
            // **A NAME, AND THEN NOTHING.** This returned without asking
            // whether anything was left, so four verbs threw away the rest
            // of the sentence and reported success: `unalign the mutant
            // with outlines` was `unalign the mutant`, and `call that the
            // rim in red` named the selection and dropped the colour. Found
            // through the on-device model, whose answer `use the elora
            // style as sticks` was offered to the user as `use the elora
            // style` — validated by a parse that had discarded half of it.
            guard done else {
                throw GrammarError.nothingMayFollow("end of statement",
                                                    got: cur!.raw)
            }
            return st
        }

        // **`look along AXIS`** — consumed here rather than by a modifier
        // clause, because there is no object for a modifier to follow and
        // the generic object branch would read `the x axis` as a noun
        // phrase. It did exactly that for one build: `look along the x axis`
        // parsed, rendered back as `look at the x axis`, and named a
        // selection no structure has.
        if verbPhrase == "look along" {
            if isWord("the") { _ = advanceWord() }
            // **`look along the long axis of the protein`**, 2026-12-31:
            // down a helix, a barrel, a duplex. The axis is the thing's
            // own — the direction it is longest in — and the rest of the
            // line is the thing, in the words a `select` takes.
            if let w = cur, ["long", "longest", "principal", "main"]
                   .contains(w.lower),
               peek(1)?.lower == "axis", peek(2)?.lower == "of",
               i + 3 < t.count {
                let said = t[(i + 3)...].map(\.raw).joined(separator: " ")
                let inner = try Canon.parse("select " + said)
                guard inner.object != nil, inner.modifiers.isEmpty else {
                    throw GrammarError.expected("what the axis is of",
                                                got: t[i + 3].raw)
                }
                let phrase = String(inner.render().dropFirst("select ".count))
                i = t.count
                st.modifiers.append(Modifier(
                    kind: .alongAxis,
                    canonical: "the long axis of \(phrase)",
                    operands: ["long", phrase]))
                return st
            }
            guard let axis = cur, Vocab.axes.contains(axis.lower) else {
                throw GrammarError.expected("an axis — x, y or z",
                                            got: cur?.raw ?? "end")
            }
            _ = try advance()
            // `axis` is optional in and present out: `look along x`
            // canonicalises to `look along the x axis`, the same way `from
            // top` canonicalises to `from the front`'s shape.
            if isWord("axis") { _ = advanceWord() }
            st.modifiers.append(Modifier(kind: .alongAxis,
                                         canonical: "the \(axis.lower) axis",
                                         operands: [axis.lower]))
            guard done else {
                throw GrammarError.expected("end of statement", got: cur!.raw)
            }
            return st
        }

        // **`turn the view ANGLE about AXIS` and `save the view as NAME`.**
        //
        // The noun is matched here rather than by `parseObjectPhrase`
        // because what follows it is a bare number: `the view 90` reads as
        // an entity with a LIST, so `turn the view 90 degrees about y` came
        // back *Expected end of statement, found "90"* — the number had
        // been swallowed into the noun and the angle was gone.
        // **`pan the view to X Y Z` and `zoom the view to N angstroms`.**
        //
        // Beside `turn` and `save` because they share the shape — a verb,
        // the view, then something that is not an object phrase — and for
        // the same reason: `the view 12.3` reads as an entity with a list,
        // so the numbers have to be taken here.
        // **`clip nothing` TAKES THE SLAB OFF** — 2026-12-30.
        //
        // `clip the view to 12 angstroms` could be said and not unsaid:
        // the only thing that cleared a slab was `look at`, which also
        // re-frames. `turn off clipping`, ChimeraX's `clip off` and
        // PyMOL's habit of widening the planes until they stop mattering
        // all had nowhere to go. The form is `select nothing` and `spin
        // nothing`: the verb, and the one object that means none of it.
        if verb == .clip, isWord("nothing"), peek(1) == nil {
            _ = advanceWord()
            st.object = .literal("nothing")
            return st
        }
        if verb == .pan || verb == .zoom || verb == .clip {
            if isWord("the") { _ = advanceWord() }
            guard isWord("view") else {
                throw GrammarError.expected("\"the view\"",
                                            got: cur?.raw ?? "end")
            }
            _ = advanceWord()
            st.object = .noun(NounPhrase(entity: .view, plural: false,
                                         definite: true))
            // **`clip the view`, AND NO THICKNESS: TEN ÅNGSTRÖMS**,
            // 2026-12-31. “Turn on clipping” and ChimeraX's bare `clip`
            // name no number, and were refused for it — “which GAWP
            // cannot say yet”. Ten is a slab that shows a ligand and the
            // residues against it and cuts away what stands in front.
            // The number is WRITTEN into the statement, so the script
            // says what was done and the next line can change it.
            if verb == .clip, done {
                st.modifiers.append(Modifier(
                    kind: .toDistance,
                    canonical: "to \(Parser.defaultSlab) angstroms",
                    operands: [Parser.defaultSlab]))
                return st
            }
            // **`by` IS THE FACTOR, `to` IS THE PLACE**, and only `zoom`
            // takes both. `pan the view by 0.8` means nothing — a pan has
            // no scalar to multiply — and `clip the view by 0.8` would be a
            // slab thickness multiplied, which nobody has asked for and
            // which `ClipStatements` has no reading of.
            // (`.zoom`, not `.lookAt`: `zoom the view` is in
            // `keepsItsOwnVerb`, so the synonym table never sees it. I
            // wrote `.lookAt` first and the branch silently never ran.)
            if verb == .zoom, isWord("by") {
                _ = advanceWord()
                st.modifiers.append(try consumeViewFactor())
                guard done else {
                    throw GrammarError.expected("end of statement",
                                               got: cur!.raw)
                }
                return st
            }
            // **`pan the view by 5 angstroms along x` — THE RELATIVE PAN,
            // 2026-12-30.** `pan left` is still refused: it names no
            // amount, so replaying it means whatever the window's size
            // made it mean. This names the amount and the axis, which is
            // what `turn the view 20 degrees about y` and `zoom the view
            // by 0.8` already do — the same script gives the same camera.
            if verb == .pan, isWord("by") {
                _ = advanceWord()
                st.modifiers.append(try consumeAlongAxis())
                guard done else {
                    throw GrammarError.expected("end of statement",
                                               got: cur!.raw)
                }
                return st
            }
            guard isWord("to") else {
                throw GrammarError.expected("\"to\"", got: cur?.raw ?? "end")
            }
            // Consumed here and written back by the modifier's canonical
            // text, so the line round-trips.
            _ = advanceWord()
            if verb == .pan {
                st.modifiers.append(try consumePoint())
            } else if verb == .clip, let c = cur,
                      c.kind != .number, c.kind != .measure {
                // **`clip the view to the ligand`: A SLAB THAT HOLDS IT.**
                // The rest of the line is what to clip to, in the words a
                // `select` takes. The slab is centred on what the camera
                // looks at (`Camera.Slab`), so the camera is turned to
                // look at it: see `ViewStatements`.
                let said = t[i...].map(\.raw).joined(separator: " ")
                let inner = try Canon.parse("select " + said)
                guard inner.object != nil, inner.modifiers.isEmpty else {
                    throw GrammarError.expected(
                        "a distance in ångströms, or what to clip to",
                        got: c.raw)
                }
                let phrase = String(inner.render().dropFirst("select ".count))
                i = t.count
                st.modifiers.append(Modifier(kind: .toTarget,
                                             canonical: "to \(phrase)",
                                             operands: [phrase]))
            } else {
                // `zoom the view to N angstroms` and, since 2026-12-17,
                // `clip the view to N angstroms`. One length in ångströms
                // in both: a distance from the target, and a thickness about
                // it. Sharing the clause is what makes them canonicalise
                // the same way, so a script cannot carry two spellings of
                // one number.
                st.modifiers.append(try consumeViewDistance())
            }
            guard done else {
                throw GrammarError.expected("end of statement", got: cur!.raw)
            }
            return st
        }

        if verb == .turn || verb == .save {
            if isWord("the") { _ = advanceWord() }
            // **`save` TAKES THE SESSION TOO, 2026-11-27.** `turn` does not:
            // there is nothing to rotate about a session, and accepting the
            // word there would make a sentence that parses and cannot mean
            // anything. See `Entity.session`.
            guard isWord("view") || (verb == .save && isWord("session")) else {
                throw GrammarError.expected(
                    verb == .save ? "\"the view\" or \"the session\""
                                  : "\"the view\"",
                    got: cur?.raw ?? "end")
            }
            let entity: Entity = isWord("session") ? .session : .view
            _ = advanceWord()
            st.object = .noun(NounPhrase(entity: entity, plural: false,
                                         definite: true))
            if verb == .turn { st.modifiers.append(try consumeAngle()) }
            st.modifiers += try parseModifiers(verb: verb)
            guard done else {
                throw GrammarError.expected("end of statement", got: cur!.raw)
            }
            return st
        }

        if verb == .measure {
            // **POLAR CONTACTS ARE HYDROGEN BONDS**, 2027-01-01. The word
            // "polar" was read by nothing: `measure polar contacts between
            // the ligand and the protein` reached the dispatch's
            // `contains("contact")` and answered 86 van der Waals contacts
            // on 1ATP, under the name of the kind that was asked for —
            // the defect `MeasureDispatch` records for "hydrophobic
            // contacts", a second time. PyMOL's polar contacts are its
            // hydrogen-bond search run without hydrogens, which is what
            // `measure hydrogen bonds` is here (22 for that pair), so the
            // phrase is that statement and `Canon` says so in a note.
            do {
                var at = i
                if at < t.count, ["the", "all", "any"].contains(t[at].lower) {
                    at += 1
                }
                if at + 1 < t.count, t[at].lower == "polar",
                   ["contacts", "contact", "interactions", "interaction"]
                       .contains(t[at + 1].lower) {
                    t.replaceSubrange(i...(at + 1),
                                      with: Parser.ws("hydrogen bonds"))
                }
                // PyMOL's menu, read aloud: “polar contacts to other
                // atoms, excluding solvent”. With nothing selected that
                // is every atom against every other, and no water on
                // either side.
                let tail = t[i...].filter { $0.kind != .comma }.map(\.lower)
                // `excluding` is already `not in` by now: the synonym
                // pass above this one wrote it.
                let noWater: Set<[String]> = [
                    ["not", "in", "solvent"], ["not", "in", "water"],
                    ["not", "in", "the", "solvent"], ["not", "in", "waters"],
                    ["not", "in", "the", "water"],
                    ["without", "solvent"], ["without", "water"],
                ]
                if tail.starts(with: ["hydrogen", "bonds"]) {
                    var rest = Array(tail.dropFirst(2))
                    for lead in [["to", "other", "atoms", "in", "object"],
                                 ["to", "other", "atoms"],
                                 ["to", "any", "atoms"]]
                    where rest.starts(with: lead) {
                        rest.removeFirst(lead.count)
                        break
                    }
                    if noWater.contains(rest) {
                        t = Array(t[0..<i]) + Parser.ws(
                            "hydrogen bonds between atoms not in water "
                            + "and atoms not in water")
                    }
                }
            }
            // SYMMETRY_MAPS.md §3 writes several kinds with a leading article —
            // "measure the radius of gyration of the protein" — so the article
            // is skipped before matching the kind.
            if isWord("the"), let next = peek(1),
               Vocab.measureKinds.contains(where: { $0.hasPrefix(next.lower) }) {
                _ = advanceWord()
            }
            if let kind = matchPhrase(Vocab.measureKinds) {
                let display = Vocab.torsionDisplay[kind]
                    ?? Vocab.propertyDisplay[kind] ?? kind
                // The article is part of the canonical form for the singular
                // noun kinds, and absent for the plural and acronym ones.
                st.object = .literal(
                    Vocab.articledMeasureKinds.contains(kind)
                        ? "the \(display)" : display)
                // A measurement may carry a scope tail: `measure clashes in the
                // mutant`, `measure the radius of gyration of the protein`.
                // Both are in SYMMETRY_MAPS.md §3's own list of measurement
                // kinds and neither parsed before — `in` and `of` fell through
                // to the colour-modifier path, which then wanted a hue.
                // **A DISTANCE WITHIN ONE SELECTION TAKES A SELECTION.**
                // The scope below is a NAME and its `of` chain, which is
                // what `the dihedral of residue 45` needs. `the distance
                // in atoms named MN` is a filtered phrase, and a name
                // stops at `atoms`. This form had no meaning before
                // 2026-12-30, so reading it as a phrase changes no
                // sentence that worked.
                if kind == "distance", isWord("in"), i + 1 < t.count {
                    var inner = Parser(
                        [Token(kind: .word, raw: "show", lower: "show",
                               value: nil, unit: nil)]
                        + Array(t[(i + 1)...]))
                    if let shown = try? inner.parseStatement(raw: ""),
                       shown.verb == .show, shown.modifiers.isEmpty,
                       let phrase = shown.object {
                        st.modifiers.append(Modifier(
                            kind: .forTarget, canonical: "in \(phrase.text)",
                            operands: [phrase.text]))
                        i = t.count
                        return st
                    }
                }
                if isWord("in") || isWord("of") {
                    let head = advanceWord()
                    var scope = try consumeName()
                    // **AND `of chain A` AFTER IT, 2026-11-28.**
                    //
                    // `consumeName` stops at a filter head, and `of` is one
                    // — so `measure clashes in residue 45 of chain A` came
                    // back *Expected end of statement, found "of"*, and so
                    // did every other measurement of one residue in a
                    // structure with more than one chain.
                    //
                    // That is a refusal with no way out: residue 45 of a
                    // two-chain file names two residues, a torsion of two
                    // residues is two numbers, and the sentence that says
                    // which one did not parse. The tail is taken into the
                    // same name here rather than by changing `consumeName`,
                    // which every verb shares.
                    while isWord("of") {
                        _ = advanceWord()
                        let more = try consumeName()
                        guard !more.isEmpty else { break }
                        scope += " of \(more)"
                    }
                    st.modifiers.append(Modifier(kind: .forTarget,
                                                 canonical: "\(head) \(scope)",
                                                 operands: [scope]))
                }
                // **A DISTANCE SCOPE: `measure contacts within 4 Å of ATP`.**
                //
                // One of Fable's eleven, and the refusal was oddly specific:
                // `measure contacts between chain A and chain B` worked and
                // `within 4 Å of ATP` came back *Expected end of statement,
                // found "within"*. The measure object is a LITERAL — the
                // kind's name — so it has no noun phrase for a filter to
                // attach to, and `within` belongs to `filterHead` and never
                // to `modifierHead`.
                //
                // Read here, where the kind has just been matched, and kept
                // as `withinOf` rather than as `forTarget`: the `in`/`of`
                // scope above names a STRUCTURE and this names a sphere
                // around a selection, and an executor that read one as the
                // other would measure the wrong thing and say so
                // confidently.
                else if isWord("within") {
                    _ = advanceWord()
                    let d = try consumeMeasure()
                    try expect("of")
                    let obj = try consumeName()
                    st.modifiers.append(Modifier(
                        kind: .withinOf,
                        canonical: "within \(d) of \(obj)",
                        operands: [d, obj]))
                }
            } else if !done, modifierHead(afterObject: false) == nil {
                st.object = .literal(try consumeName())
            }
        } else if !done, verb == .load, isWord("smiles") {
            // **`load smiles <string>`**, and the string is taken as the
            // next chunk WHOLE.
            //
            // `consumeName` joins words and folds case, and a SMILES is
            // case-significant — `c1ccccc1` is benzene and `C1CCCCC1` is
            // cyclohexane, a different compound — so the raw token is read
            // and nothing is done to it. It is one chunk by construction:
            // the lexer splits on whitespace (`Lexer.swift`) and a SMILES
            // has none in it.
            //
            // **AND IT IS READ HERE**, in the general object position,
            // rather than beside the accession. An earlier attempt put it
            // inside the `measure` branch, where it compiled, did nothing,
            // and let `load smiles` through as a statement with no object
            // at all — reported as success.
            _ = advanceWord()
            guard let token = cur else {
                throw GrammarError.expected(
                    "a SMILES string after \"smiles\"",
                    got: "end of statement")
            }
            _ = advanceWord()
            st.object = .smiles(token.raw)
        } else if !done, modifierHead(afterObject: false) == nil {
            // **THE OBJECT HAS NOT BEEN READ YET**, so a bare hue here is
            // the object, not a colour clause. See `modifierHead`.
            st.object = try parseObjectPhrase()
        }
        // `+=`, not `=`: the measure branch may already have appended a
        // scope modifier, and assigning here silently discarded it.
        st.modifiers += try parseModifiers(verb: verb)

        if !done {
            throw GrammarError.expected("end of statement", got: cur!.raw)
        }
        try refuseAScopedHideStyle(st)
        return st
    }

    /// Parse a complete object phrase from a token slice, used for verb arguments
    /// that are split on a separator before parsing (e.g. `between A and B`).
    static func objectPhrase(_ tokens: [Token]) throws -> ObjectPhrase {
        var p = Parser(tokens)
        let o = try p.parseObjectPhrase()
        guard p.done else {
            throw GrammarError.expected("end of operand", got: p.cur!.raw)
        }
        return o
    }

    // MARK: object phrase

    mutating func parseObjectPhrase() throws -> ObjectPhrase {
        skipDeterminer()
        // **AND THE ARTICLE IN FRONT OF A REFERENT — 2026-12-25.**
        //
        // `skipDeterminer` skips `all`/`every`/`any` and never an article;
        // a noun phrase reads its own `the`, and the referent branch below
        // did not. So the two verbs disagreed about one phrase:
        //
        //     colour the selection in red   -> reference("selection")
        //     look at the selection         -> literal("the selection")
        //
        // because `colour`'s article is consumed before this is reached and
        // `look at`'s is not. A literal goes to `reference(_:)`, which asks
        // what the STRUCTURE calls a thing, so `look at the selection` came
        // back *nothing in this structure is called 'the selection'* and
        // the camera did not move — for a sentence ⌘J and ⌥⌘F's submit both
        // write. The 2026-12-24 ruling that made `the selection` a referent
        // rather than a pronoun reached one of the two paths.
        //
        // Stepped over only when a referent actually follows, so a literal
        // whose name begins with an article is untouched.
        if let a = cur, Vocab.articles.contains(a.lower),
           let n = peek(1), Vocab.referents.contains(n.lower) {
            _ = advanceWord()
        }
        // Pronouns (GRAMMAR.md §5.3), and `selection`, which the rewrite
        // above collapses `the selection` into. It is parsed in the same
        // position and bound differently; see `Vocab.selectionNoun`.
        if let c = cur, Vocab.referents.contains(c.lower) {
            var ref = try advance().lower
            // `those sidechains`
            if let n = cur, Vocab.entityPhrases.contains(where: { $0.0 == n.lower }) {
                let next = try advance().lower
                ref += " " + next
            }
            return .reference(ref)
        }

        let save = i
        if let np = try parseNounPhrase() {
            if residueWordMayBeginAName, strandedAfterResidueWord(from: save) {
                i = save
                readANameFromAResidueWord = true
                let name = try consumeName()
                let filters = try parseFilters()
                return try conjoin(.literal(name, filters: filters))
            }
            return try conjoin(.noun(np))
        }
        i = save
        // **A NAME, AND THEN ITS FILTERS — Marc, 2026-12-18
        // (`scope: literal-filters`).**
        //
        // `show CAU of 2rh1 as sticks` was *Expected end of statement, found
        // "of"*: `consumeName` stops at a filter head, so the name came back
        // as `CAU` and the rest of the sentence had nowhere to go. Every
        // noun-phrase spelling of the same scope worked, which is the
        // asymmetry the ruling removes.
        //
        // `parseFilters` is the SAME function the noun phrase uses, so the
        // two cannot drift into reading `of 2rh1` differently — and it is
        // what keeps `colour my pocket in red` safe: `filterHead` declines
        // `in` when a colour follows it, and declines `from` when a
        // direction does. Reimplementing a narrower version here is how
        // those two discriminations would have been lost on this path.
        let name = try consumeName()
        let filters = try parseFilters()
        return try conjoin(.literal(name, filters: filters))
    }

    /// **`<noun phrase> and <noun phrase>`, GRAMMAR.md §5 as amended.**
    ///
    /// §9's own worked example needs this and §5 did not define it; the gap
    /// was carried as an open item for the author from 2026-11-19 and
    /// authorised on 2026-11-23.
    ///
    /// THE CONJUNCTION IS TRIED AND ROLLED BACK. `and` is load-bearing
    /// elsewhere — `measure the distance between X and Y` joins a modifier's
    /// operands, and §5's `list` production uses it inside a single noun
    /// phrase (`chains A and B`). Both are parsed before this is reached, so
    /// what arrives here is an `and` that no narrower rule claimed. If what
    /// follows is not a noun phrase, the position is restored and the `and`
    /// is left for whoever wants it.

    /// **Does this `and` begin a second noun phrase, or join two filters?**
    ///
    /// §5.2 forbids `and` joining FILTERS and that is unchanged. What the
    /// 2026-11-23 amendment adds is `and` joining NOUN PHRASES, and the two
    /// look identical until you read what follows:
    ///
    ///     show residues within 5 Å of ATP and buried      ← filters, refused
    ///     show residue 238 of the mutant and the equivalent residue of wild type
    ///                                                     ← noun phrases, legal
    ///
    /// So the question is answered by TRYING to parse a noun phrase and
    /// rolling back. Deciding it by keyword lists instead would mean a second
    /// definition of what a noun phrase is, which is the divergence this
    /// project keeps paying for one layer down.
    /// **THE ANSWER IS CACHED, OR THE GRAMMAR IS EXPONENTIAL.**
    ///
    /// Measured 2026-11-29, in a debug build: `select residue 1 of chain A
    /// and …` took 0.1 s at six residues, 14 s at twelve, and had not
    /// finished after twenty minutes at twenty-five. Doubling per residue,
    /// which is what a `sample` of the hung process shows —
    /// `parseFilters → andBeginsNounPhrase → parseNounPhrase → parseFilters`
    /// with no memory, each level re-parsing the whole tail.
    ///
    /// **And the sentence is one GAWP writes itself.** `ResidueOpening`
    /// joins the open residues with `and`, so a drag across a dozen residues
    /// on the sequence ruler — or a click on an annotation chip — produced a
    /// statement the parser would not come back from. A hang, not an error,
    /// in the one surface §1 makes load-bearing.
    ///
    /// This is a LOOKAHEAD: it parses the tail, throws the result away and
    /// restores the cursor. So its answer depends on nothing but the token
    /// stream, the cursor and `stopAtFilters` — `t` never changes during a
    /// parse and the three verb flags are set once, before the object — and
    /// a cache keyed on the pair is exact rather than an approximation of
    /// the grammar. Linear thereafter: 60 residues parse in milliseconds.
    /// True when the noun phrase just read was an amino acid's name and
    /// nothing else — `glycine`, `the glycine` — and the word after it is
    /// one no clause begins with. `the glycine residues` is not that (the
    /// phrase took `residues`); nor is `glycine as sticks`, `glycine in
    /// red`, `glycine and proline` or `glycine within 4 Å of …`.
    func strandedAfterResidueWord(from start: Int) -> Bool {
        var k = start
        if k < t.count, t[k].lower == "the" { k += 1 }
        guard k < t.count, Vocab.residueNameWords[t[k].lower] != nil,
              i == k + 1, let next = cur, next.kind == .word else {
            return false
        }
        if ["and", "or", "than"].contains(next.lower) { return false }
        if verbTakesTarget, Vocab.targetSynonyms.contains(next.lower) {
            return false
        }
        var probe = self
        return probe.modifierHead() == nil && probe.filterHead() == nil
    }

    struct AndLookahead: Hashable {
        let at: Int
        let stopAtFilters: Bool
    }
    mutating func andBeginsNounPhrase() -> Bool {
        let key = AndLookahead(at: i, stopAtFilters: stopAtFiltersStorage)
        if let remembered = andLookahead[key] { return remembered }
        // **THE DEPTH IS THE STACK.** Past the limit the answer is "no" and
        // `parseStatement` raises `tooManyConjuncts` rather than letting the
        // sentence run off the end of the thread. Not cached: the limit is
        // a property of where this call sits, not of the tokens under it.
        guard andDepth < Self.conjunctionLimit else {
            conjunctionOverrun = true
            return false
        }
        andDepth += 1
        let answer = andBeginsNounPhraseUncached()
        andDepth -= 1
        andLookahead[key] = answer
        return answer
    }

    /// Set when the limit above was reached, so the refusal is raised by the
    /// statement rather than swallowed as "that `and` is not a noun phrase".
    /// A quiet truncation here would select SOME of what was asked for,
    /// which is R2's plausible wrong answer exactly.
    var conjunctionOverrun = false

    mutating func andBeginsNounPhraseUncached() -> Bool {
        let save = i
        defer { i = save }
        guard let c = cur, c.lower == "and" else { return false }
        i += 1
        guard let np = (try? parseNounPhrase()) ?? nil else { return false }
        // A noun phrase that consumed nothing is not one: `and buried` parses
        // `buried` as an adjective with no entity after it, and accepting
        // that would quietly turn a refused filter conjunction into a union
        // over an entity nobody named.
        _ = np
        return true
    }

    /// `ATP`, `MN`, `HOH`, `2PG`: upper case and digits, at least one
    /// letter, at most five characters.
    static func looksLikeAComponentCode(_ raw: String) -> Bool {
        raw.count >= 2 && raw.count <= 5
            && raw.contains(where: \.isLetter)
            && raw.allSatisfy { ($0.isLetter && $0.isUppercase) || $0.isNumber }
    }

    /// **A COMMA JOINS AS WELL AS `and`, SINCE 2026-12-19.**
    ///
    /// `select residues named ASP, GLU and HIS` is one of the corpus's 323
    /// lines and came back *Expected a transparency percentage, found
    /// "GLU"* — the comma had been read as the start of `show X, 50%
    /// transparent`, so the error named a clause the user had not typed.
    /// The `and` spelling worked, and nothing distributes a head: a bare
    /// residue code IS a noun phrase (`select GLU` is `select residues named
    /// GLU`), so the conjunction was only ever joining phrases parsed on
    /// their own. The comma needed to join them too.
    ///
    /// **THE TRANSPARENCY CLAUSE IS WHAT THE RESTORE PROTECTS.** `show the
    /// ligand, 50% transparent` must keep working, and it does for the same
    /// reason `and the ligand` already did — a separator whose follower is
    /// not a noun phrase puts `i` back and leaves the clause to the
    /// statement.
    mutating func conjoin(_ first: ObjectPhrase) throws -> ObjectPhrase {
        var parts = [first]
        while let c = cur, c.lower == "and" || c.kind == .comma {
            let save = i
            i += 1
            // `A, B and C` — a comma may be followed by the final `and`.
            if let a = cur, a.lower == "and", c.kind == .comma { i += 1 }
            let here = i
            if let next = (try? parseNounPhrase()) ?? nil {
                parts.append(.noun(next))
                continue
            }
            // **`ATP and MN` — A CODE IS A NAME, AND NAMES JOIN TOO.**
            // `select ATP` is a literal, not a noun phrase, so the second
            // of two codes ended the conjunction and the statement with
            // it. One token, written as a component id is written, with
            // nothing after it but a clause or the end: narrow enough that
            // `show the ligand, 50% transparent` and `ball and stick` are
            // still nobody's second conjunct.
            //
            // **NOT AFTER `atoms named CA`**, where the next token is an
            // atom's name: `atoms named CA, CB in residue 72` read `CB` as
            // a component and selected every alpha carbon in the
            // structure. `OtherViewersWordsTests` caught it the same hour.
            i = here
            var afterNames = false
            if case .noun(let np)? = parts.last,
               np.postFilters.contains(where: { $0.kind == .named }) {
                afterNames = true
            }
            if !afterNames, let code = cur,
               Self.looksLikeAComponentCode(code.raw) {
                i += 1
                if cur == nil || cur?.kind == .comma || cur?.lower == "and"
                    || modifierHead() != nil || filterHead() != nil {
                    parts.append(.literal(code.raw,
                                          filters: try parseFilters()))
                    continue
                }
            }
            i = save
            break
        }
        return parts.count == 1 ? first : .conjunction(parts)
    }

    /// `the top 5 predictions`, `chains A and B`, `residues within 5 Å of ATP`

    /// `the equivalent <entity> of <structure-ref>` as a complete phrase.
    ///
    /// Returns nil when the input does not start that way, having consumed
    /// nothing. The filter form in `ParserClauses` is unchanged and still
    /// reachable; this reads the same words into a noun phrase that carries
    /// the filter, so one spelling cannot mean two things.
    mutating func parseEquivalentHead() throws -> NounPhrase? {
        let save = i
        var sawArticle = false
        if let c = cur, c.lower == "the", peek(1)?.lower == "equivalent" {
            i += 1
            sawArticle = true
        }
        guard let c = cur, c.lower == "equivalent" else {
            i = save
            return nil
        }
        i += 1
        guard let what = try? consumeName(), !what.isEmpty,
              (try? expect("of")) != nil,
              let ref = try? consumeName(), !ref.isEmpty else {
            i = save
            return nil
        }
        // THE SAME TABLE THE REST OF THE PARSER USES. A second mapping from
        // word to entity would be a second answer to "what is a residue".
        let key = what.lowercased()
        let resolved = Vocab.entityPhrases.first { $0.0 == key }?.1
            ?? Vocab.entityPhrases.first { $0.0 == "the \(key)" }?.1
            ?? Vocab.entitySynonyms[key].flatMap { syn in
                Vocab.entityPhrases.first { $0.0 == syn }?.1
            }
        guard let entity = resolved else { i = save; return nil }
        var np = NounPhrase(entity: entity)
        // THE ENTITY AS WRITTEN. `the equivalent residue` reads as ONE
        // residue because it is one, and §9's example says exactly that.
        np.plural = what.hasSuffix("s")
        np.definite = sawArticle
        np.postFilters = [Filter(kind: .equivalent, negated: false,
                                 canonical: "the equivalent \(what) of \(ref)",
                                 operands: [what, ref])]
        return np
    }

    /// Set while parsing a filter's TARGET, so the target cannot take the
    /// filters that belong to the phrase the filter is attached to. See
    /// where it is read, in `parseNounPhrase`.
    var stopAtFilters: Bool {
        get { stopAtFiltersStorage }
        set { stopAtFiltersStorage = newValue }
    }

    mutating func parseNounPhrase() throws -> NounPhrase? {
        // The determiner belongs to every noun phrase, not only the one an
        // object starts with: `within 4 Å of all hydrophobic residues` is
        // the same phrase in a filter's target.
        skipDeterminer()
        var count: CountSpec?

        let save = i
        // **`the equivalent <entity> of <structure>` IS A NOUN PHRASE.**
        //
        // §5.1 lists it among the FILTERS, and as a filter it can only
        // modify some other entity — but it names its own entity inside
        // itself, and §9's worked example uses it as a thing to show:
        //
        //     show residue 238 of the mutant and the equivalent residue of wild type
        //
        // Read as a filter the second half has no head, which is why that
        // example could not parse even once the filter itself was built.
        // Read as a noun phrase it is "the residue of wild type equivalent
        // to the one just named", which is what §9 says it means.
        //
        // Done HERE rather than inside `conjoin`, so the phrase also stands
        // on its own: a user who types it alone gets the same reading as one
        // who types it after `and`, and two readings of one phrase is the
        // divergence this grammar exists to prevent.
        if let eq = try parseEquivalentHead() { return eq }
        var definite = skipArticles()
        if let sup = matchPhrase(["top", "best", "worst", "first", "last"]) {
            var c = CountSpec(superlative: "the " + sup, number: nil)
            if let n = cur, n.kind == .number { c.number = Int(n.value!); i += 1 }
            count = c
        } else if let n = cur, n.kind == .number,
                  let nxt = peek(1), Vocab.entityPhrases.contains(where: { $0.0 == nxt.lower }) {
            count = CountSpec(superlative: nil, number: Int(n.value!)); i += 1
        } else {
            i = save
            definite = skipArticles()
        }

        // Flag filters may be written adjectivally: "hydrophobic residues buried".
        var adjectives: [Filter] = []
        while let c = cur {
            if c.lower == "not", let n = peek(1), Vocab.flagFilters.contains(n.lower),
               let after = peek(2), Vocab.entityPhrases.contains(where: { $0.0 == after.lower })
                                    || Vocab.flagFilters.contains(after.lower) {
                i += 1
                let w = try advance().lower
                adjectives.append(Filter(kind: .flag, negated: true, canonical: w, operands: [w]))
                continue
            }
            // **A MULTI-WORD ADJECTIVE IS STILL AN ADJECTIVE.**
            //
            // `negatively charged residues` and `sulfur-containing
            // residues` are two tokens in front of a noun, and this loop
            // only ever looked at one — so the whole phrase fell through to
            // the name lookup and came back "nothing in this structure is
            // called 'negatively charged residues'". The filter path has
            // matched multi-word flags since `well supported by density`;
            // the adjective path never did.
            if let phrase = Vocab.multiWordFlags.first(where: { flag in
                let words = flag.split(separator: " ").map(String.init)
                for (n, w) in words.enumerated() {
                    guard let t = peek(n), t.lower == w else { return false }
                }
                // Something has to follow it, or `select negatively
                // charged` would take the adjective and leave no noun.
                let after = peek(words.count)
                guard let next = after else { return false }
                let word = next.lower
                return Vocab.entityPhrases.contains(where: { $0.0 == word })
                    || Vocab.entitySynonyms[word] != nil
                    || Vocab.flagFilters.contains(word)
            }) {
                i += phrase.split(separator: " ").count
                adjectives.append(Filter(kind: .flag, negated: false,
                                         canonical: phrase,
                                         operands: [phrase]))
                continue
            }
            // `surface residues` is `exposed residues`, and ONLY in front
            // of a noun: the word also ends the measure kind `the solvent
            // accessible surface`, which it broke when it was a flag
            // everywhere. Rewritten to the flag the engine computes, so one
            // word does not become a second definition of the other.
            if c.lower == "surface", let n = peek(1),
               Vocab.entityPhrases.contains(where: { $0.0 == n.lower })
                || Vocab.entitySynonyms[n.lower] != nil {
                i += 1
                adjectives.append(Filter(kind: .flag, negated: false,
                                         canonical: "exposed",
                                         operands: ["exposed"]))
                continue
            }
            guard Vocab.flagFilters.contains(c.lower), let n = peek(1),
                  Vocab.entityPhrases.contains(where: { $0.0 == n.lower })
                  || Vocab.flagFilters.contains(n.lower)
                  || Vocab.entitySynonyms[n.lower] != nil else { break }
            let w = try advance().lower
            adjectives.append(Filter(kind: .flag, negated: false, canonical: w, operands: [w]))
        }

        // Entity, longest match. "ball and stick" is a style, never an entity here.
        //
        // ARTICLE-STRIPPED FORMS TOO. `skipArticles()` has already consumed
        // "the", so a phrase listed as "the nucleic acid" can never match the
        // remaining tokens. Single-word entities survived this because
        // `entitySynonyms` maps the bare word, but that lookup reads ONE
        // token — so a multi-word entity after an article was unreachable,
        // and "the nucleic acid" failed with *Expected end of statement,
        // found "acid"*.
        var entityNames = Vocab.entityPhrases.map(\.0)
            .filter { $0 != "ball and stick" }
        // **`the solvent` IS WATER, EXCEPT IN `the solvent accessible
        // surface`.** Adding the noun broke that line within the minute —
        // *Expected end of statement, found "accessible"* — because the
        // entity matched the first word and left the rest of a measure kind
        // stranded. The third word in this grammar to need scoping after
        // `around` and `surface`, and the lesson is the same each time: a
        // synonym for a word that already appears inside a longer phrase
        // needs a rule, not a table line.
        if cur?.lower == "solvent", peek(1)?.lower == "accessible" {
            entityNames.removeAll { $0 == "solvent" || $0 == "the solvent" }
        }
        // MULTI-WORD ONLY. Stripping the article from single-word entities
        // too made `pocket` match here directly, and that broke
        // `call that the pocket` — a user-defined name that shadows an entity
        // word stopped being a name and became the built-in entity, so a
        // forward reference the planner must reject started passing.
        //
        // Single-word entities already reach this through `entitySynonyms`,
        // which reads one token. The gap was only ever phrases longer than
        // that lookup can see.
        // **OR A HYPHEN.** By the time this list is matched the article has
        // already been read, so an articled name is only reachable through
        // the bare form added here — and that was added for names with a
        // SPACE in them. `the active-site` has none: it sat in the entity
        // table and resolved to nothing on every structure, while `the
        // active site` beside it worked.
        for name in entityNames
        where name.hasPrefix("the ")
            && (name.dropFirst(4).contains(" ") || name.dropFirst(4).contains("-")) {
            entityNames.append(String(name.dropFirst(4)))
        }
        // **`alpha carbons` IS `atoms named CA`, and `the carbons` is every
        // atom of carbon.**
        //
        // Marc, 2026-11-26: the six sentences were examples. An atom can be
        // asked for by its name in the residue and by its element, and only
        // the first had a spelling. The Greek form is tested first because
        // `carbons` is itself an element word, and `alpha carbons` must not
        // read as "alpha" followed by "every carbon".
        if let c = cur, let n = peek(1),
           let name = Vocab.greekAtomWords["\(c.lower) \(n.lower)"] {
            i += 2
            var np = NounPhrase(count: count, entity: .atoms,
                                plural: true, definite: false)
            np.adjectives = adjectives
            np.postFilters.append(Filter(kind: .named, negated: false,
                                         canonical: "named \(name)",
                                         operands: [name]))
            return np
        }
        if let c = cur, let symbol = Vocab.elementWords[c.lower] {
            i += 1
            // `sulfur atoms` and `the sulfurs` are the same phrase; the
            // noun is optional because English makes it so.
            if let n = cur, n.lower == "atoms" || n.lower == "atom" {
                i += 1
            }
            var np = NounPhrase(count: count, entity: .atoms,
                                plural: true, definite: false)
            np.adjectives = adjectives
            np.postFilters.append(Filter(kind: .ofElement, negated: false,
                                         canonical: "of element \(symbol)",
                                         operands: [symbol]))
            return np
        }

        // **`CB atoms` IS `atoms named CB`.**
        //
        // Marc, 2026-11-26: *"select all cb atoms"*. The selection landed
        // earlier today; this is the English for it. A word in front of
        // `atoms` that is not an entity, a flag or a residue name can only
        // be naming them.
        //
        // **`CA atoms` MEANS THE α-CARBON, not calcium.** The two share a
        // spelling in the PDB — `CA` is both an atom name and a component
        // id — and inside a phrase that says `atoms` the atom name is the
        // reading that makes sense. Calcium is still reachable as the
        // component: `select CA` and `select the calcium`.
        if let c = cur, let n = peek(1),
           n.lower == "atoms" || n.lower == "atom",
           c.kind == .word, c.raw.count <= 4,
           !Vocab.flagFilters.contains(c.lower),
           Vocab.entitySynonyms[c.lower] == nil,
           Vocab.residueNameWords[c.lower] == nil,
           !Vocab.entityPhrases.contains(where: { $0.0 == c.lower }),
           // **NOT WHEN THE TWO WORDS TOGETHER ARE A NOUN.** `het atoms` is
           // in the entity table as the heteroatoms and could never be
           // reached: this rule took `het` for an atom NAME first, so the
           // entry answered *nothing in this structure is called 'HET'* on
           // every structure. A vocabulary entry no sentence can reach.
           !Vocab.entityPhrases.contains(where: {
               $0.0 == "\(c.lower) \(n.lower)" }),
           c.raw.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "'" }) {
            let name = c.raw.uppercased()
            i += 2
            var np = NounPhrase(count: count, entity: .atoms,
                                plural: true, definite: false)
            np.adjectives = adjectives
            np.postFilters.append(Filter(kind: .named, negated: false,
                                         canonical: "named \(name)",
                                         operands: [name]))
            return np
        }

        // **A RESIDUE NAME IS A NOUN: `cysteines`, `lysine residues`.**
        //
        // Marc, 2026-11-26: *"show all cysteines"*. The selection behind it
        // already worked — `select residues named CYS` resolves — so what
        // was missing was the word. It canonicalises to that phrase, which
        // is why this is a parse rule and not a second kind of selection:
        // one meaning, one spelling on output.
        //
        // The optional `residues` after it covers `lysine residues` and
        // `LYS residues`, which is how half of a methods section reads.
        if let c = cur, let comp = Vocab.residueNameWords[c.lower] {
            i += 1
            if let n = cur, n.lower == "residues" || n.lower == "residue" {
                i += 1
            }
            // NOT `definite`: `the lysines` is every lysine, and `the
            // residues named LYS` reads as though some other residues were
            // also named LYS. The canonical form is the plural.
            var np = NounPhrase(count: count, entity: .residues,
                                plural: true, definite: false)
            np.adjectives = adjectives
            np.postFilters.append(Filter(kind: .named, negated: false,
                                         canonical: "named \(comp)",
                                         operands: [comp]))
            return np
        }

        var entity: Entity?
        var wrotePlural = true
        if let name = matchPhrase(entityNames) {
            entity = Vocab.entityPhrases.first { $0.0 == name }?.1
                ?? Vocab.entityPhrases.first { $0.0 == "the \(name)" }?.1
            if let e = entity { wrotePlural = (name == e.canonical) }
        } else if let c = cur, let syn = Vocab.entitySynonyms[c.lower] {
            i += 1
            entity = Vocab.entityPhrases.first { $0.0 == syn }?.1
                ?? Vocab.entityPhrases.first { $0.0 == syn.replacingOccurrences(of: "the ", with: "") }?.1
        }
        guard let entity else { i = save; return nil }
        _ = adjectives

        var np = NounPhrase(count: count, entity: entity, plural: wrotePlural,
                            definite: definite)
        np.adjectives = adjectives

        // Identifier list: `chains A and B`, `chains A, B or C`
        if entity == .chains || entity == .models || entity == .frames {
            while let c = cur, c.isIdentifierish || c.kind == .number {
                np.list.append(try advance().raw)
                // **`chain E and chain I` IS TWO NOUN PHRASES — 2026-12-31.**
                // The list took `chain` for the second chain's name, and
                // the statement was refused at the `I` after it; `chain E
                // and the ligand` went the same way. A separator followed
                // by a word that begins a noun phrase ends the list and is
                // left for `conjoin`, which joins phrases. `chains A and B`
                // is untouched: `B` begins nothing.
                //
                // **AND `H` BEGINS NOTHING EITHER, WHICH THE FIRST CUT GOT
                // WRONG.** `h` is a synonym for the hydrogens, so `show
                // chains A and H as cartoon` became chain A and the
                // hydrogens — the heavy chain of every antibody. The
                // training-set generator refuses to write a corpus with a
                // target that does not parse back to itself, threw on that
                // template, and the multi-turn set fell from 20,000 to
                // 4,455: that is how it was found. One character after a
                // chain is a chain.
                if let sep = cur, sep.kind == .comma || sep.lower == "and",
                   let after = peek(1), after.raw.count > 1,
                   after.lower == "the" || after.lower == "every"
                    || Self.beginsANounPhrase(after.lower) {
                    break
                }
                if let n = cur, n.kind == .comma { i += 1; continue }
                if isWord("and") { np.listIsUnion = true; i += 1; continue }
                if isWord("or") { np.listIsUnion = false; i += 1; continue }
                break
            }
            if np.list.count == 1 { np.listIsUnion = true }
        }

        // `residue 238` — A BARE AUTHOR NUMBER after the noun.
        //
        // GRAMMAR.md §9.1 calls this rule "load-bearing": "`residue 238`
        // always means author numbering of the named structure. Never a global
        // index. Never `label_seq_id`." Its own example is `show residue 238 of
        // the mutant and the equivalent residue of wild type` — and the form
        // did not parse at all, so the rule the spec calls load-bearing had
        // nothing to bear on.
        //
        // Canonicalised to the `from N to N` range that already exists and
        // already means author numbering, so there is ONE representation of a
        // residue range rather than two to keep in agreement.
        var bareNumber: Filter?
        if entity == .residues, let n = cur, n.kind == .number {
            let number = n.raw
            i += 1
            // `residues 10 to 20` — A RANGE, not residue 10.
            //
            // The bare number made a 10–10 range and stopped, so `to 20` was
            // taken as the TARGET modifier that `align X to Y` uses. The
            // statement round-tripped perfectly and selected **one residue
            // where the user asked for eleven** — a plausible wrong answer
            // about the most ordinary selection there is. §6's own worked
            // example writes a binding site as `A/45-49`.
            //
            // Unambiguous here: after `residues <number>`, a following
            // `to <number>` can only close a range. `align` never has
            // `residues N` as its object.
            var upper = number
            if let here = cur, here.lower == "to",
               let next = peek(1), next.kind == .number {
                i += 1
                upper = try advance().raw
            }
            // `residues 238, 240 and 242` — §5's LIST, for residues too.
            //
            // §5 writes `list := id ("," id)* (("and" | "or") id)?` as part
            // of `noun-phrase := [count] entity list? filter*`, with no
            // restriction on which entity. It was implemented for chains,
            // models and frames only, so:
            //
            //     show residues 238 and 240  → "Nested boolean logic …"
            //     show residues 238, 240     → "Expected a transparency
            //                                   percentage, found …"
            //
            // The second is the worse of the two: a comma fell through to
            // the transparency clause, so the error named a feature the
            // statement never mentioned and sent the reader nowhere useful.
            //
            // A range is kept as a range; a LIST of numbers becomes the same
            // union `chains A and B` produces, so there is one mechanism for
            // both rather than a second kind of residue selection.
            //
            // **AND A RANGE INSIDE A LIST — `residues 50 and 70 to 85`,
            // 2026-12-30.** The list loop took `50` and `70` and stopped at
            // `to`, which was then read as the target clause `align X to Y`
            // uses: the statement round-tripped, said nothing, and selected
            // two residues where seventeen were asked for. The same defect
            // the comment above describes for a bare range, one clause
            // further along. A range in a list is written out as its
            // numbers, so there is still one kind of list.
            var numbers: [String] = []
            func expanded(_ low: String, _ high: String) throws -> [String] {
                guard let a = Int(low), let b = Int(high), a <= b,
                      b - a < 400 else {
                    throw GrammarError.expected(
                        "a range of at most 400 residues, low to high",
                        got: "\(low) to \(high)")
                }
                return (a...b).map(String.init)
            }
            func followsAList() -> Bool {
                guard let c = cur,
                      c.kind == .comma || c.lower == "and" || c.lower == "or",
                      let n2 = peek(1), n2.kind == .number else { return false }
                return true
            }
            if followsAList() {
                numbers = upper == number ? [number]
                    : try expanded(number, upper)
                while followsAList(), let c = cur {
                    if c.lower == "and" { np.listIsUnion = true }
                    else if c.lower == "or" { np.listIsUnion = false }
                    i += 1
                    let low = try advance().raw
                    if let here = cur, here.lower == "to",
                       let next = peek(1), next.kind == .number {
                        i += 1
                        numbers += try expanded(low, try advance().raw)
                    } else {
                        numbers.append(low)
                    }
                }
            }
            if numbers.count > 1 {
                np.list = numbers
                if np.listIsUnion == false, numbers.count > 1 {
                    // `or` over single residues is still a union: a residue
                    // cannot be two numbers at once, so an intersection
                    // would select nothing and read as a silent empty.
                    np.listIsUnion = true
                }
            } else {
                bareNumber = Filter(kind: .range, negated: false,
                                    canonical: "from \(number) to \(upper)",
                                    operands: [number, upper])
            }
        }

        // `+=` after the assignment below would be overwritten, so the bare
        // number is prepended to what `parseFilters` returns — the same
        // overwrite that silently discarded the measure scope modifier earlier
        // in this build.
        // **A FILTER'S TARGET TAKES NO FILTERS OF ITS OWN.**
        //
        // `select charged residues in chain A / within 8 Å of the ligand /
        // not buried` has four filters, and the first version of the
        // described-target parse took three of them: the target swallowed
        // `not buried`, because a noun phrase greedily takes the filters
        // that follow it and from inside the target there is no way to tell
        // whose they are. The outer phrase lost a filter and nothing said
        // so — the selection simply got bigger.
        //
        // So a target is a head: adjectives and a noun, `hydrophobic
        // residues`, `cysteines`. Anything further belongs to the phrase
        // the filter is attached to.
        // **A DERIVED ENTITY NOW DOES TAKE ONE — Marc, 2026-12-18
        // (`derived: compute-then-filter`).**
        //
        // `the pocket` and `the interface` accepted NO scope from
        // 2026-11-18 until today: `colour the pocket of 1ubq in red` and
        // `show the interface in chain A as surface` both came back
        // *Expected end of statement*. What blocked it was §6 — a frozen
        // pocket under a filter had no defined meaning — and the ruling
        // settles it the way that needs no new freeze semantics: **the
        // scope narrows the computed result**. `resolve(_ np:)` already
        // works in that order, `baseSet` then the filters, so the pocket
        // is detected exactly as it was and the filter intersects what
        // came back; §6 records the ATOMS it resolved to, which replay
        // scope and all.
        //
        // The other reading — restrict the input the detector runs on —
        // is arguably the truer answer and was rejected as the much larger
        // change: each detector would need a restricted mode, and the two
        // readings differ on real structures, so choosing by hand here
        // would have been the app writing grammar.
        np.postFilters = stopAtFilters
            ? (bareNumber.map { [$0] } ?? [])
            : (bareNumber.map { [$0] } ?? []) + (try parseFilters())
        if !np.postFilters.isEmpty || !np.adjectives.isEmpty {
            if let c = cur, c.lower == "and" || c.lower == "or" {
                // `and` MAY begin a second noun phrase since 2026-11-23.
                // `or` may not: no disjunction of noun phrases was added,
                // and inventing one here would be the app writing grammar.
                if !(c.lower == "and" && andBeginsNounPhrase()) {
                    throw GrammarError.nestedBoolean("\(c.raw) joining filters")
                }
            }
        }
        return np
    }

    /// A bare name: an accession, path, ligand code or structure name.
    /// Consumes greedily up to a modifier, filter or conjunction boundary.
    mutating func consumeName() throws -> String {
        var words: [String] = []
        if let c = cur, c.lower == "the" { words.append(try advance().raw) }
        while let c = cur {
            if c.kind == .comma { break }
            // Conjunctions and comparatives are hard boundaries: `and` belongs to a
            // verb argument or list, never to a name (GRAMMAR.md §5.2).
            if ["and", "or", "than"].contains(c.lower) { break }
            // A target preposition ends the name, for the verbs that take
            // one. See `verbTakesTarget`.
            if verbTakesTarget, Vocab.targetSynonyms.contains(c.lower) { break }
            if words.filter({ $0.lowercased() != "the" }).count > 0,
               modifierHead() != nil || filterHead() != nil { break }
            words.append(try advance().raw)
        }
        if words.isEmpty { throw GrammarError.unexpectedEnd("a name") }
        // A one-word name that is an entity synonym expands to its canonical form.
        if words.count == 1, let syn = Vocab.entitySynonyms[words[0].lowercased()] {
            return syn
        }
        return words.joined(separator: " ")
    }

    private mutating func skipArticlesCapturing(_ words: inout [String]) throws {
        if let c = cur, c.lower == "the" { words.append(try advance().raw) }
    }
}

extension Parser {
    /// Whether a word can begin a noun phrase, which is what decides
    /// whether `all` in front of it is a determiner or is itself the noun.
    ///
    /// Deliberately a WHITELIST. The first version asked the opposite
    /// question — is this word a preposition or a filter head? — and
    /// everything it had not thought of fell through as a noun: a colour
    /// (`colour everything grey`), the style keyword (`show everything as
    /// cartoon`), a negation (`select everything except water`). A list of
    /// what a noun phrase starts with cannot fail that way, because a word
    /// nobody has classified is not on it.
    static func beginsANounPhrase(_ word: String) -> Bool {
        if Vocab.entityPhrases.contains(where: { $0.0 == word }) { return true }
        if Vocab.entityPhrases.contains(where: { $0.0 == "the \(word)" }) {
            return true
        }
        if Vocab.entitySynonyms[word] != nil { return true }
        if Vocab.flagFilters.contains(word) { return true }
        // `show all cysteines` — a residue name is a noun too.
        if Vocab.residueNameWords[word] != nil { return true }
        return false
    }
}

extension Parser {
    /// **`all` BEFORE A NOUN IS A DETERMINER, NOT THE NOUN.**
    ///
    /// `all` and `everything` are synonyms for `atoms`, which is right
    /// when they stand alone: `select all` means every atom. But Marc
    /// writes — and so does everyone — `select all acidic residues`,
    /// `show all cysteines`, `select all residues in contact with the
    /// ATP`, and those came back *Expected end of statement, found
    /// "acidic"*, because `all` had already been read as the noun.
    ///
    /// In this grammar a bare plural ALREADY means all of them: `select
    /// residues` is every residue, and `select acidic residues` is every
    /// acidic one. So the word adds nothing to a phrase that has a noun
    /// of its own, and the canonical form drops it — generous on input,
    /// prose on output, which is §2's rule.
    ///
    /// **ONLY BEFORE SOMETHING THAT CAN START A NOUN PHRASE**, which the
    /// first version of this got wrong and fable caught within the hour.
    /// It dropped the word before ANY word that was not a preposition or
    /// a filter head, so `colour everything grey` became `colour grey` —
    /// the colour read as the object — `show everything as cartoon`
    /// became `show as cartoon`, and `select everything except water`
    /// lost its subject. A determiner can only be a determiner of
    /// something: an entity, an adjective, or a flag.
    /// **`every`, `any` AND `each` TOO, 2026-11-27.** Fable's E.2 #3a.
    ///
    /// `select any acidic residue` was refused outright. The other two
    /// parsed and were worse: `select every cysteine` and `show every helix
    /// as cartoon` came back UNCHANGED, which means the determiner was read
    /// as part of a literal name — a thing called "every cysteine", which
    /// no structure contains. A dead end, by the measurement that says a
    /// fifth of all sentences end in one.
    ///
    /// They are dropped on the same condition as `all`, for the same
    /// reason: a determiner can only be a determiner of something. Singular
    /// after them is accepted because that is how the words are said —
    /// `every cysteine`, `any acidic residue` — and GAWP's nouns are
    /// plural, so the entity lookup sees the singular form it already
    /// carries in its own table.
        mutating func skipDeterminer() {
        if let c = cur,
               ["all", "everything", "every", "any", "each"].contains(c.lower),
               let next = peek(1), next.kind == .word,
               // Either the word itself starts a noun phrase, or it names the
               // atoms that follow it: `all cb atoms`.
               Parser.beginsANounPhrase(next.lower)
                 || peek(2)?.lower == "atoms" || peek(2)?.lower == "atom" {
                _ = advanceWord()
            }
    }
}

extension Parser {

    /// **`make`, `generate`, `create`, `build` — ON THE COMPLEMENT.**
    ///
    /// Fable's E.3 #7, and the reason it is a rule rather than four lines in
    /// the synonym table: of the seven `make` sentences it collected, one
    /// means show-as-a-style (`make the protein a cartoon`), two mean colour
    /// (`make chain E blue`, `make the background white`), one transparency,
    /// one "build me a surface" and two are taste (`make it look nice`). A
    /// word that means five things cannot be a synonym for one of them, and
    /// a wrong guess is worse than a refusal — the refusal reaches the
    /// model, which can ask.
    ///
    /// So the rule reads what FOLLOWS and rewrites the tokens:
    ///
    ///     make NOUN [a] STYLE     → show NOUN as STYLE
    ///     make NOUN COLOUR        → colour NOUN in COLOUR
    ///     make [a] STYLE          → show atoms as STYLE
    ///     anything else           → left alone, and refused as before
    ///
    /// Transparency is NOT rewritten here. `make the protein 50%
    /// transparent` needs a decoration, not a verb swap, and guessing which
    /// style to attach it to would be the five-meanings mistake again.
    /// **`make it publication quality` NAMES A PRESET — Marc's ruling of
    /// 2026-12-18.**
    ///
    /// It was the one sentence in the refused band that named no operation
    /// at all: every other refusal names a thing to do and fails on
    /// spelling, while this one asks the tool to have taste. His answer was
    /// to map it to a preset AND SAY WHICH, so a vague request becomes an
    /// exact line a reader can check — `export at nature-single`, whose
    /// size, dpi and renderer are fixed by `JournalPreset`.
    ///
    /// The note is the part that keeps it honest: the user is told which
    /// preset answered them, so a wrong assumption is correctable rather
    /// than invisible. `Canon` adds it, because `Canon` has the words the
    /// user typed and this rewrite has only tokens.
    /// **`make it look nice` NAMES A STYLE — Marc's ruling of 2026-12-30.**
    ///
    /// The 2026-11-27 rule above refuses it: the sentence asks the tool to
    /// have taste. The 2026-12-18 ruling took the same kind of sentence —
    /// `make it publication quality` — and gave it an exact answer AND
    /// SAID WHICH. Put the two side by side on the decision page and he
    /// chose the second for this one too: apply a named style, and say
    /// which, so a vague request becomes a line a reader can check and
    /// change. `Canon` adds the note, naming the looks that were not
    /// chosen.
    ///
    /// Only the sentence that names NO look. `make it look like a cartoon`
    /// and `make the ligand look nice` are not this.
    mutating func rewriteLookNice() {
        guard cur != nil else { return }
        let words = t[i...].map(\.lower)
        guard Parser.asksForANiceLook(words) else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + ["use", "the", "press", "style"].map(word)
    }

    /// The shapes `rewriteLookNice` takes, shared with `Canon` so the note
    /// is said for exactly the sentences the rewrite fired on.
    static func asksForANiceLook(_ words: [String]) -> Bool {
        let verbs: Set<String> = ["make", "render", "have", "get"]
        let things: [[String]] = [
            ["it"], ["this"], ["that"], ["everything"], ["the", "figure"],
            ["the", "picture"], ["the", "image"], ["the", "structure"],
            ["the", "scene"], ["the", "view"], ["things"],
        ]
        let looks: Set<String> = [
            "nice", "good", "pretty", "better", "great", "beautiful",
            "professional", "nicer", "prettier", "lovely", "polished",
        ]
        guard let first = words.first, verbs.contains(first) else {
            return false
        }
        for thing in things {
            let rest = Array(words.dropFirst())
            guard rest.starts(with: thing) else { continue }
            let tail = Array(rest.dropFirst(thing.count))
            if tail.count == 2, tail[0] == "look", looks.contains(tail[1]) {
                return true
            }
            if tail.count == 1, looks.contains(tail[0]),
               ["nice", "pretty", "beautiful", "nicer", "prettier"]
                   .contains(tail[0]) {
                return true
            }
        }
        return false
    }

    /// **`the distance between the manganese ions` NAMES ONE THING, AND
    /// THE THING IS A PAIR.**
    ///
    /// `between` wants `X and Y`, and a sentence with no `and` is an
    /// unfinished one — `measure the distance between ATP` is waiting for
    /// its second operand, and saying so is what keeps a constrained
    /// decoder from stopping there. A PLURAL is different: `between the
    /// two manganese ions` is finished English. It is written `measure
    /// the distance in <selection>`, the form the grammar already has for
    /// a measurement within one selection, and `MeasureDispatch` answers
    /// it when the selection is exactly two atoms and says why not when it
    /// is any other number.
    mutating func rewriteDistanceWithinOne() {
        guard let first = cur,
              ["measure", "monitor", "report", "find", "get", "calculate",
               "show", "compute"].contains(first.lower) else { return }
        let words = t[i...].map(\.lower)
        guard words.count >= 5,
              Array(words[1...3]) == ["the", "distance", "between"],
              !words.contains("and") else { return }
        var rest = Array(t[(i + 4)...])
        // `the two …`, `both …`, `the pair of …`: the count is what the
        // sentence leans on, and the executor checks it rather than
        // trusting it.
        var counted = false
        if rest.count > 1, rest[0].lower == "the", rest[1].lower == "two" {
            rest.remove(at: 1); counted = true
        } else if let w = rest.first, ["both", "two"].contains(w.lower) {
            rest[0] = Token(kind: .word, raw: "the", lower: "the",
                            value: nil, unit: nil)
            counted = true
        }
        // **PLURAL BY THE WORD THAT WAS WRITTEN.** `NounPhrase.plural`
        // records a rendering choice, not grammatical number — `the
        // ligand` carries true — so it cannot answer this. The last word
        // can: `ions`, `atoms`, `waters`.
        let last = rest.last?.lower ?? ""
        let pluralWord = last.count > 3 && last.hasSuffix("s")
            && !last.hasSuffix("ss")
        guard counted || pluralWord else { return }
        // Read as the object of a whole statement, not as a bare operand:
        // the words that become `atoms of element MN` are rewritten on
        // the statement's path, and an operand parsed alone never sees
        // them.
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s.lowercased(), value: nil,
                  unit: nil)
        }
        var inner = Parser([word("show")] + rest)
        guard let shown = try? inner.parseStatement(raw: ""),
              shown.verb == .show, shown.modifiers.isEmpty,
              let phrase = shown.object,
              // A bare class with nothing said about it — `two atoms`,
              // `the residues` — names no pair.
              !["atoms", "residues", "the atoms", "the residues"]
                  .contains(phrase.text) else { return }
        guard let scope = try? Lexer.tokenise(phrase.text) else { return }
        t = Array(t[0..<i]) + ["measure", "the", "distance", "in"].map(word)
            + scope
    }

    /// **`add a scale bar` IS `show the scale bar`.** A scale bar and a
    /// legend are put ON a figure, and the verb people reach for is `add`
    /// — ChimeraX's own translator writes `add a 10 Å scale bar` for
    /// “scalebar 10”. GAWP has no `add`, and should not grow one for two
    /// nouns: these are things a figure shows or does not.
    ///
    /// ONLY when what follows names the furniture (`Furniture.names`), so
    /// `add hydrogens` and `add a title` are still what they were — not
    /// understood, rather than shown as a selection called "hydrogens".
    /// **`list the colours`, `report the version`, `get the view matrix`.**
    /// Whatever verb asks, a `Report` is written the one way GAWP writes
    /// it: `show the colours`. Only when the object IS one — `list the
    /// chains` is a count and `get the area of the ligand` is a
    /// measurement, and both are somebody else's rule.
    mutating func rewriteReports() {
        guard let first = cur else { return }
        var words = Array(t[i...].dropFirst())
        switch first.lower {
        case "list", "report", "get", "print", "display", "show", "fetch":
            break
        case "give", "tell":
            guard words.first?.lower == "me" else { return }
            words.removeFirst()
        case "what":
            guard let be = words.first?.lower,
                  ["is", "are"].contains(be) else { return }
            words.removeFirst()
        default:
            return
        }
        guard !words.isEmpty, words.count <= 6,
              let report = Report.named(
                words.map(\.lower).joined(separator: " ")) else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + (["show"] + report.rawValue
            .split(separator: " ").map(String.init)).map(word)
    }

    mutating func rewriteFurniture() {
        guard let first = cur,
              ["add", "put", "include", "insert", "place", "give"]
                .contains(first.lower) else { return }
        var words = Array(t[i...].dropFirst())
        if first.lower == "give", words.first?.lower == "me" {
            words.removeFirst()
        }
        // `… to the figure`, `… on the image`: where furniture goes anyway.
        if words.count >= 4,
           ["figure", "image", "picture", "view", "canvas", "scene"]
               .contains(words[words.count - 1].lower),
           words[words.count - 2].lower == "the",
           ["to", "on", "in", "onto", "into"]
               .contains(words[words.count - 3].lower) {
            words.removeLast(3)
        }
        let phrase = words.map(\.raw).joined(separator: " ")
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        // **A TITLE IS A LABEL ON THE FIGURE.** `add a title` → `label the
        // figure`; `add the title Kinase with ATP`, `add the text … to the
        // figure` → `label the figure as …`. `label` already takes the
        // rest of its line as the words, so nothing is quoted or guessed.
        var rest = words
        if let article = rest.first, ["a", "an", "the"].contains(article.lower) {
            rest.removeFirst()
        }
        if let noun = rest.first,
           ["title", "text", "caption", "heading"].contains(noun.lower) {
            rest.removeFirst()
            if let link = rest.first,
               ["as", "of", "saying", "reading"].contains(link.lower) {
                rest.removeFirst()
            }
            if rest.isEmpty {
                // `add the text`, with no text, is not a sentence. A title
                // with no words has the structure's name to fall back on.
                guard noun.lower != "text" else { return }
                t = Array(t[0..<i]) + ["label", "the", "figure"].map(word)
            } else {
                t = Array(t[0..<i])
                    + ["label", "the", "figure", "as"].map(word) + rest
            }
            return
        }
        // Written the one way GAWP writes them, since this rule is laying
        // the sentence out anyway: `add a color key` is `show the legend`.
        // A bar with a length keeps its own words, which are the length.
        if Furniture.isLegend(phrase) {
            t = Array(t[0..<i]) + ["show", "the", "legend"].map(word)
        } else if let bar = Furniture.scaleBar(phrase) {
            t = Array(t[0..<i]) + (bar.ångströms == nil
                ? ["show", "the", "scale", "bar"].map(word)
                : [word("show")] + words)
        }
    }

    /// **AN ARROW IS A LABEL WITH NO WORDS.** `add an arrow pointing at
    /// the ligand`, `point an arrow at residue 72`, `put an arrow on ATP`
    /// → `label the ligand with an arrow`. The thing pointed at is a
    /// selection like any other, so it is left to the selection grammar.
    mutating func rewriteArrow() {
        guard let first = cur else { return }
        var rest = Array(t[i...].dropFirst())
        func dropArticleAndArrow() -> Bool {
            if let a = rest.first, ["a", "an", "the"].contains(a.lower) {
                rest.removeFirst()
            }
            guard rest.first?.lower == "arrow" else { return false }
            rest.removeFirst()
            return true
        }
        switch first.lower {
        case "add", "put", "draw", "place", "show", "make":
            guard dropArticleAndArrow() else { return }
            if let w = rest.first,
               ["pointing", "aimed", "directed"].contains(w.lower) {
                rest.removeFirst()
            }
        case "point":
            // `point an arrow at X`. NOT `point at X`: with no arrow in
            // it that could as well be about the camera, and guessing
            // which is how a sentence comes to do the wrong thing.
            guard dropArticleAndArrow() else { return }
        default:
            return
        }
        guard let link = rest.first,
              ["at", "to", "on", "toward", "towards"].contains(link.lower)
        else { return }
        rest.removeFirst()
        guard !rest.isEmpty else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + [word("label")] + rest
            + ["with", "an", "arrow"].map(word)
    }

    /// `title the figure Kinase with ATP`, `title it …` → `label the
    /// figure as …`. `title` is not a GAWP verb and is the word a person
    /// starts this sentence with.
    mutating func rewriteTitleVerb() {
        guard let first = cur, ["title", "caption"].contains(first.lower)
        else { return }
        var rest = Array(t[i...].dropFirst())
        if rest.count >= 2, rest[0].lower == "the",
           Furniture.isFigure(rest[1].lower) {
            rest.removeFirst(2)
        } else if let it = rest.first, ["it", "this"].contains(it.lower) {
            rest.removeFirst()
        }
        if let link = rest.first, ["as", "with"].contains(link.lower) {
            rest.removeFirst()
        }
        guard !rest.isEmpty else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + ["label", "the", "figure", "as"].map(word)
            + rest
    }

    /// `set the stick radius to 0.3` → `show atoms with stick radius 0.3`,
    /// and `set the sphere scale to 0.5` likewise — which is also what
    /// both translators write for their own commands.
    ///
    /// `make the sticks thicker` names no number, and is given one that
    /// `Canon` then says (`FigureSize.from(word:)`). Absolute, so saying
    /// it twice is the same figure — a script line means one thing.
    /// `place a marker at the center of the ligand` is `label the ligand
    /// with a marker`: a label whose content is the place. "The centre
    /// of" is where a marker on several atoms is anyway.
    mutating func rewriteMarker() {
        guard let first = cur,
              ["place", "put", "add", "drop", "draw", "make", "show"]
                .contains(first.lower) else { return }
        let words = Array(t[(i + 1)...])
        let low = words.map(\.lower)
        guard low.count >= 4, ["a", "the"].contains(low[0]),
              ["marker", "dot"].contains(low[1]),
              ["at", "on", "over"].contains(low[2]) else { return }
        var rest = Array(words.dropFirst(3))
        let r = rest.map(\.lower)
        for lead in [["the", "center", "of"], ["the", "centre", "of"],
                     ["the", "middle", "of"], ["the", "centroid", "of"],
                     ["center", "of"], ["centre", "of"]]
        where r.starts(with: lead) {
            rest = Array(rest.dropFirst(lead.count))
            break
        }
        guard !rest.isEmpty else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + [word("label")] + rest
            + ["with", "a", "marker"].map(word)
    }

    mutating func rewriteFigureSizes() {
        guard let first = cur,
              ["set", "make", "change", "use", "draw"].contains(first.lower)
        else { return }
        var words = Array(t[i...].dropFirst())
        if words.first?.lower == "the" { words.removeFirst() }
        let low = words.map(\.lower)
        var found: (FigureSize, Double)?
        for size in FigureSize.all {
            let name = size.name.split(separator: " ").map(String.init)
            if low.starts(with: name) {
                var rest = Array(words.dropFirst(name.count))
                if let w = rest.first,
                   ["to", "of", "at", "="].contains(w.lower) {
                    rest.removeFirst()
                }
                guard let n = rest.first,
                      n.kind == .number || n.kind == .measure,
                      let v = n.value,
                      rest.count == 1 || (rest.count == 2 && (
                          (size.ångströms && rest[1].kind == .unit)
                          || size.unitWords.contains(rest[1].lower)))
                else { return }
                found = (size, v)
            } else if let last = low.last, let v = size.from(word: last),
                      size.isMeant(by: low) {
                // `make the sticks thicker`, `make the ligand sticks
                // thicker`, `make the spheres smaller`: whatever stands
                // before the noun names whose, and the figure has one
                // size — `Canon` says so.
                found = (size, v)
            }
        }
        guard let (size, v) = found,
              let line = try? Lexer.tokenise(
                  "show atoms with \(size.name) \(Parser.oneDecimal2(v))")
        else { return }
        t = Array(t[0..<i]) + line
    }

    /// Two sentences GAWP already has, under the words another viewer's
    /// manual uses for them.
    ///
    /// `print the sequence of chain E` is `show the sequence of chain E`:
    /// a script has no console to print to, and the sequence panel is
    /// where the sequence is read. `view the ligand without clipping` is
    /// `look at the ligand` — looking at a thing clears the slab, which is
    /// the whole of what the sentence asks.
    mutating func rewriteSmallEnglish() {
        guard let first = cur else { return }
        let words = t[i...].map(\.lower)
        // `disable the object`, `enable the object`: PyMOL's switch for
        // whether an object is drawn at all, which here is `hide` and
        // `show` of the whole of what is loaded — and only of that. What
        // else could be disabled (a lamp, clipping) is not this rule's.
        if ["disable", "enable"].contains(first.lower),
           [["the", "object"], ["the", "model"], ["the", "structure"],
            ["the", "molecule"], ["everything"], ["all"]]
               .contains(Array(words.dropFirst())) {
            t = Array(t[0..<i]) + Parser.ws(
                first.lower == "disable" ? "hide atoms" : "show atoms")
            return
        }
        // `list the hydrogen bonds`, `… in the log`: the list is what
        // `measure` prints. The log is where every answer goes anyway.
        // Whatever follows the bonds — `between the ligand and the
        // protein`, or the `in atoms` that `Canon` supplies when no scope
        // was said — is kept as it stands.
        if ["print", "list", "get", "display", "report"].contains(first.lower) {
            var rest = Array(t[i...].dropFirst())
            let lowered = rest.map(\.lower)
            if let at = lowered.indices.first(where: {
                lowered[$0...].starts(with: ["in", "the", "log"])
            }) {
                rest.removeSubrange(at..<(at + 3))
            }
            if ["the", "all"].contains(rest.first?.lower ?? "") {
                rest.removeFirst()
            }
            if rest.first?.lower == "the" { rest.removeFirst() }
            let low = rest.map(\.lower)
            let kinds: [([String], String)] = [
                (["hydrogen", "bonds"], "hydrogen bonds"),
                (["h-bonds"], "hydrogen bonds"),
                (["hbonds"], "hydrogen bonds"),
                (["salt", "bridges"], "salt bridges"),
            ]
            if let (said, kind) = kinds.first(where: { low.starts(with: $0.0) }) {
                t = Array(t[0..<i]) + Parser.ws("measure " + kind)
                    + rest.dropFirst(said.count)
                return
            }
        }
        if ["print", "list", "get", "display", "report"].contains(first.lower),
           words.count >= 4, Array(words[1...3]) == ["the", "sequence", "of"] {
            t[i] = Token(kind: .word, raw: "show", lower: "show",
                         value: nil, unit: nil)
            return
        }
        if ["view", "show", "see", "look"].contains(first.lower),
           words.count >= 4,
           Array(words.suffix(2)) == ["without", "clipping"] {
            var object = Array(t[(i + 1)..<(t.count - 2)])
            if first.lower == "look", object.first?.lower == "at" {
                object.removeFirst()
            }
            guard !object.isEmpty else { return }
            func word(_ s: String) -> Token {
                Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
            }
            t = Array(t[0..<i]) + ["look", "at"].map(word) + object
        }
    }

    /// `apply the pretty preset`: PyMOL's presets, asked for in English.
    /// The same answers `PyMOLDialect` gives the command — the press
    /// style for the two looks (with the note that says so), and the
    /// representation for the one that is a representation.
    mutating func rewriteEnglishPresets() {
        guard let first = cur, ["apply", "use"].contains(first.lower)
        else { return }
        let words = Array(t[i...].map(\.lower).dropFirst())
        guard words.count >= 3, words.first == "the", words.last == "preset"
        else { return }
        let name = words.dropFirst().dropLast().joined(separator: " ")
        let line: [String]
        switch name {
        case "pretty", "publication":
            line = ["use", "the", "press", "style"]
        case "ball-and-stick", "ball and stick", "ball - and - stick":
            line = ["show", "atoms", "as", "ball", "and", "stick"]
        case "default", "simple":
            line = ["use", "the", "default", "style"]
        // PyMOL's `ligand sites`: the residues around the ligand, drawn
        // so they can be read. GAWP has the same 5 Å as `the pocket`
        // (`ParserClauses`, where the distance is argued), and the
        // statement's note says what the preset also does that one line
        // does not.
        case "ligand sites", "ligand site", "ligand - sites":
            line = ["show", "the", "pocket", "as", "sticks"]
        default:
            return
        }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + line.map(word)
    }

    /// `change the chain ID from I to B` → `rename chain I to chain B`.
    ///
    /// The ways a person says it without the verb: change, set or switch
    /// the chain's ID, name, identifier or letter; and `relabel`.
    mutating func rewriteChangeAChainsName() {
        guard let first = cur else { return }
        var w = Array(t[(i + 1)...])
        func drop(_ words: String...) -> Bool {
            guard let f = w.first, words.contains(f.lower) else { return false }
            w.removeFirst()
            return true
        }
        var from: Token?
        if first.lower == "relabel" {
            // relabel chain I as B
            guard drop("chain") else { return }
        } else if ["change", "set", "switch", "edit", "alter"]
                    .contains(first.lower) {
            _ = drop("the")
            guard drop("chain") else { return }
            // **ONLY WITH THE WORD.** `change chain I to red` is a colour,
            // and `red` is a perfectly good chain name.
            guard drop("id", "ids", "identifier", "name", "letter", "label")
            else { return }
            // … of chain I to B · … from I to B
            if drop("of") {
                _ = drop("chain")
            } else if !drop("from") {
                return
            }
            _ = drop("chain")
        } else {
            return
        }
        guard let named = w.first else { return }
        from = named
        w.removeFirst()
        guard drop("to", "as", "into") else { return }
        _ = drop("chain")
        guard w.count == 1, let to = w.first, let from else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s.lowercased(), value: nil,
                  unit: nil)
        }
        t = Array(t[0..<i]) + [word("rename"), word("chain"), from,
                                word("to"), word("chain"), to]
    }

    /// `rename chain I to chain P` and `renumber chain I from 1`.
    ///
    /// Read whole, here, and not by the clause parser: the new name is a
    /// chain's name and must keep the case it was typed in, which a noun
    /// phrase does not promise, and `from 1` is neither a direction nor
    /// a distance, which are the two things `from` heads everywhere else.
    ///
    /// The start number is held as the statement's `to` target: it is
    /// what the numbering goes to, and a second modifier kind read by
    /// these two lines alone would be one more list to keep in step.
    mutating func parseRenaming(_ start: Statement) throws -> Statement {
        var st = start
        let rest = Array(t[i...])
        func object(_ words: ArraySlice<Token>) throws -> ObjectPhrase {
            let said = words.map(\.raw).joined(separator: " ")
            let inner = try Canon.parse("select " + said)
            guard let o = inner.object, inner.modifiers.isEmpty else {
                throw GrammarError.expected("what to \(st.verb.canonical)",
                                            got: said)
            }
            return o
        }
        if st.verb == .rename {
            guard let at = rest.lastIndex(where: {
                      ["to", "as"].contains($0.lower) }),
                  at > 0, at + 1 < rest.count else {
                throw GrammarError.expected(
                    "a chain and its new name, as in `rename chain I to "
                    + "chain P`", got: rest.last?.raw ?? "the end")
            }
            var name = Array(rest[(at + 1)...])
            if name.first?.lower == "chain" { name.removeFirst() }
            guard name.count == 1 else {
                throw GrammarError.expected(
                    "one chain name", got: name.map(\.raw)
                        .joined(separator: " "))
            }
            st.object = try object(rest[..<at])
            let new = name[0].raw
            st.modifiers = [Modifier(kind: .toTarget,
                                     canonical: "to chain \(new)",
                                     operands: [new])]
        } else {
            var words = rest
            guard let last = words.popLast(), var start = Int(last.raw) else {
                throw GrammarError.expected(
                    "the number to start from, as in `renumber chain I "
                    + "from 1`", got: rest.last?.raw ?? "the end")
            }
            if words.last?.raw == "-" {
                words.removeLast()
                start = -start
            }
            let lead: Set<String> = [
                "from", "starting", "start", "at", "to", "with",
                "beginning", "begin",
            ]
            var led = false
            while let w = words.last, lead.contains(w.lower) {
                words.removeLast()
                led = true
            }
            guard led, !words.isEmpty else {
                throw GrammarError.expected(
                    "`from` and a number, as in `renumber chain I from 1`",
                    got: last.raw)
            }
            // `the residues of chain I` is chain I.
            var lower = words.map(\.lower)
            if lower.first == "the" { words.removeFirst(); lower.removeFirst() }
            if lower.count >= 3, lower[0] == "residues",
               ["of", "in"].contains(lower[1]), lower[2] == "chain" {
                words.removeFirst(2)
            }
            st.object = try object(words[...])
            st.modifiers = [Modifier(kind: .toTarget,
                                     canonical: "from \(start)",
                                     operands: ["\(start)"])]
        }
        i = t.count
        return st
    }

    /// `run the script figure.pml` → `load figure.pml`, 2027-01-01.
    ///
    /// Only when what is named ends in a script's extension. `run` is
    /// not a verb, and `run the analysis` should go on being told so;
    /// a file name is what makes this a sentence about a file. The
    /// extensions are spelled here because GAWPGrammar cannot see
    /// GAWPMigrate, which owns them; `ScriptInclusionTests` holds the
    /// two lists to each other.
    static let scriptExtensions = ["gawp", "pml", "cxc"]

    mutating func rewriteRunAScript() {
        guard let first = cur,
              ["run", "execute", "source", "play", "replay"]
                .contains(first.lower)
        else { return }
        var rest = Array(t[(i + 1)...])
        let filler: Set<String> = [
            "the", "a", "script", "file", "commands", "command", "in",
            "from", "macro",
        ]
        while let w = rest.first, filler.contains(w.lower) {
            rest.removeFirst()
        }
        guard !rest.isEmpty else { return }
        let name = rest.map(\.raw).joined().lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard Self.scriptExtensions.contains(where: {
            name.hasSuffix(".\($0)")
        }) else { return }
        t = Array(t[0..<i])
            + [Token(kind: .word, raw: "load", lower: "load", value: nil,
                     unit: nil)]
            + rest
    }

    /// `show the nucleotides as a ladder` → `show the nucleic acid as
    /// cartoon with a base ladder`, and the other three ways a base is
    /// drawn, 2027-01-01. The drawings were all there, as options of the
    /// cartoon; what was missing was that a person names the drawing
    /// as if it were a representation, which is how ChimeraX has it.
    ///
    /// Always the whole nucleic acid: the option is the cartoon's, and
    /// `the bases as cartoon` would be a cartoon of atoms with no
    /// backbone among them.
    mutating func rewriteNucleotideStyles() {
        guard let first = cur,
              ["show", "draw", "display", "render"].contains(first.lower)
        else { return }
        let words = Array(t[i...].map(\.lower).dropFirst())
        guard let asAt = words.lastIndex(of: "as") else { return }
        var subject = Array(words[..<asAt])
        if subject.first == "the" { subject.removeFirst() }
        let nouns: Set<String> = [
            "nucleotides", "nucleotide bases", "bases", "nucleobases",
            "nucleic acid", "nucleic acids", "dna", "rna", "dna bases",
            "rna bases", "base pairs",
        ]
        guard nouns.contains(subject.joined(separator: " ")) else { return }
        var drawing = Array(words[(asAt + 1)...])
        if ["a", "an"].contains(drawing.first ?? "") { drawing.removeFirst() }
        let option: [String]
        switch drawing.joined(separator: " ") {
        case "ladder", "base ladder", "rungs", "ladder rungs":
            option = ["with", "a", "base", "ladder"]
        case "stubs", "base stubs", "stub":
            option = ["with", "base", "stubs"]
        case "slabs", "blocks", "base blocks", "base slabs", "boxes":
            option = ["with", "base", "blocks"]
        case "filled rings", "filled bases", "rings":
            option = ["with", "filled", "bases"]
        default:
            return
        }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i])
            + (["show", "the", "nucleic", "acid", "as", "cartoon"] + option)
                .map(word)
    }

    /// `make the material shiny` → `colour atoms in glossy`. ChimeraX's
    /// `material shiny` and `material dull`, and PyMOL's `set specular`,
    /// said in English: the whole figure's finish, with no colour named.
    mutating func rewriteTheMaterial() {
        guard let first = cur,
              ["make", "set", "use", "give", "change"].contains(first.lower)
        else { return }
        let words = Array(t[i...].map(\.lower).dropFirst())
        let finish: [String: String] = [
            "shiny": "glossy", "glossy": "glossy", "dull": "matte",
            "matte": "matte", "matt": "matte", "metallic": "metallic",
        ]
        var named: String?
        // make the material shiny · set the material to shiny
        if words.count == 3, words[0] == "the", words[1] == "material" {
            named = finish[words[2]]
        } else if words.count == 4, words[0] == "the", words[1] == "material",
                  words[2] == "to" {
            named = finish[words[3]]
        } else if words.count == 3, ["a", "the"].contains(words[0]),
                  words[2] == "material" {
            // use a shiny material
            named = finish[words[1]]
        }
        guard let material = named else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + ["colour", "atoms", "in", material].map(word)
    }

    /// `record a spin movie`, `save a movie`, `record a movie of the model
    /// rotating` → `export a spin movie`: the one movie GAWP makes, under
    /// the verbs people reach for.
    mutating func rewriteAMovie() {
        guard let first = cur,
              ["record", "save", "make", "create", "write", "render",
               "produce"].contains(first.lower) else { return }
        var words = Array(t[i...].map(\.lower).dropFirst())
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        if let a = words.first, ["a", "the"].contains(a) {
            words.removeFirst()
        }
        let kinds: [[String]] = [["movie"], ["spin", "movie"],
                                 ["rotation", "movie"],
                                 ["spinning", "movie"], ["turntable"],
                                 ["turntable", "movie"]]
        guard let kind = kinds.first(where: { words == $0 || (
            words.starts(with: $0) && words.dropFirst($0.count).first == "of"
        ) }) else { return }
        let tail = Array(words.dropFirst(kind.count))
        if !tail.isEmpty {
            // `of the model rotating`, `of it spinning`.
            guard tail.count >= 3, tail.first == "of",
                  ["rotating", "spinning", "turning"].contains(tail.last!)
            else { return }
            let subject = Array(tail.dropFirst().dropLast())
            guard [["the", "model"], ["it"], ["the", "structure"],
                   ["the", "protein"], ["the", "molecule"],
                   ["the", "figure"]].contains(subject) else { return }
        }
        t = Array(t[0..<i]) + ["export", "a", "spin", "movie"].map(word)
    }

    mutating func rewritePublicationQuality() {
        guard let first = cur,
              ["make", "create", "build", "give", "export", "render",
               "publication", "publication-quality"].contains(first.lower)
        else { return }
        var hit: Int?
        for k in i..<t.count {
            if t[k].lower == "publication-quality" { hit = k; break }
            if t[k].lower == "publication", k + 1 < t.count,
               ["quality", "ready"].contains(t[k + 1].lower) { hit = k; break }
        }
        guard hit != nil else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t = Array(t[0..<i]) + ["export", "at", "nature-single"].map(word)
    }

    mutating func rewriteMakeIntoItsMeaning() {
        guard let first = cur,
              ["make", "generate", "create", "build", "give"]
                  .contains(first.lower)
        else { return }
        // Where the object ends and the complement begins: scan for a style
        // or a colour at the end of the statement.
        let afterVerb = i + 1
        guard afterVerb < t.count else { return }
        // **`generate a surface FOR the protein` HANDS OVER TO `show`.**
        //
        // `show a surface for the protein` is already `show the protein as
        // surface` — `rewriteStyleFirst` reads the `for` phrase, and it runs
        // two lines after this one. The complement scan below looks for a
        // style at the END of the statement and there is an object after it
        // here, so `generate a surface for the protein` fell through to
        // *"generate" is not one of the 27 verbs* while `generate a surface`
        // worked. Changing the verb is the whole fix; the rule that already
        // knows this shape does the rest.
        if t[afterVerb...].contains(where: { $0.lower == "for" }) {
            func word(_ s: String) -> Token {
                Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
            }
            t[i] = word("show")
            return
        }
        // The last token, and the one before it, are what decide: a style
        // phrase may be two words (`ball and stick`) and a colour may be
        // two (`light blue`).
        var complementStart: Int?
        var kind: Complement?
        for start in afterVerb..<t.count {
            var probe = self
            probe.i = start
            // `a`/`an` belongs to the complement, not the object.
            var afterArticle = start
            if ["a", "an"].contains(t[start].lower) {
                probe.i = start + 1
                afterArticle = start + 1
            }
            if probe.matchStyle() != nil, probe.i == t.count {
                complementStart = start
                kind = .style(afterArticle)
                break
            }
            probe.i = afterArticle
            if (try? probe.matchColour()) ?? nil != nil, probe.i == t.count {
                complementStart = start
                kind = .colour(afterArticle)
                break
            }
            // **AND A TRANSPARENCY, 2026-12-19.** `make the surface 50%
            // transparent` is one of the corpus's 323 lines and was
            // *"make" is not one of the 27 verbs*, because the complement
            // scan knew only a style and a colour. `show the surface 50%
            // transparent` has always worked — the sentence needed its verb
            // changed and nothing else.
            if afterArticle + 1 < t.count,
               t[afterArticle].kind == .percent,
               t[afterArticle + 1].lower == "transparent",
               afterArticle + 2 == t.count {
                complementStart = start
                kind = .transparency(afterArticle)
                break
            }
        }
        guard let cs = complementStart, let k = kind, cs > afterVerb - 1
        else { return }
        // **AN OBJECT IS REQUIRED FOR A COLOUR, NOT FOR A STYLE.** `make a
        // surface` means "give me a surface of everything", which is what
        // `show atoms as surface` says. `make blue` means nothing.
        let hasObject = cs > afterVerb
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        switch k {
        case .style(let afterArticle):
            // Drop the article, insert `as` before the style, and make the
            // verb `show`.
            if afterArticle != cs { t.removeSubrange(cs..<afterArticle) }
            // **UNLESS THE SENTENCE ALREADY SAYS `as`.** `give me the
            // ligand as sticks` is already in `show`'s own shape, and
            // inserting a second `as` produced *Expected a style, found
            // "as"* — the rule breaking a sentence that only needed its
            // verb changed.
            let alreadySaysAs = cs > 0 && t[cs - 1].lower == "as"
            if !alreadySaysAs { t.insert(word("as"), at: cs) }
            if !hasObject { t.insert(word("atoms"), at: afterVerb) }
            t[i] = word("show")
        case .colour(let afterArticle):
            guard hasObject else { return }
            if afterArticle != cs { t.removeSubrange(cs..<afterArticle) }
            t.insert(word("in"), at: cs)
            t[i] = word("colour")
        case .transparency(let afterArticle):
            // **THE OBJECT IS REQUIRED.** `make 50% transparent` names
            // nothing to make transparent, and the whole-structure default
            // would be a figure nobody asked for.
            guard hasObject else { return }
            if afterArticle != cs { t.removeSubrange(cs..<afterArticle) }
            t[i] = word("show")
        }
    }

    private enum Complement {
        case style(Int)
        case colour(Int)
        /// `make the surface 50% transparent` — a percentage and the word,
        /// which `show` takes as a trailing clause.
        case transparency(Int)
    }
}

extension Parser {

    /// **STYLE-FIRST: `show cartoon`, `show sticks for the ligand`, `show
    /// the protein surface`, `show the surface of the protein`.**
    ///
    /// Fable's E.3 #6, nine corpus sentences. Every one of these said the
    /// style before the thing, which is how people talk and the reverse of
    /// GAWP's `show NOUN as STYLE`. Three of the four PARSED before this and
    /// were worse for it: `show cartoon` was a sentence about a thing called
    /// "cartoon", and nothing in any structure is called that.
    ///
    ///     show STYLE                → show atoms as STYLE
    ///     show STYLE for NOUN       → show NOUN as STYLE
    ///     show STYLE of NOUN        → show NOUN as STYLE
    ///     show NOUN STYLE           → show NOUN as STYLE
    ///     show the STYLE of NOUN    → show NOUN as STYLE
    ///
    /// **`show` ONLY, and `hide` was in it until it was measured.**
    ///
    /// `hide the surface` became `hide atoms as surface`, which GAWP applies
    /// as *hide → 660 atoms*: the style is ignored and the whole figure goes
    /// dark. A per-style hide is a capability GAWP does not have — fable
    /// lists it under the gaps no wording will fix — and rewriting the
    /// sentence into one that silently means something much larger is the
    /// plausible-wrong-answer failure R2 exists to prevent. `hide the
    /// surface` is left to be refused, which routes it to the model.
    ///
    /// A style-first `colour` means something else again (`colour the
    /// surface red` is a decoration's colour), and a style-first `select`
    /// means nothing at all.
    /// **`Asp184` IS HOW THE FIELD WRITES A RESIDUE.**
    ///
    /// Three-letter code against the number, no space — it is in every
    /// paper, every figure legend and every email about a structure, and
    /// GAWP answered *nothing in this structure is called 'Asp184'*.
    ///
    ///     Asp184   →   residue 184 named ASP
    ///
    /// **THE CODE IS KEPT, NOT DROPPED.** Rewriting to a bare `residue 184`
    /// would be shorter and would be the plausible wrong answer R2 exists
    /// to prevent: someone typing `Asp184` believes residue 184 is an
    /// aspartate, and if the file is numbered differently they would be
    /// handed a glutamate without being told. `residue 184 named ASP`
    /// already parses, already resolves, and already matches nothing when
    /// the type is wrong — which the app explains and the CLI now does too.
    ///
    /// **ONE-LETTER CODES ARE LEFT ALONE**, and that is the whole reason
    /// this is restricted to three. `D184` means Asp184 to one reader and
    /// chain D residue 184 to another, and both conventions are in daily
    /// use. A rewrite would have to choose, silently, in a sentence about
    /// an atom someone is going to publish. It stays refused, where the
    /// model can ask which was meant.
    /// **A BARE NUMBER IS A RESIDUE NUMBER.**
    ///
    ///     select 129   →   select residue 129
    ///     look at 170  →   look at residue 170
    ///
    /// `select 129` parsed, canonicalised to itself, and answered
    /// *"nothing in this structure is called 129"* — because a lone
    /// number fell through to a name lookup, and no residue is named
    /// "129". It is the shortest thing a crystallographer types and it
    /// was the one shape that did nothing.
    ///
    /// **THE CONVENTION IS ALREADY THIS APP'S OWN.** ⌥⌘F's find box
    /// "searches by number (`170`), name (`E170`) or motif (`DFG`)", so
    /// the app had already decided what a bare number means and only the
    /// command bar disagreed — one number, two answers, depending on
    /// which box it was typed into.
    ///
    /// Narrow on purpose. The number must sit immediately after the verb
    /// (an article may intervene), must carry NO UNIT — `spin for 10
    /// seconds` and `show the map at 1.5 sigma` are numbers with units
    /// and are untouched — and must not be followed by another number or
    /// a unit word. Anything else keeps whatever meaning it had.
    mutating func rewriteBareResidueNumber() {
        guard i < t.count else { return }
        var at = i + 1
        // `look at` is a two-word verb, so the number sits one further
        // along — and `look at 170` was the shape this rule missed first
        // time, which is the one the find box's own help teaches.
        if t[i].lower == "look", at < t.count, t[at].lower == "at" { at += 1 }
        if at < t.count, ["the", "a", "an"].contains(t[at].lower) { at += 1 }
        guard at < t.count, t[at].kind == .number, t[at].unit == nil,
              let v = t[at].value, v == v.rounded(), v >= 1
        else { return }
        // **A RESIDUE NUMBER HAS NO LEADING ZERO. A COMPONENT CODE MAY.**
        //
        // This rule's first version turned `show 010 as sticks with green
        // carbons` into `show residue 010 as sticks` — and `010` is a real
        // PDB chemical component, present in these fixtures. The corpus
        // generator caught it, refusing to write a label that no longer
        // says what the sentence says, which is what that refusal is for:
        // nothing else would have noticed a selection quietly changing its
        // subject from a ligand to whichever residue shares its number.
        //
        // `raw` and not `value`, because `value` is 10 for both `10` and
        // `010` — the leading zero is exactly the information that tells
        // them apart, and converting to a number throws it away.
        let raw = t[at].raw
        guard !(raw.count > 1 && raw.hasPrefix("0")) else { return }
        // Nothing unit-like or numeric may follow, or this is a measurement
        // and not a residue: `within 5 Å`, `at 1.5 sigma`, `for 10 seconds`.
        if at + 1 < t.count {
            let next = t[at + 1]
            guard next.kind != .number, next.unit == nil else { return }
        }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t.insert(word("residue"), at: at)
    }

    mutating func rewriteResidueCodeAndNumber() {
        var k = 0
        while k < t.count {
            let w = t[k].lower
            // Three letters then digits, or digits then three letters.
            guard w.count >= 4 else { k += 1; continue }
            var letters = String(w.prefix(3))
            var digits = String(w.dropFirst(3))
            // **`129PHE` IS THE SAME CLAIM AS `PHE129`.**
            //
            // Coot writes the number first and so does half the PDB's own
            // validation output, so a crystallographer reading a report
            // types what is in front of them. It parsed — as one opaque
            // word — and then matched nothing, which is the shape of
            // failure this rewrite exists to prevent in the other order.
            //
            // Same safety reasoning as above, unchanged: the CODE IS
            // KEPT, so someone who believes 129 is a phenylalanine is
            // told when the file disagrees rather than handed a leucine.
            if Vocab.residueNameWords[letters] == nil {
                let tail = String(w.suffix(3))
                let head = String(w.dropLast(3))
                if !head.isEmpty, head.allSatisfy(\.isNumber),
                   tail.allSatisfy(\.isLetter),
                   Vocab.residueNameWords[tail] != nil {
                    letters = tail
                    digits = head
                }
            }
            guard !digits.isEmpty, digits.allSatisfy(\.isNumber),
                  letters.allSatisfy(\.isLetter),
                  let code = Vocab.residueNameWords[letters] else {
                k += 1
                continue
            }
            func word(_ s: String) -> Token {
                Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
            }
            let number = Token(kind: .number, raw: digits, lower: digits,
                               value: Double(digits), unit: nil)
            // **THE CODE GOES BACK UPPERCASE.** The lookup compares
            // lowercased words, so a token built with both fields
            // lowercased rendered `named asp` while `select the
            // aspartates` renders `named ASP` — one thing spelled two ways
            // in the script a user reads back.
            let codeToken = Token(kind: .word, raw: code,
                                  lower: code.lowercased(),
                                  value: nil, unit: nil)
            t.replaceSubrange(k...k, with: [
                word("residue"), number, word("named"), codeToken,
            ])
            k += 4
        }
    }

    /// **`colour by chain` MEANS COLOUR EVERYTHING BY CHAIN.**
    ///
    /// Measured 2026-11-27 against fable's 323 sentences: eight of the 51
    /// dead ends were this one shape, and it is the worst kind — the
    /// sentence parsed, the figure did not change, and nothing was said.
    /// `gawp-cli render` reports it as *selects nothing*, because a bare
    /// `colour by chain` carries a modifier and NO OBJECT at all.
    ///
    ///     colour by chain       → colour atoms by chain
    ///     color by b-factor     → colour atoms by B-factor
    ///
    /// Every viewer this replaces reads it that way, and so does anyone who
    /// types it. The rewrite is to `atoms`, the same noun `everything`
    /// resolves to, so the script shows what was actually done rather than
    /// the shorthand — the §1 rule that a user can read back what the
    /// figure is made of.
    ///
    /// **ONLY WHEN `by` FOLLOWS THE VERB DIRECTLY.** `colour the protein by
    /// chain` already names its object, and `colour bychain` — a real
    /// corpus typo — is a sentence about a thing called "bychain", which
    /// belongs with the refusals where the model can ask about it.
    /// **`around the x axis`, which is how the rotation is said.**
    ///
    /// **`turn the protein blue` COLOURS IT — Marc's ruling of 2026-12-18.**
    ///
    /// `turn` is the ROTATION verb, so this was refused with *Expected end
    /// of statement, found "blue"* — a message about a sentence whose
    /// meaning was never in doubt, for a word PyMOL users type daily.
    ///
    /// **A POSITIONAL RULE ON A WORD THE LANGUAGE ALREADY CLAIMS IS WHAT
    /// WENT WRONG WITH `around`**, which was tried as a proximity head and
    /// reverted because `spin the protein around x` became `spin the
    /// protein within 5 Å of x` — parses, and is nonsense. The reason it is
    /// safe here is that the discriminator is a CLOSED LIST: a rotation
    /// carries a number and an angle, and `matchColour` answers for a fixed
    /// vocabulary of hues, neutrals, materials, steps and hex. A sentence
    /// is rewritten only when a colour is the WHOLE tail and no number
    /// appears anywhere, so every rotation is untouched by construction.
    ///
    /// Runs BEFORE `rewriteTurnAxis`, or that rewrite would claim the verb
    /// first and leave `about` in a colour statement.
    mutating func rewriteTurnColour() {
        guard let first = cur,
              ["turn", "rotate"].contains(first.lower) else { return }
        // A rotation names an angle. No number, no rotation.
        guard !t[i...].contains(where: { $0.kind == .number }) else { return }
        guard t.count - i >= 3 else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        for k in 1..<(t.count - i) {
            var p = self
            p.i = i + k
            guard let _ = try? p.matchColour(), p.i == t.count else { continue }
            t[i] = word("colour")
            t.insert(word("in"), at: i + k)
            return
        }
    }

    /// The capability was there — `turn the view 90 degrees about y` has
    /// worked all along, and so have `rotate` for `turn` and a `by` before
    /// the angle. Two spellings were not: `around` for `about`, and `the y
    /// axis` for a bare `y`. `rotate the view by 90 degrees around the x
    /// axis` was in `language-coverage.sh`'s refusals, answered with
    /// *Expected end of statement, found "around"* — a message about a
    /// sentence whose meaning was never in doubt, for an operation PyMOL
    /// spells `turn x, 90` and every crystallographer uses daily.
    ///
    /// Scoped to a turn, because `around` means something else elsewhere:
    /// `with 2 Å carve around the ligand` is a distance from a selection,
    /// and rewriting that word everywhere would break it.
    mutating func rewriteTurnAxis() {
        guard let first = cur,
              ["turn", "rotate", "spin"].contains(first.lower) else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        var n = i
        while n < t.count {
            if t[n].lower == "around" { t[n] = word("about") }
            n += 1
        }
        // `about the y axis` → `about y`. The article and the noun carry
        // nothing the axis letter does not.
        n = i
        while n + 3 < t.count {
            if t[n].lower == "about", t[n + 1].lower == "the",
               ["x", "y", "z"].contains(t[n + 2].lower),
               t[n + 3].lower == "axis" {
                t.remove(at: n + 3)
                t.remove(at: n + 1)
                continue
            }
            n += 1
        }
    }

    /// **`add shadows` AND `turn on shadows` — A RULE THAT WAS WRITTEN AND
    /// NEVER CALLED.**
    ///
    /// This function existed, complete with the silhouette mapping below,
    /// and `grep` found exactly one occurrence of its name: this line. Four
    /// corpus sentences — `add shadows`, `turn on shadows`, `add outlines`,
    /// `turn on silhouettes` — were refused by a rule that handles them,
    /// because nothing invoked it. The commonest defect in this repository
    /// is code reached from one path and not the others; here it was reached
    /// from none.
    ///
    /// **IT SUPERSEDES THE REFUSAL OF 2026-11-27.** That log entry made
    /// `turn on shadows` the example of a switch that could NOT be
    /// rewritten: it names a decoration and GAWP cannot guess the object —
    /// *show WHAT with shadows?* — so attaching it to whatever happened to
    /// be loaded was R2's plausible wrong answer. **Marc's ruling of
    /// 2026-12-16 answers that directly**: unless an object is specified it
    /// should default to everything, with a note saying a specific object
    /// was not named. `show everything with shadows` is that ruling applied,
    /// and `everything` canonicalises to `atoms`, so the output is a form
    /// that already worked.
    ///
    /// The note is NOT optional — it is the half of the ruling that keeps a
    /// default honest, and `Canon` supplies it the same way it does for the
    /// zoom step and the transparency setting.
    /// **`restore the view front` PUTS THE NAME ON THE WRONG SIDE.**
    ///
    /// `use the front view` is the canonical spelling and the one that
    /// restores a camera saved by `save the view as front`. With `restore`
    /// mapped onto `use`, the corpus's own phrasing parsed — as `use the
    /// view front`, whose object is the ENTITY PHRASE "the view front". It
    /// refused honestly (*no style sheet called 'view front'*) rather than
    /// silently, but a refusal is the wrong answer when the intent is
    /// unambiguous and the capability is there.
    ///
    /// Only the two words are swapped, and only when a name follows `the
    /// view` at the end of the statement — `use the view` alone and `save
    /// the view as front` are untouched, the latter because its verb is not
    /// one of these.
    /// **`flip it over` AND THE PRONOUN NO CAMERA VERB WOULD TAKE.**
    ///
    /// Two gaps in one sentence. `turn`, `rotate`, `pan` and `clip` answer
    /// *Expected "the view", found "it"* — and the error says why the
    /// pronoun is unambiguous: **the view is the only object those verbs
    /// take**, so `it` cannot mean anything else. `spin it about y` is
    /// untouched, because spin DOES take a real object and there `it` is a
    /// pronoun with a referent to resolve.
    ///
    /// And `over` is not an angle. `flip it over` is a definite half turn,
    /// not a vague one — the same reading `rotate 180 degrees` already has,
    /// which `Canon` notes as *no axis was named, so y was used*. The axis
    /// is what gets defaulted here, so that note is the one that fires.
    /// **"THE SELECTION" IS NOT A NOUN IN THIS LANGUAGE, AND IT IS HOW
    /// PEOPLE REFER TO WHAT THEY JUST SELECTED.**
    ///
    /// GAWP says `that` and `those`; §5.3's pronouns are the way to name the
    /// last selection. So `clear the selection`, `name the selection site`
    /// and `reset the selection` all failed on the same missing word —
    /// `reset the selection` worst of all, because `reset` maps to `look at`
    /// and it became `look at the selection`, refused with *nothing in this
    /// structure is called 'the selection'*: a true sentence about the wrong
    /// problem.
    ///
    /// **`clear the selection` IS `select nothing`**, which `deselect` has
    /// meant all along — another capability reachable by one spelling and
    /// not the obvious one.
    ///
    /// **AND THE PRONOUN PARITY.** The verb is registered as the two-word
    /// forms `call that` and `call those`, so `call it the site` answered
    /// *"call" is not one of the 27 verbs* while `call that the site`
    /// parsed. All four words are in `Vocab.pronouns`; only two reached this
    /// verb.
    /// **`around X` IS `within 5 Å of X` — AS A RULE, WHICH IS WHAT THE
    /// LOG ASKED FOR.**
    ///
    /// `near X` has been `within 5 Å of X` since Marc's ruling of
    /// 2026-11-26, and that clause's own comment records why `around` was
    /// NOT added beside it: the word already means two other things.
    /// `spin the protein around x` names an AXIS, and `with carve 2 Å around
    /// the ligand` is a decoration's own operand — a table line turned the
    /// first into `spin the protein within 5 Å of x`, which parses and is
    /// nonsense, and refused the second. *"A word another part of the
    /// language already claims needs a rule, not a table line."*
    ///
    /// This is that rule, and it is three exclusions rather than a guess:
    ///
    ///   * **not a camera verb.** Spin, turn, rotate and orient take an axis
    ///     there, and that is the failure the log names first.
    ///   * **not inside a carve.** The decoration's operand is a distance
    ///     followed by `around`, so the presence of the word `carve`
    ///     anywhere in the statement leaves it alone.
    ///   * **not a map.** `show the density around the ligand` would become
    ///     `show the map within 5 Å of the ligand` — a volume filtered by
    ///     distance, which is a plausible wrong answer, and that sentence is
    ///     declared refused until the volume renderer carves.
    /// **`the ligand and nearby residues` — THE COMMONEST FIGURE THERE IS.**
    ///
    /// A ligand drawn with its binding site is what most structure papers
    /// put in a panel, and this is how people say it. GAWP refused it with
    /// *Expected end of statement, found "and"*.
    ///
    /// **`nearby` IS NOT A VOCABULARY WORD AT ALL**, which is why the bare
    /// `show nearby residues as sticks` parses and then reports *nothing in
    /// this structure is called 'nearby residues'* — the phrase falls
    /// through to the bound-name path. That refusal is honest, and it stays:
    /// with nothing to be near, there is no sentence to write.
    ///
    /// **The word only means something next to another selection**, which is
    /// what makes this a rewrite over a conjunction rather than a table
    /// line. `nearby` takes its referent from the conjunct in front of it,
    /// so `the ligand and nearby residues` is `the ligand and residues
    /// within 5 Å of THE LIGAND` — and 5 Å is `near`'s own radius, ruled on
    /// 2026-11-26 and shared with `around`.
    ///
    /// The target spelling already parsed: `show the ligand and residues
    /// near the ligand as sticks` is a sentence GAWP has always accepted.
    /// **`from N to C terminus` IS THE RAINBOW**, and the implementation
    /// says so rather than the name suggesting it.
    ///
    /// `ColourScheme.byRainbow` ramps `t = ordinal within chain / (chain
    /// length - 1)` — residue ordinal from the first residue of a chain to
    /// its last, which IS N-terminus to C-terminus. GAWP's own splash copy
    /// has said *"rainbow cartoon, N to C terminus"* all along. So the two
    /// spellings are one request, and `colour the chain from N to C
    /// terminus` answered *Expected a residue number, found "N"*.
    ///
    /// **THE REVERSE IS NOT MAPPED.** `from C to N terminus` is a reversed
    /// ramp, which GAWP does not have, and handing back the forward one
    /// would be a wrong answer that looks deliberate. The normalisation
    /// below accepts `from n to c` and nothing else, so the reverse keeps
    /// its refusal.
    ///
    /// Articles and the words `terminus` / `terminal` / `term` are dropped
    /// before matching, so every way of writing it reaches the same place.
    mutating func rewriteNToCTerminus() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard let first = cur,
              ["colour", "color", "set", "make", "show"].contains(first.lower)
        else { return }
        guard let from = (i..<t.count).first(where: { t[$0].lower == "from" })
        else { return }
        let skip: Set<String> = ["the", "a", "an", "terminus", "terminal",
                                 "term", "termini", "-"]
        let shape = t[from..<t.count].map(\.lower)
            .flatMap { $0.split(separator: "-").map(String.init) }
            .filter { !skip.contains($0) }
            .joined(separator: " ")
        guard shape == "from n to c" else { return }
        t.replaceSubrange(from..<t.count, with: [word("by"), word("rainbow")])
    }

    mutating func rewriteNearbyConjunct() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard let at = (i..<t.count).first(where: { n in
            t[n].lower == "and" && n + 1 < t.count
                && (t[n + 1].lower == "nearby"
                    || (t[n + 1].lower == "the" && n + 2 < t.count
                        && t[n + 2].lower == "nearby"))
        }) else { return }
        // The referent is everything between the verb and the `and`.
        //
        // **THIS GUARD IS NOT LOAD-BEARING TODAY, AND SAYS SO.** The only
        // sentences that reach it are `show and nearby residues` and its
        // kin, which refuse with *Statement ended while expecting a name*
        // whether the guard is here or not — measured both ways. It stays
        // because without it the rule emits a stream ending in `of` with no
        // operand, and that stream refusing correctly is today's parser
        // being lucky rather than this rule being right. No test asserts it
        // fires; removing it breaks nothing, which is recorded here so the
        // next reader does not have to rediscover it.
        let referent = Array(t[(i + 1)..<at])
        guard !referent.isEmpty else { return }
        var nearbyAt = at + 1
        if t[nearbyAt].lower == "the" { nearbyAt += 1 }
        // One noun follows `nearby`. A longer phrase is left alone rather
        // than guessed at — it refuses honestly, and that is the better of
        // the two wrong answers.
        guard nearbyAt + 1 < t.count, t[nearbyAt + 1].kind == .word
        else { return }
        let noun = t[nearbyAt + 1]
        let five = Token(kind: .number, raw: "5 angstroms",
                         lower: "5 angstroms", value: 5, unit: "angstroms")
        t.replaceSubrange(nearbyAt...(nearbyAt + 1),
                          with: [noun, word("within"), five, word("of")]
                                + referent)
    }

    mutating func rewriteAroundAsWithin() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard let first = cur else { return }
        let meaning = Vocab.verbSynonyms[first.lower] ?? first.lower
        let takesAnAxis: Set<String> = ["spin", "turn", "rotate", "orient",
                                        "roll", "rock"]
        guard !takesAnAxis.contains(meaning), !takesAnAxis.contains(first.lower)
        else { return }
        guard let at = (i..<t.count).first(where: { t[$0].lower == "around" }),
              at + 1 < t.count, at > i
        else { return }
        let words = t[i..<at].map(\.lower)
        guard !words.contains("carve") else { return }
        let mapWords: Set<String> = ["map", "maps", "density", "densities"]
        guard !words.contains(where: { mapWords.contains($0) }) else { return }
        let five = Token(kind: .number, raw: "5 angstroms",
                         lower: "5 angstroms", value: 5, unit: "angstroms")
        t.replaceSubrange(at...at,
                          with: [word("within"), five, word("of")])
    }

    mutating func rewriteSelectionWords() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard let first = cur else { return }
        // `clear the selection`, `clear selection`, `unselect` — and
        // **`reset the selection`, which this rule had to claim rather than
        // leave.** `reset` is a spelling of `look at`, so once "the
        // selection" became `that` the sentence read `look at that`: FRAME
        // the selection, when it plainly means empty it. That turned an
        // honest refusal into a plausible wrong answer, which is the one
        // outcome worse than the refusal. `reset the view` is untouched,
        // because the object is what decides.
        if ["clear", "unselect", "reset"].contains(first.lower) {
            let rest = t[(i + 1)...].map(\.lower).joined(separator: " ")
            let emptyIt = first.lower == "reset"
                ? ["the selection", "selection"]
                : ["", "the selection", "selection"]
            if emptyIt.contains(rest) {
                t.replaceSubrange(i..<t.count,
                                  with: [word("select"), word("nothing")])
                return
            }
            // `reset` has its own meaning for everything else, so it falls
            // through to the synonym table rather than stopping here.
            if !emptyIt.isEmpty, first.lower != "reset" { return }
        }
        // **`the selection` IN THE OBJECT POSITION IS `selection`, NOT
        // `that` — MARC'S RULING OF 2026-12-24.**
        //
        // It was `that` until then, which meant the phrase resolved through
        // the ANTECEDENT: the last thing any of `show`, `colour`, `hide` or
        // `select` mentioned. With nothing selected that is a wrong answer
        // rather than a refusal — on 1CRN straight after loading, `colour
        // the selection in red` coloured the whole protein, 327 atoms, and
        // said "ok", following the opening script's `colour the protein by
        // rainbow`. §14 carries the measurement.
        //
        // The word collapses to one token so the rest of the grammar sees a
        // single referent rather than an article and a noun; where it POINTS
        // is decided by whoever binds it, not here. Only in the object
        // position, so a filter that mentions it is left for a rule of its
        // own rather than rewritten on a guess.
        if i + 2 < t.count, t[i + 1].lower == "the",
           t[i + 2].lower == "selection" {
            t.replaceSubrange((i + 1)...(i + 2),
                              with: [word(Vocab.selectionNoun)])
        }
        // `call it` is `call that`; `call them` is `call those`, because the
        // plural referent has its own registered form.
        if ["call", "name"].contains(t[i].lower), i + 1 < t.count {
            if t[i + 1].lower == "it" { t[i + 1] = word("that") }
            else if t[i + 1].lower == "them" { t[i + 1] = word("those") }
            // **`name the selection site` NAMES THE SELECTION — a third
            // registered phrase since Marc's ruling of 2026-12-24.**
            //
            // The object-position rule above has already turned the words
            // into the bare referent, and `call` takes its referent in the
            // VERB PHRASE rather than in its object, which is the name. So
            // the phrase is spelled out again here, with its article: `call
            // the selection the site` is what a person writes and what the
            // journal shows, and `CommandLayer` reads the phrase to decide
            // WHICH referent to bind — `selected` for this one, the
            // antecedent for `call that`.
            //
            // Caught by `SelectionWordsTests`, which had asserted that
            // `name the selection site` becomes `call that the site`: true
            // before the ruling and exactly what it overturns, since `call
            // that` binds whatever was last mentioned.
            else if t[i + 1].lower == Vocab.selectionNoun {
                t.replaceSubrange(i...(i + 1),
                                  with: [word("call"), word("the"),
                                         word(Vocab.selectionNoun)])
            }
        }
        // **THE ARTICLE ON THE NAME IS LOAD-BEARING, and `name the selection
        // site` has none.**
        //
        // The binding key is the object's canonical text, so `call that
        // site` binds `site` and `call that the site` binds `the site`.
        // Each is self-consistent — `show site` finds the first, `show the
        // site` the second — but a person who writes `name the selection
        // site` goes on to write `show the site`, which found nothing.
        // Measured: with the article the ligand draws under its new name,
        // without it the statement is *not applied — nothing in this
        // structure is called 'the site'*.
        //
        // **SO EVERY BINDING IS NORMALISED TO THE ARTICLED FORM, including
        // `call that site` typed directly.** That is the point rather than a
        // side effect: two namespaces for one name is a trap, and a person
        // who binds `site` and then writes the English `show the site` gets
        // a refusal naming something they just defined. One spelling, which
        // every other noun phrase in this grammar also carries.
        //
        // Checked before changing it: nothing in the corpus or the suites
        // binds the bare form — line 208 is `name the selection site` and
        // 209 is `call that the site`.
        if ["call", "name"].contains(t[i].lower), i + 2 < t.count,
           ["that", "those"].contains(t[i + 1].lower),
           !Vocab.articles.contains(t[i + 2].lower) {
            t.insert(word("the"), at: i + 2)
        }
        // The same normalisation for `call the selection site`, whose name
        // starts one token later because the phrase is three words. One
        // namespace for a bound name, whichever referent bound it.
        if t[i].lower == "call", i + 3 < t.count,
           t[i + 1].lower == "the", t[i + 2].lower == Vocab.selectionNoun,
           !Vocab.articles.contains(t[i + 3].lower) {
            t.insert(word("the"), at: i + 3)
        }
    }

    mutating func rewriteFlipOver() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard let first = cur else { return }
        // `flip` is a spelling of `turn`, and only ever of the camera: it
        // takes no object of its own in any tool that has it. Remembered,
        // because a bare `flip the view` is a half turn and a bare `turn
        // the view` is an unfinished sentence that must stay one.
        let wasFlip = first.lower == "flip"
        if wasFlip { t[i] = word("turn") }
        // **THE PRONOUN, for the verbs whose only object is the view.**
        let viewOnly: Set<String> = ["turn", "rotate", "pan", "clip"]
        if viewOnly.contains(t[i].lower), i + 1 < t.count,
           ["it", "that", "them", "those"].contains(t[i + 1].lower) {
            t.replaceSubrange((i + 1)...(i + 1),
                              with: [word("the"), word("view")])
        }
        guard t[i].lower == "turn", i + 2 < t.count,
              t[i + 1].lower == "the", t[i + 2].lower == "view"
        else { return }
        // **THE AXIS IS WRITTEN HERE TOO.** `turn the view 180 degrees` is
        // not a statement — the axis is required, and the rewrite that
        // supplies a default one for `rotate 180 degrees` has already run by
        // the time this fires. Emitting a half turn without it produced
        // *Expected end of statement, found "degrees"*.
        // **ONE TOKEN, WITH ITS UNIT.** `180 degrees` lexes as a single
        // number token carrying unit "degrees"; splicing a separate
        // `degrees` word gives *Expected end of statement, found
        // "degrees"* — a sentence the parser's own lexer would never have
        // produced. The rewrite for `turn y 90` records this same lesson in
        // its own comment, which is where I should have read it.
        // **THE AXIS IS LEFT OFF ON PURPOSE.** `Canon` supplies `about y`
        // for any `turn` without one AND writes the note that says so — so
        // emitting the axis here would produce the same figure and lose the
        // note, which is the half of Marc's ruling that keeps a default
        // honest. `flip it over` reported nothing until this was taken back
        // out.
        let halfTurn = [Token(kind: .number, raw: "180 degrees",
                              lower: "180 degrees", value: 180,
                              unit: "degrees")]
        // **`over` IS A HALF TURN**, and only as the whole of what is left,
        // so `turn the view over the ligand` — were it ever written — is not
        // quietly read as a rotation.
        if i + 3 < t.count, t[i + 3].lower == "over", i + 4 == t.count {
            t.replaceSubrange((i + 3)...(i + 3), with: halfTurn)
        } else if wasFlip, i + 3 == t.count {
            // `flip the view`, with nothing after it.
            t.append(contentsOf: halfTurn)
        }
    }

    mutating func rewriteViewByName() {
        guard let first = cur,
              ["use", "apply", "restore", "recall"].contains(first.lower),
              i + 3 < t.count,
              t[i + 1].lower == "the", t[i + 2].lower == "view",
              t[i + 3].kind == .word,
              i + 4 == t.count
        else { return }
        // `the view front` → `the front view`.
        t.swapAt(i + 2, i + 3)
    }

    mutating func rewriteAddDecoration() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        var at = i + 1
        if first.lower == "add" {
            // `add` alone.
        } else if first.lower == "turn", peek(1)?.lower == "on" {
            at = i + 2
        } else {
            return
        }
        guard at < t.count else { return }
        // **THE ARTICLE, because `turn on silhouettes` worked and `turn on
        // THE silhouettes` did not.** The sibling switch rule strips it; an
        // inconsistency between the two spellings is not a decision anybody
        // made, and the corpus line has the article.
        if ["the", "a", "an"].contains(t[at].lower), at + 1 < t.count {
            at += 1
        }
        // ChimeraX's word for the same pass, which is the vocabulary a
        // crystallographer coming from it will reach for first.
        if t[at].lower == "silhouettes" || t[at].lower == "silhouette" {
            t[at] = word("outlines")
        }
        let rest = t[at...].map(\.lower).joined(separator: " ")
        guard Vocab.decorations.contains(rest) else { return }
        t.replaceSubrange(i..<at, with: [word("show"), word("everything"),
                                         word("with")])
    }

    /// **A BACKGROUND AND A COLOUR, IN EITHER ORDER AND WITH NO VERB.**
    ///
    /// `white background` and `bg_color white` are what a decade of PyMOL
    /// users type, and `Vocab` has held `bg`, `bgcolor` and `bg_color` as
    /// spellings of the background entity since the list at line 662 was
    /// written — the NOUN was reachable and the sentence was not, because
    /// neither spelling begins with a verb. They answered *"white" is not
    /// one of the 27 verbs*, which is true and useless about a sentence two
    /// of the corpus's 323 lines are.
    ///
    /// Rewritten to `colour the background in <colour>`, the form that has
    /// always worked, so the script records one spelling whichever was
    /// typed. **No default is supplied and no note is needed**: both words
    /// are present, only the verb between them is missing, and Marc's
    /// `default-not-refusal` ruling is about choosing something the user did
    /// not say. Here nothing is chosen.
    ///
    /// The colour may be two words (`light blue`, `deep red`), which is why
    /// the scan is from the ends rather than by position.
    /// **`turn off the shadows` IS `show everything without shadows`.**
    ///
    /// The other half of `rewriteAddDecoration`, and until 2026-12-30 the
    /// half that had nowhere to go: a decoration could be switched on by
    /// sentence and not off, so `turn off the shadows` was answered
    /// *Expected "the view", found "off"* — an error about the camera.
    /// Marc ruled the switch be built; `Scene` now takes a decoration
    /// off, and this is how a person says so.
    ///
    ///     turn off | switch off | disable | remove | hide | drop | no
    ///         [the]  shadows | outlines | silhouettes | silhouette edges
    ///                | ambient occlusion
    ///
    /// **THE LIST IS THE FIGURE-WIDE PASSES, NOT EVERY DECORATION.**
    /// `hide the labels` and `hide the hydrogens` are older sentences with
    /// their own meanings — one clears labels, one hides atoms — and a
    /// rule that took every word in `Vocab.decorations` would have
    /// quietly changed both.
    mutating func rewriteRemoveDecoration() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        var at = i + 1
        switch first.lower {
        case "turn", "switch":
            guard peek(1)?.lower == "off" else { return }
            at = i + 2
        case "disable", "remove", "hide", "drop", "no":
            break
        default:
            return
        }
        guard at < t.count else { return }
        if ["the", "a", "an", "all"].contains(t[at].lower), at + 1 < t.count {
            at += 1
        }
        var rest = t[at...].map(\.lower).joined(separator: " ")
        if ["silhouettes", "silhouette", "silhouette edges", "outline",
            "the outlines", "edges"].contains(rest) {
            rest = "outlines"
        }
        if rest == "shadow" { rest = "shadows" }
        guard ["shadows", "outlines", "ambient occlusion"].contains(rest)
        else { return }
        t.replaceSubrange(i..., with: [word("show"), word("everything"),
                                       word("without")]
                          + rest.split(separator: " ").map { word(String($0)) })
    }

    mutating func rewriteVerblessBackground() {
        guard let first = cur, t.count > i + 1 else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let bgWords: Set<String> = ["background", "bg", "bgcolor", "bg_color"]
        let tail = t[i...].map(\.lower)
        // Where the background word sits, if the sentence is only these two
        // things. Anything else in it is a different sentence.
        let bgAt: Int
        let colourWords: [String]
        if bgWords.contains(first.lower) {
            bgAt = i
            colourWords = Array(tail.dropFirst())
        } else if let last = t.last, bgWords.contains(last.lower) {
            bgAt = t.count - 1
            // **A VERB IN FRONT OF IT IS NOT PART OF THE COLOUR.** This
            // rule is for a sentence with no verb, and it took any
            // sentence that ended in the word: `show a white background`
            // became `colour the background in show a in white`, and
            // `export with transparent background` became `colour the
            // background in export with transparent` — a canonical line
            // made of the sentence's own verb, written to the script.
            //
            // A lead-in that only asks for the ground is dropped, so
            // `use a white background` is the two-word sentence it
            // contains. Any other verb is a different sentence and is
            // left to be read, or refused, as itself.
            var words = Array(tail.dropLast())
            let leadIns: Set<String> = ["show", "use", "set", "make", "give",
                                        "add", "draw", "want", "with", "on"]
            if let lead = words.first, leadIns.contains(lead) {
                words.removeFirst()
                while let w = words.first,
                      ["it", "me", "a", "an", "the", "figure"].contains(w) {
                    words.removeFirst()
                }
            } else if let lead = words.first,
                      GrammarVocabulary.beginsWithAVerb(lead) {
                return
            }
            // `a dark blue background`, with no lead-in: the article is
            // not part of the colour either, and went through as one —
            // `colour the background in a in dark blue`.
            while let w = words.first, ["a", "an"].contains(w),
                  words.count > 1 {
                words.removeFirst()
            }
            colourWords = words
            // `the background` — an article before it is not a colour.
            if colourWords.last == "the" { return }
        } else {
            return
        }
        guard !colourWords.isEmpty else { return }
        // **A COLOUR IS A FEW WORDS; A SENTENCE IS NOT A COLOUR.** `make
        // the ligand transparent on a white background` ends in the word,
        // so everything in front of it was handed on as the colour and
        // came back `colour the background in ligand transparent on a in
        // white` — accepted, because the clause found `in white` at the
        // end and the noun phrase took the rest. The colour is still not
        // checked here; only its LENGTH is, and four words is more than
        // any colour the grammar has with its preposition (`in light
        // grey`, `by secondary structure`). Anything longer is a sentence
        // about something else that happens to end in `background`, and
        // is left to be read as itself.
        guard colourWords.count <= 4 else { return }
        _ = bgAt
        // **THE COLOUR IS NOT CHECKED HERE, AND THAT IS DELIBERATE.**
        //
        // `matchColour` in `ParserClauses` is the recogniser — hues, the
        // neutrals, the `light`/`deep` steps, the run-together spellings
        // like `darkred`, the materials and the synonym table. Writing a
        // second list here is the defect this session has now fixed twice:
        // `Vocab.measureKinds` against the decoder's candidate universe,
        // and the same list against `rewriteShowAMeasurement`'s seven
        // hand-written spellings.
        //
        // So this rule only REORDERS, and the real clause decides. The
        // consequence is better refusals as well as less code: `background
        // shadows` comes back *Expected a colour, found "shadows"*, which
        // names the actual problem, where a guard here would have answered
        // *"background" is not one of the 27 verbs*.
        //
        // `by` is passed through rather than replaced, so `bg_color by
        // chain` becomes `colour the background by chain` — a colouring the
        // grammar already has — instead of `in by chain`.
        let preposition = ["in", "by", "to"].contains(colourWords[0])
            ? [] : [word("in")]
        t.replaceSubrange(i..<t.count,
                          with: [word("colour"), word("the"),
                                 word("background")]
                              + preposition + colourWords.map(word))
    }

    /// **`set the transparency to 0.5` — PyMOL'S OWN SETTING.**
    ///
    /// `set` is a synonym for `colour`, so the sentence became `colour the
    /// transparency to 0.5` and answered *Expected a colour, found "0.5"* —
    /// true, and about a word the user did not choose.
    ///
    /// **TWO THINGS ARE SUPPLIED AND BOTH ARE REPORTED.** Marc's
    /// `default-not-refusal` ruling is explicit about the first: *"unless an
    /// object is specified shouldn't it default to everything … with a note
    /// telling the user that a specific object was not named?"* So the
    /// object is `atoms`, which is what every other unnamed object in this
    /// grammar becomes — `look at atoms`, `measure clashes in atoms` — and
    /// NOT the surface, even though PyMOL's setting only affects surfaces.
    /// Transparency applies to every style GAWP draws, so picking the
    /// surface would be choosing for the user where the ruling says to
    /// choose everything.
    ///
    /// The second is the scale. PyMOL's setting runs 0–1 and GAWP's clause
    /// is a percentage, so a value at or below 1 is read as a FRACTION and
    /// anything above it as a percentage already. `0.5` and `50` therefore
    /// both mean half, which is what both spellings mean to the person
    /// typing them.
    mutating func rewriteTransparencySetting() {
        guard let first = cur,
              ["set", "make", "colour", "color"].contains(first.lower)
        else { return }
        var at = i + 1
        if at < t.count, t[at].lower == "the" { at += 1 }
        // **PyMOL SETS THESE PER REPRESENTATION**, and the names are its own:
        // `cartoon_transparency`, `sphere_transparency`,
        // `stick_transparency`, and bare `transparency` for the surface. So
        // `set cartoon transparency to 0.5` names the thing it applies to,
        // and that is not a defaulted object — it is a stated one, which is
        // why it gets no note while the bare spelling does.
        //
        // The target spelling already existed: `show the cartoon, 50%
        // transparent` parses today, for every one of these words.
        let perStyle: [String: String] = [
            "cartoon": "the cartoon", "cartoons": "the cartoon",
            "ribbon": "the ribbon", "ribbons": "the ribbon",
            "surface": "the surface", "surfaces": "the surface",
            "stick": "the sticks", "sticks": "the sticks",
            "sphere": "the spheres", "spheres": "the spheres",
            "line": "the lines", "lines": "the lines",
            "mesh": "the mesh", "dots": "the dots",
        ]
        // No flag is kept for "was the object named": `Canon` decides the
        // note from the noun this rewrite produces, which is the right
        // place for it. It did NOT when this was written — the note fired on
        // the word `transparency` alone and claimed nothing was named even
        // here, where PyMOL's setting names it. Fixed in `Canon`, the same
        // way the decoration note beside it already was.
        var object = "atoms"
        if at + 1 < t.count, t[at + 1].lower == "transparency",
           let named = perStyle[t[at].lower] {
            object = named
            at += 1
        }
        guard at < t.count, t[at].lower == "transparency" else { return }
        at += 1
        if at < t.count, ["to", "at"].contains(t[at].lower) { at += 1 }
        guard at < t.count, let v = t[at].value, at + 1 == t.count else { return }
        // **ZERO IS ALLOWED, because `show atoms 0% transparent` parses and
        // means opaque** — a real request from somebody undoing a previous
        // line. I guarded `v > 0` first on no reasoning at all; the clause
        // itself accepts it, so the guard was mine to justify and I could
        // not.
        guard v >= 0, v <= 100 else { return }
        let percent = v <= 1 ? v * 100 : v
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let pct = Parser.oneDecimal(percent)
        let head = object.split(separator: " ").map { word(String($0)) }
        t.replaceSubrange(i..<t.count,
                          with: [word("show")] + head
                                + [Token(kind: .percent, raw: "\(pct)%",
                                         lower: "\(pct)%", value: percent,
                                         unit: nil),
                                   word("transparent")])
    }

    /// **A COLOURING NAMED WITH NO VERB AT ALL: `rainbow`.**
    ///
    /// `colour rainbow` has meant `colour atoms by rainbow` since 2026-12-01,
    /// when Marc typed `color white` and then `color rainbow` and the figure
    /// stayed white. The bare word was still *"rainbow" is not one of the 27
    /// verbs* — the shorthand's shorthand, which is what PyMOL's `spectrum`
    /// users type and what one of the corpus's 323 lines is.
    ///
    /// Only when the WHOLE statement is the property name. `rainbow the
    /// protein` is not English and `b-factor` alone is, so the test is
    /// length rather than prefix: a word that merely begins a longer
    /// sentence is left to the grammar.
    ///
    /// The names come from `ColourProperty`, the same list
    /// `rewriteBareColourBy` reads — not a copy of it.
    mutating func rewriteBareColourProperty() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let said = t[i...].map(\.lower).joined(separator: " ")
        for name in ColourProperty.byLength where name.lowercased() == said {
            t.insert(word("colour"), at: i)
            return
        }
    }

    mutating func rewriteBareColourBy() {
        guard let first = cur, first.lower == "colour" || first.lower == "color",
              t.count > i + 1 else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        if t[i + 1].lower == "by" {
            t.insert(word("atoms"), at: i + 1)
            return
        }
        // **AND `colour rainbow` MEANS `colour atoms by rainbow`.**
        //
        // `colour white` already became `colour atoms in white`, because the
        // bare-colour shorthand knows what a colour is. `colour rainbow` did
        // not become anything: `rainbow` is not a colour, so it was read as
        // the NAME of a selection and the statement resolved to nothing. The
        // CLI said so — "nothing in this structure is called 'rainbow'" —
        // and the app left the figure as it was.
        //
        // Marc, 2026-12-01: typed `color white` and then `color rainbow`,
        // and the figure stayed white. Two shorthands that look alike, one
        // of which worked, is worse than neither working.
        //
        // The names come from `ColourProperty`, which `GAWPStyle` reads for
        // `MissingInput.known` — one list, so a property the tool knows how
        // to draw cannot be a property this rewrite has never heard of.
        // Longest first, so `secondary structure` is not matched as
        // `secondary`.
        for name in ColourProperty.byLength {
            let parts = name.lowercased().split(separator: " ").map(String.init)
            // **AND IT MUST BE THE WHOLE OF WHAT FOLLOWS.**
            //
            // `chain` and `element` are property names AND entities, so
            // matching the word alone rewrote `colour chain E` into `colour
            // atoms by chain E` and left the `E` with nothing to attach to:
            // "Expected end of statement, found E". Four grammar tests and a
            // backticked spec example caught it, which is what a closed
            // vocabulary with its own suite is for.
            //
            // A shorthand is what someone types INSTEAD of a sentence, so it
            // is only a shorthand when nothing follows it. `colour chain E`
            // is already a sentence and is left exactly as it was.
            guard i + 1 + parts.count == t.count else { continue }
            let ahead = (0..<parts.count).map { t[i + 1 + $0].lower }
            guard ahead == parts else { continue }
            // `by` before the property, `atoms` before that: the same shape
            // the `colour by …` branch above produces.
            t.insert(word("by"), at: i + 1)
            t.insert(word("atoms"), at: i + 1)
            return
        }
    }

    mutating func rewriteStyleFirst() {
        guard let first = cur, first.lower == "show",
              t.count > i + 1 else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        // **`as` ANYWHERE MEANS THE SENTENCE IS ALREADY IN SHAPE.**
        for k in (i + 1)..<t.count where t[k].lower == "as" { return }

        // 1. `show [the] STYLE [of|for NOUN]` — the style comes first.
        //
        // **`a` AND `an` TOO, 2026-11-28.** Only `the` was skipped, so
        // `show a surface` left the article where the noun should be and
        // rendered **`show a as surface`** — a sentence about a thing
        // called "a", which parses, reads as nonsense and selects nothing.
        // `generate a surface for the protein` and `make me a surface` both
        // reach here, so the indefinite article is the commoner one.
        //
        // **AND AN ADJECTIVE IN FRONT OF THE STYLE.** `show a transparent
        // surface` is one of fable's 323: the adjective is a DECORATION the
        // grammar already has, so it moves to the tail where §3 writes it.
        // 50% because that is the figure convention and the number anyone
        // adjusts first; it is written into the script, so it is visible
        // and changeable rather than a hidden default.
        var at = i + 1
        if ["the", "a", "an"].contains(t[at].lower), at + 1 < t.count {
            at += 1
        }
        var transparency: [Token] = []
        if at + 1 < t.count,
           ["transparent", "see-through", "translucent"].contains(t[at].lower) {
            var probe2 = self
            probe2.i = at + 1
            if probe2.matchStyle() != nil {
                transparency = [
                    Token(kind: .comma, raw: ",", lower: ",",
                          value: nil, unit: nil),
                    Token(kind: .percent, raw: "50%", lower: "50%",
                          value: 50, unit: "%"),
                    word("transparent"),
                ]
                t.remove(at: at)
            }
        }
        var probe = self
        probe.i = at
        if probe.matchStyle() != nil {
            let styleEnd = probe.i
            // A style at the very end with nothing else: everything gets it.
            if styleEnd == t.count {
                let style = Array(t[at..<styleEnd])
                t.removeSubrange(i + 1..<t.count)
                t.append(word("atoms"))
                t.append(word("as"))
                t.append(contentsOf: style)
                t.append(contentsOf: transparency)
                return
            }
            // `of` or `for` introduces the object: swap the two sides.
            if ["of", "for"].contains(t[styleEnd].lower), styleEnd + 1 < t.count {
                let style = Array(t[at..<styleEnd])
                let object = Array(t[(styleEnd + 1)..<t.count])
                defer { t.append(contentsOf: transparency) }
                t.removeSubrange(i + 1..<t.count)
                t.append(contentsOf: object)
                t.append(word("as"))
                t.append(contentsOf: style)
                return
            }
            return
        }

        // 2. `show NOUN STYLE` — the style is the LAST word, with a noun
        //    before it: `show the protein surface`.
        // **SCANNED FORWARD, NOT BACKWARD**, and the backward version
        // spliced a sentence in half. Walking back from the end, the first
        // position that matches a style in `show the ligand in ball and
        // stick` is `stick` — a synonym for `sticks` on its own — so the
        // rule inserted `as` before it and produced `show the ligand in
        // ball as stick`. The EARLIEST position whose style match runs to
        // the end of the statement is the style's real start.
        var back = t.count
        for k in (i + 2)..<t.count {
            var p2 = self
            p2.i = k
            if p2.matchStyle() != nil, p2.i == t.count { back = k; break }
        }
        guard back > i + 1, back < t.count else { return }
        // **A PREPOSITION ALREADY INTRODUCING THE STYLE IS NOT A NOUN.**
        // `show the protein in cartoon` is handled elsewhere — `in` before
        // a style means `as` — and inserting a second introducer gave
        // `show the protein in as cartoon`. The suite said so immediately,
        // which is the third time today a rewrite has had to learn that a
        // sentence already in shape must be left alone.
        // `by` too: `show the protein by secondary structure` ends in two
        // words that are ALSO a style synonym (for cartoon), and this rule
        // made it `show the protein by as secondary structure`, which does
        // not parse. After `by` the words are a property.
        if ["in", "as", "like", "with", "to", "of", "for", "by"]
            .contains(t[back - 1].lower) { return }
        // **AND A DECORATION BEFORE THE STYLE IS NOT A NOUN EITHER.** `show
        // a transparent surface` became `show a transparent as surface` —
        // the adjective read as the thing being dressed. The coverage
        // harness found it; nothing else would have, because the sentence
        // parsed and resolved to a literal name.
        //
        // `transparent surface` is one noun phrase with its finish in
        // front, which GAWP spells `as surface, 50% transparent`. Supplying
        // a percentage nobody named would be a guess, so the sentence is
        // left to be refused and reaches the model.
        let decorationWords: Set<String> = [
            "transparent", "translucent", "opaque", "shiny", "matte",
            "glossy", "smooth", "flat", "thick", "thin", "solid",
        ]
        if decorationWords.contains(t[back - 1].lower) { return }
        var p3 = self
        p3.i = back
        guard p3.matchStyle() != nil, p3.i == t.count else { return }
        t.insert(word("as"), at: back)
    }
}

extension Parser {

    /// **`save an image` IS `export the figure`.**
    ///
    /// Fable's E.3 #8, eight corpus sentences. `save` in GAWP means save the
    /// VIEW — `save the view as closed` — so every sentence about writing a
    /// picture was answered *Expected "the view", found "an"*. PyMOL spells
    /// it `png`/`ray`/`draw`, ChimeraX `save`/`snapshot`, and a person says
    /// "save an image" or "take a screenshot".
    ///
    ///     save a|an|the image|picture|figure|screenshot|snapshot|png
    ///                             → export the figure
    ///     save <name>.<ext>       → export the figure as <ext>
    ///     take a screenshot       → export the figure
    ///     render the image        → export the figure
    ///
    /// `save the view` is untouched, which is the whole reason this is a
    /// rule and `save` is not a synonym for `export`: the verb dispatches on
    /// its object, and the two objects mean entirely different things.
    mutating func rewriteSaveAnImage() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let pictureWords: Set<String> = [
            "image", "picture", "figure", "screenshot", "snapshot",
            "png", "photo", "shot", "render",
        ]
        // `take a screenshot`, `take a picture`.
        if first.lower == "take", let n = peek(1) {
            let at = ["a", "an", "the"].contains(n.lower) ? 2 : 1
            guard let subject = peek(at),
                  pictureWords.contains(subject.lower) else { return }
            t.replaceSubrange(i..<min(i + at + 1, t.count),
                              with: [word("export"), word("the"),
                                     word("figure")])
            return
        }
        // `render the image` — but `render NOUN` is a show, and the
        // discrimination is exactly what fable warned about for `draw`:
        // PyMOL's `draw` means export while "draw the protein as ribbons"
        // means show. So the word only becomes `export` in front of a
        // picture word.
        if ["render", "draw"].contains(first.lower), let n = peek(1) {
            let at = ["a", "an", "the"].contains(n.lower) ? 2 : 1
            guard let subject = peek(at),
                  pictureWords.contains(subject.lower),
                  i + at + 1 >= t.count else {
                // Not a picture: `draw the protein as ribbons` is a show,
                // and so is `render the ligand as sticks`.
                //
                // **BOTH WORDS, because the comment above already said
                // both.** For a long time this converted `draw` alone, so
                // `render` fell through to the verb table and answered
                // *"render" is not one of the 27 verbs* — while two other
                // rules in this same file listed it beside `show`,
                // `display` and `draw`, and the two-statement split fired
                // on `render only the ligand` before the verb was refused.
                // The discrimination was written and half-applied.
                if ["draw", "render"].contains(first.lower) {
                    t[i] = word("show")
                }
                return
            }
            t.replaceSubrange(i..<min(i + at + 1, t.count),
                              with: [word("export"), word("the"),
                                     word("figure")])
            return
        }
        guard first.lower == "save", let n = peek(1) else { return }
        // `save the view …` keeps its own verb.
        if n.lower == "the", peek(2)?.lower == "view" { return }
        let at = ["a", "an", "the"].contains(n.lower) ? 2 : 1
        guard let subject = peek(at) else { return }
        if pictureWords.contains(subject.lower) {
            t.replaceSubrange(i..<min(i + at + 1, t.count),
                              with: [word("export"), word("the"),
                                     word("figure")])
            return
        }
        // `save figure.png` — a filename decides the format.
        if at == 1, subject.raw.contains("."),
           let ext = subject.raw.split(separator: ".").last.map(String.init),
           Vocab.formats.contains(ext.lowercased()) {
            // `save 1atp.pdb` is the STRUCTURE: a pdb is written from
            // atoms. It read `export the figure as pdb` until 2026-12-31,
            // which nothing could carry out, and a PNG was written.
            let atoms = ["pdb", "cif", "mmcif", "fasta"]
                .contains(ext.lowercased())
            t.replaceSubrange(i..<min(i + 2, t.count),
                              with: [word("export"), word("the"),
                                     word(atoms ? "structure" : "figure"),
                                     word("as"), word(ext.lowercased())])
        }
    }

    /// **FOUR WAYS TO NAME A FORMAT, three of them refused.**
    ///
    /// Measured 2026-11-27 against fable's 323. `export the figure as png`
    /// and `save figure.png` worked; every other way a person writes the
    /// same instruction did not:
    ///
    ///     save the image as figure.png     Expected a format, found "figure.png"
    ///     export the structure as a PDB file   Expected a format, found "a"
    ///     export the structure as pdb file     Expected end of statement, found "file"
    ///     save the structure as pdb        Expected "the view" or "the session"
    ///
    /// The capability has shipped since 1.3 in each case. What was missing
    /// was an article, the word "file", a filename, and `save` meaning
    /// `export` for something that is not a picture — which is how the
    /// sentence is written in a figure legend and in an email.
    ///
    /// **THE FILENAME IS DROPPED, and that is a decision rather than an
    /// omission.** `save figure.png` has always dropped it: §1 makes the
    /// script the state, and where a file was written is not state — the
    /// same script run tomorrow into a different directory produces the
    /// same figure. Keeping the name in the statement would put a path
    /// inside a published figure's own provenance.
    ///
    /// `save the view` and `save the session` keep their own verb, which is
    /// checked FIRST: a session is not exported, it is saved, and §1's
    /// whole argument for sessions is that the two are different things.
    mutating func rewriteFormatTail() {
        guard let first = cur else { return }
        let isSave = first.lower == "save"
        let isExport = first.lower == "export"
            || Vocab.verbSynonyms[first.lower] == "export"
        guard isSave || isExport else { return }
        // `save the view as closed`, `save the session as yesterday`: the
        // tail is a NAME, not a format, and this rewrite must not touch it.
        if isSave, peek(1)?.lower == "the",
           ["view", "session"].contains(peek(2)?.lower ?? "") { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        guard var j = (i..<t.count).first(where: { t[$0].lower == "as" })
        else { return }
        j += 1
        guard j < t.count else { return }
        // **NOTHING IS MUTATED UNTIL THE TAIL IS KNOWN TO BE A FORMAT.**
        //
        // The first version stripped the article and THEN checked, so
        // `export as a Cell double column` and `export as a poster` — two
        // lines of the committed parity corpus, which name an export PRESET
        // and not a format — lost their article and stopped parsing. Caught
        // by `parityCorporaParse`, which exists because one refusal costs
        // the whole parity sweep.
        let articled = ["a", "an", "the"].contains(t[j].lower)
            && j + 1 < t.count
        let head = articled ? j + 1 : j
        var format = t[head].lower
        let raw = t[head].raw
        if raw.contains("."),
           let ext = raw.split(separator: ".").last.map(String.init) {
            format = ext.lowercased()
        }
        guard Vocab.formats.contains(format) else { return }
        if articled { t.remove(at: j) }
        t[j] = word(format)
        // "as pdb file", "as a PDB format"
        // **ONE WORD, NOT THE REST OF THE SENTENCE.** This read
        // `t.removeSubrange((j + 1)..<t.count)`, which handled `as pdb file`
        // — where the word is last — and silently dropped everything after
        // it in `export the figure as a png image at 300 dpi`: the dpi the
        // user asked for, gone, with the statement reporting success. Found
        // by reading my own diff an hour after writing it, which is the only
        // reason it is not in the release.
        if j + 1 < t.count,
           ["file", "files", "format", "image", "picture"]
               .contains(t[j + 1].lower) {
            t.remove(at: j + 1)
        }
        // **AND `save` MEANS `export` ONCE A FORMAT IS NAMED.** `save the
        // structure as pdb` is the sentence a crystallographer writes; §4's
        // `save` is for the view and the session, which returned above.
        if isSave { t[i] = word("export") }
    }

    /// **`load 1ubq from the PDB` — the source, parsed and dropped.**
    ///
    /// Fable's E.3 #11, four corpus sentences. `from the PDB`, `from RCSB`,
    /// `from the PDBe`, `from the wwPDB` are how people say where an
    /// accession comes from, and GAWP answered *Expected end of statement,
    /// found "from"*.
    ///
    /// DROPPED rather than recorded, and that is a decision worth stating:
    /// GAWP's fetcher resolves an accession through its own audited path
    /// with an egress ledger, and it does not take a mirror from the
    /// sentence. Keeping the words would imply a choice the program does
    /// not offer. The accession is the whole of the instruction.
    mutating func dropTheSourceAfterAnAccession() {
        // **THE SYNONYMS COUNT TOO**, and keying on `load` alone meant
        // `get 1ubq from RCSB` and `fetch 2rh1 from the PDBe` — the two
        // spellings a person is most likely to use for a word about
        // fetching — still failed. These rewrites all run BEFORE the
        // synonym table is consulted, which is the third time that ordering
        // has bitten in one session, so the test is on the word's MEANING.
        guard let first = cur,
              first.lower == "load"
                || Vocab.verbSynonyms[first.lower] == "load"
        else { return }
        guard let fromAt = (i..<t.count).first(where: { t[$0].lower == "from" })
        else { return }
        let sources: Set<String> = [
            "pdb", "rcsb", "pdbe", "pdbj", "wwpdb", "ebi", "alphafold",
            "afdb", "emdb",
        ]
        var at = fromAt + 1
        if at < t.count, t[at].lower == "the" { at += 1 }
        guard at < t.count, sources.contains(t[at].lower),
              at + 1 >= t.count else { return }
        t.removeSubrange(fromAt..<t.count)
    }
}

extension Parser {

    /// **THE SMALL SYNTAX EVERY TOOL HAS.** Fable's E.3 #10, sixteen
    /// sentences, each a spelling GAWP already understands in another form:
    ///
    ///     residues 40-50          → residues from 40 to 50
    ///     B factor greater than N → B factor over N
    ///     B factor less than N    → B factor under N
    ///     chain E residue 45      → residue 45 of chain E
    ///     everything except X     → atoms not in X
    ///     compare A and B         → compare A to B
    ///     distance between A and B → measure the distance from A to B
    ///
    /// Each is a rewrite rather than a new rule in the grammar, because
    /// §5's shapes are already there — what was missing was the English.
    /// **`how many waters are there` IS `count the water`.**
    ///
    /// The question people actually ask. `count` was added on 2026-11-27
    /// because Marc picked it off fable's E.7 list, and nobody walks up to a
    /// viewer and says "count the waters" first — they say "how many".
    ///
    /// Three shapes, and nothing else:
    ///
    ///     how many waters                   → count waters
    ///     how many waters are there         → count waters
    ///     how many waters are near the ATP  → count waters near the ATP
    ///
    /// **THE COPULA IS DROPPED ONLY BEFORE A FILTER WORD.** `are` and `is`
    /// are not in the language, so leaving one in produces `unknown word`,
    /// and removing every one of them would be a rule about a word the
    /// grammar does not have. The list is the words that can begin a filter
    /// — `near`, `within`, `in`, `of`, `touching` and the rest — read from
    /// nothing, written out, because a wrong entry here deletes a word in a
    /// sentence that was fine.
    ///
    /// `how` with anything but `many` after it is left alone. `how far is
    /// the ATP from the catalytic lysine` is a measurement and a different
    /// question, and guessing at it would be the plausible wrong answer.
    /// **`what is the distance between A and B` IS THE MEASUREMENT.**
    ///
    /// `how many residues are there` has been `count residues` since
    /// `rewriteHowMany` was written, and this is the same shape with the
    /// other question word: a person asking a figure for a number phrases it
    /// as a question, and `measure the distance between …` is the sentence
    /// that answers it. It came back *"what" is not one of the 27 verbs*.
    ///
    /// **ONLY IN FRONT OF A MEASUREMENT.** `what is the ligand` is not a
    /// measurement and stays refused — the on-device model can ask what was
    /// meant by it, and a guess here would answer a question nobody asked.
    /// The kinds come from `Vocab.measureKinds`, the same list the measure
    /// default and `rewriteShowAMeasurement` read.
    mutating func rewriteWhatIs() {
        // `what's` keeps its apostrophe through the lexer, so all three
        // spellings are listed rather than stripped — a contraction is one
        // token here and `whats` is what somebody types without it.
        let contracted = ["what's", "whats"]
        guard let first = cur,
              ["what"].contains(first.lower) || contracted.contains(first.lower)
        else { return }
        var at = i + 1
        // `what is`, `what are`; the contraction already carries the verb.
        if at < t.count, ["is", "are"].contains(t[at].lower) { at += 1 }
        else if !contracted.contains(first.lower) { return }
        var head = at
        if head < t.count, t[head].lower == "the" { head += 1 }
        guard head < t.count else { return }
        // Longest kind first, so `radius of gyration` is not read as
        // `radius`.
        let kinds = Vocab.measureKinds
            .sorted { $0.split(separator: " ").count
                        > $1.split(separator: " ").count }
        for kind in kinds {
            let words = kind.split(separator: " ").map(String.init)
            guard head + words.count <= t.count else { continue }
            guard t[head..<(head + words.count)].map(\.lower) == words
            else { continue }
            func word(_ s: String) -> Token {
                Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
            }
            t.replaceSubrange(i..<head, with: [word("measure"), word("the")])
            return
        }
    }

    mutating func rewriteHowMany() {
        guard let first = cur, first.lower == "how",
              peek(1)?.lower == "many", i + 2 < t.count else { return }
        t.replaceSubrange(i...(i + 1), with: [
            Token(kind: .word, raw: "count", lower: "count",
                  value: nil, unit: nil),
        ])
        // A trailing `are there` / `is there` is the question's own tail and
        // names nothing.
        if t.count >= 2, ["there"].contains(t[t.count - 1].lower),
           ["are", "is"].contains(t[t.count - 2].lower) {
            t.removeSubrange((t.count - 2)...(t.count - 1))
        }
        // The copula before a filter.
        let filterWords: Set<String> = [
            "near", "close", "within", "in", "inside", "of", "on", "at",
            "touching", "contacting", "bonded", "coordinating",
            "coordinated", "next", "present", "around", "beyond", "outside",
            "between", "from", "with", "part", "buried", "exposed",
        ]
        if let at = t.indices.dropFirst(i + 1).first(where: {
            ["are", "is"].contains(t[$0].lower)
        }), at + 1 < t.count, filterWords.contains(t[at + 1].lower) {
            t.remove(at: at)
        }
    }

    mutating func rewriteFamiliarSpellings() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        func number(_ s: String) -> Token {
            Token(kind: .number, raw: s, lower: s, value: Double(s), unit: nil)
        }
        guard let first = cur else { return }

        // `distance between A and B` with no verb. PyMOL's own `distance`
        // command, and a person saying it out loud.
        if ["distance", "angle", "dihedral", "torsion", "rmsd"]
            .contains(first.lower) {
            let kind = first.lower == "torsion" ? "dihedral" : first.lower
            t.replaceSubrange(i...i, with: [word("measure"), word("the"),
                                            word(kind)])
        }

        var k = i
        while k < t.count {
            let w = t[k].lower
            // **A HYPHENATED RANGE.** `40-50` arrives as one token because
            // the lexer does not split on a hyphen inside a word, so this
            // reads the token rather than the stream.
            if t[k].kind == .word || t[k].kind == .number,
               w.contains("-"),
               k > i,
               ["residues", "residue", "res", "chains", "atoms"]
                   .contains(t[k - 1].lower) {
                let parts = w.split(separator: "-", maxSplits: 1)
                    .map(String.init)
                if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
                    t.replaceSubrange(k...k,
                                      with: [word("from"), number("\(a)"),
                                             word("to"), number("\(b)")])
                    k += 4
                    continue
                }
            }
            // `greater than` / `less than` / `more than` / `fewer than`.
            if ["greater", "less", "larger", "smaller", "higher", "lower",
                "bigger"].contains(w), k + 1 < t.count,
               t[k + 1].lower == "than" {
                // **`above` AND `below`, WHICH ARE THE COMPARATORS.** This
                // wrote `over` and `under`, and neither is one: `over` is
                // the frame scope of `over the trajectory`. So `residues
                // with B-factor greater than 40` became `with B-factor` — a
                // clause GAWP neither draws nor computes — and `over 40`,
                // a span of frames. `gawp-cli select` answered with all
                // 3,070 atoms of 1ATP where `above 40` selects 995; a
                // script refused the line. The test beside this rule
                // asserted the `over` and passed for as long as it existed.
                let replacement = ["greater", "larger", "higher", "bigger"]
                    .contains(w) ? "above" : "below"
                t.replaceSubrange(k...(k + 1), with: [word(replacement)])
                k += 1
                continue
            }
            // And typed outright, after a `with`: `with B-factor over 40`.
            // Before a bare number neither word can be a span of frames.
            if ["over", "under"].contains(w), k + 1 < t.count, k > i,
               t[k + 1].kind == .number || t[k + 1].kind == .percent,
               t[i..<k].contains(where: { $0.lower == "with" }) {
                t[k] = word(w == "over" ? "above" : "below")
                k += 1
                continue
            }
            // `B factor` is `B-factor`: with the space it is two words and
            // matched no property, so the whole clause read as a decoration.
            if w == "b", k + 1 < t.count,
               ["factor", "factors"].contains(t[k + 1].lower) {
                t.replaceSubrange(k...(k + 1), with: [
                    Token(kind: .word, raw: "B-factor", lower: "b-factor",
                          value: nil, unit: nil)])
                k += 1
                continue
            }
            // **`chain E residue 45` IS `residue 45 of chain E`.** PyMOL and
            // ChimeraX both write the broadest scope first; GAWP writes the
            // narrowest. The swap is the whole difference.
            if ["chain", "chains"].contains(w), k + 3 < t.count,
               ["residue", "residues", "res"].contains(t[k + 2].lower),
               t[k + 3].kind == .number {
                // **ONLY THE SELECTION MOVES, NOT THE REST OF THE
                // SENTENCE.** The first version appended `of chain E` at
                // the END, which took the complement with it: `colour chain
                // E residue 45 red` became `colour residue 45 red of chain
                // E`. The swap is local — four tokens for four — and
                // everything after them stays where it was.
                let chain = Array(t[k...(k + 1)])
                let residue = Array(t[(k + 2)...(k + 3)])
                t.replaceSubrange(k...(k + 3),
                                  with: residue + [word("of")] + chain)
                k += 5
                continue
            }
            // `everything except X` is `atoms not in X`.
            //
            // **`but` IS ONLY A NEGATION AFTER A DETERMINER**, and taking
            // it everywhere broke a spec sentence: `show waters present in
            // wild type but missing from the mutant` became `… present in
            // wild type not in missing from the mutant`, answered
            // *Expected a residue number, found "the"*. §5's own filter
            // conjunction is `present in X but missing from Y`, so the word
            // is already claimed — the fifth this session, after `around`,
            // `present`, `bonds` and `the solvent`.
            //
            // The whole script went with it: `gawp-cli run` refuses a
            // script on one bad line, so the parity sweep reported "the cli
            // reported nothing" and measured neither binary. Its own header
            // comment predicted exactly that.
            let butIsANegation = w != "but"
                || (k > i + 1
                    && ["all", "everything", "atoms", "anything"]
                        .contains(t[k - 1].lower))
            if ["except", "excluding", "but"].contains(w), k > i,
               butIsANegation {
                t.replaceSubrange(k...k, with: [word("not"), word("in")])
                k += 2
                continue
            }
            // `compare A and B` is `compare A to B`, and ONLY for compare:
            // `and` joins selections everywhere else in the grammar.
            if w == "and", first.lower == "compare" {
                t.replaceSubrange(k...k, with: [word("to")])
                k += 1
                continue
            }
            // **`between A and B` KEEPS ITS `and`**, and a rule here
            // turned it into `to` and broke the sentence it was meant to
            // fix: *Statement ended while expecting "and" and a second
            // operand after "between"*. §3's own spelling of a measurement
            // is `between A and B`; only `from A to B` takes `to`. The
            // verbless form needed nothing but its verb.
            k += 1
        }
    }
}

extension Parser {

    /// **THE CAMERA, SAID THE WAY PEOPLE SAY IT.** Fable's E.3 #9, fourteen
    /// corpus sentences and the largest single package in its plan. Every
    /// one of these was refused:
    ///
    ///     turn 90 degrees about y     → turn the view 90 degrees about y
    ///     turn y 90                   → turn the view 90 degrees about y
    ///     turn the view by 30 degrees → turn the view 30 degrees about y
    ///     centre on the ligand        → look at the ligand
    ///     zoom on the ligand          → look at the ligand
    ///     view from the top           → look along the y axis
    ///     look down the z axis        → look along the z axis
    ///
    /// `the view` is the camera's only object, so a sentence that leaves it
    /// out is unambiguous — there is nothing else `turn` could be about.
    /// That is what makes these safe to supply, where `make` was not.
    ///
    /// **`zoom in`, `zoom out` AND `pan left` ARE NOT HERE.** They need a
    /// RELATIVE camera move — a step of some size — and GAWP's camera
    /// sentences are absolute: `zoom the view to 19.8 angstroms`, `pan the
    /// view to 1 2 3`. Inventing a step size would freeze a number nobody
    /// chose into every script that used the word, so the question went to
    /// Marc. Fable flagged the same gap.
    ///
    /// **HE ANSWERED ON 2026-11-27: a fifth closer.** And the words are
    /// still not here, because this is the parser — what reads a FILE, which
    /// has no "where the camera was". `CommandLayer.relativeZoom` resolves
    /// `zoom in` against the live camera and writes the absolute sentence,
    /// so the command bar understands the word and the file format never
    /// does. `pan left` has no agreed step and stays refused everywhere.
    /// **WHICH AXIS EACH NAMED DIRECTION LOOKS DOWN, IN ONE PLACE.**
    ///
    /// The top looks down y, the front down z, the side down x — the
    /// convention every viewer uses, and what `look along` already
    /// implements. Stated once because `view from the front` and the short
    /// `view front` both need it: two copies of this table is how the front
    /// and the top come to disagree about their axes, with nothing failing.
    static func viewAxis(_ word: String) -> String? {
        switch word {
        case "top", "above", "bottom", "below": return "y"
        case "front", "behind", "back", "rear": return "z"
        case "left", "right", "side": return "x"
        default: return nil
        }
    }

    mutating func rewriteCameraLeniency() throws {
        guard let first = cur else { return }
        // **A RELATIVE MOVE IS REFUSED BY NAME**, before the synonym table
        // can turn it into nonsense. `zoom` expands to `look at`, so `zoom
        // in` parsed as `look at in`: a sentence about a thing called "in",
        // rendered back unchanged so it looked accepted, selecting nothing.
        // The message names the absolute form that works.
        let relative: Set<String> = [
            "in", "out", "closer", "further", "farther", "nearer", "back",
            "left", "right", "up", "down",
        ]
        // **`zoom in` RESOLVES NOW; `pan left` STILL DOES NOT.** Marc's
        // ruling of 2026-12-19, under the default-not-refusal rule: a
        // default beats a refusal when there is a defensible default. A
        // zoom has one — a fifth, `ZoomSteps.zoomStep` — and a pan does
        // not, because "left" needs a number of ångströms nobody has
        // chosen. So the two part company here rather than sharing a
        // refusal.
        //
        // `a bit` and `a little` take THE SAME STEP, not a smaller one.
        // Inventing a second step size is a decision nobody made, and two
        // step sizes is a camera with two memories.
        let closer = Vocab.zoomCloser
        let further = Vocab.zoomFurther
        // `zoom in on the ligand` NAMES WHAT TO FRAME, so both words go and
        // the synonym table turns the rest into `look at the ligand`. Left
        // in, it rendered `look at in on the ligand` — a sentence about a
        // thing called "in on the ligand", which is exactly the failure
        // `relativeCameraMove`'s comment says was worse than a refusal.
        // **ONE DECISION, THREE OUTCOMES, AND NO EARLY `return`.**
        //
        // A step (`zoom in`), a framing (`zoom in chain A`), or neither —
        // and "neither" has to reach the refusal below. Written as three
        // separate branches first, each guard said `return`, which exits
        // this whole rewrite: `zoom in a bit` escaped the step branch and
        // rendered `look at in a bit`, and `zoom out chain A` escaped the
        // refusal and rendered `look at out chain A`. Both are sentences
        // about things called "in a bit" and "out chain A" — the failure
        // `relativeCameraMove`'s comment calls worse than a refusal, made
        // twice in one edit by a `return` that should have been a
        // fall-through.
        let softeners = ["a bit", "a little", "a touch", "slightly"]
        let stepVerbs = Vocab.stepVerbs
        let comparatives = Vocab.zoomCloser.union(Vocab.zoomFurther)
            .subtracting(["in", "out"])
        if stepVerbs.contains(first.lower), let n = peek(1),
           closer.contains(n.lower) || further.contains(n.lower),
           first.lower == "zoom" || comparatives.contains(n.lower) {
            let rest = i + 2 < t.count
                ? t[(i + 2)...].map(\.lower).joined(separator: " ") : ""
            if rest.isEmpty || softeners.contains(rest) {
                // **A STEP.** A tenth for `a bit`, a fifth otherwise —
                // Marc's ruling of 2026-12-18: "`a bit` is a smaller
                // definite factor, not a vague one". Definite is the
                // operative word: the canonical form carries the number
                // either way, so a reader of the script sees which step was
                // taken.
                let small = !rest.isEmpty
                let factor: Double
                switch (closer.contains(n.lower), small) {
                case (true, false):  factor = ZoomSteps.zoomStep
                case (true, true):   factor = ZoomSteps.zoomSmallStep
                case (false, false): factor = ZoomSteps.zoomStepOut
                case (false, true):  factor = ZoomSteps.zoomSmallStepOut
                }
                t.replaceSubrange(i..<t.count,
                                  with: [word("zoom"), word("the"),
                                         word("view"), word("by"),
                                         number(factor)])
                return
            }
            // **A FRAMING.** `zoom in on X` and `zoom in X` both name what
            // to look at; the synonym table turns the remainder into `look
            // at X`. Only the CLOSER words do this — `zoom out chain A` is
            // not English for anything and falls through to the refusal,
            // because you cannot zoom out onto a thing.
            if first.lower == "zoom", closer.contains(n.lower) {
                let onward = peek(2)?.lower == "on" ? 2 : 1
                if i + onward < t.count {
                    t.removeSubrange((i + 1)...(i + onward))
                    return
                }
            }
            // Neither: fall through.
        }
        // `move 5 Å along x`, `move the camera 10 Å along z`: an amount
        // and an axis, in the words another viewer's manual uses.
        if ["pan", "move", "shift", "translate"].contains(first.lower) {
            var at = i + 1
            for lead in [["the", "view"], ["the", "camera"], ["the", "model"],
                         ["the", "structure"], ["it"], ["everything"]]
            where at + lead.count <= t.count
                && t[at..<(at + lead.count)].map(\.lower) == lead {
                at += lead.count
                break
            }
            if at < t.count, t[at].lower == "by" { at += 1 }
            if at < t.count, [.number, .measure].contains(t[at].kind),
               let v = t[at].value {
                var after = at + 1
                if t[at].kind == .number, after < t.count,
                   t[after].kind == .unit
                    || ["angstroms", "angstrom", "å"].contains(t[after].lower) {
                    after += 1
                }
                if after < t.count, t[after].lower == "along" {
                    var ax = after + 1
                    if ax < t.count, t[ax].lower == "the" { ax += 1 }
                    if ax < t.count, ["x", "y", "z"].contains(t[ax].lower),
                       ax + 1 == t.count
                        || (ax + 2 == t.count && t[ax + 1].lower == "axis") {
                        let s = v == v.rounded() ? String(Int(v)) : String(v)
                        guard let line = try? Lexer.tokenise(
                            "pan the view by \(s) angstroms along "
                            + t[ax].lower) else { return }
                        t.replaceSubrange(i..<t.count, with: line)
                        return
                    }
                }
            }
        }
        if ["zoom", "pan", "move", "shift", "translate"].contains(first.lower),
           let n = peek(1), relative.contains(n.lower) {
            let instead = ["zoom"].contains(first.lower)
                ? "zoom the view to <N> angstroms"
                : "pan the view to <x> <y> <z>"
            throw GrammarError.relativeCameraMove(
                "\(first.lower) \(n.lower)", instead: instead)
        }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        func number(_ v: Double) -> Token {
            let s = v == v.rounded() ? String(Int(v)) : String(v)
            return Token(kind: .number, raw: s, lower: s, value: v, unit: nil)
        }
        let axes: Set<String> = ["x", "y", "z"]

        // `look down the z axis` is `look along` it. PyMOL's own phrasing.
        if first.lower == "look", peek(1)?.lower == "down" {
            t[i + 1] = word("along")
            return
        }

        // `view from the top|bottom|front|back|left|right` — ChimeraX's
        // `view` with a named direction. The axis each one looks down is
        // stated here rather than guessed: the top looks down y, the front
        // down z, the side down x, which is the convention every viewer
        // uses and which `look along` already implements.
        if first.lower == "view", peek(1)?.lower == "from" {
            var at = i + 2
            if at < t.count, t[at].lower == "the" { at += 1 }
            guard at < t.count, at + 1 >= t.count else { return }
            guard let a = Parser.viewAxis(t[at].lower) else { return }
            t.replaceSubrange(i..<t.count,
                              with: [word("look"), word("along"), word("the"),
                                     word(a), word("axis")])
            return
        }

        // **“show the side view”, “show the top view”, 2027-01-01.** The
        // first was read as showing atoms called “the side view” and
        // selected nothing; the second came out as `show the top the
        // view`, which is not a sentence. The six faces and the same
        // table. `use the front view` is untouched: that is a view
        // somebody saved under that name.
        if ["show", "display", "see"].contains(first.lower) {
            var at = i + 1
            if at < t.count, ["the", "a"].contains(t[at].lower) { at += 1 }
            if at + 2 == t.count, t[at + 1].lower == "view",
               let a = Parser.viewAxis(t[at].lower) {
                t.replaceSubrange(i..<t.count,
                                  with: [word("look"), word("along"),
                                         word("the"), word(a), word("axis")])
                return
            }
        }

        // **AND THE SHORT SPELLINGS, 2026-12-20.** `view front`, `view top`,
        // `orient front` and `look at front` all canonicalised to **`look at
        // front`** — the direction read as a BOUND NAME, which at execution
        // reported *nothing in this structure is called 'front'* and then
        // *look at front selects nothing*. A dead camera command, beside a
        // `view from the front` that had worked all along and already knew
        // which axis each direction looks down.
        //
        // The same last-token guard as above, so `view front teeth` is not
        // swallowed, and the SAME axis table — two tables for one convention
        // is how the front and the top come to disagree about their axes.
        if ["view", "orient"].contains(first.lower)
            || (first.lower == "look" && peek(1)?.lower == "at") {
            var at = first.lower == "look" ? i + 2 : i + 1
            if at < t.count, t[at].lower == "the" { at += 1 }
            if at < t.count, at + 1 >= t.count,
               let a = Parser.viewAxis(t[at].lower) {
                t.replaceSubrange(i..<t.count,
                                  with: [word("look"), word("along"),
                                         word("the"), word(a), word("axis")])
                return
            }
        }

        // `centre on X`, `zoom on X`, `focus on X` — the preposition after a
        // framing verb. `look at on the ligand` is what it produced, and it
        // parsed, which is worse than failing.
        //
        // **`to` AND `towards` WERE MISSING FROM THIS LIST, which is the
        // same defect this rule was written to fix.** `zoom to chain A` is
        // the most natural way anybody says this, and it canonicalised to
        // *look at to chain A* — ungrammatical English, in the one output
        // GAWP teaches by. Ten forms were broken: `to` and `towards`
        // across all five framing verbs. It survived because nothing
        // reads canonical output as prose; it was found by writing a
        // screenshot script, typing `zoom to the cross-brace zinc
        // module`, and looking at what came back.
        //
        // `look at to X` parses and is idempotent, so the stray word was
        // never a round-trip failure — which is exactly why no test saw
        // it. `CameraPrepositionTests` now checks the sentence a user
        // reads, not just that it survives a round trip.
        if ["centre", "center", "zoom", "focus", "orient", "look"]
            .contains(first.lower) {
            let onAt = first.lower == "look" ? i + 2 : i + 1
            if onAt < t.count,
               ["on", "onto", "in", "upon", "at", "to", "towards", "toward"]
                .contains(t[onAt].lower),
               // `look at` already has its preposition; `zoom in` is a
               // relative move and not a framing at all.
               !(first.lower == "look" && t[onAt].lower == "at"),
               onAt + 1 < t.count {
                t.remove(at: onAt)
            }
        }

        // From here on, only the camera verbs with a missing `the view`.
        guard ["turn", "rotate", "pan", "zoom", "spin"].contains(first.lower),
              i + 1 < t.count else { return }
        // Already says it.
        if t[i + 1].lower == "the", i + 2 < t.count,
           t[i + 2].lower == "view" {
            // `turn the view by 30 degrees` — the preposition is noise,
            // because an angle is the only number a rotation takes.
            //
            // **EXCEPT FOR `zoom`, WHERE IT IS THE WHOLE MEANING.** Since
            // 2026-12-19 `zoom the view by 0.8` is a FACTOR and `zoom the
            // view to 20 angstroms` is a place; stripping the preposition
            // here left `zoom the view 0.8` and the parser then answered
            // *Expected "to", found "0.8"* — a rewrite three hundred lines
            // from the clause deleting the word the clause reads.
            if i + 3 < t.count, t[i + 3].lower == "by",
               first.lower != "zoom" {
                t.remove(at: i + 3)
            }
            return
        }
        // `turn y 90` — axis then angle, which is PyMOL's `turn y, 90`.
        if ["turn", "rotate"].contains(first.lower),
           axes.contains(t[i + 1].lower), i + 2 < t.count,
           t[i + 2].kind == .number, i + 3 >= t.count {
            let axis = t[i + 1].lower
            let angle = t[i + 2].value ?? 0
            // **THE ANGLE CARRIES ITS UNIT IN THE TOKEN.** `90 degrees`
            // lexes as ONE token with value 90 and unit "degrees", so
            // splicing a separate `degrees` word gave *Expected end of
            // statement, found "degrees"* — the rewrite producing a
            // sentence the parser's own lexer would never have made.
            let degrees = Token(kind: .number, raw: "\(Int(angle)) degrees",
                                lower: "\(Int(angle)) degrees",
                                value: angle, unit: "degrees")
            t.replaceSubrange(i..<t.count,
                              with: [word("turn"), word("the"), word("view"),
                                     degrees, word("about"), word(axis)])
            return
        }
        // `turn 90 degrees about y` — the object is the only thing missing.
        if t[i + 1].kind == .number {
            t.insert(contentsOf: [word("the"), word("view")], at: i + 1)
            // And `by` before the angle, if they said it.
            if i + 3 < t.count, t[i + 3].lower == "by" { t.remove(at: i + 3) }
        }
    }
}

extension Parser {

    /// **`turn off the water` IS `hide the water`.** Fable's E.3 #12.
    ///
    /// PyMOL and ChimeraX both spell showing and hiding as switches —
    /// `turn on`, `turn off`, ChimeraX's `~show` — and `turn` in GAWP is the
    /// camera verb, so `turn off the water` was answered *Expected "the
    /// view", found "off"*.
    ///
    /// Only with a NOUN after it. `turn on shadows` names a decoration,
    /// which needs an object GAWP cannot guess — `show WHAT with shadows?`
    /// — so it stays refused and reaches the model. Fable said the same:
    /// this one "needs a default object", and inventing one would attach a
    /// decoration to whatever happened to be loaded.
    /// **`stop spinning` IS `spin nothing`.**
    ///
    /// The app's `applySpin` already records the decision and the reason:
    /// *"`spin nothing` is the stop form because `select nothing` already
    /// is: a second spelling for 'stop' would be a word the grammar does
    /// not have, and §4 is a closed verb list."* The note the app prints
    /// when a spin starts even tells the user so.
    ///
    /// What was missing is that nobody types it. `stop spinning`, `stop the
    /// spin`, `stop rotating` were answered *"stop" is not one of the 26
    /// verbs* — a true sentence about the grammar that leaves a figure
    /// turning on screen with no way to settle it but the mouse. §4 stays
    /// closed: these are spellings of a statement GAWP already has.
    ///
    ///     stop spinning   →   spin nothing
    ///     stop the spin   →   spin nothing
    ///     stop rotating   →   spin nothing
    /// **`color bychain` AND `select non-protein atoms`.**
    ///
    /// Two more of fable's 323, both a word other viewers join up and GAWP
    /// read as a name: *"nothing in this structure is called 'bychain'"*
    /// and the same for `non-protein atoms`. ChimeraX's `color bychain` and
    /// PyMOL's `not polymer` are how a decade of users say these.
    ///
    ///     color bychain              → colour atoms by chain
    ///     color byelement            → colour atoms by element
    ///     select non-protein atoms   → select atoms not in the protein
    ///     hide non-protein atoms     → hide atoms not in the protein
    ///
    /// **`byres` IS NOT IN THE LIST**, deliberately: in PyMOL it expands a
    /// selection to whole residues and does not colour anything, so reading
    /// it as `by residue` would answer a different question with a figure
    /// that looks plausible.
    mutating func rewriteJoinedModifiers() {
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let joined: [String: String] = [
            "bychain": "chain", "bychains": "chain",
            "byelement": "element", "byelem": "element",
            "byatom": "element",
            "bybfactor": "B-factor", "byb": "B-factor",
        ]
        var k = i
        while k < t.count {
            if let property = joined[t[k].lower] {
                t.replaceSubrange(k...k, with: [word("by"), word(property)])
                k += 2
                continue
            }
            // `non-protein atoms`, `nonprotein atoms`, `non protein atoms`.
            let stem = t[k].lower.hasPrefix("non-")
                ? String(t[k].lower.dropFirst(4))
                : (t[k].lower.hasPrefix("non") && t[k].lower.count > 3
                   ? String(t[k].lower.dropFirst(3)) : nil)
            if let stem, !stem.isEmpty,
               Vocab.entityPhrases.contains(where: {
                   $0.0 == "the " + stem || $0.0 == stem
               }) {
                var end = k + 1
                if end < t.count, t[end].lower == "atoms" { end += 1 }
                // The article only when the table carries it: `the
                // protein` and `water` are both entity spellings, and
                // `atoms not in the water` is not one.
                let articled = Vocab.entityPhrases
                    .contains { $0.0 == "the " + stem }
                t.replaceSubrange(k..<end, with:
                    [word("atoms"), word("not"), word("in")]
                    + (articled ? [word("the")] : []) + [word(stem)])
                k += articled ? 5 : 4
                continue
            }
            k += 1
        }
    }

    /// **`chi 1` IS ONE KIND SPELLED AS TWO TOKENS.**
    ///
    /// `measure chi 1 of residue 45` is the sentence a structural biologist
    /// says, and the number is part of the measurement's NAME rather than an
    /// operand — χ1 and χ2 are different angles of different atoms, not one
    /// angle with a parameter. So the two tokens are joined into the kind
    /// `chi1`, which `Vocab.torsionDisplay` writes back as `chi 1`: one
    /// spelling in the script, the one that was typed.
    ///
    /// Only after `measure`, and only before a digit 1–4: `chi` is not a
    /// word GAWP claims anywhere else, and `measure chi 9 of residue 45`
    /// has no answer to give — it stays refused rather than becoming a
    /// measurement of nothing.
    mutating func rewriteChiNumber() {
        guard let first = cur,
              first.lower == "measure"
                || Vocab.verbSynonyms[first.lower] == "measure" else { return }
        var k = i + 1
        while k + 1 < t.count {
            if t[k].lower == "chi", t[k + 1].kind == .number,
               let v = t[k + 1].value, v >= 1, v <= 4, v == v.rounded() {
                let joined = "chi\(Int(v))"
                t.replaceSubrange(k...(k + 1), with: [
                    Token(kind: .word, raw: joined, lower: joined,
                          value: nil, unit: nil),
                ])
                return
            }
            k += 1
        }
    }

    /// **`add hydrogens` IS `compute hydrogens`, 2026-11-28.**
    ///
    /// Marc's standing question — *"whether a figure should carry riding
    /// hydrogens by default"* — answered on his *"complete the list"*: **a
    /// figure does not carry them unless it is asked**, and even then GAWP
    /// places them without editing the structure. A crystal structure's
    /// hydrogens are not observed, so drawing them by default would put
    /// something in every figure that is not in the data, and §9's honesty
    /// line would travel with every caption whether its author chose it or
    /// not.
    ///
    /// So `add` is not a 27th verb: it is the word people type for what
    /// `compute hydrogens` does, and that report now says plainly that
    /// nothing was added. **ACTUALLY adding them is a separate decision**
    /// with a cost the report cannot hide: `HydrogenPlacement.Placed`
    /// carries no atom NAME, and inventing HA/HB2/HG1 would put names into
    /// an exported PDB that a downstream tool reads as measurements.
    ///
    /// **NARROW, AND THE FIRST VERSION WAS NOT.** Mapping `add` → `compute`
    /// in the synonym table made `add a surface` into `compute a surface`,
    /// `add shadows` into `compute shadows` and `add the ligand` into
    /// `compute the ligand` — three sentences that mean something else, one
    /// of which is a style request. Only hydrogens: everything else `add`
    /// could begin stays refused, where the model can ask.
    /// `add the electron density` is a `show`, and only that.
    ///
    /// Marc, 2026-12-12: *"All show synonyms should work ('display',
    /// 'fetch', 'add', 'draw')"*, of the density. `add` in the synonym
    /// table is how I tried it, and `add hydrogens` came back `show
    /// hydrogens` — the table is read before `rewriteAddHydrogens`, so
    /// the narrow rule never saw the word it guards. The table's own
    /// comment already records an earlier `add` put there and taken out
    /// again; this is the second.
    ///
    /// Narrow for the same reason that one was: `add` begins sentences
    /// that mean compute, and a verb swap that reaches them is worse
    /// than a refusal, because it parses.
    mutating func rewriteAddDensity() {
        guard let first = cur, first.lower == "add" else { return }
        var at = i + 1
        if at < t.count, ["the", "a", "an"].contains(t[at].lower) { at += 1 }
        guard at < t.count,
              ["density", "map", "electron", "2fo-fc", "2mfo-dfc",
               "difference"].contains(t[at].lower)
        else { return }
        t[i] = Token(kind: .word, raw: "show", lower: "show",
                     value: nil, unit: nil)
    }

    mutating func rewriteAddHydrogens() {
        guard let first = cur, first.lower == "add" else { return }
        var at = i + 1
        if at < t.count, ["the", "all", "some"].contains(t[at].lower) {
            at += 1
        }
        guard at < t.count,
              ["hydrogens", "hydrogen", "hs", "protons"].contains(t[at].lower)
        else { return }
        t[i] = Token(kind: .word, raw: "compute", lower: "compute",
                     value: nil, unit: nil)
        // **AND THE NOUN, or the verb swap is worse than the refusal.**
        // `add protons` became `compute protons`, and `ComputeDispatch`
        // matches on the word "hydrogen" — so it was a compute of something
        // GAWP does not compute, which is a statement that parses and then
        // reports nothing. One spelling out, as everywhere else.
        t[at] = Token(kind: .word, raw: "hydrogens", lower: "hydrogens",
                      value: nil, unit: nil)
    }

    /// **`show the hydrogen bonds between A and B` IS A MEASUREMENT.**
    ///
    /// Four of fable's 323, and the capability was complete in both halves
    /// before this: `measure hydrogen bonds between the ligand and the
    /// protein` computes them with the frozen criteria §3 requires, and the
    /// viewport has drawn measurements as DASHED LINES WITH THEIR VALUES
    /// since layer ④. What was missing is that the verb a person reaches for
    /// is `show`.
    ///
    ///     show the hydrogen bonds between X and Y  → measure hydrogen bonds between X and Y
    ///     show contacts between chain A and chain B → measure contacts between chain A and chain B
    ///
    /// **A `show` BECOMING A `measure` IS NOT A LIBERTY**, it is what §3
    /// says a measurement is: a claim about the figure that carries the
    /// cutoffs which produced it. Drawing hydrogen bonds without recording
    /// donor–acceptor ≤ 3.5 Å and D–H···A ≥ 120° would be the thing that
    /// file's own header warns about — "PyMOL, ChimeraX and PISA report
    /// different H-bond counts for the same structure because their cutoffs
    /// differ" — and the canonical form shows the user which verb ran.
    ///
    /// **WITHOUT `between`, IT TAKES THE DEFAULT — 2026-12-19.**
    ///
    /// It was REFUSED BY NAME until then, with this rationale: *"`show
    /// hydrogen bonds` is a real request and not a sentence: a hydrogen bond
    /// is between two things and GAWP will not pick them."* GAWP picks them
    /// now. Marc's `default-not-refusal` ruling gave `measure hydrogen
    /// bonds` the whole structure as its subject — `measure hydrogen bonds
    /// in atoms`, with a note saying no selection was named — so the thing
    /// this refusal said could not be chosen has a chosen answer, and
    /// refusing the `show` spelling of the same request while obeying the
    /// `measure` one was two answers to one question.
    ///
    /// **AND THAT RETIRED `GrammarError.measurementNeedsTwo` ENTIRELY.**
    /// This was its only throw site. I first wrote here that it was "still
    /// thrown, by the `between` clause", and that was false — written
    /// without checking. Grepping for the throw found none, which is the
    /// `guard-that-cannot-fail` method: delete the thing and see whether
    /// anything complains. Nothing did, so the case is gone rather than left
    /// as an error that cannot fire.
    ///
    /// `show contacts between …` is the one that was WORSE than refused: it
    /// parsed as a show of a thing called "contacts between chain A and
    /// chain B", resolved to nothing, and was one of the dead ends.
    /// **`show b-factor` DIED IN A NAME LOOKUP, 2026-12-20.** Found by
    /// sweeping every word in `Vocabulary.swift` through `show <word>` on
    /// 1UBQ and reading which ones reported *nothing in this structure is
    /// called 'X'*. Most of the 158 hits are honest — `show red` is not a
    /// sentence, and neither is `show png` — but the PROPERTIES are
    /// different: every one of them has a working `colour by X`, and
    /// `colour by b-factor` has always given `colour atoms by B-factor`.
    ///
    /// GAWP set this precedent itself. `show secondary structure` already
    /// routes, to `show atoms as cartoon` — the most useful reading of a
    /// property named with `show`. For the rest the useful reading is the
    /// colouring, which is the one thing you can do with a per-atom number.
    ///
    /// Marc, 2026-12-19: *"a default is better than a refusal, with a note
    /// telling the user that a specific object was not named."* The note is
    /// supplied in `Canon`, so the figure says a colouring was chosen rather
    /// than leaving the author to infer it from the output.
    ///
    /// The whole remainder must be the property, so `show chain A` is a
    /// selection and only the bare `show chain` becomes a colouring; and
    /// `secondary structure` is left to the rule that already has it.
    mutating func rewriteShowAProperty() {
        guard let first = cur,
              ["show", "display", "draw", "render"].contains(first.lower)
        else { return }
        var at = i + 1
        if at < t.count, ["the", "all", "any"].contains(t[at].lower) { at += 1 }
        guard at < t.count else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        // Longest first, so `local resolution` is not read as `local`.
        let props = Vocab.properties
            .filter { $0 != "secondary structure" }
            .sorted { $0.split(separator: " ").count
                        > $1.split(separator: " ").count }
        for prop in props {
            let words = prop.split(separator: " ").map(String.init)
            guard at + words.count == t.count else { continue }
            guard t[at..<(at + words.count)].map(\.lower) == words
            else { continue }
            t.replaceSubrange(i..<t.count,
                              with: [word("colour"), word("atoms"),
                                     word("by")]
                                + words.map { word($0) })
            return
        }
    }

    mutating func rewriteShowAMeasurement() throws {
        guard let first = cur,
              ["show", "display", "draw", "render"].contains(first.lower)
                || Vocab.verbSynonyms[first.lower] == "show"
        else { return }
        var at = i + 1
        if at < t.count, ["the", "all", "any"].contains(t[at].lower) { at += 1 }
        guard at < t.count else { return }
        // **THE KINDS COME FROM THE GRAMMAR'S OWN LIST NOW.**
        //
        // This was seven hand-written spellings covering three kinds, and
        // the eight PLIP kinds added to `Vocab.measureKinds` earlier today
        // did not reach it — so `show hydrogen bonds` was refused by name
        // while `show salt bridges` parsed as a show of a thing CALLED "salt
        // bridges" and failed at execution with *nothing in this structure
        // is called 'salt bridges'*. Two lists that had to agree and did
        // not, for the second time in one day.
        //
        // Filtered by `Canon.twoSidedMeasure`, which is the function that
        // already answers this exact question for the `measure` default: a
        // radius of gyration is not drawn as a line and `show the radius of
        // gyration` is a different question. The abbreviations people type
        // are kept, because no vocabulary table holds them.
        var kinds: [([String], String)] = [
            (["hydrogen", "bond"], "hydrogen bonds"),
            (["h-bonds"], "hydrogen bonds"),
            (["hbonds"], "hydrogen bonds"),
            (["h", "bonds"], "hydrogen bonds"),
            (["polar", "contacts"], "hydrogen bonds"),
            (["polar", "interactions"], "hydrogen bonds"),
        ]
        kinds += Vocab.measureKinds
            // **AND THE ONES THAT STAND ALONE**, 2026-12-19. "Not
            // two-sided" was read as "not routable", so `show the radius of
            // gyration` fell through to the noun-phrase parse and came back
            // `show the radius of THE gyration` — the `of` tail
            // canonicalised as an object, about a thing called "gyration".
            // `measure the radius of gyration` has always worked.
            .filter { Canon.twoSidedMeasure($0)
                        || Canon.wholeStructureMeasure($0) }
            .sorted { $0.split(separator: " ").count
                        > $1.split(separator: " ").count }
            .map { ($0.split(separator: " ").map(String.init), $0) }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        for (words, kind) in kinds {
            guard at + words.count <= t.count else { continue }
            let slice = t[at..<(at + words.count)].map(\.lower)
            guard slice == words else { continue }
            let after = at + words.count
            // No `between` is no longer a refusal: the `measure` default
            // supplies the whole structure and says so.
            // `measure` plus the canonical kind, replacing the verb, any
            // article and however the kind was spelled.
            t.replaceSubrange(i..<after,
                              with: [word("measure")]
                                + kind.split(separator: " ")
                                      .map { word(String($0)) })
            return
        }
    }

    /// The thickness `clip the view` means when it names none, as the
    /// statement writes it.
    static let defaultSlab = "10"

    /// `turn on clipping`, `enable clipping`, `clip on` → `clip the view`.
    /// `rewriteOnOffSwitches` has made `turn on clipping` into `show
    /// clipping` by the time this runs.
    mutating func rewriteStartClipping() {
        guard let first = cur else { return }
        let words = t[i...].map(\.lower)
        let nouns: Set<String> = [
            "clipping", "the clipping", "clipping planes",
            "the clipping planes", "the clip planes", "clip planes",
            "the slab", "the view clipping",
        ]
        var rest: [String]?
        switch first.lower {
        case "show", "enable", "start", "activate", "use":
            rest = Array(words.dropFirst())
        case "turn", "switch":
            if words.count > 2, words[1] == "on" {
                rest = Array(words.dropFirst(2))
            } else if words.count > 2, words.last == "on" {
                rest = Array(words.dropFirst().dropLast())
            }
        case "clip":
            if words == ["clip", "on"] || words == ["clip"] {
                rest = ["clipping"]
            }
        default:
            return
        }
        guard let rest, nouns.contains(rest.joined(separator: " "))
        else { return }
        t.replaceSubrange(i..<t.count, with: Parser.ws("clip the view"))
    }

    /// `turn off clipping`, `stop clipping`, `remove the clipping planes`,
    /// `clip off`, `unclip` → `clip nothing`.
    mutating func rewriteStopClipping() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        let words = t[i...].map(\.lower)
        let nouns: Set<String> = [
            "clipping", "the clipping", "clipping planes",
            "the clipping planes", "the clip", "the slab", "the clip planes",
            "clip planes", "the clipping plane", "the view clipping",
        ]
        var rest: [String]?
        switch first.lower {
        case "turn", "switch":
            if words.count > 2, words[1] == "off" {
                rest = Array(words.dropFirst(2))
            } else if words.count > 2, words.last == "off" {
                rest = Array(words.dropFirst().dropLast())
            }
        // `hide`, because `rewriteOnOffSwitches` has already turned `turn
        // off clipping` into `hide clipping` by the time this runs.
        case "stop", "disable", "remove", "reset", "clear", "cancel", "no",
             "hide":
            rest = Array(words.dropFirst())
        case "unclip":
            if words.count == 1 || words == ["unclip", "the", "view"] {
                rest = ["clipping"]
            }
        case "clip":
            if words == ["clip", "off"] { rest = ["clipping"] }
        default:
            return
        }
        guard let rest, nouns.contains(rest.joined(separator: " "))
        else { return }
        t.replaceSubrange(i..<t.count, with: [word("clip"), word("nothing")])
    }

    mutating func rewriteStopSpinning() {
        guard let first = cur,
              ["stop", "halt", "freeze"].contains(first.lower),
              let n = peek(1) else { return }
        var at = i + 1
        if ["the", "it"].contains(n.lower), i + 2 < t.count { at = i + 2 }
        guard at < t.count,
              ["spinning", "spin", "rotating", "rotation", "turning",
               "spinning."].contains(t[at].lower),
              at + 1 >= t.count
        else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        t.replaceSubrange(i..<t.count, with: [word("spin"), word("nothing")])
    }

    mutating func rewriteOnOffSwitches() {
        guard let first = cur, first.lower == "turn", let n = peek(1),
              ["on", "off"].contains(n.lower), i + 2 < t.count
        else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        // The decorations and settings GAWP attaches to a style rather than
        // drawing on their own. These are what `turn on` is usually about in
        // PyMOL, and what GAWP cannot answer without an object.
        let needsAnObject: Set<String> = [
            "shadows", "shadow", "depth", "cue", "depth cue", "fog",
            "outline", "outlines", "silhouette", "silhouettes", "labels",
            "label", "arrows", "ambient", "occlusion", "specular",
            "antialias", "antialiasing", "ray", "shading",
        ]
        var at = i + 2
        if ["the", "a", "an"].contains(t[at].lower), at + 1 < t.count {
            at += 1
        }
        guard !needsAnObject.contains(t[at].lower) else { return }
        t[i] = word(n.lower == "on" ? "show" : "hide")
        t.remove(at: i + 1)
    }

    /// **`invert the selection` AND `expand the selection by 4 Å`.**
    ///
    /// Fable's E.4 #17. Both are everyday PyMOL and ChimeraX operations and
    /// both are sayable in GAWP's own grammar once the words are mapped:
    ///
    ///     invert the selection        → select atoms not in it
    ///     expand the selection by 4 Å → select residues within 4 Å of it
    ///     grow the selection by 4 Å   → the same
    ///
    /// `it` is GAWP's pronoun for the current selection, so neither needs a
    /// new referent — which is why these two are here and `show only X`,
    /// which needs TWO statements, is not.
    mutating func rewriteSelectionAlgebra() {
        guard let first = cur else { return }
        func word(_ s: String) -> Token {
            Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
        }
        /// Where the noun ends, **and which referent it names** — the
        /// second half added 2026-12-24 with Marc's ruling.
        ///
        /// `expand the selection by 4 Å` and `expand it by 4 Å` are not the
        /// same sentence any more: the first names what `select` set, the
        /// second names the last thing mentioned. Collapsing both to one
        /// word put the distinction back the moment it was made, in the one
        /// place nobody would look for it — a rewrite, two thousand lines
        /// from the rule it undoes. The word the person typed is the word
        /// that travels.
        func namesTheSelection(_ at: Int) -> (end: Int, referent: String)? {
            var k = at
            if k < t.count, ["the", "my", "this"].contains(t[k].lower) { k += 1 }
            guard k < t.count else { return nil }
            if ["selection", "selected"].contains(t[k].lower) {
                return (k + 1, Vocab.selectionNoun)
            }
            if Vocab.pronouns.contains(t[k].lower) { return (k + 1, t[k].lower) }
            return nil
        }
        if ["invert", "inverse", "flip"].contains(first.lower),
           let named = namesTheSelection(i + 1), named.end >= t.count {
            t.replaceSubrange(i..<t.count,
                              with: [word("select"), word("atoms"),
                                     word("not"), word("in"),
                                     word(named.referent)])
            return
        }
        if ["expand", "grow", "extend"].contains(first.lower),
           let named = namesTheSelection(i + 1), named.end < t.count {
            var k = named.end
            if t[k].lower == "by" { k += 1 }
            guard k < t.count, t[k].kind == .number else { return }
            // **THE UNIT MAY BE ITS OWN TOKEN.** `4 Å` can arrive as one
            // token carrying the unit or as a number followed by `Å` or
            // `angstroms`, and requiring the number to be last made
            // `expand the selection by 4 Å` fail while the rule looked
            // right. Everything from the number to the end is the
            // distance, whichever way it was lexed.
            let distance = Array(t[k..<t.count])
            t.replaceSubrange(i..<t.count,
                              with: [word("select"), word("residues"),
                                     word("within")] + distance
                                    + [word("of"), word(named.referent)])
        }
    }
}
