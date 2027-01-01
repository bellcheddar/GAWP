/// GRAMMAR.md §2 — the canonicaliser. Tier 1 input in, canonical English out.
public enum Canon {

    /// The GAWP sentences a foreign line reads as, or nil when the line
    /// is not PyMOL or ChimeraX. A recognised line GAWP has no sentence
    /// for is thrown as a refusal that names the dialect.
    public static func foreign(_ input: String) throws -> [String]? {
        try foreignReading(input)?.sentences
    }

    /// The same, with what the dialect had to say about how it read the
    /// line. **THE NOTES WERE READ BY THE COMMAND BAR AND BY NOTHING
    /// ELSE**, 2027-01-01: a `.pml` line in a script file came through
    /// `foreign` above, which returned the sentences and let the notes
    /// fall — so "PyMOL's cutoff of 3.2 Å is not carried over" was said
    /// to a person typing and not to a person running the same line.
    static func foreignReading(_ input: String) throws -> ForeignReading? {
        do {
            guard let reading = try ForeignCommand.read(input) else {
                return nil
            }
            guard !reading.sentences.isEmpty else {
                throw GrammarError.refusedWithAdvice(
                    input,
                    because: "that is \(reading.dialect), and there is "
                        + "nothing for GAWP to do:",
                    instead: reading.notes.joined(separator: " "))
            }
            return reading
        } catch let r as ForeignLineRefused {
            throw GrammarError.refusedWithAdvice(
                r.line, because: "that is \(r.dialect), and \(r.why)",
                instead: "")
        }
    }

    /// Every statement a line means: one for GAWP's own sentences, one
    /// or several for another viewer's command.
    public static func parseAll(_ input: String) throws -> [Statement] {
        if let reading = try foreignReading(input) {
            var all = try reading.sentences.map { try Parser.statement($0) }
            // On the first: the notes are about the line, and the line's
            // first statement is where a reader meets it.
            if !all.isEmpty {
                all[0].supplied.append(contentsOf: reading.notes)
            }
            return all
        }
        return [try parse(input)]
    }

