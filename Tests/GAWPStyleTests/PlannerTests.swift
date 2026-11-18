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
        let plan = Self.planner("hide water").plan("tidy it up")
        #expect(plan.isReviewable)
        #expect(plan.normalised.isEmpty,
                "\(plan.normalised) recorded for a canonical step")
    }

    /// And a line the parser rejects outright takes the other branch, with the
    /// reason saying so rather than claiming a canonicality problem.
    @Test("an unparseable step is reported as unparseable")
    func unparseableRejected() {
        let plan = Self.planner("display the protein as cartoon")
            .plan("show me the fold")
        #expect(!plan.isReviewable)
        guard case .invalidStep(let line, let reason)? = plan.problem else {
            Issue.record("expected invalidStep"); return
        }
        #expect(line == "display the protein as cartoon")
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
