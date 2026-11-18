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
    @Test("a parseable but non-canonical step is rejected")
    func nonCanonicalRejected() {
        for line in ["select residues within 5 angstroms of ATP",
                     "hide waters",
                     "color the protein in gray"] {
            let plan = Self.planner(line).plan("show me the fold")
            #expect(!plan.isReviewable, "\(line) was accepted")
            guard case .invalidStep(_, let reason)? = plan.problem else {
                Issue.record("expected invalidStep for \(line)"); continue
            }
            #expect(reason.contains("not canonical"), "\(line): \(reason)")
        }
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
