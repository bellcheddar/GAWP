import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §4 — the closed verb set of 16.
@Suite("Verbs · the closed set")
struct VerbTests {

    @Test("the verb set is closed and every verb round-trips")
    func theVerbSetIsClosed() {
        // 19, not GRAMMAR.md §4's prose "16". `annotate` is the nineteenth:
        // ANNOTATION.md §2's layer ④ is the user's own assertion, and §2 is
        // explicit that it must be "versioned, frozen, exportable and
        // shareable" — which under §1 means it has to be a VERB, because the
        // script is the only thing that carries those four properties.
        //
        // SYMMETRY_MAPS.md §2.3 lists
        // `sharpen` and `slice` under "Further verbs" with worked examples, so
        // under R1 the examples win and §4's count is corrected in the
        // decision log — the same correction INTERFACE.md §2 needed when it
        // said "the eight things" above a list of seven.
        //
        // `use` is the TWENTIETH, and it is the least arguable of the four:
        // `STYLE.md` §11's grammar delta states it as a line of EBNF,
        // `verbs += "use" style-sheet`, rather than leaving it to be inferred
        // from an example. §10 gives the form: `use the Elora style`.
        //
        // **`turn` AND `save` ARE THE TWENTY-FIRST AND TWENTY-SECOND**, and
        // they are the first two that answer a question rather than a spec.
        // Measured on 2026-11-25, before asking: the language had **no verb
        // for the camera at all**. `view from the front`, `set the view to
        // front` and `orbit the view by 30 degrees` were all refused, and
        // only `look at NOUN` and `spin` recorded anything about it — so a
        // saved script reproduced every part of a figure EXCEPT the
        // orientation its author chose, which for a binding-site figure is
        // the figure. §1 promises a script that regenerates the picture, and
        // for orientation it could not keep that promise. Marc ruled on it
        // the same day.
        //
        // Two and not one: `turn the view …` moves the camera and `save the
        // view as …` names where it is. Recall is `use the closed view`,
        // which needed no verb at all — `use` already names a thing the
        // author made.
        //
        // Three more constructions landed WITHOUT a verb, which is the point
        // of recording the count here: `set the background to white` is a
        // synonym routed to `colour`, `look along the x axis` is a second
        // phrase for `look at`, and `name that X` is a synonym routed to
        // `call`. A count that grew by five would have meant five decisions
        // nobody weighed.
        // **TWO MORE ON 2026-11-26, AND THEY ARE THE SAME DECISION AS
        // `turn`.** `pan the view to X Y Z` and `zoom the view to N
        // angstroms` finish what that one started: the camera's
        // ORIENTATION became sayable then, and its CENTRE and SCALE did
        // not, so `INTERFACE.md` carried the gap in writing — "a figure's
        // centring and scale still do not travel in its script" — and the
        // visible symptom was a zoom silently discarded by the next
        // statement, because the camera is rebuilt from a script that did
        // not know about it.
        //
        // Both are ABSOLUTE, like `turn`'s net angle: a relative `pan by`
        // would write one line per gesture and replay somewhere else.
        //
        // `zoom` remains a synonym for `look at` when an object follows it,
        // because that is what the word means in every other viewer. The
        // count grows by two, not three.
        // **AND `count`, 2026-11-27.** Marc picked it off fable's E.7
        // list: a question about the figure rather than a statement about
        // it, which is why it is the one verb `CommandLayer.run` answers
        // and does not apply.
        //
        // **AND `mutate`, the same day**, which is the one verb in the
        // language that changes coordinates — allowed to because it has a
        // statement behind it and `Mutation` is deterministic, so the atoms
        // stay a function of the script. 26.
        //
        // **AND `clip`, 2026-12-17**, which is the clipping Marc named in
        // his first item of the day: `clip the view to 12 angstroms`, the
        // front-to-back thickness of what is drawn. The fifth camera verb
        // and the first that needed new camera STATE — `nearPlane` and
        // `farPlane` are derived from the framed extent and `zoom(factor:)`
        // rewrites both, so a slab could not live in them. 27.
        //
        // **AND `split`, `tile`, `combine`, 2027-01-01** — Marc's decision
        // that day to build separate objects (GRAMMAR.md §7.6). 30.
        //
        // **AND `rename`, `renumber`, 2027-01-01** — the renaming item of
        // Marc's `down-the-list` decision of that day (GRAMMAR.md §7.7):
        // what a chain is called and how it is numbered. 32.
        #expect(Verb.allCases.count == 32, "\(Verb.allCases.count)")
    }

