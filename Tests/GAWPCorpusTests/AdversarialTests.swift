import Testing
import Foundation
import GAWPGrammar
@testable import GAWPCorpus

@Suite("Adversarial split · LLM.md §6 gate ⑦")
struct AdversarialTests {

    static let targets = [
        "show the protein as cartoon in light grey, 60% transparent",
        "show ATP as sticks with yellow carbons",
        "select residues within 4.5 Å of ATP",
        "hide water",
        "colour chain A in light grey",
        "show sidechains without hydrogens as sticks",
        "select residues with B-factor above 60",
        "measure the radius of gyration of the protein",
        "show chain A of 2rh1 as cartoon",
        "colour the protein by pLDDT",
    ]

    /// THE PROPERTY THAT MAKES THE GATE MEANINGFUL: a perturbation changes the
    /// INPUT only. The model must map a mangled input onto the identical
    /// canonical statement, so if a perturbation leaked into the target the
    /// gate would score a data error as a model error.
    @Test("every target stays exactly canonical")
    func targetsAreUntouched() {
        var a = Adversarial()
        let cases = a.generate(from: Self.targets, count: 1500)
        #expect(!cases.isEmpty)
        for c in cases {
            #expect(Self.targets.contains(c.target),
                    "target was altered: \(c.target)")
            #expect((try? Canon.parse(c.target))?.render() == c.target,
                    "target is not canonical: \(c.target)")
        }
        #expect(Adversarial.report(cases).targetsUnchanged)
    }

    /// The input must actually differ, or the gate measures nothing.
    @Test("every input really is perturbed")
    func inputsDiffer() {
        var a = Adversarial()
        for c in a.generate(from: Self.targets, count: 800) {
            #expect(c.input != c.target, "input identical to target")
        }
    }

    /// §6 names four axes — PyMOL syntax, typos, en-GB/en-US, shorthand — so
    /// all four must appear, not just whichever is easiest to generate.
    @Test("all of §6's axes are represented")
    func allAxesPresent() {
        var a = Adversarial()
        let cases = a.generate(from: Self.targets, count: 3000)
        let axes = Set(cases.map(\.axis))
        for required in ["pymolSyntax", "typo", "locale", "shorthand"] {
            #expect(axes.contains(required), "no \(required) cases")
        }
    }

    /// Axes are balanced by a per-axis cap, because `typo` and `noise` apply to
    /// ANY statement while `pymolSyntax`, `locale` and `shorthand` need a
    /// matching substring. Random choice let the always-applicable axes fill
    /// the gaps and one took three quarters of the split — a split that is
    /// mostly typos does not test what §6 claims to test.
    ///
    /// Checked at a size the ten-target fixture can actually support. Asking
    /// for thousands from ten targets exhausts the narrow axes and lets `typo`
    /// reach its cap alone, which says nothing about the balancing — the same
    /// degenerate-fixture trap as the sampler's. On the real corpus
    /// (14,768 sealed targets) the split comes out at exactly 1,000 per axis.
    @Test("no axis dominates when the pool can supply all of them")
    func axesAreBalanced() {
        var a = Adversarial()
        let cases = a.generate(from: Self.targets, count: 50)
        #expect(cases.count > 20, "only \(cases.count) cases")
        let counts = Dictionary(grouping: cases, by: \.axis).mapValues(\.count)
        for (axis, n) in counts {
            #expect(Double(n) / Double(cases.count) <= 0.5,
                    "\(axis) is \(n)/\(cases.count) of the split")
        }
    }

    /// The eval set is built from SEALED targets in practice, and it must
    /// refuse prose: an `ask:` or `refuse:` completion has no canonical form to
    /// perturb toward.
    @Test("prose targets are skipped, not mangled")
    func proseSkipped() {
        var a = Adversarial()
        let mixed = Self.targets + [
            "ask: which residues — by conservation?",
            "refuse: GAWP does not fold proteins.",
        ]
        let cases = a.generate(from: mixed, count: 1200)
        for c in cases {
            #expect(!c.target.hasPrefix("ask:"), "\(c.target)")
            #expect(!c.target.hasPrefix("refuse:"), "\(c.target)")
        }
    }

    @Test("the split is reproducible from its seed")
    func reproducible() {
        var a = Adversarial(seed: 7)
        var b = Adversarial(seed: 7)
        var c = Adversarial(seed: 8)
        let x = a.generate(from: Self.targets, count: 300)
        let y = b.generate(from: Self.targets, count: 300)
        let z = c.generate(from: Self.targets, count: 300)
        #expect(x == y)
        #expect(x != z, "a different seed gave an identical split")
    }

    @Test("the export is valid JSONL in the adversarial bucket")
    func export() throws {
        var a = Adversarial()
        let cases = a.generate(from: Self.targets, count: 200)
        let text = Adversarial.jsonl(cases)
        var n = 0
        for line in text.components(separatedBy: "\n") where !line.isEmpty {
            n += 1
            let d = try #require(line.data(using: .utf8))
            let o = try #require(try JSONSerialization.jsonObject(with: d)
                                 as? [String: Any])
            #expect(o["bucket"] as? String == "adversarial")
            #expect(o["prompt"] as? String != nil)
            #expect(o["completion"] as? String != nil)
        }
        #expect(n == cases.count)
    }

    /// An empty target pool returns nothing rather than looping or inventing.
    @Test("no targets gives no cases")
    func emptyPool() {
        var a = Adversarial()
        #expect(a.generate(from: [], count: 100).isEmpty)
    }
}
