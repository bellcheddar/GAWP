// VerblessShorthandTests.swift — the sentences whose only missing word was the verb.
import Testing
@testable import GAWPGrammar

/// **THREE SHORTHANDS A DECADE OF PyMOL USERS TYPE.**
///
/// `white background`, `rainbow` and `set the transparency to 0.5` all named
/// things GAWP could already do, and all answered *"white"/"rainbow"/… is not
/// one of the 27 verbs*. The noun was reachable, the colouring was reachable,
/// the transparency clause was reachable — only the verb between them was
/// missing.
///
/// Each rewrites to the form that already worked, so the script records ONE
/// spelling whichever was typed.
@Suite("shorthand with no verb")
struct VerblessShorthandTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    // MARK: the background, in either order

    @Test("a background and a colour, in either order", arguments: [
        "white background", "background white", "bg white", "white bg",
        "bg_color white", "bgcolor white", "set the background to white",
        "make the background white", "colour the background white",
    ])
    func background(_ said: String) throws {
        let got = try render(said)
        #expect(got == "colour the background in white", "\(said) → \(got)")
    }

    /// A two-word colour survives, which is why the rule scans from the ends
    /// rather than by position.
    @Test("a two-word colour survives", arguments: [
        ("light blue background", "colour the background in light blue"),
        ("deep red background", "colour the background in deep red"),
        ("bg_color light blue", "colour the background in light blue"),
    ])
    func twoWordColour(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **`by` IS PASSED THROUGH, NOT REPLACED.** `bg_color by chain` is a
    /// colouring the grammar already has, and inserting `in` would have made
    /// it `in by chain`.
    @Test("a property colouring of the background still works")
    func backgroundByProperty() throws {
        let got = try render("bg_color by chain")
        #expect(got == "colour the background by chain", "\(got)")
    }

    /// **NOTHING IS SUPPLIED HERE, SO NOTHING IS REPORTED.** Both words are
    /// present and only the verb between them is missing; Marc's
    /// `default-not-refusal` ruling is about choosing something the user did
    /// not say, and here nothing is chosen.
    @Test("the background shorthand supplies nothing")
    func backgroundSuppliesNothing() throws {
        let st = try Canon.parse("white background")
        #expect(st.supplied.isEmpty,
                "nothing was chosen, so nothing should be reported: \(st.supplied)")
    }

    // MARK: a bare colour property

    @Test("a bare property name is a colouring", arguments: [
        ("rainbow", "colour atoms by rainbow"),
        ("b-factor", "colour atoms by B-factor"),
        ("hydrophobicity", "colour atoms by hydrophobicity"),
        ("secondary structure", "colour atoms by secondary structure"),
    ])
    func bareProperty(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **ONLY WHEN IT IS THE WHOLE STATEMENT.** `rainbow the protein` is not
    /// English, and a word that merely BEGINS a longer sentence is left to
    /// the grammar — the test is length, not prefix.
    ///
    /// **`rainbow the protein` LEFT THIS LIST ON 2026-12-29.** It is not
    /// English and it is ChimeraX: `rainbow` is that viewer's command, the
    /// documentation corpus has it, and `OtherViewersWordsTests` asserts
    /// what it becomes. The claim here is about THIS rule and still holds
    /// for it — the bare-property rule does not fire on a prefix — which
    /// `b-factor the ligand` shows, and a second property word beside it.
    @Test("a property word that starts a longer sentence is untouched",
          arguments: ["hydrophobicity the protein", "b-factor the ligand"])
    func notAPrefix(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    // MARK: PyMOL's transparency setting

    /// Both spellings of a half-transparent figure. PyMOL's setting runs 0–1
    /// and GAWP's clause is a percentage, so a value at or below 1 is read as
    /// a fraction — `0.5` and `50` mean the same thing to the person typing
    /// them.
    @Test("the setting takes either scale", arguments: [
        ("set the transparency to 0.5", "show atoms, 50% transparent"),
        ("set the transparency to 50", "show atoms, 50% transparent"),
        ("set transparency to 0.25", "show atoms, 25% transparent"),
        ("make the transparency 0.5", "show atoms, 50% transparent"),
        ("set the transparency to 0", "show atoms, 0% transparent"),
    ])
    func theSetting(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **PyMOL SETS THESE PER REPRESENTATION**, and the names are its own:
    /// `cartoon_transparency`, `sphere_transparency`, `stick_transparency`,
    /// and bare `transparency` for the surface. The target spelling already
    /// existed for every one of these words — `show the cartoon, 50%
    /// transparent` parses today — so only the setting's own phrasing was
    /// missing.
    ///
    /// Measured on 1ATP: `set cartoon transparency to 0.5` changes 19.27% of
    /// the pixels against the opaque cartoon, and is **byte-identical** to
    /// `show the cartoon, 50% transparent`.
    @Test("the setting names its representation", arguments: [
        ("set cartoon transparency to 0.5", "show the cartoon, 50% transparent"),
        ("set surface transparency to 0.3", "show the surface, 30% transparent"),
        ("set sphere transparency to 50%", "show the spheres, 50% transparent"),
        ("set stick transparency to 0.25", "show the sticks, 25% transparent"),
        ("set ribbon transparency to 0.5", "show the ribbon, 50% transparent"),
        ("set cartoon transparency to 2", "show the cartoon, 2% transparent"),
    ])
    func theSettingPerStyle(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **A NAMED OBJECT IS NOT A DEFAULTED ONE**, so it gets no OBJECT note
    /// — but it still gets the SCALE note, because `0.5` was rescaled either
    /// way and a reader of the script sees 50% where the author wrote 0.5.
    ///
    /// Both of those were wrong when first written. The object note fired on
    /// `said.contains("transparency")` alone and so claimed nothing was named
    /// when PyMOL's own setting names it; the fix is the one the decoration
    /// note three lines below already carried, keyed on the noun the rewrite
    /// produced. Suppressing it then took the scale note with it, since both
    /// lived in one branch. They are separate conditions now because they
    /// answer separate questions.
    ///
    /// **The reading that sent me wrong was a stale release binary** — it
    /// predated the rule, so the sentence did not parse and reported zero
    /// notes, which I took for the right answer and wrote down as measured.
    @Test("naming the representation supplies nothing")
    func namedStyleSuppliesNothing() throws {
        let named = try Canon.parse("set cartoon transparency to 0.5")
        #expect(!named.supplied.contains { $0.contains("no object was named") },
                "the object was named, so nothing should be supplied: \(named.supplied)")
        // The scale note still belongs here: 0.5 was rescaled.
        #expect(named.supplied.contains { $0.contains("read as a fraction") },
                "the scale reading is not reported: \(named.supplied)")
    }

    /// **THE CONTROL.** `set` is a synonym for `colour`, and these two
    /// sentences are why the rule has to find the word `transparency`
    /// immediately after the style name rather than claiming every `set`.
    @Test("set still colours", arguments: [
        ("set the cartoon to red", "colour the cartoon in red"),
        ("set the background to white", "colour the background in white"),
    ])
    func setStillColours(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **AND IT SAYS WHAT IT CHOSE.** Two things are supplied — the object,
    /// because the user named none, and the scale when they wrote 0–1 — and
    /// Marc's ruling asks for the first by name.
    @Test("the setting reports both supplied values")
    func theSettingsNotes() throws {
        let fraction = try Canon.parse("set the transparency to 0.5")
        #expect(fraction.supplied.contains { $0.contains("no object was named") },
                "the object default is not reported: \(fraction.supplied)")
        #expect(fraction.supplied.contains { $0.contains("read as a fraction") },
                "the scale reading is not reported: \(fraction.supplied)")
        // A percentage was written outright, so only the object was supplied.
        let percent = try Canon.parse("set the transparency to 50")
        #expect(percent.supplied.contains { $0.contains("no object was named") },
                "the object default is not reported: \(percent.supplied)")
        #expect(!percent.supplied.contains { $0.contains("read as a fraction") },
                "nothing was rescaled, so nothing should say so: \(percent.supplied)")
    }

    /// `make X N% transparent` needed its verb changed and nothing else —
    /// the `make` rule's complement scan knew only a style and a colour.
    @Test("make something transparent", arguments: [
        ("make the surface 50% transparent", "show the surface, 50% transparent"),
        ("make the protein 30% transparent", "show the protein, 30% transparent"),
    ])
    func makeTransparent(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **AN OBJECT IS REQUIRED FOR THE `make` SPELLING.** `make 50%
    /// transparent` names nothing, and `show atoms` there would be a figure
    /// nobody asked for — unlike the `set` spelling, which is PyMOL's global
    /// setting and means exactly that.
    @Test("make with no object is refused")
    func makeNeedsAnObject() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("make 50% transparent")
        }
    }

    // MARK: the sentences these rules must not touch

    @Test("the neighbouring sentences are unchanged", arguments: [
        "colour the protein in blue", "colour atoms by chain",
        "show the surface, 50% transparent", "show atoms as surface",
        "colour the background in white", "show the protein as cartoon",
    ])
    func controls(_ said: String) throws {
        let got = try render(said)
        #expect(got == said, "\(said) → \(got)")
    }

    @Test("make's other complements still work", arguments: [
        ("make a surface", "show atoms as surface"),
        ("make the protein blue", "colour the protein in blue"),
        ("give me the ligand as sticks", "show the ligand as sticks"),
    ])
    func makeControls(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    // MARK: a question is a measurement — 2026-12-19

    /// **`what is the distance between A and B` IS THE MEASUREMENT.**
    ///
    /// `how many residues are there` has been `count residues` since
    /// `rewriteHowMany` was written; this is the same shape with the other
    /// question word, and it came back *"what" is not one of the 27 verbs*.
    /// A person asking a figure for a number phrases it as a question.
    @Test("a question about a measurement is the measurement", arguments: [
        ("what is the distance between residue 45 and residue 184",
         "measure the distance between residue 45 and residue 184"),
        ("what's the distance between the ligand and the protein",
         "measure the distance between the ligand and the protein"),
        ("whats the distance between the ligand and the protein",
         "measure the distance between the ligand and the protein"),
        ("what is the radius of gyration", "measure the radius of gyration"),
    ])
    func aQuestionIsAMeasurement(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **ONLY IN FRONT OF A MEASUREMENT.** `what is the ligand` is not one,
    /// and a guess would answer a question nobody asked — the refusal reaches
    /// the on-device model, which can ask what was meant.
    @Test("a question about anything else is refused", arguments: [
        "what is the ligand", "what is the protein as cartoon",
        "what is blue",
    ])
    func otherQuestionsRefused(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    /// **`generate a surface FOR the protein` HANDS OVER TO `show`.** The
    /// complement scan looks for a style at the END of the statement, and
    /// there is an object after it here — so this fell through to
    /// *"generate" is not one of the 27 verbs* while `generate a surface`
    /// worked. `show a surface for the protein` already meant the right
    /// thing; only the verb needed changing.
    @Test("a surface made FOR something", arguments: [
        ("generate a surface for the protein", "show the protein as surface"),
        ("make a surface for the protein", "show the protein as surface"),
        ("create a surface for the ligand", "show the ligand as surface"),
    ])
    func aSurfaceForSomething(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }
}
