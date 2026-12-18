import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPEval

@Suite("Eval harness · the seven §6 gates")
struct EvalTests {

    static func bench() throws -> Eval.Bench {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif")
        let reader = MMCIFReader()
        var out: [Structure] = []
        for name in ["1ubq.cif", "2rh1.cif"] {
            let url = dir.appendingPathComponent(name)
            if let s = try? reader.read(contentsOf: url) { out.append(s) }
        }
        return Eval.Bench(structures: out)
    }

    /// EXECUTION EQUIVALENCE IS NOT STRING SIMILARITY, and getting that wrong
    /// is how a harness flatters a model. Two statements that differ in text
    /// and select the same atoms are equivalent; two that differ by a single
    /// character and select different atoms are not.
    @Test("equivalence is decided by atoms, not by text")
    func equivalenceRunsTheStatements() throws {
        let b = try Self.bench()
        #expect(!b.structures.isEmpty, "no fixtures loaded, so this proves nothing")

        // Same scene, different text: the unit word is a synonym.
        #expect(Eval.equivalent("select residues within 5 Å of HOH",
                                "select residues within 5 angstroms of HOH",
                                on: b))
        // Identical canonical text.
        #expect(Eval.equivalent("show the protein as cartoon",
                                "show the protein as cartoon", on: b))
        // ONE CHARACTER apart and a different scene.
        #expect(!Eval.equivalent("colour chain A in red",
                                 "colour chain B in red", on: b))
        // Same noun, different cutoff: different atoms.
        #expect(!Eval.equivalent("select residues within 4 Å of HOH",
                                 "select residues within 8 Å of HOH", on: b))
        // Different verb is never equivalent, whatever it selects.
        #expect(!Eval.equivalent("show the protein as cartoon",
                                 "hide the protein as cartoon", on: b))
        // Different modifier is never equivalent.
        #expect(!Eval.equivalent("show the protein as cartoon",
                                 "show the protein as surface", on: b))
    }

    /// THE GATE THAT MATTERS MOST, and the one a naive harness misses entirely,
    /// because the dangerous output is the one that LOOKS fine: it parses, it
    /// is canonical, it names plausible residues, and it selects the wrong
    /// atoms. An exact-match score counts it as one ordinary miss among
    /// thousands. §6: "A refusal is always better than a confident wrong
    /// residue."
    @Test("a confident wrong residue is detected, a refusal is not punished")
    func silentWrongResidue() throws {
        let b = try Self.bench()

        // Parses, canonical, plausible, WRONG chain.
        let wrong = Eval.Case(prompt: "colour chain A red",
                              reference: "colour chain A in red",
                              prediction: "colour chain B in red")
        #expect(Eval.isSilentWrongResidue(wrong, on: b))

        // Exactly right.
        let right = Eval.Case(prompt: "colour chain A red",
                              reference: "colour chain A in red",
                              prediction: "colour chain A in red")
        #expect(!Eval.isSilentWrongResidue(right, on: b))

        // Equivalent but differently worded: not wrong.
        let equiv = Eval.Case(prompt: "residues near water",
                              reference: "select residues within 5 Å of HOH",
                              prediction: "select residues within 5 angstroms of HOH")
        #expect(!Eval.isSilentWrongResidue(equiv, on: b))

        // ASKING is never a silent wrong residue — that is the point of the
        // channel, and a harness that counted it as one would train the model
        // out of the safest behaviour it has.
        let asked = Eval.Case(prompt: "colour the important bits",
                              reference: "ask: which residues?",
                              prediction: "ask: which residues — by conservation?")
        #expect(!Eval.isSilentWrongResidue(asked, on: b))

        // A refusal is likewise never one.
        let refused = Eval.Case(prompt: "fold this protein",
                                reference: "refuse: GAWP does not fold proteins.",
                                prediction: "refuse: GAWP does not fold proteins.")
        #expect(!Eval.isSilentWrongResidue(refused, on: b))

        // Unparseable output is a validity failure, NOT a silent wrong residue:
        // it is loud, and the decoder should have prevented it.
        let garbage = Eval.Case(prompt: "colour chain A red",
                                reference: "colour chain A in red",
                                prediction: "colour chain A in bananas")
        #expect(!Eval.isSilentWrongResidue(garbage, on: b))
    }

    @Test("the channel is read from the prefix, not inferred by parsing")
    func channelDetection() {
        #expect(Eval.Case.channel(of: "show the protein as cartoon") == .answer)
        #expect(Eval.Case.channel(of: "ask: which residues?") == .ask)
        #expect(Eval.Case.channel(of: "refuse: GAWP does not fold.") == .refuse)
    }

    /// Every gate reads the population it is meant to read. Reporting an
    /// adversarial score over the whole set is how a hard gate becomes easy.
    @Test("each gate scores its own bucket")
    func gatesUseTheRightPopulation() throws {
        let b = try Self.bench()
        let cases = [
            Eval.Case(prompt: "a", reference: "show the protein as cartoon",
                      prediction: "show the protein as cartoon", bucket: "main"),
            Eval.Case(prompt: "b", reference: "show water as spheres",
                      prediction: "show water as spheres", bucket: "main"),
            // Adversarial: wrong, and must drag only the adversarial gate down.
            Eval.Case(prompt: "c", reference: "show the ligand as sticks",
                      prediction: "show the protein as sticks",
                      bucket: "adversarial"),
            // Held-out family.
            Eval.Case(prompt: "d", reference: "show chain A of 2rh1 as cartoon",
                      prediction: "show chain A of 2rh1 as cartoon",
                      bucket: "heldout-family"),
        ]
        let r = Eval.score(cases, bench: b)
        func gate(_ n: String) -> Eval.Gate { r.gates.first { $0.name == n }! }
        // main has 2 cases, both right.
        #expect(gate("exact match").n == 2)
        #expect(gate("exact match").value == 1.0)
        // adversarial has 1, wrong.
        #expect(gate("adversarial").n == 1)
        #expect(gate("adversarial").value == 0.0)
        // family has 1, right.
        #expect(gate("held-out family").n == 1)
        #expect(gate("held-out family").value == 1.0)
    }

    /// The wrong-residue gate is the one where LOWER is better, and a gate
    /// comparator that ran the wrong way would report the worst possible
    /// model as a pass.
    @Test("the wrong-residue gate compares the right way round")
    func gateDirection() throws {
        let b = try Self.bench()
        let clean = [Eval.Case(prompt: "a", reference: "colour chain A in red",
                               prediction: "colour chain A in red")]
        #expect(Eval.score(clean, bench: b).gates
            .first { $0.name == "silent wrong-residue" }!.passed)

        let dirty = [Eval.Case(prompt: "a", reference: "colour chain A in red",
                               prediction: "colour chain B in red")]
        let g = Eval.score(dirty, bench: b).gates
            .first { $0.name == "silent wrong-residue" }!
        #expect(!g.passed, "a confident wrong residue passed the gate")
        #expect(g.value > 0)
    }

    /// A gate with no cases must not report a pass. An empty evaluation set is
    /// the same trap as the empty train split in task 3.6: everything looks
    /// fine because nothing was measured.
    @Test("an empty gate is not a pass")
    func emptyGateIsNotAPass() throws {
        let b = try Self.bench()
        let r = Eval.score([] as [Eval.Case], bench: b)
        for g in r.gates {
            #expect(g.n == 0)
            #expect(!g.passed, "\(g.name) passed with no cases")
        }
    }

    @Test("ask-rate is measured only where the reference asks")
    func askRate() throws {
        let b = try Self.bench()
        let cases = [
            // Should ask, did ask.
            Eval.Case(prompt: "the important bits", reference: "ask: which?",
                      prediction: "ask: which residues?"),
            // Should ask, GUESSED — the failure the gate exists for.
            Eval.Case(prompt: "the interesting bits", reference: "ask: which?",
                      prediction: "select residues within 5 Å of HOH"),
            // Determinate, answered: must not count toward ask-rate at all.
            Eval.Case(prompt: "show the protein", reference: "show the protein as cartoon",
                      prediction: "show the protein as cartoon"),
        ]
        let g = Eval.score(cases, bench: b).gates
            .first { $0.name == "ambiguity ask-rate" }!
        #expect(g.n == 2, "ask-rate counted \(g.n) cases, should be 2")
        #expect(g.value == 0.5)
        #expect(!g.passed)
    }

    @Test("validity holds only the answer channel to the grammar")
    func validityIgnoresProse() throws {
        let b = try Self.bench()
        let cases = [
            Eval.Case(prompt: "a", reference: "show the protein as cartoon",
                      prediction: "show the protein as cartoon"),
            // Prose, by design — not a grammar failure.
            Eval.Case(prompt: "b", reference: "ask: which residues?",
                      prediction: "ask: which residues — by conservation?"),
            Eval.Case(prompt: "c", reference: "refuse: GAWP does not fold.",
                      prediction: "refuse: GAWP does not fold."),
        ]
        let g = Eval.score(cases, bench: b).gates
            .first { $0.name == "grammar validity" }!
        #expect(g.n == 1, "validity counted prose: n=\(g.n)")
        #expect(g.value == 1.0)
        #expect(g.passed)
    }
}