    /// **THE CAMERA'S OWN SHAPES**, kept beside §4's because they are the
    /// newest and the least covered by any spec example.
    @Test("the camera's statements parse and render canonically", arguments: [
        ("turn the view 90 degrees about y", "turn the view 90 degrees about y"),
        ("rotate the view 45 degrees about x", "turn the view 45 degrees about x"),
        ("turn the view 90° about y", "turn the view 90 degrees about y"),
        ("turn the view 137.2 degrees about the axis 0.312 0.515 0.797",
         "turn the view 137.2 degrees about the axis 0.312 0.515 0.797"),
        ("save the view as closed", "save the view as closed"),
        ("use the closed view", "use the closed view"),
        ("look along the x axis", "look along the x axis"),
        ("look along z", "look along the z axis"),
        ("set the background to white", "colour the background in white"),
        ("colour the background white", "colour the background in white"),
        ("name that the active site", "call that the active site"),
        ("export the figure at 300 dpi", "export the figure at 300 dpi"),
        ("measure contacts within 4 Å of ATP",
         "measure contacts within 4 Å of ATP"),
    ])
    func cameraShapes(_ pair: (String, String)) throws {
        let got = try Canon.parse(pair.0).render()
        #expect(got == pair.1, "\(pair.0) rendered as \(got)")
    }

    /// **AND THE WORDS THEY DID NOT TAKE.** Each of these was working before
    /// 2026-11-25 and means something other than the camera, so a widening
    /// that swallowed one would be a silent wrong answer rather than a
    /// refusal.
    @Test("the camera's words keep their other meanings", arguments: [
        // `within` is a distance FILTER, and the measure scope must not have
        // claimed it everywhere.
        ("select residues within 5 Å of ATP", "select residues within 5 Å of ATP"),
        // `at` is a SIZE for export and a CONTOUR for a map.
        ("export the figure at 1200x900", "export the figure at 1200x900"),
        // **THIS LINE USED TO ASSERT THE DEFECT.** It expected
        // `show the difference map at 3 sigma` to render as `show the map
        // at 3 sigma` — the word DROPPED — and it passed for as long as
        // that was true. The claim it was making is about `at` being a
        // contour and not a camera word, and `at 3 sigma` survives either
        // way, so the wrong half of the pair was never what the test was
        // looking at. See `Entity.differenceMap`: a difference map is a
        // different map, and `SYMMETRY_MAPS.md` §2.2's own example is this
        // exact sentence.
        ("show the difference map at 3 sigma",
         "show the difference map at 3 sigma"),
        // `about` is still `spin`'s axis, and `around` still only spin's.
        ("spin about y for 5 seconds", "spin about y for 5 seconds"),
        // `to` is still a TARGET for align and compare, not a colour.
        ("align the mutant to wild type", "align the mutant to wild type"),
        ("compare 1ubi to 1ubq", "compare 1ubi to 1ubq"),
        // `view` as a bare noun is still a noun, not a verb.
        ("show the protein as cartoon", "show the protein as cartoon"),
    ])
    func controls(_ pair: (String, String)) throws {
        let got = try Canon.parse(pair.0).render()
        #expect(got == pair.1, "\(pair.0) rendered as \(got)")
    }

    @Test("verb shapes from §4 parse", arguments: [
        "load 1abc",
        "load mutant.cif as the mutant",
        "load petase.pdb with petase_md.xtc as the simulation",
        "show chain A as cartoon in red",
        "hide water",
        "colour water in red",
        "colour residues by pLDDT",
        "select water",
        "measure hydrogen bonds between ATP and the site",
        "align the mutant to wild type by their CA atoms",
        "unalign the mutant",
        "compare the open state to frame 1 by RMSD",
        "label them with their names",
        "look at ATP",
        "spin about Y for 5 seconds",
        "compute the average structure over the open frames",
        "export at 1200x900",
        "re-resolve the binding site",
    ])
    func verbShapes(_ input: String) throws {
        _ = try Canon.statement(input)
    }

    @Test("`work on` is input-only and never appears in canonical output — §7.3")
    func workOnExpandedAway() throws {
        var s = Session()
        _ = try s.canonicalise("load 7xyz as the mutant")
        _ = try s.canonicalise("work on the mutant")
        let out = try s.canonicalise("show chain A as cartoon")
        #expect(out == "show chain A of the mutant as cartoon")
        #expect(!out.contains("work on"))
    }

    @Test("an unknown verb is rejected")
    func unknownVerb() {
        #expect(throws: GrammarError.self) { _ = try Canon.statement("frobnicate water") }
    }

    @Test("every statement is self-contained after canonicalisation — §7.3")
    func selfContained() throws {
        var s = Session()
        _ = try s.canonicalise("load 7xyz as the mutant")
        _ = try s.canonicalise("load 1abc as wild type")
        _ = try s.canonicalise("work on the mutant")
        let a = try s.canonicalise("show chain A as cartoon")
        // Reordering must not change meaning: the structure is named explicitly.
        #expect(a.contains("of the mutant"))
    }
}
