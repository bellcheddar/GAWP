import Testing
@testable import GAWPGrammar

/// **A RULE THAT WAS WRITTEN AND NEVER CALLED, AND A WORD THAT DREW
/// NOTHING.**
///
/// `rewriteAddDecoration` existed in full — the `silhouettes → outlines`
/// mapping included — and `grep` found exactly one occurrence of its name:
/// its own declaration. Four corpus sentences were refused by a rule that
/// handles them. Wiring it then exposed a second defect one layer down:
/// `shadows` was a word the grammar took and the renderer never read.
@Suite("add a decoration")
struct AddDecorationTests {
    func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// **THE FOUR SENTENCES THE DEAD RULE WAS FOR.** Under the 2026-11-27
    /// reasoning these were refused because a decoration switch names no
    /// object — *show WHAT with shadows?* Marc's ruling of 2026-12-16
    /// answers it: default to everything and say so.
    @Test("a decoration switched on with no object", arguments: [
        ("add shadows", "show atoms with shadows"),
        ("turn on shadows", "show atoms with shadows"),
        ("add outlines", "show atoms with outlines"),
        ("turn on outlines", "show atoms with outlines"),
        ("add labels", "show atoms with labels"),
    ])
    func decorationWithNoObject(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// ChimeraX's word for the same pass, which is what a crystallographer
    /// coming from it reaches for first.
    @Test("silhouettes are outlines", arguments: [
        "turn on silhouettes", "turn on silhouette", "add silhouettes",
        // The article, which `turn on silhouettes` took and `turn on THE
        // silhouettes` refused until the sibling rule's strip was copied.
        "turn on the silhouettes", "add the silhouettes",
    ])
    func silhouettesAreOutlines(_ said: String) throws {
        let got = try render(said)
        #expect(got == "show atoms with outlines", "\(said) → \(got)")
    }

    /// **`shadows` AND `ambient occlusion` ARE DIFFERENT DECORATIONS, AND I
    /// BRIEFLY MADE THEM ONE.**
    ///
    /// Recorded because the mistake is instructive. `SurfaceRaymarch`
    /// documents `occlusionRays` as "one or more adds ambient occlusion AND
    /// A SOFT SHADOW", and on 1ATP at nature-single — with a deterministic
    /// renderer, the same script twice differing in 0 pixels — `show the
    /// protein as surface with shadows` differed from the plain surface in
    /// **0 pixels** while `with ambient occlusion` differed in 279,758
    /// (25.33%). On that evidence I mapped `shadows` onto `ambient
    /// occlusion`.
    ///
    /// **`AmbientOcclusionTests` said no, in seven tests.** They are
    /// different: `with shadows` asks for the TRACER and keeps
    /// `Lighting.threePoint`, while `with ambient occlusion` selects
    /// `Lighting.ambientOnly`, which has no key light at all. Collapsing
    /// them would have deleted a lighting mode the app can only reach this
    /// way.
    ///
    /// **THE MEASUREMENT WAS TAKEN WHERE THE DIFFERENCE COULD NOT SHOW.**
    /// Lighting is what separates the two, and I compared them on a surface
    /// — the one representation whose own comment says the occlusion pass
    /// "applies to surfaces only". A metric blind to its own case.
    ///
    /// **AND THE "DEFECT" I THEN LOGGED WAS ALSO WRONG.** I recorded the 0
    /// pixels as an open question about the export path. It is not one: the
    /// loader asks for shadows on EVERY structure — `ExecuteScript` says so
    /// above its raster verdict, and the CLI printed it in the same runs I
    /// measured (*default with shadows — kept from the opening line that
    /// `show the protein` replaced*). Both figures trace; the explicit
    /// decoration is redundant with the default, so 0 px is correct.
    ///
    /// Three readings of one number: *the word is dead*, *the export path is
    /// broken*, and finally the true one, *it was already on*. The reading
    /// where the measurement is right and the BASELINE is not what I assumed
    /// came last, and its evidence was in a run I had already done.
    @Test("shadows is its own decoration, not ambient occlusion")
    func shadowsAreNotOcclusion() throws {
        #expect(try render("show the protein as surface with shadows")
                == "show the protein as surface with shadows")
        #expect(try render("show the protein with ambient occlusion")
                == "show the protein with ambient occlusion")
        let added = try render("add shadows")
        #expect(added == "show atoms with shadows", "add shadows → \(added)")
    }

    /// **A COMPUTATION WINS OVER A DECORATION SPELLED THE SAME WAY.**
    /// `with hydrogens` shows the ones a file already has; `add hydrogens`
    /// asks for ones that are NOT there, which GAWP computes. Called before
    /// `rewriteAddHydrogens`, the decoration rule turned it into `show atoms
    /// with hydrogens` and dropped the request to compute them — only one of
    /// the two can invent atoms.
    @Test("add hydrogens is still the computation")
    func hydrogensAreComputed() throws {
        let got = try render("add hydrogens")
        #expect(got == "compute hydrogens", "add hydrogens → \(got)")
    }

    /// And what `add` must still refuse: a style request and a bare entity
    /// mean something the model should ask about, which is the rationale
    /// `ShowAMeasurementTests` has carried since the verb was first mapped.
    @Test("add anything that is not a decoration is refused", arguments: [
        "add a surface", "add the ligand", "add water", "add the protein",
    ])
    func addElseRefusedCases(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    /// **`turn off` IS THE MIRROR OF `turn on` — since 2026-12-30.**
    ///
    /// This test asserted the opposite, and was right to: switching a
    /// decoration off had no canonical form that did anything — `show
    /// atoms without shadows` parsed and left the figure identical to the
    /// pixel. Marc ruled the form be built. `Scene` now takes a figure-wide
    /// pass off, `SceneWithoutTests` holds that, and these are the words
    /// for it.
    @Test("turning a decoration off writes `without`", arguments: [
        ("turn off shadows", "show atoms without shadows"),
        ("turn off outlines", "show atoms without outlines"),
        ("turn off the silhouettes", "show atoms without outlines"),
        ("remove the shadows", "show atoms without shadows"),
        ("no shadows", "show atoms without shadows"),
    ])
    func turnedOff(_ said: String, _ expected: String) throws {
        let got = try render(said)
        #expect(got == expected, "\(said) → \(got)")
    }

    /// **`clip nothing`** — the slab could be put on by sentence and
    /// taken off only by re-framing.
    @Test("clipping is switched off by `clip nothing`", arguments: [
        "clip nothing", "turn off clipping", "stop clipping", "unclip",
        "remove the clipping planes", "clip off", "turn the clipping off",
        "disable clipping",
    ])
    func clipOff(_ said: String) throws {
        let got = try render(said)
        #expect(got == "clip nothing", "\(said) → \(got)")
    }

    /// The form that puts it on is unchanged, and a bare `clip` is still
    /// not a sentence: it has no thickness.
    @Test("and the slab's own sentence is as it was")
    func clipOn() throws {
        #expect(try render("clip the view to 12 Å")
                == "clip the view to 12 angstroms")
        #expect(throws: GrammarError.self) { try Canon.parse("clip") }
        #expect(throws: GrammarError.self) {
            try Canon.parse("clip nothing at all")
        }
    }

    @Test("`list the chains` asks the question `count the chains` answers",
          arguments: ["list the chains", "list chains",
                      "what chains are there", "print the chain ids"])
    func listChains(_ said: String) throws {
        #expect(try render(said) == "count the chains")
    }

    /// **AND LABELS ARE NOT A PASS.** `hide the labels` already clears
    /// them; `turn off labels` is not that sentence and is not this rule's
    /// to take, so it still reaches the model.
    @Test("a switch for something that is not a pass is still refused",
          arguments: ["turn off labels", "turn off depth cue"])
    func addElseRefused(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    /// The note is the half of Marc's ruling that keeps a default honest,
    /// and it must be absent when the object WAS named — otherwise it says
    /// something untrue about the sentence.
    @Test("the default object is reported, and only when defaulted")
    func theNote() throws {
        let defaulted = try Canon.parse("add shadows")
        #expect(defaulted.supplied.contains {
            $0.contains("no object was named")
        }, "add shadows supplied no note: \(defaulted.supplied)")

        let named = try Canon.parse("show the surface with shadows")
        #expect(named.supplied.isEmpty,
                "show the surface with shadows supplied \(named.supplied)")
    }
}