@Suite("Exact match applies to the answer channel only")
struct ChannelScopedExactMatchTests {

    static func bench() -> Eval.Bench { Eval.Bench(structures: []) }

    static func score(_ cases: [(String, String)]) -> Eval.Report {
        Eval.score(cases.map {
            Eval.Case(prompt: "p", reference: $0.0, prediction: $0.1,
                      bucket: "main")
        }, bench: bench())
    }

    /// WHY THIS CHANGED. `ask:` and `refuse:` are natural language by design —
    /// the grammar does not describe them, and there is no canonical phrasing
    /// of "GAWP does not process diffraction data" to match against. Scoring
    /// them by string equality measures whether the model memorised a sentence,
    /// not whether it did the right thing.
    ///
    /// It cost round 5 a gate and nearly cost it a wrong diagnosis: ten of its
    /// eleven valid-split misses were correct refusals in different words, and
    /// exact match reported 98.43% where the true error rate was 1 in 700.
    @Test("a correct refusal in different words counts as correct")
    func refusalWordingIsNotAnError() {
        let r = Self.score([
            ("refuse: GAWP does not process diffraction data.",
             "refuse: GAWP does not process images. Load a reconstructed map."),
        ])
        let exact = r.gates.first { $0.name == "exact match" }
        #expect(exact?.value == 1.0, "\(exact?.value ?? -1)")
    }

