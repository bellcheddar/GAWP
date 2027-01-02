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

    /// The form that puts it on is unchanged.
    ///
    /// A bare `clip` was not a sentence until 2026-12-31 — it has no
    /// thickness — and ChimeraX's `clip` was refused as “`clip the
    /// view`, which GAWP cannot say yet”. It can: ten ångströms, WRITTEN
    /// into the statement, so the script says what was done.
    @Test("and the slab's own sentence is as it was")
    func clipOn() throws {
        #expect(try render("clip the view to 12 Å")
                == "clip the view to 12 angstroms")
        #expect(throws: GrammarError.self) {
            try Canon.parse("clip nothing at all")
        }
    }

    @Test("clipping is switched on, and the thickness is written down",
          arguments: ["clip the view", "clip", "clip on", "turn on clipping",
                      "enable clipping", "turn the clipping on",
                      "show the clipping planes"])
    func clipDefault(_ said: String) throws {
        let got = try render(said)
        #expect(got == "clip the view to 10 angstroms", "\(said) → \(got)")
        // And what it writes reads back as itself.
        #expect(try render(got) == got)
    }

    @Test("a slab that holds something is clipped TO it", arguments: [
        ("clip the view to the ligand", "clip the view to the ligand"),
        ("set the clipping planes around the ligand",
         "clip the view to the ligand"),
        ("clip around the ligand", "clip the view to the ligand"),
        ("clip the view around chain I", "clip the view to chain I"),
        ("clip the view to residues within 5 Å of the ligand",
         "clip the view to residues within 5 Å of the ligand"),
        ("clip the view to the selection", "clip the view to the selection"),
    ])
    func clipTo(_ said: String, _ expected: String) throws {
        let got = try render(said)
        #expect(got == expected, "\(said) → \(got)")
        #expect(try render(got) == got, "it does not read back as itself")
        let st = try Canon.parse(said)
        #expect(st.verb == .clip)
        #expect(st.modifiers.contains { $0.kind == .toTarget })
        #expect(!st.modifiers.contains { $0.kind == .toDistance })
    }

    @Test("a thickness is still a thickness, and a style is not a target")
    func clipToANumber() throws {
        let st = try Canon.parse("clip the view to 4 Å")
        #expect(st.modifiers.map(\.kind) == [.toDistance])
        #expect(throws: GrammarError.self) {
            try Canon.parse("clip the view to the ligand as sticks")
        }
    }

    @Test("`list the chains` asks the question `count the chains` answers",
          arguments: ["list the chains", "list chains",
                      "what chains are there", "print the chain ids"])
    func listChains(_ said: String) throws {
        #expect(try render(said) == "count the chains")
    }

    /// **`make it look nice` NAMES A STYLE AND SAYS WHICH** — Marc's
    /// ruling of 2026-12-30, the same shape as `publication quality`.
    @Test("a request for a nice look is given the press style, and told so",
          arguments: ["make it look nice", "make the figure look good",
                      "make it pretty", "render it look nice",
                      "make everything look better"])
    func lookNice(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "use the press style", "\(said)")
        #expect(st.supplied.contains { $0.contains("no look was named")
                    && $0.contains("ink") },
                "the note has to name the looks not chosen: \(st.supplied)")
    }

    /// Only the sentence that names no look and no object. These name
    /// one or the other, and a style applied to them would be a guess.
    @Test("and a sentence that names a thing or a look is not that request",
          arguments: ["make the ligand look nice", "make it look like a cartoon",
                      "make it look nice and export it"])
    func notLookNice(_ said: String) {
        #expect((try? Canon.parse(said))?.render() != "use the press style",
                "\(said) was given the press style")
    }

    /// The style asked for by name gets no note: nothing was assumed.
    @Test("a style asked for by name is not told it was assumed")
    func namedStyleHasNoNote() throws {
        let st = try Canon.parse("use the press style")
        #expect(st.supplied.isEmpty, "\(st.supplied)")
    }

    /// **A MATERIAL WITH NO COLOUR.** The scene has always kept the two
    /// apart; the parser wanted a colour after the material, so `in
    /// glossy` fell through to the scope filter and the run said nothing
    /// in the structure is called glossy.
    @Test("a material stands alone at the end of a colour statement",
          arguments: [
        ("colour the protein in glossy", "colour the protein in glossy"),
        ("colour atoms in matte", "colour atoms in matte"),
        ("make the material shiny", "colour atoms in glossy"),
        ("make the material dull", "colour atoms in matte"),
        ("use a shiny material", "colour atoms in glossy"),
        // And with a colour it is what it always was.
        ("colour the protein in glossy grey",
         "colour the protein in glossy grey"),
    ])
    func materialAlone(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected, "\(said) → \(st.render())")
        #expect(st.modifiers.contains { $0.kind == .inColour },
                "it has to arrive as a colour clause, not a scope: \(st.modifiers.map(\.canonical))")
    }

    /// A scope that happens to follow `in` is still a scope.
    @Test("and a scope is not mistaken for a material")
    func scopeIsNotAMaterial() throws {
        let st = try Canon.parse("colour atoms in chain E in red")
        #expect(st.render() == "colour atoms in chain E in red")
    }

    /// **A PLURAL AFTER `between` IS A FINISHED SENTENCE; A SINGULAR IS
    /// NOT.** The pair is written as a measurement within one selection.
    @Test("the distance between a pair is written as a distance within it",
          arguments: [
        ("measure the distance between the two manganese ions",
         "measure the distance in atoms of element MN"),
        ("measure the distance between the manganese ions",
         "measure the distance in atoms of element MN"),
        ("monitor the distance between the manganese ions",
         "measure the distance in atoms of element MN"),
        // The scope is a selection, filters and all.
        ("measure the distance in atoms named MN",
         "measure the distance in atoms named MN"),
        ("measure the distance in the manganese ions",
         "measure the distance in atoms of element MN"),
    ])
    func distanceWithinOne(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
        // And what was written reads back as itself.
        #expect(try render(expected) == expected)
    }

    /// `between ATP` is waiting for `and …`, and has to stay unfinished:
    /// that is what stops a constrained decoder ending the sentence there.
    ///
    /// **REWRITTEN 2027-01-02, AND THIS IS A CHANGE OF BEHAVIOUR, NOT OF
    /// WORDING.** This list held `measure the distance between two atoms`
    /// with the reason *"names no pair at all"*. It is now read as the two
    /// atoms that are selected (`measure the distance of it`), which is
    /// what the sentence means in the manuals it comes from: pick, then
    /// ask. `SelectedAtomsGrammarTests` holds it, and
    /// `SelectedAtomsMeasureTests` holds that it is refused when the
    /// selection is not two atoms. The two left here are the unfinished
    /// ones, and the decoder's reason for them stands.
    @Test("and an unfinished pair is still not a sentence",
          arguments: ["measure the distance between ATP",
                      "measure the distance between the ligand"])
    func distanceStillUnfinished(_ said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }

    @Test("PyMOL's presets, asked for in English", arguments: [
        ("apply the pretty preset", "use the press style"),
        ("apply the publication preset", "use the press style"),
        ("apply the ball-and-stick preset", "show atoms as ball and stick"),
    ])
    func englishPresets(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected, "\(said) → \(st.render())")
        if expected == "use the press style" {
            #expect(st.supplied.contains { $0.contains("press style") },
                    "a look that was substituted has to be named: \(st.supplied)")
        }
    }

    @Test("sentences GAWP has, under another manual's words", arguments: [
        ("print the sequence of chain E", "show the sequence of chain E"),
        ("view the ligand without clipping", "look at the ligand"),
        ("use full lighting", "show atoms with shadows"),
        ("use simple lighting", "show atoms without shadows"),
    ])
    func anotherManualsWords(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// **A PAN WITH AN AMOUNT.** `pan left` names none and is still
    /// refused; this is the form `turn` and `zoom … by` already have.
    @Test("a pan by a distance along a screen axis", arguments: [
        ("pan the view by 5 angstroms along x",
         "pan the view by 5 angstroms along x"),
        ("pan the view by -2.5 angstroms along y",
         "pan the view by -2.5 angstroms along y"),
        ("move 5 Å along x", "pan the view by 5 angstroms along x"),
        ("move the camera 10 Å along z",
         "pan the view by 10 angstroms along z"),
        ("move the view 5 angstroms along the y axis",
         "pan the view by 5 angstroms along y"),
    ])
    func panByADistance(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected, "\(said) → \(st.render())")
        #expect(try render(expected) == expected, "it has to read back")
        let m = try #require(st.modifiers.first { $0.kind == .byDistanceAlong })
        #expect(m.operands.count == 2)
    }

    @Test("and a pan with no amount, or no axis, is still not one",
          arguments: ["pan left", "move the view right",
                      "pan the view by 5 angstroms",
                      "pan the view by 0 angstroms along x",
                      "pan the view by 5 angstroms along w"])
    func panNeedsBoth(_ said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }

    /// **A SIZE THE FIGURE HAS.** One radius for every stick, written on
    /// `atoms` because that is what the renderer draws.
    @Test("a stick radius is a number on the figure", arguments: [
        ("show atoms with stick radius 0.3", "show atoms with stick radius 0.3"),
        ("show atoms with stick radius 0.35 angstroms",
         "show atoms with stick radius 0.35"),
        ("set the stick radius to 0.3", "show atoms with stick radius 0.3"),
        ("set stick radius 0.25 Å", "show atoms with stick radius 0.25"),
        ("make the sticks thicker", "show atoms with stick radius 0.27"),
        ("make the ligand sticks thicker", "show atoms with stick radius 0.27"),
        ("make the sticks thinner", "show atoms with stick radius 0.09"),
        ("show atoms with sphere scale 0.5", "show atoms with sphere scale 0.5"),
        ("set the sphere scale to 0.5", "show atoms with sphere scale 0.5"),
        ("make the spheres smaller", "show atoms with sphere scale 0.5"),
        ("make the spheres bigger", "show atoms with sphere scale 1.25"),
        // The third size, 2026-12-30: points on the page, for every label.
        ("show atoms with label size 9", "show atoms with label size 9"),
        ("set the label size to 12", "show atoms with label size 12"),
        ("set the label size to 12 pt", "show atoms with label size 12"),
        ("make the labels bigger", "show atoms with label size 10"),
        ("make the residue labels larger", "show atoms with label size 10"),
        // Half of 7 pt is under §8's floor; smaller is the floor.
        ("make the labels smaller", "show atoms with label size 5"),
    ])
    func stickRadius(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected, "\(said) → \(st.render())")
        #expect(try render(expected) == expected, "it has to read back")
        let m = try #require(st.modifiers.first)
        #expect(FigureSize.read(m) != nil, "\(m.kind) \(m.operands)")
        // A word with no number is told what number it was given.
        let vague = said.hasSuffix("er")
        #expect(st.supplied.contains { $0.contains("no number was said") }
                    == vague, "\(st.supplied)")
    }

    @Test("and a radius with no number, or one that is not a stick, is refused",
          arguments: ["show atoms with stick radius",
                      "show atoms with stick radius 5",
                      "show atoms with stick radius 0.001",
                      "set the stick radius to big",
                      "show atoms with sphere scale",
                      "show atoms with sphere scale 9",
                      "show atoms with label size",
                      // Under §8's 5 pt floor, and past a poster heading.
                      "show atoms with label size 3",
                      "show atoms with label size 80"])
    func stickRadiusNeedsANumber(_ said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }

    @Test("a movie, under the verbs people reach for", arguments: [
        "record a spin movie", "save a movie", "make a movie",
        "record a movie of the model rotating", "record a turntable movie",
    ])
    func aMovie(_ said: String) throws {
        #expect(try render(said) == "export a spin movie")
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