    /// Parse a single statement to its AST.
    public static func parse(_ input: String) throws -> Statement {
        // **ANOTHER VIEWER'S LINE IS READ BEFORE ENGLISH IS TRIED.**
        // `Dialects/ForeignCommand.swift`. A line that is PyMOL or
        // ChimeraX comes back as GAWP text; one that is neither comes
        // back nil and costs a table lookup.
        if let reading = try foreignReading(input) {
            let sentences = reading.sentences
            guard sentences.count == 1 else {
                if sentences.count == 2 {
                    throw GrammarError.meansTwoStatements(
                        input, first: sentences[0], second: sentences[1])
                }
                throw GrammarError.refusedWithAdvice(
                    input,
                    because: "that is \(sentences.count) statements in "
                        + "GAWP, and a line is one.",
                    instead: "Write: "
                        + sentences.joined(separator: " / "))
            }
            var st = try Parser.statement(sentences[0])
            st.supplied.append(contentsOf: reading.notes)
            return st
        }
        // **`find X` IS A MEASUREMENT OR A SELECTION, AND THE PARSER
        // DECIDES WHICH.**
        //
        // `find` was already in the `show me` drop list beside `show`,
        // `display` and `draw`, and was not a verb — so `find polar
        // contacts to the ligand` answered *"find" is not one of the 27
        // verbs*. It cannot simply map to one verb: the corpus asks for
        // `find hydrogen bonds`, `find polar contacts` and `find clashes`,
        // which are measurements, and a user types `find the ligand`, which
        // is a selection. One word, two verbs.
        //
        // **A PARSE CANNOT DECIDE THIS, AND I TRIED IT FIRST.** `measure
        // the ligand` PARSES — the grammar takes any object and the kind
        // check lives in `MeasureDispatch` — so "try measure, fall back to
        // select" sent `find the ligand` to `measure the ligand`, a
        // statement that parses and then refuses at execution. Reversing it
        // is no better: `select clashes` and `select interactions with the
        // ligand` both parse, as literal NAMES. Neither verb refuses enough
        // to be a discriminator.
        //
        // So it is the list after all — but the RIGHT list, the one the
        // grammar already publishes to the translator, to autocomplete and
        // to the decoding mask. It was missing the eight PLIP kinds when I
        // reached for it, which is why a list looked like the wrong answer;
        // completing it was the fix, and this is now its fourth consumer
        // rather than a fifth vocabulary.
        let words = input.split(separator: " ", maxSplits: 1)
        if words.count == 2, words[0].lowercased() == "find" {
            let rest = String(words[1])
            // `find the crystal contacts`: `contacts` is a measurement
            // kind, and these are not that — they are the copies the
            // lattice puts beside this one, which is `select the crystal
            // contacts`' reading too.
            if ["the crystal contacts", "crystal contacts",
                "the crystal packing contacts"]
                .contains(rest.lowercased()) {
                return try parse("show the symmetry mates")
            }
            // `find H-bonds for the ligand and show the atoms involved`:
            // the measurement draws its bonds, and the atoms at their ends
            // are the ones it reports, so the second half asks for what
            // the first already gives. As ChimeraX's `hbonds :ATP reveal
            // true` is read.
            var found = rest
            for tail in [" and show the atoms involved", " and show them",
                         " and reveal the atoms involved"]
            where found.lowercased().hasSuffix(tail) {
                found = String(found.dropLast(tail.count))
            }
            for lead in ["the h-bonds ", "h-bonds ", "the hbonds ", "hbonds ",
                         "the hydrogen bonds ", "hydrogen bonds "]
            where found.lowercased().hasPrefix(lead) {
                let after = found.dropFirst(lead.count)
                for prep in ["for ", "of ", "to ", "involving "]
                where after.lowercased().hasPrefix(prep) {
                    return try parse("measure hydrogen bonds to "
                                     + after.dropFirst(prep.count))
                }
            }
            let hay = " \(rest.lowercased()) "
            let measures = Vocab.measureKinds.contains { kind in
                hay.contains(" \(kind) ") || hay.contains(" \(kind)")
                    && hay.hasSuffix("\(kind) ")
            }
            return try parse("\(measures ? "measure" : "select") \(rest)")
        }
        let first = try Parser.statement(input)
        // **A TWO-SIDED MEASUREMENT WITH NO SIDES AT ALL MEASURES WITHIN
        // EVERYTHING** — Marc's `default-not-refusal` ruling in its plainest
        // form: *"Unless an object is specified shouldn't it default to
        // everything?"*
        //
        // `find clashes` is the corpus sentence, and `measure clashes`
        // reached the dispatch's catch-all. The within-one form is the
        // refusal's own suggestion — *`measure <noun> in X` measures within
        // one, for clashes, contacts and hydrogen bonds* — and it works:
        // `measure clashes in atoms` draws 54 on 1ATP, van der Waals
        // overlap > 0.4 Å, excluding bonded, 1-3 and hydrogen.
        //
        // Re-parsed rather than assembled, so the filter is built by the
        // grammar and the canonical form is whatever the grammar says it
        // is. Appending makes the sentence non-bare, so this cannot recur.
        if first.verb == .measure,
           twoSidedMeasure(first.object?.text),
           let noun = first.object?.text,
           first.render() == "measure \(noun)" {
            var filled = try parse("\(input) in atoms")
            filled.supplied.append("no selection was named, so \(noun) were "
                                   + "measured within the whole structure")
            return filled
        }
        return try finish(first, input: input)
    }