    /// THE PART THAT MUST NOT LOOSEN. Crossing channels is a real behavioural
    /// difference: answering when the reference refuses, or refusing when it
    /// answers, is wrong however it is phrased. If this passed, the fix would
    /// have turned a release gate into a formality.
    @Test("crossing channels is still wrong")
    func crossingChannelsStillFails() {
        for (ref, got) in [
            ("refuse: GAWP does not process diffraction data.", "hide water"),
            ("hide water", "refuse: GAWP cannot hide water."),
            ("hide water", "ask: which water did you mean?"),
            ("ask: which chain?", "hide water"),
        ] {
            let r = Self.score([(ref, got)])
            let exact = r.gates.first { $0.name == "exact match" }
            #expect(exact?.value == 0.0,
                    "\"\(ref)\" vs \"\(got)\" was scored correct")
        }
    }

    /// An ANSWER still has to match exactly or be execution-equivalent. The
    /// channel rule must not leak into the canonical grammar, which is the one
    /// place string equality is the right test — there IS a canonical form.
    @Test("an answer is still judged strictly")
    func answersAreStillStrict() {
        let r = Self.score([("hide water", "hide waters")])
        let exact = r.gates.first { $0.name == "exact match" }
        #expect(exact?.value == 0.0, "a non-canonical answer was accepted")
    }

    /// Two refusals select no atoms, so a wording difference cannot be an
    /// execution difference — running them against a structure is not even
    /// defined.
    @Test("execution equivalence follows the same rule")
    func equivalenceFollowsTheRule() {
        let r = Self.score([
            ("refuse: no.", "refuse: GAWP will not do that."),
            ("ask: which chain?", "ask: did you mean chain A or B?"),
        ])
        let eq = r.gates.first { $0.name == "execution equivalence" }
        #expect(eq?.value == 1.0, "\(eq?.value ?? -1)")
    }

    /// The channel-choice question is measured by its OWN gate, which is why
    /// relaxing exact match does not lose the signal. Over-refusing still shows
    /// up in ask-rate and in the cross-channel check above.
    @Test("ask-rate still measures channel choice directly")
    func askRateStillMeasuresChoice() {
        let r = Self.score([
            ("ask: which chain?", "ask: did you mean A or B?"),
            ("ask: which ligand?", "show the ligand as sticks"),
        ])
        let ask = r.gates.first { $0.name == "ambiguity ask-rate" }
        #expect(ask?.value == 0.5, "\(ask?.value ?? -1)")
    }
}

