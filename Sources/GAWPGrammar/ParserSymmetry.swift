// ParserSymmetry.swift — the shorthands that worked in one position and not
// the next.
//
// **WHY THIS FILE EXISTS.** On 2026-12-01 Marc typed `color white` and then
// `color rainbow`. The first coloured the figure and the second did nothing:
// `white` is a colour and the bare-colour shorthand knew it, `rainbow` is a
// property and nothing expanded it, so it was read as the NAME of a selection
// and resolved to no atoms. The missing rule was fixed the same day. The
// defect was not the missing rule. It was the ASYMMETRY — two shorthands that
// look alike to the person typing, one of which worked.
//
// So the vocabulary was crossed with itself: every verb and verb synonym
// against every entity, style, colour, property, decoration, flag and
// measurement, in every frame a person plausibly types — 34,098 sentences,
// run through `gawp-cli parse --as-typed` and resolved against eight
// committed fixtures. What follows is the set of asymmetries that matrix
// found and that have one honest reading.
//
// **THE CONSTRAINT EVERY REWRITE HERE OBEYS.** GRAMMAR.md defines a closed
// vocabulary and a canonical form, and §1 says the script IS the state. So
// each of these widens what may be TYPED and none widens what GAWP WRITES:
// the output of every rewrite is a sentence the grammar already had, and
// `VocabularyMatrixTests` holds each one to rendering as a fixed point.
import Foundation

extension Parser {

    fileprivate static func word(_ s: String) -> Token {
        Token(kind: .word, raw: s, lower: s, value: nil, unit: nil)
    }

    /// **A SYNONYM OF `show` OR `colour` IS THAT VERB BEFORE ANY SHORTHAND
    /// LOOKS AT IT.**
    ///
    /// Synonyms are expanded late in `parseStatement`, after the shorthand
    /// rewrites, and every one of those asks whether the first word is
    /// literally `show` or `colour`. So the documented abbreviations fell
    /// straight through them:
    ///
    ///     colour rainbow   -> colour atoms by rainbow
    ///     col rainbow      -> colour rainbow        (a selection NAMED rainbow)
    ///     c red            -> colour red            (a selection NAMED red)
    ///     show sticks      -> show atoms as sticks
    ///     display sticks   -> show sticks           (refused: not atoms)
    ///
    /// `gawp-cli render 1atp.cif out.png "col rainbow"` answered *nothing in
    /// this structure is called 'rainbow'* — Marc's bug of this morning, to
    /// the letter, reached through the abbreviation GRAMMAR.md §2 advertises.
    /// And the line it wrote, `colour rainbow`, did not survive a second
    /// parse unchanged, so a saved script and the session that wrote it
    /// disagreed about what the sentence meant.
    ///
    /// Read from `Vocab.verbSynonyms` rather than listed, so a synonym added
    /// tomorrow is covered.
    mutating func normaliseShorthandVerb() {
        guard let first = cur, first.kind == .word,
              let means = Vocab.verbSynonyms[first.lower],
              means == "show" || means == "colour" else { return }
        t[i] = Parser.word(means)
    }

    /// `set colour red` is `colour red`. PyMOL's `set` takes a setting name
    /// first, and `set` alone already means `colour` here, so the sentence
    /// became `colour colour in red` — a selection named "colour".
    mutating func dropSetBeforeColour() {
        guard let first = cur, first.lower == "set", let n = peek(1),
              ["colour", "color"].contains(n.lower), i + 2 < t.count
        else { return }
        t.remove(at: i)
    }

