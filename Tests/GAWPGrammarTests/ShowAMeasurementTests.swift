import Testing
@testable import GAWPGrammar

/// **`show the hydrogen bonds between A and B` — BOTH HALVES WERE ALREADY
/// BUILT.**
///
/// `measure hydrogen bonds between the ligand and the protein` has computed
/// them with §3's frozen criteria since Phase 3, and the viewport has drawn
/// measurements as dashed lines with their values since layer ④. The verb a
/// person reaches for is `show`, and that answered *Expected end of
/// statement, found "bonds"*.
///
/// Measured after the rewrite, on 1ATP: 22 bonds, the criteria frozen into
/// the script, 22 lines drawn, and the figure 1.44% of pixels different from
/// the same script without the line. Four of fable's 323.
@Suite("a show of a measurement is the measurement")
struct ShowAMeasurementTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// **THE VERB CHANGES AND NOTHING ELSE DOES.**
    @Test("show becomes measure, keeping both operands")
    func showBecomesMeasure() throws {
        #expect(try render("show the hydrogen bonds between the ligand and the protein")
                == "measure hydrogen bonds between the ligand and the protein")
        #expect(try render("show contacts between chain A and chain B")
                == "measure contacts between chain A and chain B")
        #expect(try render("show clashes between the ligand and the protein")
                == "measure clashes between the ligand and the protein")
    }

    /// Every spelling of a hydrogen bond a person types.
    @Test("hbonds, h-bonds and hydrogen bond all name the same kind")
    func theSpellings() throws {
        for said in ["show hbonds between ATP and chain E",
                     "show h-bonds between ATP and chain E",
                     "show the hydrogen bond between ATP and chain E",
                     "display the hydrogen bonds between ATP and chain E"] {
            #expect(try render(said)
                    == "measure hydrogen bonds between ATP and chain E",
                    "`\(said)` did not become a measurement")
        }
    }

    /// **WITHOUT `between` IT IS REFUSED BY NAME.** A hydrogen bond is
    /// between two things and GAWP will not pick them; what is new is that
    /// the refusal says the form instead of naming a token.
    @Test("a measurement without its two things names the form")
    func withoutBetween() throws {
        for said in ["show hydrogen bonds", "show hydrogen bonds to the ligand",
                     "show contacts"] {
            do {
                let out = try render(said)
                Issue.record("`\(said)` became `\(out)`")
            } catch let e as GrammarError {
                let text = e.description
                #expect(text.contains("between <this> and <that>"),
                        "the refusal does not name the form: \(text)")
                #expect(!text.contains("Expected end of statement"),
                        "the old message came back: \(text)")
            }
        }
    }

    /// **THE ORDER, WHICH WAS THE DEFECT.** The rewrite changes the verb,
    /// and the verb-synonym expansion keys on the token captured at the top
    /// of `parse` — so with this rewrite placed before that expansion,
    /// `display hbonds between …` had its new `measure` replaced by `show`
    /// and came back *Expected end of statement, found "bonds"*. `show`
    /// worked and `display` did not, which is how it was found. Both are
    /// here because one of them passing is not evidence about the other.
    @Test("a synonym verb survives the rewrite")
    func synonymVerbsSurvive() throws {
        #expect(try render("display the hydrogen bonds between ATP and chain E")
                == "measure hydrogen bonds between ATP and chain E")
        #expect(try render("display contacts between chain A and chain B")
                == "measure contacts between chain A and chain B")
    }

    /// **AND AN ORDINARY `show` IS UNTOUCHED**, which is the whole risk: a
    /// rewrite keyed on the verb must not take a style or a noun with it.
    @Test("a show of atoms is still a show")
    func ordinaryShowsAreUntouched() throws {
        for said in ["show the protein as cartoon", "show the ligand",
                     "show the water as spheres", "show the disulfides",
                     "show the pocket as sticks"] {
            let out = try render(said)
            #expect(out.hasPrefix("show "),
                    "`\(said)` was rewritten to `\(out)`")
        }
    }

    /// **A MEASUREMENT IS STILL A MEASUREMENT.** The rewrite keys on `show`,
    /// so the `measure` form must come through unchanged — including the
    /// kinds this rewrite does not name, which are measured and not drawn as
    /// a line between two things.
    @Test("measure is untouched, including the kinds a line cannot draw")
    func measureIsUntouched() throws {
        #expect(try render("measure hydrogen bonds between the ligand and the protein")
                == "measure hydrogen bonds between the ligand and the protein")
        #expect(try render("measure the radius of gyration of the protein")
                == "measure the radius of gyration of the protein")
    }
}

/// **`add hydrogens` — AND THE ANSWER TO WHETHER A FIGURE CARRIES THEM.**
///
/// `V1_3.md` §3 left Marc the question: *"whether a figure should carry
/// riding hydrogens by default, which is Marc's to answer."* Answered on his
/// *"complete the list"*: **not by default.** A crystal structure's
/// hydrogens are not observed, so drawing them unasked would put something
/// in every figure that is not in the data.
///
/// `add` is therefore not a 27th verb. It is the word people type for what
/// `compute hydrogens` does, and that report now says plainly that nothing
/// was added — which it did not before, so a user who typed `add hydrogens`
/// read a sentence about 598 hydrogens and could reasonably believe the
/// structure had them.
@Suite("add hydrogens computes them and says they are not added")
struct AddHydrogensTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("every spelling becomes compute hydrogens")
    func theSpellings() throws {
        for said in ["add hydrogens", "add the hydrogens", "add protons",
                     "add hs", "add all hydrogens"] {
            let out = try render(said)
            #expect(out.hasPrefix("compute "), "`\(said)` became \(out)")
            #expect(out.contains("hydrogens"),
                    "`\(said)` lost the noun: \(out)")
        }
    }

    /// **AND NOTHING ELSE `add` COULD BEGIN.** The first version mapped the
    /// verb wholesale in the synonym table, which made `add a surface` into
    /// `compute a surface`, `add shadows` into `compute shadows` and `add
    /// the ligand` into `compute the ligand` — three sentences that mean
    /// something else, one of them a style request. They stay refused,
    /// where the model can ask.
    @Test("add anything else is still refused")
    func onlyHydrogens() throws {
        for said in ["add a surface", "add shadows", "add outlines",
                     "add the ligand", "add water"] {
            let out = try? render(said)
            #expect(out == nil,
                    "`\(said)` was given a meaning: \(out ?? "")")
        }
    }

    /// The noun is canonicalised as well as the verb, or the swap is worse
    /// than the refusal: `ComputeDispatch` matches on the word "hydrogen",
    /// so `compute protons` is a compute of something GAWP does not
    /// compute — a statement that parses and reports nothing.
    @Test("a synonym noun is canonicalised too")
    func theNounToo() throws {
        #expect(try render("add protons") == "compute hydrogens")
        #expect(try render("add hs") == "compute hydrogens")
    }
}