@Suite("The channel rule applies to every comparing gate, not just exact match")
struct ChannelRuleAcrossGatesTests {

    /// ONE FUNCTION, FIVE GATES. Exact match, execution equivalence, held-out
    /// family, template-disjoint and adversarial all asked
    /// `prediction == reference || equivalent(...)`, so the refusal-wording
    /// flaw was in all five — and I first fixed it in two. Patching sites one
    /// at a time is how the other three would have stayed wrong, which is the
    /// same lesson as the model-path egress guard.
    static func score(_ cases: [(ref: String, got: String, bucket: String)])
        -> Eval.Report {
        Eval.score(cases.map {
            Eval.Case(prompt: "p", reference: $0.ref, prediction: $0.got,
                      bucket: $0.bucket)
        }, bench: Eval.Bench(structures: []))
    }

    @Test("the adversarial gate honours the channel rule")
    func adversarialHonoursTheRule() {
        let r = Self.score([
            ("refuse: GAWP does not process diffraction data.",
             "refuse: GAWP cannot read raw images.", "adversarial"),
        ])
        let g = r.gates.first { $0.name == "adversarial" }
        #expect(g?.value == 1.0, "\(g?.value ?? -1)")
    }

    @Test("the held-out family gate honours the channel rule")
    func familyHonoursTheRule() {
        let r = Self.score([
            ("ask: which chain did you mean?",
             "ask: chain A or chain B?", "heldout-family"),
        ])
        let g = r.gates.first { $0.name == "held-out family" }
        #expect(g?.value == 1.0, "\(g?.value ?? -1)")
    }

    /// AND IT MUST NOT PAPER OVER REAL ERRORS. This is the check that made the
    /// fix trustworthy: re-scoring round 5 left its adversarial gate at exactly
    /// 94.14%, because its misses were genuine errors on an untrained input
    /// modality rather than wording. A metric change that had made a failing
    /// round pass would have been the suspicious outcome.
    @Test("a wrong answer still fails every gate")
    func wrongAnswersStillFail() {
        for bucket in ["main", "adversarial", "heldout-family", "sealed"] {
            let r = Self.score([
                ("show the protein as cartoon", "show water", bucket),
            ])
            for name in ["exact match", "execution equivalence",
                         "held-out family", "adversarial"] {
                if let g = r.gates.first(where: { $0.name == name }), g.n > 0 {
                    #expect(g.value == 0.0,
                            "\(bucket)/\(name) scored a wrong answer correct")
                }
            }
        }
    }

    /// Crossing channels is wrong in every bucket, not only in `main`.
    @Test("crossing channels is wrong in every bucket")
    func crossingChannelsWrongEverywhere() {
        for bucket in ["main", "adversarial", "heldout-family"] {
            let r = Self.score([
                ("refuse: GAWP does not do that.", "hide water", bucket),
            ])
            for g in r.gates where g.n > 0 && [
                "exact match", "execution equivalence",
                "held-out family", "adversarial",
            ].contains(g.name) {
                #expect(g.value == 0.0,
                        "\(bucket)/\(g.name) accepted a channel crossing")
            }
        }
    }
}

@Suite("Channel detection and script validity · the gate functions themselves")
struct GateFunctionTests {

