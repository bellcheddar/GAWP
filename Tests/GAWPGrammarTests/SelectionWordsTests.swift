import Testing
@testable import GAWPGrammar

/// **"THE SELECTION" IS NOT A NOUN IN THIS LANGUAGE, AND IT IS HOW PEOPLE
/// REFER TO WHAT THEY JUST SELECTED.**
///
/// GAWP says `that` and `those` — §5.3's pronouns are the way to name the
/// last selection. Three corpus sentences failed on that one missing word,
/// and `reset the selection` failed worst: `reset` maps to `look at`, so it
/// became `look at the selection` and was refused with *nothing in this
/// structure is called 'the selection'* — a true sentence about the wrong
/// problem.
@Suite("the words people use for a selection")
struct SelectionWordsTests {
    func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// **`clear the selection` IS `select nothing`**, which `deselect` has
    /// meant all along — another capability reachable by one spelling and
    /// not the obvious one.
    ///
    /// Measured on 1ATP: after `clear the selection`, `show it as spheres`
    /// draws NOTHING, where without it the same line draws the ligand. The
    /// pronoun is what proves the selection was emptied rather than merely
    /// parsed.
    @Test("clearing a selection empties it", arguments: [
        "clear the selection", "clear selection", "unselect", "deselect",
        "reset the selection", "reset selection",
    ])
    func clearingEmpties(_ said: String) throws {
        let got = try render(said)
        #expect(got == "select nothing", "\(said) → \(got)")
    }

    /// **`reset` HAD TO BE CLAIMED RATHER THAN LEFT.** Once "the selection"
    /// became `that`, `reset the selection` read `look at that` — FRAME the
    /// selection, when it plainly means empty it. That turned an honest
    /// refusal into a plausible wrong answer, the one outcome worse than the
    /// refusal. The object is what decides, so the camera keeps its own
    /// meaning.
    @Test("reset still means the camera everywhere else", arguments: [
        ("reset the view", "look at atoms"),
        ("reset", "look at atoms"),
    ])
    func resetKeepsTheCamera(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **THE PRONOUN PARITY.** The verb is registered as the two-word forms
    /// `call that` and `call those`, so `call it the site` answered *"call"
    /// is not one of the 27 verbs* while `call that the site` parsed. All
    /// four words are in `Vocab.pronouns`; only two reached this verb.
    @Test("every way of saying it binds the name", arguments: [
        "name the selection site", "call the selection the site",
        "call it the site", "call that the site", "call that site",
    ])
    func everySpellingBinds(_ said: String) throws {
        let got = try render(said)
        #expect(got == "call that the site", "\(said) → \(got)")
    }

    /// The plural referent has its own registered form, so `them` goes to
    /// `those` rather than to `that`.
    @Test("a plural referent stays plural")
    func pluralStaysPlural() throws {
        #expect(try render("call them the helices")
                == "call those the helices")
    }

    /// **THE ARTICLE ON THE NAME IS LOAD-BEARING.** The binding key is the
    /// object's canonical text, so `call that site` bound `site` and `call
    /// that the site` bound `the site`. Each was self-consistent — `show
    /// site` found the first, `show the site` the second — but a person who
    /// writes `name the selection site` goes on to write `show the site`,
    /// which found nothing.
    ///
    /// Measured: with the article, `show the site as spheres` draws the
    /// ligand under its new name; without it the statement is *not applied —
    /// nothing in this structure is called 'the site'*.
    ///
    /// **Every binding is normalised to the articled form**, `call that
    /// site` included. Two namespaces for one name is a trap. Checked before
    /// changing it: nothing in the corpus or the suites binds the bare form
    /// — line 208 is `name the selection site`, 209 is `call that the site`.
    @Test("a bound name carries its article")
    func nameCarriesItsArticle() throws {
        let st = try Canon.parse("name the selection site")
        #expect(st.render() == "call that the site",
                "bound as \(st.render())")
        #expect(st.render().contains("the site"),
                "the name lost its article: \(st.render())")
    }

    /// And what this rule must not swallow: `clear` means nothing else in
    /// this language yet, so a `clear` of anything but a selection stays
    /// refused and reaches the model, which can ask.
    @Test("clear of anything else is refused", arguments: [
        "clear the background", "clear the ligand", "clear everything",
    ])
    func clearElseRefused(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    // MARK: closing is hiding — 2026-12-19

    /// **GAWP HAS NO UNLOAD, BY DESIGN.** Marc's ruling of 2026-11-26:
    /// nothing destroys atoms, because a figure's script has to regenerate
    /// the figure from the file it names. So `remove` and `delete` have
    /// meant `hide` since then, and `close` is the same request in the word
    /// a person closing a window reaches for.
    ///
    /// Measured: `close 1atp` hides 3,070 atoms — the whole structure.
    @Test("closing a structure hides it", arguments: [
        ("close 1ubq", "hide 1ubq"),
        ("close everything", "hide atoms"),
        ("delete 1ubq", "hide 1ubq"),
        ("remove everything", "hide atoms"),
    ])
    func closingIsHiding(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **`start over` IS DELIBERATELY NOT HERE**, which is the same ruling
    /// read the other way. §14 says the statements ARE the session, so
    /// starting over means emptying the script — an editor action, not a
    /// statement a script can hold. A sentence that cannot be written down
    /// is refused, and the model can say what to do instead.
    @Test("starting over is not a statement", arguments: [
        "start over", "start again", "begin again",
    ])
    func startingOverRefused(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }
}
