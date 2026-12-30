import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Planner · LLM.md §2 job ③")
struct PlannerTests {

    static func planner(_ reply: String?,
                        known: [String] = []) -> Planner {
        Planner(model: "offtheshelf-27b-4bit",
                context: .current(known: known),
                complete: { _ in reply })
    }

    /// TASK 3.13'S ACCEPTANCE CRITERION: "multi-step request yields a
    /// reviewable script, never direct mutation."
    ///
    /// Enforced by type rather than by discipline — `Plan` has no `apply` and
    /// `plan()` takes no scene, so there is no expression that could mutate.
    /// The only route to the scene is `approve()`, which returns echoes for the
    /// command layer to run, exactly as a typed utterance would. The planner
    /// gets no privileged channel.
    @Test("a multi-step request yields a reviewable script and mutates nothing")
    func reviewableNeverDirect() throws {
        let p = Self.planner("""
            # the fold, de-emphasised
            show the protein as cartoon in light grey, 60% transparent
            # the ligand, as the subject
            show ATP as sticks with yellow carbons
            # the contacts that explain the pose
            show sidechains within 4.5 Å of ATP as sticks with cyan carbons
            # solvent is noise here
            hide water
            """)
        let plan = p.plan("make me a figure of the ATP site")
        #expect(plan.isReviewable)
        #expect(plan.steps.count == 4)
        #expect(plan.authoredWith == "offtheshelf-27b-4bit")
        // Every step carries its reason: a step that cannot say why cannot be
        // reviewed.
        for s in plan.steps {
            #expect(s.rationale != "no rationale given", "\(s.line)")
        }

        // Nothing has happened yet.
        var scene = JournalledScene()
        #expect(scene.mutations == 0)

        // Approval produces echoes, which the command layer runs — the same
        // path a typed utterance takes.
        let echoes = plan.approve()
        #expect(echoes.count == 4)
        for e in echoes {
            #expect(e.isRunnable)
            _ = try CommandLayer.run(e, on: &scene)
        }
        #expect(scene.mutations == 4)
        #expect(scene.invariantHolds)
        #expect(scene.scene.script == plan.script)
    }

    /// A plan that half-parses is WORSE than one rejected: the user approves
    /// the readable part and inherits the rest. A 24B model with the grammar in
    /// context will still occasionally emit something the parser merely
    /// tolerates, so the whole plan is refused on any bad step.
    @Test("one bad step rejects the whole plan")
    func oneBadStepRejectsAll() {
        let p = Self.planner("""
            show the protein as cartoon
            show ATP as banana
            hide water
            """)
        let plan = p.plan("figure please")
        #expect(!plan.isReviewable)
        guard case .invalidStep(let line, _)? = plan.problem else {
            Issue.record("expected invalidStep, got \(String(describing: plan.problem))")
            return
        }
        #expect(line == "show ATP as banana")
        #expect(plan.approve().isEmpty, "a rejected plan produced echoes")
    }