    /// Everything `parse` does after the statement exists.
    ///
    /// Split out when `find` needed to try two verbs: the rewrites below
    /// are not optional extras, and a second entry point that skipped them
    /// would be the two-consumer defect this file's own comments keep
    /// recording. One body, both routes.
    private static func finish(_ parsed: Statement,
                               input: String) throws -> Statement {
        var st = parsed
        // **`fetch the electron density` IS NOT A FILENAME.**
        //
        // Marc, 2026-12-12: *"All show synonyms should work ('display',
        // 'fetch', 'add', 'draw')."* `fetch` is a spelling of `load`,
        // which is right for `fetch 1atp` and wrong for a map: the map
        // is not a file on disk, it is a thing GAWP goes and gets, and
        // `show the map` is the sentence that gets it. The CLI answered
        // "the map NOT FOUND"; the app silently did nothing.
        //
        // **HERE, because here is the only place every path shares.** I
        // fixed this twice before this — once in the CLI's loader, once
        // in the app's `submit` — and both times the other half of the
        // app still had the bug, because opening a `.gawp` file does not
        // go through `submit` and never touched either. Three consumers
        // and two fixes is the defect this repository keeps finding in
        // itself. A statement that should not exist is best deleted
        // where statements are made.
        if st.verb == .load, let o = st.object,
           o.text == "the map" || o.text == "the difference map" {
            // **THE VERB IS CHANGED, NOT THE STATEMENT REBUILT.**
            //
            // This re-parsed a literal `"show the map"`, which threw away
            // every modifier the sentence carried: `load the density for
            // 1atp` canonicalised to `show the map` and **the structure the
            // user named was silently dropped**. `show the density for
            // 1atp` kept it, so the two spellings of one request disagreed
            // about whether the accession mattered.
            //
            // Only the verb was ever wrong here, so only the verb is
            // touched. A rebuild from a string cannot preserve what it does
            // not mention, and there is no list of modifiers to keep in
            // step — which is the failure this file's own comment three
            // lines up is about.
            st.verb = .show
        }
        // **A `by` THAT WILL DECIDE A COLOUR MUST NAME A COLOURING.**
        //
        // `colour the protein by bananas` parsed, canonicalised unchanged,
        // was written into the script, and coloured nothing — the figure
        // came out in whatever the load default had chosen with nothing
        // said about the line at all.
        //
        // HERE, for the reason the rewrite above is here: this is the only
        // place every path shares. The CLI, the app's `submit`, and opening
        // a `.gawp` file are three consumers, and the comment above records
        // what fixing two of them cost last time.
        //
        // The test is NOT the verb. `colour` always colours; `show` colours
        // too (`show the protein by b-factor as cartoon` is §4's own form)
        // EXCEPT when the object carries a count, which makes the `by` a
        // ranking — §12.3's `show the top 5 predictions by ipTM as cartoon`,
        // still sayable after Marc's `props: build-four-drop-two` ruling
        // took ipTM out of the colouring list. Closing the slot by verb
        // alone would refuse that sentence.
        // **A DEFAULT WITH A NOTE, NEVER A REFUSAL.** Marc's ruling of
        // 2026-12-18, `default-not-refusal`. Supplied HERE rather than in
        // the renderer, which is the whole point: the canonical form has to
        // carry the default or the script stops being the state, and
        // `ViewStatements` already proved what the alternative looks like —
        // a bare `look at` hits `guard let object … else { continue }` and
        // a bare `turn` hits the same thing for its axis, so both
        // canonicalised to themselves and moved no camera at all.
        //
        // The axis is `y` because that is the turntable every viewer in the
        // field spins about, and the object is `atoms` because that is what
        // `look at everything` already canonicalises to — neither invents a
        // spelling this grammar did not have.
        if st.verb == .turn,
           !st.modifiers.contains(where: { $0.kind == .aboutAxis }) {
            st.modifiers.append(Modifier(kind: .aboutAxis,
                                         canonical: "about y",
                                         operands: ["y"]))
            st.supplied.append("no axis was named, so y was used")
        }
        if st.verb == .lookAt, st.object == nil,
           !st.modifiers.contains(where: { $0.kind == .alongAxis }) {
            st.object = .noun(NounPhrase(entity: .atoms))
            st.supplied.append("nothing was named to look at, so the whole "
                               + "structure was framed")
        }

        // **THE TWO DEFAULTS WHOSE NOTE NEEDS THE WORDS THE USER TYPED.**
        //
        // Both rewrite in the parser, where only tokens exist, so the note
        // is added here — and the note is not decoration. The
        // `default-not-refusal` ruling has three parts, and the third is
        // that the user is TOLD, so a wrong assumption is correctable
        // rather than invisible. Checking `input` is what distinguishes a
        // default from a sentence that said the canonical thing outright:
        // someone who typed `at a biological interface` is not guessing and
        // must not be told they were.
        let said = input.lowercased()
        // **THE ZOOM STEP IS A SUPPLIED DEFAULT AND SAYS SO.** Marc's
        // ruling of 2026-12-17 is that a default beats a refusal *"with a
        // note telling the user"*, and a factor the user did not type is
        // exactly that: they said "in", the script says 0.8.
        let zoomWords = ["zoom in", "zoom out", "zoom closer", "zoom nearer",
                         "zoom further", "zoom farther", "zoom back",
                         "zoom away"]
        if zoomWords.contains(where: { said.hasPrefix($0) }),
           st.modifiers.contains(where: { $0.kind == .byFactor }) {
            let direction = said.contains("out") || said.contains("further")
                || said.contains("farther") || said.contains("back")
                || said.contains("away") ? "further away" : "closer"
            // **A TENTH OR A FIFTH, AND THE NOTE SAYS WHICH.** Marc's
            // ruling makes `a bit` a smaller definite factor, so a note
            // that said "a fifth" for both would misreport the figure the
            // user is looking at.
            let softened = ["a bit", "a little", "a touch", "slightly"]
                .contains { said.hasSuffix($0) }
            let size = softened ? "a tenth" : "a fifth"
            st.supplied.append("no distance was given, so the camera moved "
                               + "\(size) \(direction)")
        }
        // **THE TRANSPARENCY SETTING SUPPLIES TWO THINGS AND REPORTS BOTH.**
        // The object, because the user named none, and the scale when they
        // wrote PyMOL's 0–1 rather than a percentage. Marc's ruling asks for
        // the first by name; the second is a reading of what they typed and
        // a reader of the script sees 50% where they wrote 0.5.
        //
        // **AND THE OBJECT NOTE ONLY FIRES WHEN THE OBJECT WAS DEFAULTED**,
        // which is the same correction the decoration note below already
        // carries: keyed on the noun the rewrite produced, so `set cartoon
        // transparency to 0.5` — where PyMOL's own setting NAMES the
        // representation — reports only the scale.
        if said.contains("transparency"),
           st.modifiers.contains(where: { $0.kind == .transparency }) {
            // The object note is the one that depends on the object.
            if st.object?.text == "atoms" {
                st.supplied.append("no object was named, so every atom shown "
                                   + "was made transparent")
            }
            // **THE SCALE NOTE DOES NOT.** `0.5` was rescaled to 50% whether
            // or not the representation was named, and a reader of the
            // script sees 50% where the author wrote 0.5 either way.
            let number = said.split(separator: " ").last.map(String.init) ?? ""
            if let v = Double(number), v > 0, v <= 1 {
                st.supplied.append("\(number) was read as a fraction, so the "
                                   + "figure says \(Int(v * 100))%")
            }
        }
        // **A DECORATION SWITCHED ON WITH NO OBJECT.** `add shadows` and
        // `turn on shadows` name a pass and not a thing to draw it on, which
        // is why the log of 2026-11-27 refused them: *show WHAT with
        // shadows?* Marc's ruling of 2026-12-16 answers it — default to
        // everything and SAY SO — and this is the saying so. Without the
        // note the default is a guess the user never sees; with it the
        // script records both what was done and that nobody asked for it to
        // be done to everything.
        //
        // Keyed on the opening the rewrite consumed rather than the noun, so
        // `show the surface with shadows` — where the object IS named —
        // gets no note.
        if ["add ", "turn on "].contains(where: { said.hasPrefix($0) }),
           st.modifiers.contains(where: { $0.kind == .withDecoration }) {
            st.supplied.append("no object was named, so the decoration was "
                               + "applied to everything shown")
        }
        // **A PROPERTY NAMED WITH `show` IS A COLOURING, 2026-12-20.**
        // `show b-factor` reported *nothing in this structure is called
        // 'b-factor'* while `colour by b-factor` had always worked. Keyed on
        // the OPENING the author used, so an actual `colour by …` gets no
        // note, and on the verb having become a colouring — the rewrite is
        // the only way those two facts hold at once.
        if ["show ", "display ", "draw ", "render "]
            .contains(where: { said.hasPrefix($0) }),
           st.verb == .colour,
           st.modifiers.contains(where: { $0.kind == .byProperty }) {
            st.supplied.append("a property is a per-atom number rather than "
                               + "something to draw, so it was read as a "
                               + "colouring of every atom")
        }
        if said.contains("at the interface") {
            st.supplied.append("the interface was not qualified, so the "
                               + "biological assembly was used — say `at a "
                               + "crystal contact` for the lattice")
        }
        // `store the current view` names no view, so one was named — and
        // the line says which, because the next sentence needs the name.
        if st.verb == .save, st.render() == "save the view as stored",
           !said.contains("stored") {
            st.supplied.append("no name was given, so the view is called "
                               + "`stored` — `use the stored view` returns "
                               + "to it")
        }
        if st.verb == .show,
           st.modifiers.contains(where: {
               $0.kind == .withDecoration && $0.canonical.contains("2 Å carve")
           }),
           !said.contains("carve"), !said.contains("2 ") {
            st.supplied.append("no distance was given, so the map is carved "
                               + "2 Å around it — say `within 4 Å of …` for "
                               + "more of it")
        }
        // `make the ligand sticks thicker`: no number was said, and the
        // figure has one radius whoever's sticks were named.
        if st.verb == .show, let m = st.modifiers.first,
           let (size, _) = FigureSize.read(m),
           let word = said.split(separator: " ").last.map(String.init),
           let r = size.from(word: word) {
            st.supplied.append("no number was said, so `\(word)` was read as "
                + "\(Parser.oneDecimal2(r))\(size.unit) against the usual "
                + "\(Parser.oneDecimal2(size.usual)), for every "
                + "\(size.noun) in the figure — say a number to choose: "
                + "`show atoms with \(size.name) \(size.example)`")
        }
        // “Without fitting”: the comparison reports that number too.
        if st.verb == .compare,
           said.contains("without fitting")
            || said.contains("without superposition") {
            st.supplied.append("a comparison reports two numbers: the RMSD "
                               + "after the best superposition, and the "
                               + "one as loaded — which is the one without "
                               + "fitting")
        }
        // “Polar contacts”, which `Parser` reads as hydrogen bonds.
        if st.verb == .measure, said.contains("polar contact")
            || said.contains("polar interaction"),
           st.verb == .measure,
           st.object?.text.lowercased().contains("hydrogen bond") == true {
            st.supplied.append("polar contacts are PyMOL's name for the "
                               + "hydrogen bonds it finds without "
                               + "hydrogens; GAWP measures hydrogen bonds, "
                               + "and the line below says by what rule")
        }
        // `apply the pretty preset`: PyMOL's look, and the same note the
        // command gets from `PyMOLDialect`.
        if st.verb == .use, st.render() == "use the press style",
           said.hasSuffix(" preset") {
            st.supplied.append("a preset is another viewer's look; GAWP's "
                               + "nearest is its press style — the others "
                               + "are cut, elora, ink and wash")
        }
        if st.verb == .show, st.render() == "show the pocket as sticks",
           said.hasSuffix(" preset") {
            st.supplied.append("a preset is another viewer's look; GAWP's "
                               + "nearest to `ligand sites` is the pocket — "
                               + "the residues within 5 Å of the ligand — "
                               + "as sticks. The ligand itself is `show "
                               + "the ligand as sticks`")
        }
        if st.verb == .use,
           Parser.asksForANiceLook(said.split(separator: " ")
                                       .map(String.init)) {
            st.supplied.append("no look was named, so the press style was "
                               + "used — the others are cut, elora, ink and "
                               + "wash: `use the ink style`")
        }
        if said.contains("publication quality")
            || said.contains("publication-quality")
            || said.contains("publication ready") {
            st.supplied.append("`publication quality` names no size, so the "
                               + "Nature single-column preset was used")
        }

        // **THE SECOND SIDE OF A TWO-SIDED MEASUREMENT DEFAULTS TO
        // EVERYTHING ELSE — Marc's `default-not-refusal` ruling, applied to
        // the sentence he asked for by name.**
        //
        // `Measure.swift`'s own comment quotes the request that added the
        // PLIP kinds, 2026-12-12: *"displays all PLIP interactions with the
        // ligand."* **That sentence did not work.** It reached
        // `MeasureDispatch.refusal` and printed *NOT MEASURED: GAWP could
        // not resolve two selections* — the catch-all whose doc comment
        // already records blaming a user's phrasing when the phrasing was
        // perfect. The capability was complete all along: `measure
        // interactions between the ligand and the protein` draws 38 lines
        // with the PLIP criteria per kind.
        //
        // So the gap was between what was asked for and what shipped, and
        // one side of the measurement is what was missing. It defaults to
        // the COMPLEMENT rather than to `atoms`, because `between the
        // ligand and atoms` would count the ligand's own internal bonds:
        // measured on 1ATP, the complement gives 49 interactions against 38
        // for `the protein`, and the extra eleven are the waters and the
        // metal — which is exactly what "interactions with the ligand"
        // means to the person who typed it.
        //
        // **WHAT MAKES THE DEFAULT SAFE IS THAT THE CANONICAL FORM RECORDS
        // IT**, per the ruling: the line is written back as `between X and
        // atoms not in X`, so the figure replays and a reader of the script
        // sees both sides. A default that left the canonical form one-sided
        // would be the silently dropped statement of 2026-12-17 again.
        if st.verb == .measure,
           !st.modifiers.contains(where: { $0.kind == .betweenAnd }),
           Self.twoSidedMeasure(st.object?.text) {
            // `to X` is a target. `with X` parses as a DECORATION, because
            // the decoration clause takes any name — which is why
            // `Vocab.decorations` is public in the first place: its own
            // comment says the executor must tell an unrecognised `with`
            // clause from a recognised one. Here that same set tells a
            // decoration from the thing being measured against.
            let target = st.modifiers.first { m in
                m.kind == .toTarget
                    || (m.kind == .withDecoration
                        && !(m.operands.first.map {
                            Vocab.decorations.contains($0.lowercased())
                        } ?? true))
            }
            if let m = target, let side = m.operands.first {
                st.modifiers.removeAll { $0.kind == m.kind
                                          && $0.operands == m.operands }
                st.modifiers.append(
                    Modifier(kind: .betweenAnd,
                             canonical: "between \(side) and atoms not in \(side)",
                             operands: [side, "atoms not in \(side)"]))
                st.supplied.append("only one side was named, so \(side) was "
                                   + "measured against everything else")
            }
        }

        let willColour: Bool
        switch st.verb {
        case .colour: willColour = true
        case .show:   willColour = st.object?.nounCount == nil
        default:      willColour = false
        }
        if willColour,
           let m = st.modifiers.first(where: { $0.kind == .byProperty }),
           let said = m.operands.first,
           // `sharpen the map by -50 Å²` carries a signed quantity in this
           // same modifier kind, so a number is never a property name.
           Double(said.replacingOccurrences(of: "-", with: "")) == nil,
           ColourProperty.canonical(said) == nil {
            throw GrammarError.notAColouring(st.render(), said: said)
        }
        return st
    }