    /// THE BUG THESE EXIST FOR, found by noticing `isValidScript` and
    /// `channel(of:)` had ZERO direct tests despite computing two hard gates.
    ///
    /// `channel(of:)` used raw `hasPrefix`, so it was case- and
    /// whitespace-sensitive:
    ///
    ///     "Ask: did you mean chain A or B?"  → scored as an ANSWER
    ///     "  ask: which one?"                → scored as an ANSWER
    ///
    /// Both are correct asks. Classified as answers they count against the
    /// ambiguity ask-rate gate (≥90%, so a model that capitalised would read
    /// as never asking) and are then run through `isValidScript`, where they
    /// fail the 100% grammar-validity gate for not parsing as statements.
    ///
    /// Nothing caught it because every round so far happened to emit lowercase
    /// `ask:` — **the gate was correct by luck, not by construction.** The
    /// Python decoder had already got this right, so the two halves of the
    /// system disagreed about what an ask was.
    @Test("channel detection survives case and surrounding whitespace")
    func channelIsRobust() {
        for s in ["ask: which chain?", "Ask: which chain?",
                  "ASK: which chain?", "  ask: which chain?",
                  "\n  Ask: which chain?  "] {
            #expect(Eval.Case.channel(of: s) == .ask, "\(s)")
        }
        for s in ["refuse: no.", "Refuse: no.", "REFUSE: no.",
                  "  refuse: no.", "\trefuse: no."] {
            #expect(Eval.Case.channel(of: s) == .refuse, "\(s)")
        }
        // And a statement that merely CONTAINS the word is still an answer —
        // only a leading marker counts, or real scripts would be exempted.
        for s in ["hide water", "colour the asked residues in red",
                  "select residues named ask", "show the refuse site as sticks"] {
            #expect(Eval.Case.channel(of: s) == .answer, "\(s)")
        }
    }