    /// Parseable but NOT canonical is also rejected. Otherwise the script a
    /// user approved would differ from the line stored in the file.
    ///
    /// The line has to be one the parser really accepts and then rewrites —
    /// `select residues within 5 angstroms of ATP` canonicalises to `5 Å`, and
    /// `hide waters` to `hide water`. An earlier version used `display the
    /// protein as cartoon`, which is not parseable at all (`display` is a
    /// paraphrase the TRANSLATOR handles, not a verb), so it exercised the
    /// does-not-parse branch instead and the test proved nothing about
    /// canonicality.
    /// BEHAVIOUR CHANGED, deliberately. This test used to assert that a
    /// parseable but non-canonical step FAILED THE WHOLE PLAN. That was
    /// defensible — the planner is handed the exact vocabulary, so `gray` for
    /// `grey` means it ignored its instructions — but the failure mode was
    /// wrong: a six-step plan was discarded because one distance came back as
    /// `5.0 Å`, and the user got nothing for a difference the parser had
    /// already resolved.
    ///
    /// `LLM.md` §3 settles it: the planner "only decides *what*, with the
    /// grammar and translator guaranteeing syntax". Normalising IS the grammar
    /// guaranteeing syntax, and the user reviews the canonical rendering either
    /// way — so normalising never shows them anything worse than rejection
    /// would have. It shows them something.
    ///
    /// The diagnostic value is kept rather than thrown away: every
    /// normalisation is recorded, so planner drift stays visible.
    @Test("a parseable but non-canonical step is normalised, and the drift recorded")
    func nonCanonicalNormalised() {
        for line in ["select residues within 5 angstroms of ATP",
                     "hide waters",
                     "colour the protein in gray"] {
            let plan = Self.planner(line).plan("show me the fold")
            #expect(plan.isReviewable, "\(line) was rejected, not normalised")
            #expect(plan.problem == nil)
            // The step the user reviews is canonical.
            let rendered = plan.script.joined(separator: " · ")
            #expect(rendered != line,
                    "\(line) was accepted unchanged rather than normalised")
            #expect(try! Canon.parse(plan.script[0]).render() == plan.script[0],
                    "\(plan.script[0]) is not canonical")
            // And the drift is reported rather than absorbed.
            #expect(plan.normalised.count == 1,
                    "\(line) recorded \(plan.normalised.count) normalisations")
            #expect(plan.normalised.first?.from == line)
        }
    }

    /// THE BUG THAT MADE MULTI-STEP PLANNING IMPOSSIBLE.
    ///
    /// `known` was a `let`, so a `call that the pocket` step never made
    /// `the pocket` available to a later step — and every plan that defined a
    /// name and then used it was rejected. That is the most natural multi-step
    /// shape there is, and the worked example in the planner's own preamble
    /// demonstrates exactly it, so the model was following its instructions
    /// and being refused for doing so.
    ///
    /// `Session.execute` already did this at RUN time (`names[name] = prior`
    /// on a `.call` verb), so the planner was simply not modelling semantics
    /// the runtime already had.
    ///
    /// Found by running the real 30B planner end to end rather than by
    /// reasoning about the code: three successive prompt fixes all produced the
    /// same rejection, which is what pointed at the parser instead of the
    /// model.
    @Test("a name defined by an earlier step is usable by a later one")
    func callThatDefinesAName() {
        let script = """
        select sidechains within 4.5 Å of ATP
        call that the pocket
        show the pocket as sticks with cyan carbons
        """
        let plan = Self.planner(script).plan("highlight the ATP site")
        #expect(plan.isReviewable,
                "\(String(describing: plan.problem))")
        #expect(plan.steps.count == 3)
        #expect(plan.script.last == "show the pocket as sticks with cyan carbons")
    }

    /// And the scoping is ORDERED: using a name before the step that defines it
    /// must still fail, or the check would be worthless.
    @Test("a name used before it is defined is still rejected")
    func orderStillMatters() {
        let script = """
        show the pocket as sticks
        select sidechains within 4.5 Å of ATP
        call that the pocket
        """
        let plan = Self.planner(script).plan("highlight the site")
        #expect(!plan.isReviewable, "forward reference was accepted")
        guard case .invalidStep(_, let reason)? = plan.problem else {
            let got = "expected invalidStep, got "
                    + "\(String(describing: plan.problem))"
            Issue.record("\(got)")
            return
        }
        #expect(reason.contains("nothing has defined"), "\(reason)")
    }

    /// An already-canonical step records NO normalisation, or the signal would
    /// be noise — every plan would look like it had drifted.
    @Test("a canonical step records no normalisation")
    func canonicalRecordsNothing() {
        let plan = Self.planner("hide the water").plan("tidy it up")
        #expect(plan.isReviewable)
        #expect(plan.normalised.isEmpty,
                "\(plan.normalised) recorded for a canonical step")
    }

    /// And a line the parser rejects outright takes the other branch, with the
    /// reason saying so rather than claiming a canonicality problem.
    @Test("an unparseable step is reported as unparseable")
    func unparseableRejected() {
        // **THE EXAMPLE MOVED, THE CLAIM DID NOT.** This read `display the
        // protein as cartoon`, which became good English on 2026-11-26 when
        // `display` joined `show` in the synonym table. `make it pretty`
        // replaces it and should stay unparseable: fable collected seven
        // `make` sentences and found one meant show-as-a-style, two colour,
        // one transparency, one "build me a surface" and two were taste —
        // so `make` is deliberately NOT a synonym, and a request with no
        // definite action in it is exactly what this branch is for.
        // **AND MOVED AGAIN ON 2026-12-30**, when Marc ruled that `make it
        // pretty` is given the press style and told so. `make it better`
        // asks for an improvement and names no direction, and stays here.
        let plan = Self.planner("make it better")
            .plan("show me the fold")
        #expect(!plan.isReviewable)
        guard case .invalidStep(let line, let reason)? = plan.problem else {
            Issue.record("expected invalidStep"); return
        }
        #expect(line == "make it better")
        #expect(reason.contains("does not parse"), "\(reason)")
    }

    /// The same executability check the command layer makes. A plan built on a
    /// name nothing has defined produces an empty selection at run time —
    /// INTERFACE.md §0's PyMOL tell 7 — and it must not reach review.
    @Test("a step naming something undefined is rejected")
    func undefinedNameRejected() {
        let p = Self.planner("colour the allosteric pocket in yellow")
        let plan = p.plan("highlight the allosteric site")
        #expect(!plan.isReviewable)
        guard case .invalidStep(_, let reason)? = plan.problem else {
            Issue.record("expected invalidStep"); return
        }
        #expect(reason.contains("nothing has defined"), "\(reason)")

        // Once the user HAS named it, the same plan is fine.
        let p2 = Self.planner("colour the allosteric pocket in yellow",
                              known: ["the allosteric pocket"])
        #expect(p2.plan("highlight it").isReviewable)
    }

    /// §2 job ② is deliberately not a model job, so the planner is told never
    /// to invent a residue number and asking instead is the correct behaviour.
    @Test("needing a fact it was told not to invent is an answer, not a failure")
    func needsFact() {
        let p = Self.planner("ask: which residues form the allosteric site?")
        let plan = p.plan("show the allosteric site")
        #expect(!plan.isReviewable)
        guard case .needsFact(let q)? = plan.problem else {
            Issue.record("expected needsFact"); return
        }
        #expect(q.contains("allosteric"))
        #expect(plan.approve().isEmpty)
    }

    @Test("a refusal is carried through")
    func refusal() {
        let p = Self.planner("refuse: GAWP does not run molecular dynamics.")
        let plan = p.plan("simulate this for 100 ns and show me the movie")
        guard case .refused(let r)? = plan.problem else {
            Issue.record("expected refused"); return
        }
        #expect(r.contains("molecular dynamics"))
        #expect(plan.approve().isEmpty)
    }

    /// The context is built from the LIVE tables, not hand-written into a
    /// prompt — the same reason the corpus generator reads GrammarVocabulary.
    /// A planner prompt with its own copy of the style names drifts the moment
    /// a style is added, and the drift is invisible.
    @Test("the context is built from the live vocabulary")
    func contextIsLive() {
        let c = Planner.Context.current()
        #expect(c.styles == GrammarVocabulary.styles)
        #expect(c.colours == GrammarVocabulary.hues)
        #expect(c.verbs == GrammarVocabulary.verbs)
        #expect(c.entities == GrammarVocabulary.entities)
        #expect(!c.verbs.isEmpty)
        #expect(!c.entities.isEmpty)

        let pre = c.preamble
        // The grammar really is in context.
        #expect(pre.contains("cartoon"))
        #expect(pre.contains("show"))
        // And so are the tool schemas (§2 job ②).
        #expect(pre.contains("sifts"))
        #expect(pre.contains("dssp"))
        // Including the instruction that keeps job ② out of the model.
        #expect(pre.contains("Never invent a residue number"))
    }

    /// THE PREAMBLE IS A CONTRACT WITH THE PARSER, and the two can drift.
    ///
    /// Every gap found by running the real planner was a thing the parser
    /// required and the prompt never said: that `measure` takes a closed set,
    /// that filters chain by juxtaposition, that an `ask:` line is how to ask,
    /// that there are no quoted strings. Each was a silent mismatch, so each is
    /// now asserted — a prompt that stops teaching one of these would fail here
    /// rather than in a plan nobody could explain.
    @Test("the preamble teaches what the parser actually requires")
    func preambleMatchesTheParser() {
        let pre = Planner.Context.current().preamble

        // `measure` takes a CLOSED set, read from the live table. A verb list
        // says `measure` is a word; it cannot say it takes one of ten named
        // quantities, and the planner invented `measure distances from …`
        // while holding the verb list in context.
        #expect(!GrammarVocabulary.measurables.isEmpty)
        for kind in GrammarVocabulary.measurables {
            #expect(pre.contains(kind),
                    "the preamble never names the measurable \(kind)")
        }

        // How to ask. `Planner.parse` had handled `ask:` all along; nothing
        // had told the model it existed, so it produced unparseable prose.
        #expect(pre.contains("ask:"), "the preamble never shows how to ask")
        #expect(pre.lowercased().contains("asking is a correct answer")
                || pre.lowercased().contains("ask"),
                "asking is not presented as legitimate")

        // Filters intersect by adjacency; the grammar rejects `and` outright.
        #expect(pre.lowercased().contains("juxtaposition")
                || pre.contains("named HIS within"),
                "the preamble never shows filters chaining")

        // No quoted strings anywhere in the language. This one needed an
        // explicit list of WRONG forms — stating it positively did not displace
        // the pattern the model brought with it.
        #expect(pre.contains("NO QUOTED STRINGS")
                || pre.lowercased().contains("quoted string"),
                "the preamble never rules out quoted strings")
        #expect(pre.contains("NEVER"),
                "the preamble has no explicit list of wrong forms")

        // A style is not an entity — the very first failure.
        #expect(pre.contains("show cartoon"),
                "the preamble never warns against a style as an entity")
    }

    /// The worked example in the preamble must itself be legal GAWP, or the
    /// prompt teaches the model to be wrong. And it must carry NO LITERALS to
    /// leak: `load 1abc` in an earlier version was copied straight into a real
    /// plan as a fabricated accession that parsed cleanly.
    @Test("the preamble's worked example is legal and leaks no literals")
    func exampleIsLegalAndLeaksNothing() throws {
        let pre = Planner.Context.current().preamble
        // No PDB-accession-shaped literal anywhere in the prompt.
        #expect(!pre.contains("1abc"),
                "the example still carries the accession that leaked")
        // The example's statements parse and are canonical.
        for line in ["show the protein as cartoon in light grey, 60% transparent",
                     "show ATP as sticks with yellow carbons",
                     "measure hydrogen bonds between ATP and those sidechains",
                     "look at ATP"] {
            #expect(pre.contains(line),
                    "the example no longer contains \(line)")
            let parsed = try Canon.parse(line)
            #expect(parsed.render() == line,
                    "the example teaches a non-canonical line: \(line)")
        }
    }

    @Test("an empty or unusable reply is handled, not crashed on")
    func degenerateReplies() {
        #expect(!Self.planner(nil).plan("figure").isReviewable)
        #expect(!Self.planner("").plan("figure").isReviewable)
        #expect(!Self.planner("   \n  \n").plan("figure").isReviewable)
        #expect(!Self.planner("show the protein as cartoon").plan("").isReviewable)
    }

    /// A plan is by definition authored, unlike canonical input, so its script
    /// must always name the model (§7).
    @Test("an approved plan is attributed to the planner model")
    func attribution() throws {
        let p = Self.planner("show the protein as cartoon\nhide water")
        let plan = p.plan("simple figure")
        var scene = JournalledScene()
        for e in plan.approve() {
            let card = try CommandLayer.run(e, on: &scene)
            #expect(card.chips.contains { $0.source == .authored
                                       && $0.detail == "offtheshelf-27b-4bit" })
        }
        let text = scene.scene.scriptText(authoredWith: plan.authoredWith)
        let stamp = try #require(try Script.parse(text).stamp)
        #expect(stamp.authoredWith == "offtheshelf-27b-4bit")
        #expect(!stamp.isDeterministicReplay)
    }
}