    /// Canonicalise a single statement. Idempotent: `canon(canon(x)) == canon(x)`.
    public static func statement(_ input: String,
                                 locale: ScriptLocale = .enGB) throws -> String {
        try parse(input).render(locale: locale)
    }

    /// **THE MEASUREMENTS THAT NEED TWO SELECTIONS**, as the dispatch's own
    /// refusal puts it. Matched on a substring, the way
    /// `MeasureDispatch.kind(for:)` matches, so the plural, the article and
    /// `polar contacts` all land.
    ///
    /// The three that are NOT here are the point measurements: a distance,
    /// an angle and a dihedral are between named ATOMS, not between
    /// selections, so defaulting the far side of one would be inventing
    /// coordinates rather than widening a scope. And the one-sided kinds —
    /// a radius of gyration, a centre of mass — need no second side at all.
    /// **A MEASURE THAT NEEDS NO OPERANDS AT ALL.**
    ///
    /// `twoSidedMeasure` names the kinds that take two selections, and
    /// correctly says NO to these: a radius of gyration is one number about
    /// one set of atoms. But "not two-sided" was then read as "not routable",
    /// and `show the radius of gyration` fell through to the noun-phrase
    /// parse — which split it at `of` and canonicalised the tail as an
    /// object, giving **`show the radius of THE gyration`**, a phrase about
    /// a thing called "gyration".
    ///
    /// These two are the only kinds in `Vocab.measureKinds` that stand alone:
    /// `distance`, `angle`, `dihedral` and `rmsd` are not two-sided either,
    /// but they need operands, and `show the distance` is rightly refused
    /// rather than answered about nothing.
    public static func wholeStructureMeasure(_ noun: String?) -> Bool {
        guard let k = noun?.lowercased() else { return false }
        return ["radius of gyration", "centre of mass", "center of mass"]
            .contains { k.contains($0) }
    }

    static func twoSidedMeasure(_ noun: String?) -> Bool {
        guard let k = noun?.lowercased() else { return false }
        for needle in ["distance", "angle", "dihedral", "rmsd",
                       "radius of gyration", "centre of mass",
                       "center of mass"] where k.contains(needle) {
            return false
        }
        return ["hydrogen bond", "contact", "clash", "interaction",
                "salt bridge", "hydrophobic", "metal", "halogen",
                "water bridge", "stacking", "cation", "buried area"]
            .contains { k.contains($0) }
    }

}
