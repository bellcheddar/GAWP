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
