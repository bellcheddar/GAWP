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

    /// **THE CARVED FORM, WHICH WAS REVERTED ON 2026-12-19 AND IS BUILT.**
    ///
    /// The first attempt wrote `show the map with carve 2 angstroms around
    /// the ligand`, saw *decoration … not applied in v1*, and took the
    /// rewrite back out rather than buy a coverage point for a sentence
    /// that drew nothing. That was the right call about the wrong
    /// spelling: the renderer reads the radius FIRST — `with 2 Å carve
    /// around the ligand` — and with it 1ATP's deposited map goes from
    /// 22,488 triangles to 1,171. The note beside it said "not applied in
    /// v1" for both spellings, which is why the working one was never
    /// noticed; `scripts/verb_checks.py` asks the picture instead.
    @Test("density around something is a carve, radius first", arguments: [
        ("show the density around the ligand",
         "show the map with 2 Å carve around the ligand"),
        ("show the map around ATP",
         "show the map with 2 Å carve around ATP"),
        ("show the map within 1.6 Å of ATP",
         "show the map with 1.6 Å carve around ATP"),
        ("show the map at 1.5 sigma around the ligand",
         "show the map at 1.5 sigma with 2 Å carve around the ligand"),
    ])
    func densityAroundIsACarve(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// **AND THE RADIUS NOBODY GAVE IS ANNOUNCED.** 2 Å is
    /// `SYMMETRY_MAPS.md` §2.2's own worked example; a default the user
    /// cannot see is a guess.
    @Test("the default carve radius is said")
    func defaultCarveIsAnnounced() throws {
        let st = try Canon.parse("show the density around the ligand")
        #expect(st.supplied.contains { $0.contains("2 Å") },
                "\(st.supplied)")
        let given = try Canon.parse("show the map within 4 Å of the ligand")
        #expect(!given.supplied.contains { $0.contains("no distance") },
                "\(given.supplied)")
    }

    /// **A MAP SENTENCE WITH NO `around` IS LEFT ALONE**, and so is an
    /// `around` that is about atoms.
    @Test("only a map is carved", arguments: [
        ("show the map", "show the map"),
        ("show residues around the ligand",
         "show residues within 5 Å of the ligand"),
    ])
    func onlyAMapIsCarved(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// And `around` keeps the meaning it already had, which is why it could
    /// never be a table line: `spin the protein around x` names an AXIS.
    @Test("around is still an axis")
    func aroundIsStillAnAxis() throws {
        #expect(try render("spin the protein around x")
                == "spin the protein about x")
    }
}