    /// **EVERY WAY OF SAYING WHAT TO COLOUR SOMETHING BY, OR IN.**
    ///
    /// The matrix, for one colour and one property across the frames a
    /// person types. Before this function:
    ///
    ///     colour the protein in red        ok
    ///     colour the protein red           ok
    ///     colour the protein with red      written `with red`, REFUSED when
    ///                                      a script ran and APPLIED by the
    ///                                      one-shot render — two paths, two
    ///                                      answers, and a second surface form
    ///     colour in red                    written `colour in red`, no object
    ///     colour red the protein           a selection named "red the protein"
    ///     colour the protein with dark grey   written `with dark in grey`
    ///
    ///     colour the protein by rainbow    ok
    ///     colour rainbow                   ok, since this morning
    ///     colour the protein rainbow       refused
    ///     colour the protein in rainbow    `in` read as a scope: nothing is
    ///                                      called 'rainbow'
    ///     colour the protein with rainbow  parsed, refused only at run time
    ///
    /// One sentence shape, five outcomes. After it, each row reads as the
    /// row at the top of its block.
    mutating func rewriteColourClause() {
        guard let first = cur, ["colour", "color"].contains(first.lower),
              t.count > i + 1 else { return }
        let start = i + 1

        // `colour in red`, `colour with red`, `colour to red`: no object,
        // so every atom — the reading `colour red` already has.
        if ["in", "with", "to", "by"].contains(t[start].lower),
           t.count > start + 1 {
            t.insert(Parser.word("atoms"), at: start)
        }

        // A PROPERTY AT THE END, under any of its names.
        //
        // NOT THE ONE-LETTER ONES. `b` and `q` are PyMOL's names for
        // B-factor and occupancy and they are read after an explicit `by`,
        // by `consumeColourProperty`. Here they would turn `colour chain B`
        // into a sentence about B-factors.
        for words in ColourProperty.spellingsByLength
        where !(words.count == 1 && words[0].count == 1) {
            let at = t.count - words.count
            guard at >= start,
                  (0..<words.count).allSatisfy({ t[at + $0].lower == words[$0] })
            else { continue }
            rewriteTrailingProperty(at: at, start: start, words: words)
            break
        }

        // A COLOUR AT THE END after the wrong little word.
        for k in (start + 1)..<max(start + 1, t.count) {
            var probe = self
            probe.i = k
            guard ((try? probe.matchColour()) ?? nil) != nil,
                  probe.i == t.count else { continue }
            if ["with", "as", "using"].contains(t[k - 1].lower), k - 1 > start {
                t[k - 1] = Parser.word("in")
            }
            break
        }

        // THE COLOUR FIRST, PyMOL's order: `colour red chain A`.
        var probe = self
        probe.i = start
        if ((try? probe.matchColour()) ?? nil) != nil, probe.i < t.count {
            var objectStart = probe.i
            if t[objectStart].kind == .comma { objectStart += 1 }
            guard objectStart < t.count else { return }
            let object = Array(t[objectStart...])
            // Only when what follows IS an object and nothing else. A
            // modifier head or a stray word leaves the sentence alone, and
            // it is refused or resolved as it always was.
            let reads: Bool = {
                var p = Parser(object)
                guard p.modifierHead(afterObject: false) == nil,
                      (try? p.parseObjectPhrase()) != nil else { return false }
                return p.done
            }()
            guard reads else { return }
            let colour = Array(t[start..<probe.i])
            t.replaceSubrange(start..., with: object + [Parser.word("in")] + colour)
        }
    }

