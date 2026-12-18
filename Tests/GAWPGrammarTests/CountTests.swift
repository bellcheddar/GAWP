import Testing
@testable import GAWPGrammar

/// **`count the waters` AND `how many waters are there`.**
///
/// Marc picked `count` off fable's E.7 list on 2026-11-27: *"the kind of
/// thing you ask a viewer twenty times a day"*. Until then the only way to
/// get a number out of GAWP was to select something and read the halo's
/// count off the margin — changing the figure in order to ask a question
/// about it.
@Suite("count, and how many")
struct CountTests {

    @Test("`count X` parses and renders canonically", arguments: [
        // The determiner survives the render, exactly as it does for
        // `select the waters` — a count is the same noun phrase as a
        // selection, and the two must not render it differently.
        ("count the waters", "count the water"),
        ("count waters", "count the water"),
        ("count the chains", "count the chains"),
        ("count the atoms", "count the atoms"),
        ("count the protein", "count the protein"),
        ("count the residues in chain E",
         "count the residues in chain E"),
        ("count the waters near the ligand",
         "count the water within 5 Å of the ligand"),
        ("count the metals", "count the metals"),
        ("count the disulfides", "count the disulfides"),
    ])
    func countParses(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .count)
        #expect(st.render() == want, "`\(said)` rendered as \(st.render())")
    }

    /// **THE QUESTION PEOPLE ACTUALLY ASK.** Nobody walks up to a viewer and
    /// says "count the waters" first; they say "how many".
    @Test("`how many X` is `count X`", arguments: [
        ("how many waters are there", "count the water"),
        ("how many waters", "count the water"),
        ("how many chains are there", "count chains"),
        ("how many waters are near the ligand",
         "count the water within 5 Å of the ligand"),
        ("how many residues are in chain E", "count residues in chain E"),
        ("how many atoms are in the ligand", "count atoms in the ligand"),
    ])
    func howManyRewrites(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .count)
        #expect(st.render() == want, "`\(said)` rendered as \(st.render())")
    }

    /// **`how` ON ITS OWN IS NOT A VERB, and must not become one.**
    ///
    /// `how far is the ATP from the catalytic lysine` is a measurement and a
    /// different question. Guessing at it from the word `how` would be the
    /// plausible wrong answer R2 forbids, so only `how many` is rewritten.
    @Test("`how` with anything but `many` after it stays refused")
    func howElseIsRefused() {
        for said in ["how far is the ligand from the lysine",
                     "how big is the pocket",
                     "how is the protein folded"] {
            #expect(throws: GrammarError.self) { try Canon.parse(said) }
        }
    }

    /// The copula is dropped only before a word that can begin a filter.
    /// `are` and `is` are not in the language, so one left in produces
    /// `unknown word` — and removing every one of them would be a rule about
    /// a word the grammar does not have.
    @Test("the copula goes before a filter and nowhere else")
    func theCopula() throws {
        let st = try Canon.parse("how many waters are within 4 Å of the ATP")
        #expect(st.render() == "count the water within 4 Å of the ATP",
                "got \(st.render())")
        // Not a filter word after `are`, so nothing is removed and the
        // sentence is refused rather than silently reshaped.
        #expect(throws: GrammarError.self) {
            try Canon.parse("how many waters are lovely")
        }
    }

    /// A `.gawp` file MAY carry a count: the script then documents its own
    /// figure, and `gawp-cli run` reports the number. So it has to survive a
    /// round trip like any other statement.
    @Test("a count round-trips through a script file")
    func itRoundTrips() throws {
        let text = """
        load 1atp
        count the water
        show the protein as cartoon
        """
        let script = try Script.parse(text)
        #expect(script.statements.count == 3)
        #expect(script.text == text, "round trip gave:\n\(script.text)")
    }
}