@Suite("A plan is an authored script · LLM.md §7, task 3.12")
struct PlanStampTests {

    /// Task 3.12's criterion is "`LLM.md` §7 format present in every AUTHORED
    /// file", and **a plan is authored by definition** — it is the one kind of
    /// script that cannot have been typed by a human.
    ///
    /// `gawp-cli plan` printed `# planned by <model>`, which named the model
    /// but was not the stamp, so a saved plan did not identify itself to any
    /// tool reading the header — including GAWP's own parser.
    @Test("a planned script's stamp round-trips and says it was model-authored")
    func plannedScriptCarriesTheStamp() throws {
        let model = "models/planner_qwen3-30b-a3b_4bit"
        let stamp = ScriptStamp(locale: .enGB, authoredWith: model)
        let line = stamp.render()

        // The §7 format, recovered by the real parser rather than by matching
        // the string this test just built.
        let back = try #require(ScriptStamp.parse(line))
        #expect(back == stamp)
        #expect(back.authoredWith == model)
        #expect(back.locale == .enGB)

        // THE DISTINCTION §7 EXISTS FOR: a model-authored script is not a
        // deterministic replay, and saying so is the whole point of recording
        // which checkpoint wrote it.
        #expect(!back.isDeterministicReplay,
                "a model-authored plan claimed to be a deterministic replay")

        // A hand-written script makes the opposite claim, and both halves have
        // to travel or the distinction is unauditable.
        let hand = ScriptStamp()
        #expect(hand.isDeterministicReplay)
        #expect(hand.authoredWith == nil)
    }

    /// The stamp must survive being written into a file and read back as part
    /// of a whole script, not just parsed in isolation.
    @Test("a stamped plan parses as a script with its header intact")
    func stampedPlanParsesAsAScript() throws {
        let model = "planner-test"
        let text = """
        \(ScriptStamp(locale: .enGB, authoredWith: model).render())
        # REVIEW BEFORE RUNNING — 2 step(s) proposed, nothing has been applied
        hide water
        show the protein as surface
        """
        let script = try Script.parse(text)
        #expect(script.statements.count == 2)
        #expect(script.locale == .enGB)
        // The comment lines are not statements — a review banner must not
        // become something that runs.
        #expect(script.statements.allSatisfy { !$0.render().hasPrefix("#") })
    }
}