    /// The property at `at` is the end of the sentence. Decide what, if
    /// anything, joins it to the object, and make that `by`.
    private mutating func rewriteTrailingProperty(at: Int, start: Int,
                                                  words: [String]) {
        var k = at
        // THE PROPERTY IS THE WHOLE OBJECT: `colour spectrum`, `colour
        // bfactor`. This morning's fix reads the fourteen canonical names
        // here; this reads their synonyms the same way, except a word that
        // is also a NOUN (`atom`), which stays the noun.
        if k == start {
            let said = words.joined(separator: " ")
            let isNoun = Vocab.entityPhrases.contains { $0.0 == said }
                || Vocab.entitySynonyms[said] != nil
            guard ColourProperty.synonyms[said] != nil, !isNoun else { return }
            t.insert(contentsOf: [Parser.word("atoms"), Parser.word("by")],
                     at: start)
            return
        }
        // `by its B-factor`, `by the chain`, `by their element`.
        if k - 1 > start, ["its", "the", "their"].contains(t[k - 1].lower),
           k - 2 >= start, isPropertyConnector(k - 2) != nil {
            t.remove(at: k - 1)
            k -= 1
        }
        if k - 1 >= start, let width = isPropertyConnector(k - 1) {
            // A connector: `by` stays, anything else becomes it.
            let from = k - width
            guard from >= start else { return }
            t.replaceSubrange(from..<k, with: [Parser.word("by")])
            if from == start { t.insert(Parser.word("atoms"), at: start) }
            return
        }
        // BARE, after an object: `colour the protein rainbow`.
        //
        // `chain` is left out because it is a noun as often as a property —
        // `colour the first chain` must stay a sentence about a chain — and
        // nobody writes `colour the protein chain`.
        guard k > start,
              !["chain", "chains"].contains(words.joined(separator: " "))
        else { return }
        let object = Array(t[start..<k])
        var p = Parser(object)
        guard p.modifierHead(afterObject: false) == nil,
              (try? p.parseObjectPhrase()) != nil, p.done else { return }
        t.insert(Parser.word("by"), at: k)
    }

    /// The width in tokens of a word that joins an object to a colouring
    /// property and ENDS at `k`, or nil.
    private func isPropertyConnector(_ k: Int) -> Int? {
        guard k >= 0, k < t.count else { return nil }
        let w = t[k].lower
        if ["by", "in", "with", "using", "as", "per", "on", "to"].contains(w) {
            // `according to`, `based on`.
            if k >= 1 {
                let pair = t[k - 1].lower + " " + w
                if ["according to", "based on"].contains(pair) { return 2 }
            }
            return 1
        }
        return nil
    }

    /// **`show … coloured by chain` IS `show … by chain`.** The participle is
    /// how the sentence is said aloud and the grammar already has the clause
    /// it introduces, so it is dropped — and before a bare colour it becomes
    /// the `in` that colour needs.
    mutating func dropColouredParticiple() {
        guard let first = cur, first.lower == "show" else { return }
        var k = i + 2
        while k < t.count - 1 {
            if ["coloured", "colored"].contains(t[k].lower) {
                if ["by", "in"].contains(t[k + 1].lower) {
                    t.remove(at: k)
                } else {
                    var probe = self
                    probe.i = k + 1
                    if ((try? probe.matchColour()) ?? nil) != nil {
                        t[k] = Parser.word("in")
                    }
                }
            }
            k += 1
        }
    }

    /// **`hide stick` IS `hide sticks`.**
    ///
    /// `show` reads a style under any of its forty names. `hide` matched the
    /// fourteen canonical ones only, and wrote down whatever plural it was
    /// given:
    ///
    ///     show licorice    -> show atoms as sticks
    ///     hide licorice    -> hide licorice     (nothing is called 'licorice')
    ///     show stick       -> show atoms as sticks
    ///     hide stick       -> hide stick        (nothing is called 'stick')
    ///
    /// 33 of 54 style spellings were dead after `hide` and alive after
    /// `show`. Each now writes the line `hide sticks` always wrote.
    mutating func rewriteHideStyle() {
        guard let first = cur, first.lower == "hide", t.count > i + 1
        else { return }
        var at = i + 1
        if t[at].lower == "the", at + 1 < t.count { at += 1 }
        var probe = self
        probe.i = at
        guard let style = probe.matchStyle(), probe.i == t.count else { return }
        // **WHAT ALREADY WORKED IS LEFT EXACTLY AS IT WAS WRITTEN.** `hide
        // the surface` and `hide cartoons` are understood by the scene and
        // are in saved scripts as typed; `StyleFirstTests` pins the first.
        // Rewriting them would change a line a script already holds, which
        // is the round trip this file exists not to break. Only a spelling
        // that was DEAD is given the canonical name.
        let typed = t[at...].map(\.lower).joined(separator: " ")
        let understood = Vocab.stylePhrases.contains(typed)
            || (typed.hasSuffix("s")
                && Vocab.stylePhrases.contains(String(typed.dropLast())))
        if understood, !typed.contains(" ") { return }
        // ONE TOKEN, so `ball and stick` is a name and its `and` is not a
        // conjunction: `hide ball and stick` was the one style of fourteen
        // that `hide` refused outright.
        t.replaceSubrange((understood ? at : i + 1)...,
                          with: [Parser.word(style)])
    }

