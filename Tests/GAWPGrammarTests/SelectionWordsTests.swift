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
        "call it the site", "call that the site", "call that site",
    ])
    func everySpellingBinds(_ said: String) throws {
        let got = try render(said)
        #expect(got == "call that the site", "\(said) → \(got)")
    }

    /// **AND NAMING THE SELECTION IS ITS OWN PHRASE SINCE MARC'S RULING OF
    /// 2026-12-24.**
    ///
    /// Both spellings used to canonicalise to `call that the site`, which
    /// binds the ANTECEDENT — so on a fresh structure `name the selection
    /// site` named whatever the opening script had last mentioned. `call the
    /// selection` is registered beside `call that` and `call those`, and
    /// `CommandLayer` reads the phrase to decide which referent the name
    /// binds. Found by this suite going red on the ruling's first build,
    /// with *"name" is not one of the 27 verbs* — the collapse to `that` was
    /// the only thing that had made the verb reachable.
    @Test("naming the selection names what select set", arguments: [
        "name the selection site", "call the selection the site",
        "call the selection site",
    ])
    func namingTheSelectionBinds(_ said: String) throws {
        let got = try render(said)
        #expect(got == "call the selection the site", "\(said) → \(got)")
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
        // The phrase moved on 2026-12-24 — `call the selection` rather than
        // `call that` — and the article rule had to move with it, since the
        // name now starts one token later. The assertion that matters is
        // unchanged: whatever bound it, the name carries `the`.
        let st = try Canon.parse("name the selection site")
        #expect(st.render() == "call the selection the site",
                "bound as \(st.render())")
        #expect(st.render().contains("the site"),
                "the name lost its article: \(st.render())")
        let pronoun = try Canon.parse("call that site")
        #expect(pronoun.render() == "call that the site",
                "bound as \(pronoun.render())")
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

    // MARK: around, as a rule rather than a table line — 2026-12-19

    /// **`around X` IS `within 5 Å of X`, AND IT HAD TO BE A RULE.**
    ///
    /// `near X` has meant `within 5 Å of X` since Marc's ruling of
    /// 2026-11-26 — PyMOL's ligand-site preset and Mol*'s "Surrounding
    /// Residues" both use 5 Å. That clause's own comment records why
    /// `around` was NOT added beside it: the word already means two other
    /// things. A table line turned `spin the protein around x` into `spin
    /// the protein within 5 Å of x` — which PARSES, and is nonsense — and
    /// refused `with carve 2 Å around the ligand`. *"A word another part of
    /// the language already claims needs a rule, not a table line."*
    ///
    /// Measured on 1ATP: `residues around the ligand` and `residues near the
    /// ligand` both report 12 unbonded atoms drawn as spheres, where
    /// `within 8 angstroms of the ligand` reports 25 — so the check moves
    /// when the radius moves, which is what makes the agreement mean
    /// something.
    @Test("around is a distance in a selection", arguments: [
        ("select residues around the ligand",
         "select residues within 5 Å of the ligand"),
        ("show residues around the ligand as sticks",
         "show residues within 5 Å of the ligand as sticks"),
        ("colour residues around the ligand red",
         "colour residues within 5 Å of the ligand in red"),
    ])
    func aroundIsADistance(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// It must agree with the word it copies, or the ruling has two readings.
    @Test("around and near are the same request")
    func aroundEqualsNear() throws {
        #expect(try render("select residues around the ligand")
                == render("select residues near the ligand"))
    }

    /// **THE FIRST EXCLUSION: a camera verb takes an axis there** — and the
    /// cases that prove it are `roll` and `rock`, NOT `spin`.
    ///
    /// My first version of this test used `spin`, and inverting the
    /// exclusion broke NOTHING: `rewriteTurnAxis` runs one line earlier and
    /// already converts `around` to `about` for turn, rotate and spin, so no
    /// `around` survives into this rule for those three. The test measured a
    /// guard that could not fail.
    ///
    /// `rewriteTurnAxis` is scoped to those three words. `roll` and `rock`
    /// reach `spin` by another path, and with the exclusion removed they
    /// become `spin the protein WITHIN 5 Å OF x` — nonsense that parses,
    /// which is the exact failure the `near` log describes. So these are the
    /// sentences the exclusion is for.
    @Test("a camera verb still reads around as an axis", arguments: [
        ("roll the protein around x", "spin the protein about x"),
        ("rock the protein around x", "spin the protein about x"),
        ("spin the protein around x", "spin the protein about x"),
        ("spin the protein around the y axis", "spin the protein about y"),
    ])
    func cameraKeepsItsAxis(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// `orient` takes no axis clause at all, so it is refused rather than
    /// rewritten — but WITHOUT the exclusion it became `look at the protein
    /// within 5 Å of x`, which parses and is a plausible wrong answer. The
    /// refusal is the thing being protected here.
    @Test("orient around an axis is refused, not turned into a distance")
    func orientStaysRefused() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("orient the protein around x")
        }
    }

    /// **THE SECOND: a carve's own operand.** The decoration is a distance
    /// followed by `around`, so the word `carve` anywhere in the statement
    /// leaves it alone.
    @Test("a carve operand is untouched")
    func carveOperandUntouched() throws {
        let said = "show the map with carve 2 angstroms around the ligand"
        let got = try render(said)
        #expect(got == said, "\(said) → \(got)")
    }

    /// **THE THIRD: a map is not filtered by distance.** `show the density
    /// around the ligand` would become `show the map within 5 Å of the
    /// ligand` — a volume filtered as though it were atoms, which is a
    /// plausible wrong answer. That sentence stays refused until the volume
    /// renderer carves; see `DensityWordsTests`.
    ///
    /// **THE RENDERER CARVES, SO THE REFUSAL LIFTED ON 2026-12-29** — by
    /// the condition this comment set for it. 1ATP's deposited map is
    /// 22,488 triangles and 1,171 carved 2 Å around the ligand. What this
    /// test protects is unchanged and is still asserted: the sentence must
    /// never be read as a DISTANCE FILTER on a volume. It is a carve.
    @Test("a map is left out of this rule", arguments: [
        "show the density around the ligand",
        "show the map around the ligand",
    ])
    func mapLeftOut(_ said: String) throws {
        let got = try render(said)
        #expect(!got.contains("within"), "\(said) → \(got)")
        #expect(got == "show the map with 2 Å carve around the ligand",
                "\(said) → \(got)")
    }

    // MARK: the ligand and its site — 2026-12-19

    /// **THE COMMONEST FIGURE IN STRUCTURAL BIOLOGY**, and GAWP refused it
    /// with *Expected end of statement, found "and"*. A ligand drawn with
    /// its binding site is what most papers put in a panel, and
    /// `the ligand and nearby residues` is how people say it.
    ///
    /// `nearby` takes its referent from the conjunct in front of it, so this
    /// is a rewrite over a conjunction and not a table line — the word means
    /// nothing on its own. 5 Å is `near`'s own radius (2026-11-26), shared
    /// with `around`.
    ///
    /// Measured on 1ATP: 3.98% of pixels change against the ligand alone.
    @Test("nearby takes its referent from the other conjunct", arguments: [
        ("show the ligand and nearby residues as sticks",
         "show the ligand and residues within 5 Å of the ligand as sticks"),
        ("show the ligand and the nearby residues as sticks",
         "show the ligand and the residues within 5 Å of the ligand as sticks"),
        ("colour the ligand and nearby residues red",
         "colour the ligand and residues within 5 Å of the ligand in red"),
    ])
    func nearbyTakesItsReferent(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// It must say the same thing as the spelling it stands in for. This is
    /// the deterministic form of that check — the two scripts render the
    /// IDENTICAL canonical statement, so comparing their pixels measures the
    /// GPU's wobble rather than the grammar (it read 1 px, against a known
    /// 2-bytes-in-3.3-million noise floor).
    @Test("nearby says what the long spelling says")
    func nearbyMatchesTheLongSpelling() throws {
        let short = try render("show the ligand and nearby residues as sticks")
        let long = try render(
            "show the ligand and residues near the ligand as sticks")
        #expect(short == long, "\(short) vs \(long)")
    }

    /// **WITH NOTHING TO BE NEAR, THERE IS NO SENTENCE TO WRITE.** The bare
    /// form parses — `nearby` is not a vocabulary word, so the phrase falls
    /// through to the bound-name path — and then reports *nothing in this
    /// structure is called 'nearby residues'*. That refusal is honest and it
    /// stays; inventing a referent would be choosing the figure for the
    /// author.
    @Test("nearby alone is left to refuse")
    func nearbyAloneRefuses() throws {
        let said = "show nearby residues as sticks"
        #expect(try render(said) == said, "a referent was invented")
    }

    /// A conjunct with nothing in front of it refuses — and would refuse
    /// with the rule's emptiness guard removed too, with the same message.
    /// Asserted because the sentence should stay refused, NOT as evidence
    /// that the guard does anything; see the note at that guard.
    @Test("a conjunct with no referent refuses", arguments: [
        "show and nearby residues as sticks",
        "select and nearby waters",
    ])
    func noReferentRefuses(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    /// **THE CONTROL.** An ordinary conjunction must not be touched. The
    /// rule returns at its first guard when there is no `nearby`, so this is
    /// cheap to satisfy — but it was written with
    /// `show chain A and chain B as cartoon`, which refuses, and refused
    /// before this rule existed too. **The repeated head noun is the thing
    /// GAWP does not take**: `chains A and B` parses and so does `chain A
    /// and B`. Recorded rather than fixed here — it is not in the corpus,
    /// and it is the same shape as the `with` list and the comma list.
    @Test("a plain conjunction is untouched", arguments: [
        "show the ligand and the protein as sticks",
        "show chains A and B as cartoon",
        "show chain A and B as cartoon",
    ])
    func plainConjunctionUntouched(_ said: String) throws {
        let got = try render(said)
        #expect(got == said, "\(said) → \(got)")
    }

    // MARK: N to C terminus — 2026-12-19

    /// **`from N to C terminus` IS THE RAINBOW**, established from the
    /// implementation and not from the name resembling it.
    /// `ColourScheme.byRainbow` ramps `t = ordinal within chain / (chain
    /// length - 1)` — residue ordinal from a chain's first residue to its
    /// last, which IS N-terminus to C-terminus. GAWP's splash copy has said
    /// *"rainbow cartoon, N to C terminus"* all along.
    ///
    /// Articles and `terminus` / `terminal` / `term` are dropped before
    /// matching, so every spelling reaches the same place.
    ///
    /// Measured on 1UBQ against a GREY baseline: 9.87% of pixels change, and
    /// the two spellings are identical. **Against the DEFAULT baseline it
    /// reads 0 px** — a freshly loaded structure is already a rainbow
    /// cartoon, so the plain script prints the same `colour by rainbow` line
    /// the test subject does. Third time this session a default has made a
    /// real change look like no change.
    @Test("N to C terminus is the rainbow", arguments: [
        ("colour the chain from N to C terminus", "colour the chain by rainbow"),
        ("colour the protein from N to C", "colour the protein by rainbow"),
        ("colour the protein from the N terminus to the C terminus",
         "colour the protein by rainbow"),
        ("color the chain from N-terminus to C-terminus",
         "colour the chain by rainbow"),
    ])
    func nToCIsTheRainbow(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **THE REVERSE IS NOT MAPPED, DELIBERATELY.** `from C to N terminus`
    /// is a reversed ramp and GAWP does not have one. Handing back the
    /// forward rainbow would be a wrong answer that looks deliberate — the
    /// author would get a figure whose colouring runs the opposite way from
    /// the sentence they wrote, and nothing would say so.
    @Test("the reverse ramp keeps its refusal")
    func reverseRampRefused() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("colour the chain from C to N terminus")
        }
    }

    /// **THE CONTROLS.** `from … to …` is a residue range and a colour ramp
    /// elsewhere, and this rule must not claim either.
    @Test("from-to still means a range", arguments: [
        ("colour residues 10 to 20 red", "colour residues from 10 to 20 in red"),
        ("colour the protein by rainbow", "colour the protein by rainbow"),
    ])
    func fromToStillMeansARange(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// A colour-to-colour ramp is a different request GAWP does not take,
    /// and this rule leaves it exactly as it found it.
    @Test("a colour ramp is untouched")
    func colourRampUntouched() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("colour the protein from blue to red")
        }
    }
}
