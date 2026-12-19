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
    /// **A MEASUREMENT WITHOUT ITS TWO THINGS TAKES THE DEFAULT —
    /// 2026-12-19.**
    ///
    /// This test asserted a refusal, and the refusal it checked
    /// (`GrammarError.measurementNeedsTwo`) has been retired: its message
    /// said GAWP "will not choose" the two sides, and Marc's
    /// `default-not-refusal` ruling chose them — the whole structure, with a
    /// note. Refusing the `show` spelling while `measure hydrogen bonds`
    /// obeyed was two answers to one question.
    ///
    /// What the old test really guarded is kept: the sentence must not come
    /// back as *Expected end of statement*, and must not become a show of a
    /// thing CALLED "hydrogen bonds".
    @Test("a measurement without its two things takes the default")
    func withoutBetween() throws {
        for said in ["show hydrogen bonds", "show hydrogen bonds to the ligand",
                     "show contacts"] {
            let st = try Canon.parse(said)
            #expect(st.verb == .measure, "`\(said)` is not a measurement")
            #expect(st.supplied.contains { $0.contains("no selection was named") }
                        || st.modifiers.contains { $0.kind == .betweenAnd },
                    "`\(said)` supplied no subject and named none: \(st.render())")
            let out = st.render()
            #expect(!out.contains("as sticks"),
                    "`\(said)` became a style again: \(out)")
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
    ///
    /// **`add shadows` AND `add outlines` LEFT THIS LIST ON 2026-12-19**,
    /// when `rewriteAddDecoration` was finally wired in. The rationale above
    /// is about `add` not becoming `compute` — and it still holds for every
    /// case left here, because a computation can invent atoms. A decoration
    /// routes to `show … with …` instead, which invents nothing; under
    /// Marc's default-not-refusal ruling the object is everything and
    /// `Canon` says so.
    ///
    /// **`add hydrogens` IS STILL THE COMPUTATION**, and the order of the
    /// two rewrites is what keeps it so — see the comment at the call site.
    /// It is asserted next door rather than here.
    @Test("add anything else is still refused")
    func onlyHydrogens() throws {
        for said in ["add a surface", "add the ligand", "add water",
                     "add a cartoon", "add the protein"] {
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

/// **A FILTER'S TARGET MAY BE DESCRIBED, AND ONE SHAPE OF DESCRIPTION WAS
/// BEING SPLIT IN TWO.**
///
/// `select residues coordinating the manganese` is one of fable's 323 and
/// canonicalises to `within 2.8 Å of atoms of element MN` — a sentence GAWP
/// writes itself. It came back *"nothing in this structure is called
/// 'atoms'"*: `describedTarget` required `np.filters`, an element phrase
/// puts its filter in `postFilters`, so the guard threw and the caller fell
/// back to `consumeName()`, which stops at `of`. The target became the bare
/// word `atoms` and `of element MN` was parsed as a second filter on the
/// outer phrase.
@Suite("a described filter target")
struct DescribedTargetTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// `NounPhrase.filters` is `adjectives + postFilters`, so it is already
    /// every filter in reading order — adding `postFilters` to it, as the
    /// first version of this helper did, counted each one twice.
    private func filters(_ s: String) throws -> [String] {
        guard case .noun(let n)? = try Canon.parse(s).object else { return [] }
        return n.filters.map(\.canonical)
    }

    /// **ONE FILTER, NOT TWO.** The count is the test: two filters on the
    /// outer phrase is the defect, whatever the rendered text looks like.
    @Test("an element target is one filter on the outer phrase")
    func elementTargetIsOneFilter() throws {
        let f = try filters("select residues coordinating the manganese")
        #expect(f.count == 1, "\(f)")
        #expect(f.first == "within 2.8 Å of atoms of element MN", "\(f)")
    }

    /// The greek-letter atom phrases take the same route.
    @Test("an alpha-carbon target is one filter too")
    func greekTargetIsOneFilter() throws {
        let f = try filters("select residues within 4 Å of alpha carbons")
        #expect(f.count == 1, "\(f)")
        #expect(f.first?.contains("named CA") == true, "\(f)")
    }

    /// **AND THE TARGETS THAT ALREADY WORKED STILL DO.** An adjective-only
    /// description, and a plain name.
    @Test("an adjective target and a named target are unchanged")
    func theOnesThatWorked() throws {
        #expect(try render("select residues within 4 Å of all acidic residues")
                == "select residues within 4 Å of acidic residues")
        #expect(try render("select residues within 5 Å of the ligand")
                == "select residues within 5 Å of the ligand")
        #expect(try render("select residues within 4 Å of ATP")
                == "select residues within 4 Å of ATP")
    }

    /// **`named X` BELONGS TO THE TARGET; A CLAUSE DOES NOT.**
    ///
    /// Both say something about the target, and only one of them is
    /// unambiguous: in `within 4 Å of residues that moved more than 2 Å`
    /// the clause is as likely to describe the residues being SELECTED, so
    /// §5 gives it to the outer phrase and the engine's message names the
    /// way round it. `named ASP` can only describe the target.
    /// **THE CLAUSE HALF OF THIS IS NOT PROVED BY MUTATION.** Letting any
    /// filter onto the target leaves this test passing, because the clause
    /// parse fails inside `describedTarget` for its own reasons rather than
    /// because the rule excluded it. `FlatFilterMessageTests` is the
    /// conclusive one for that half: it fails when the engine's message
    /// changes, and that message is only reachable when the clause has been
    /// left with the outer phrase.
    @Test("named belongs to the target and a clause does not")
    func whichFiltersTheTargetTakes() throws {
        let named = try filters(
            "select residues within 4 Å of residues named ASP")
        #expect(named.count == 1, "\(named)")
        let clause = try filters(
            "select residues within 4 Å of ATP that moved more than 2 Å from wild type")
        #expect(clause.count == 2, "\(clause)")
    }

    /// **THE SAME TEXT MUST PARSE ONE WAY.** `select residues coordinating
    /// the manganese` canonicalises to `within 2.8 Å of atoms of element
    /// MN`, and the two routes disagreed about that text: the typed
    /// sentence gave the target its description, and re-reading the
    /// canonical form split it into two filters that resolved to "nothing
    /// in this structure is called 'atoms'".
    ///
    /// A script saved from the app therefore resolved differently from the
    /// session that wrote it — the one failure §1 exists to prevent, and
    /// invisible to `canon(canon(x)) == canon(x)` because the TEXT is
    /// stable and only the tree differs.
    @Test("the canonical text parses as the sentence that produced it")
    func canonicalTextParsesTheSameWay() throws {
        let typed = "select residues coordinating the manganese"
        let canonical = try render(typed)
        #expect(canonical == "select residues within 2.8 Å of atoms of element MN",
                "\(canonical)")
        let a = try filters(typed)
        let b = try filters(canonical)
        #expect(a == b, "typed \(a) vs canonical \(b)")
    }
}