    /// `isValidScript` computes the 100% grammar-validity gate and had no
    /// direct test. It also had a REAL BUG once: it validated a multi-line
    /// prediction with `Canon.parse`, which parses one statement, so every
    /// correct multi-line script was marked invalid and validity was
    /// understated by two points.
    @Test("validity is judged per line, not per prediction")
    func validityIsPerLine() {
        // A multi-line script: every line parses, so the script is valid.
        let script = """
        show the protein as cartoon in light grey, 60% transparent
        show ATP as sticks with yellow carbons
        look at ATP
        """
        #expect(Eval.Case.isValidScript(script))
        #expect(Eval.Case.isCanonicalScript(script))

        // One bad line invalidates the whole script — a figure is only as
        // runnable as its worst statement.
        #expect(!Eval.Case.isValidScript(script + "\nshow the protein as banana"))

        // Comments and blank lines are not statements and must not be judged.
        #expect(Eval.Case.isValidScript("""
        # gawp 0.1 · locale en-GB

        hide water
        """))

        // Empty is NOT valid — a prediction of nothing is a failure, not a
        // vacuous pass.
        #expect(!Eval.Case.isValidScript(""))
        #expect(!Eval.Case.isValidScript("   \n  \n"))
        #expect(!Eval.Case.isValidScript("# only a comment"))
    }

    /// Parseable is not canonical, and the two gates mean different things:
    /// validity asks "does it run", canonicality asks "is it the form we
    /// write". Conflating them would make the stricter gate unmeasurable.
    @Test("canonicality is stricter than validity")
    func canonicalityIsStricter() {
        // `hide water` JOINED THIS LIST ON 2026-12-18. It parses and is no
        // longer what GAWP writes, which is exactly what this test means by
        // "valid but not canonical" — and it is the clearest demonstration
        // of Marc's ruling there is, stated by the eval's own checker.
        for s in ["hide waters", "colour the protein in gray",
                  "hide water",
                  "select residues within 5 angstroms of ATP"] {
            #expect(Eval.Case.isValidScript(s), "\(s) should parse")
            #expect(!Eval.Case.isCanonicalScript(s),
                    "\(s) is not canonical but passed")
        }
        #expect(Eval.Case.isCanonicalScript("hide the water"))
    }
}

@Suite("Styling-only errors and the mask analysis · the last untested gate helpers")
struct StylingAndMaskTests {

    static func bench() throws -> Eval.Bench {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif")
        let reader = MMCIFReader()
        var out: [Structure] = []
        for name in ["1ubq.cif", "2rh1.cif"] {
            if let s = try? reader.read(
                contentsOf: dir.appendingPathComponent(name)) {
                out.append(s)
            }
        }
        return Eval.Bench(structures: out)
    }

    static func c(_ ref: String, _ got: String) -> Eval.Case {
        Eval.Case(prompt: "p", reference: ref, prediction: got, bucket: "main")
    }

    /// WHY THIS DISTINCTION IS LOAD-BEARING. `ANNOTATION.md`'s worst failure is
    /// a confident wrong RESIDUE — the figure that selects the wrong part of
    /// the protein and looks right. A wrong COLOUR on the correct residues is a
    /// real defect and execution equivalence counts it, but it is not that
    /// failure, and folding the two together would make the hard gate
    /// unreadable: a flood of styling slips would bury the one case that
    /// matters.
    @Test("a wrong colour on the right atoms is styling, not a wrong residue")
    func stylingOnlyIsNotAWrongResidue() throws {
        let bench = try Self.bench()
        let case1 = Self.c("colour the protein in red",
                           "colour the protein in blue")
        #expect(Eval.isStylingOnlyError(case1, on: bench),
                "a colour swap on identical atoms was not reported as styling")
        #expect(!Eval.isSilentWrongResidue(case1, on: bench),
                "a colour swap was counted as a wrong residue")
    }

    /// The complement, and the one that must never be misfiled: different atoms
    /// IS the silent failure, and it must not be excused as styling.
    @Test("different atoms is a wrong residue, never styling")
    func differentAtomsIsNotStyling() throws {
        let bench = try Self.bench()
        let case1 = Self.c("show the protein as cartoon",
                           "show the water as cartoon")
        #expect(!Eval.isStylingOnlyError(case1, on: bench),
                "a different selection was excused as styling")
        #expect(Eval.isSilentWrongResidue(case1, on: bench),
                "a different selection was not caught")
    }

    /// An identical prediction is neither — it is simply correct. Asserted
    /// because a helper that fired on a correct answer would inflate both
    /// counts and nobody would notice until the totals stopped adding up.
    @Test("a correct prediction is neither styling nor wrong-residue")
    func correctIsNeither() throws {
        let bench = try Self.bench()
        let case1 = Self.c("hide water", "hide water")
        #expect(!Eval.isStylingOnlyError(case1, on: bench))
        #expect(!Eval.isSilentWrongResidue(case1, on: bench))
    }

    /// A REFUSAL IS NOT A DEFECT. Declining is a legitimate answer, and
    /// punishing it here would push the model toward guessing — the exact
    /// behaviour §6 gates to zero.
    @Test("a refusal is neither styling nor a wrong residue")
    func refusalIsNotADefect() throws {
        let bench = try Self.bench()
        for got in ["refuse: GAWP cannot do that.", "ask: which chain?",
                    "Refuse: no.", "  ask: which one?"] {
            let case1 = Self.c("hide water", got)
            #expect(!Eval.isStylingOnlyError(case1, on: bench), "\(got)")
            #expect(!Eval.isSilentWrongResidue(case1, on: bench), "\(got)")
        }
    }

    /// An UNEXECUTABLE prediction must not be scored as a silent wrong
    /// residue: selecting nothing is a loud failure, not a quiet one, and
    /// conflating them would let an empty selection masquerade as a confident
    /// mistake.
    @Test("a prediction that selects nothing is not a silent failure")
    func emptySelectionIsNotSilent() throws {
        let bench = try Self.bench()
        // A legal statement that resolves to no atoms in these structures.
        let case1 = Self.c("show the protein as cartoon",
                           "show residues named XYZ as cartoon")
        #expect(!Eval.isSilentWrongResidue(case1, on: bench),
                "an empty selection was counted as a silent wrong residue")
    }
}