    /// **`hide sticks for the protein` HID EVERY STICK IN THE FIGURE.**
    ///
    /// `hide <style>` takes the style off everything; the scene has no
    /// narrower meaning for it. The parser nevertheless read a clause after
    /// it — `for the protein` as a duration, of all things — wrote the whole
    /// sentence into the script, and the scene ignored the clause. A script
    /// line that says one thing and does another is the defect R2 names, so
    /// the clause is refused, with the sentence that does what was meant.
    func refuseAScopedHideStyle(_ st: Statement) throws {
        guard st.verb == .hide, var name = st.object?.text.lowercased(),
              let clause = st.modifiers.first else { return }
        // Under any of its names: with a clause after it, `licorice` has
        // not been through `rewriteHideStyle`, which reads to the end.
        if let style = Vocab.styleSynonyms[name] { name = style }
        // The spellings the scene takes for a style: an article, a plural.
        if name.hasPrefix("the ") { name = String(name.dropFirst(4)) }
        if name.hasSuffix("s"),
           Vocab.stylePhrases.contains(String(name.dropLast())) {
            name = String(name.dropLast())
        }
        guard Vocab.stylePhrases.contains(name) else { return }
        throw GrammarError.nothingMayFollow(
            "end of statement — `hide \(name)` takes \(name) off "
            + "everything, and has no narrower form. To change one thing, "
            + "show it another way: `show <it> as <style>`",
            got: clause.canonical)
    }

    /// **`residues 72 through 80` WAS RESIDUE 72, SLICED THROUGH 80.**
    ///
    /// `through` is the plane of `slice the map through ATP`, and it is a
    /// modifier head on every verb. So `select residues 72 through 80`
    /// parsed — object `residues 72`, modifier `through 80` — wrote itself
    /// down unchanged, and selected one residue of the nine asked for. The
    /// only sentence in this file that gave a WRONG answer rather than none.
    ///
    /// Between two whole numbers `through` has one meaning.
    mutating func rewriteThroughRange() {
        var k = i + 1
        while k + 1 < t.count {
            if ["through", "thru"].contains(t[k].lower),
               t[k - 1].kind == .number, t[k + 1].kind == .number {
                t[k] = Parser.word("to")
            }
            k += 1
        }
    }

    /// **`select all the waters`.** `all` was a determiner before a bare
    /// plural and a syntax error before an article: `select all residues`
    /// worked and `select all the residues` answered *Expected end of
    /// statement, found "the"*. 114 of 162 entity spellings refused it.
    mutating func dropAllBeforeTheArticle() {
        let at = i + 1
        guard at + 1 < t.count, ["all", "every"].contains(t[at].lower)
        else { return }
        if t[at + 1].lower == "of", at + 2 < t.count,
           t[at + 2].lower == "the" {
            t.removeSubrange(at...(at + 1))
        } else if t[at + 1].lower == "the", at + 2 < t.count {
            t.remove(at: at)
        }
    }