/// **`show a transparent surface` — AN ARTICLE AND AN ADJECTIVE.**
///
/// The last of fable's 323 that was dead for a reason the language could
/// fix. `rewriteStyleFirst` skipped only `the`, so `show a surface` left the
/// article where the noun should be and rendered **`show a as surface`** — a
/// sentence about a thing called "a", which parses, reads as nonsense and
/// selects nothing. `generate a surface for the protein` and `make me a
/// surface` both reach that rewrite, so the indefinite article is the
/// commoner one.
@Suite("an article and an adjective in front of a style")
struct StyleArticleAndAdjectiveTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("an indefinite article is not the object")
    func theArticleIsNotTheObject() throws {
        #expect(try render("show a surface") == "show atoms as surface")
        #expect(try render("show an envelope") != "show an as envelope")
        #expect(try render("show the surface") == "show atoms as surface")
        #expect(try render("show a cartoon") == "show atoms as cartoon")
    }

    /// **THE ADJECTIVE BECOMES THE DECORATION THE GRAMMAR ALREADY HAS**, at
    /// the figure convention of 50% — written into the script, so it is
    /// visible and changeable rather than a hidden default.
    @Test("transparent moves to the tail as a percentage")
    func transparentBecomesAPercentage() throws {
        #expect(try render("show a transparent surface")
                == "show atoms as surface, 50% transparent")
        #expect(try render("show a transparent surface of the protein")
                == "show the protein as surface, 50% transparent")
    }

    /// **AND A STATED PERCENTAGE IS UNTOUCHED**, which is the risk: a
    /// rewrite that supplied its own number over the user's would be worse
    /// than the dead end it replaces.
    @Test("a percentage the user wrote wins")
    func theUsersNumberWins() throws {
        #expect(try render("show the protein as surface, 70% transparent")
                == "show the protein as surface, 70% transparent")
        #expect(try render("show both as cartoon, 70% transparent")
                == "show both as cartoon, 70% transparent")
    }
}
