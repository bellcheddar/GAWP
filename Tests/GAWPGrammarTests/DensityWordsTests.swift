import Testing
@testable import GAWPGrammar

/// **A STRUCTURE THE USER NAMED, SILENTLY DROPPED.**
///
/// `Canon` turned `load the map` into `show the map` by RE-PARSING a literal
/// string, which threw away every modifier the sentence carried: `load the
/// density for 1atp` canonicalised to `show the map` and the accession
/// vanished. `show the density for 1atp` kept it, so two spellings of one
/// request disagreed about whether the structure mattered.
@Suite("the words for a density map")
struct DensityWordsTests {
    func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// Only the verb was ever wrong, so only the verb is changed now. A
    /// rebuild from a string cannot preserve what it does not mention, and
    /// there is no list of modifiers to keep in step.
    @Test("load keeps what the sentence said", arguments: [
        ("load the density for 1atp", "show the map for 1atp"),
        ("load the map for 1atp", "show the map for 1atp"),
        ("load the density at 1.5 sigma", "show the map at 1.5 sigma"),
        ("load the difference map for 1atp",
         "show the difference map for 1atp"),
    ])
    func loadKeepsItsModifiers(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// The two spellings of one request must agree, which is the whole point
    /// of the fix — `show` kept the accession all along.
    @Test("load and show agree about the accession")
    func loadAndShowAgree() throws {
        #expect(try render("load the density for 1atp")
                == render("show the density for 1atp"))
    }

    /// **`the density map` IS THE DENSITY MAP.** It answered *Expected end of
    /// statement, found "map"* — "the density" matched and the noun the user
    /// had actually written was left over. Listed before the shorter
    /// spellings because the entity table is matched longest-first.
    ///
    /// **WHAT THIS DOES NOT CLAIM.** The sentence still draws no map: at
    /// execution it is refused with *'the map' is not an atom selection: it
    /// is a volume, drawn by the volume renderer. Select the atoms you want
    /// it carved around instead.* What changed is the QUALITY of the
    /// refusal — a parser complaint about the word "map" became the volume
    /// renderer's own explanation, which names the shape that would work.
    /// Neither is a wrong answer; one is useful.
    @Test("every spelling of the map reaches the same entity", arguments: [
        "show the density map", "show the electron density map",
        "show the density", "show the electron density", "show the map",
    ])
    func everySpellingIsTheMap(_ said: String) throws {
        let got = try render(said)
        #expect(got == "show the map", "\(said) → \(got)")
    }

    /// **AND THE CARVED FORM IS NOT BUILT, SO IT IS NOT CLAIMED.**
    ///
    /// `show the density around the ligand` would be `show the map with
    /// carve 2 angstroms around the ligand` — `DifferenceMap` even declares
    /// `carveRadius: Float = 2.0` as its own default, so the radius would
    /// not have been invented. I wrote that rewrite and **reverted it**: run
    /// against 1CRN and its calculated map, the canonical form reports
    /// *decoration with carve 2 angstroms around the protein: not applied in
    /// v1* and the statement is not applied at all. No figure changes.
    ///
    /// I had verified the target form PARSED, not that it WORKED. Moving a
    /// sentence from a parser refusal into one that parses and then says
    /// "not applied in v1" buys a coverage point and delivers no figure —
    /// the same door to an empty room the three-point angle was left out of.
    @Test("the carved map stays refused until v1 draws it")
    func carvedMapStaysRefused() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("show the density around the ligand")
        }
    }

    /// And `around` keeps the meaning it already had, which is why it could
    /// never be a table line: `spin the protein around x` names an AXIS.
    @Test("around is still an axis")
    func aroundIsStillAnAxis() throws {
        #expect(try render("spin the protein around x")
                == "spin the protein about x")
    }
}