    /// **THE NAMES A RESIDUE, AN ION AND A WATER GO BY.**
    ///
    ///     select aspartate        ok        select aspartic acid     refused
    ///     select lys72            ok        select lys 72, Lys-72    refused, dead
    ///     select the magnesium    ok        select magnesium ions    refused
    ///     select water            ok        select water molecules   refused
    ///
    /// Each right-hand column is the left-hand one said in full.
    mutating func rewriteResidueAndIonNames() {
        var k = i + 1
        while k < t.count {
            let w = t[k].lower
            // `aspartic acid`, `glutamic acids`: the acid is in the name.
            if ["aspartic", "glutamic"].contains(w), k + 1 < t.count,
               ["acid", "acids"].contains(t[k + 1].lower) {
                t.remove(at: k + 1)
            }
            // `magnesium ions`, `the zinc ion`: an element's ions are its
            // atoms. `ions` alone stays the entity it is.
            if Vocab.elementWords[w] != nil, k + 1 < t.count,
               ["ion", "ions"].contains(t[k + 1].lower) {
                t.remove(at: k + 1)
            }
            // `water molecules`, `solvent molecules`.
            if ["water", "waters", "solvent"].contains(w), k + 1 < t.count,
               ["molecule", "molecules"].contains(t[k + 1].lower) {
                t.remove(at: k + 1)
            }
            // `lys 72`, `lysine 72`: a residue name and then its number.
            // `Lys-72` arrives as ONE token and is split here.
            if let code = Vocab.residueNameWords[w], k + 1 < t.count,
               t[k + 1].kind == .number,
               let n = t[k + 1].value, n == n.rounded(), n >= 0,
               // Not a count: `5 lysines` puts the number first, and a
               // range (`lysines 40 to 60`) is not one residue.
               !(k + 2 < t.count && ["to", "-"].contains(t[k + 2].lower)),
               !w.hasSuffix("s") || w == "lys" || w == "cys" || w == "his" {
                t.replaceSubrange(k...(k + 1), with: residue(code, t[k + 1]))
                k += 4
                continue
            }
            let parts = w.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 2, let code = Vocab.residueNameWords[String(parts[0])],
               !parts[1].isEmpty, parts[1].allSatisfy(\.isNumber) {
                let digits = String(parts[1])
                let number = Token(kind: .number, raw: digits, lower: digits,
                                   value: Double(digits), unit: nil)
                t.replaceSubrange(k...k, with: residue(code, number))
                k += 4
                continue
            }
            k += 1
        }
    }

    /// `residue 72 named LYS` — the form `lys72` has always been written as.
    private func residue(_ code: String, _ number: Token) -> [Token] {
        let digits = number.value.map { String(Int($0)) } ?? number.raw
        return [
            Parser.word("residue"),
            Token(kind: .number, raw: digits, lower: digits,
                  value: Double(digits), unit: nil),
            Parser.word("named"),
            Token(kind: .word, raw: code, lower: code.lowercased(),
                  value: nil, unit: nil),
        ]
    }

    /// **`residues that are charged` IS `residues charged`.** The relative
    /// clause is how a filter is said aloud, and it was refused outright for
    /// all thirty-six flags.
    ///
    /// **WHAT IS NOT HERE, AND WHY.** The matrix also found that a flag with
    /// its noun left off — `select hydrophobic` — is read as a NAME, and 32
    /// of 36 answered *nothing in this structure is called 'charged'*. The
    /// first version of this function appended `residues`. It was taken out:
    /// `call that exposed` is a legal sentence, so `select exposed` already
    /// means something in a script that names a selection that way, and a
    /// stateless parser cannot tell the two apart. Rewriting it would change
    /// what a saved line means. The engine now PROPOSES the full form in its
    /// refusal instead (`SelectionEngine.reference`), which is GRAMMAR.md
    /// §6's rule — errors propose, never guess.
    mutating func dropRelativeClauseBeforeAFlag() {
        var k = i + 1
        while k + 2 < t.count {
            if ["that", "which", "who"].contains(t[k].lower),
               ["are", "is"].contains(t[k + 1].lower),
               Vocab.flagFilters.contains(t[k + 2].lower)
                || t[k + 2].lower == "not" {
                t.removeSubrange(k...(k + 1))
            }
            k += 1
        }
    }
}
