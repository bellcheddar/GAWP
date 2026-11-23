import Testing
@testable import GAWPStyle

/// **The comparison that turns "run it through both and read them" into a
/// build failure.**
///
/// Every round of this audit found the same shape: the CLI acts on a
/// statement and the app drops it. `with shadows`, the lasso, `align`,
/// `compute`, a failed `measure`, `load "x.cif" as the mutant` -- six
/// defects, all found by a person reading two outputs side by side, and
/// never automated because the two binaries describe themselves in different
/// prose.
///
/// They now describe themselves identically, and this is the rule that
/// compares the two descriptions.
@Suite("two reports, one comparison")
struct ScriptReportTests {

    static func lines(_ s: String) -> [ScriptReport.Line] {
        ScriptReport.parse(s)
    }

    @Test("a line round-trips through render and parse")
    func roundTrip() {
        let l = ScriptReport.Line(outcome: .applied,
                                  statement: "show the protein as cartoon",
                                  atoms: 602)
        let back = try! #require(ScriptReport.parse(l.rendered).first)
        #expect(back.outcome == .applied, "outcome: \(back.outcome)")
        #expect(back.statement == "show the protein as cartoon",
                "statement: \(back.statement)")
        #expect(back.atoms == 602, "atoms: \(String(describing: back.atoms))")
    }

    /// **A statement ending in a number must not lose its last word.**
    /// `show residue 76` ends in an integer, so the count is separated by
    /// TWO spaces -- which `rendered` writes and a statement never contains.
    @Test("a statement ending in a number keeps it")
    func statementEndingInNumber() {
        let l = ScriptReport.Line(outcome: .applied,
                                  statement: "show residue 76", atoms: 9)
        let back = try! #require(ScriptReport.parse(l.rendered).first)
        #expect(back.statement == "show residue 76",
                "the statement lost its number: \(back.statement)")
        #expect(back.atoms == 9, "atoms: \(String(describing: back.atoms))")
    }

    @Test("agreement is no divergence")
    func agreement() {
        let a = Self.lines("applied show the protein as cartoon  602")
        #expect(ScriptReport.divergences(app: a, cli: a).isEmpty,
                "identical reports diverged")
    }

    /// **The real defect's shape**: the CLI acted, the app did not.
    @Test("a dropped statement is a divergence")
    func droppedStatement() {
        let app = Self.lines("silent  align the mutant to wild type")
        let cli = Self.lines("applied align the mutant to wild type")
        let d = ScriptReport.divergences(app: app, cli: cli)
        #expect(d.count == 1, "divergences: \(d)")
        #expect(d[0].contains("app silent"), "message: \(d[0])")
    }

    @Test("a different atom count is a divergence")
    func differentCount() {
        let app = Self.lines("applied hide water  58")
        let cli = Self.lines("applied hide water  660")
        #expect(ScriptReport.divergences(app: app, cli: cli).count == 1,
                "the counts were not compared")
    }

    /// **ONE SIDE NOT KNOWING A COUNT IS NOT A DIVERGENCE.** It is a gap
    /// worth closing, not a difference in behaviour, and reporting it as one
    /// would make the check noisy on the day it matters most.
    @Test("an absent count on one side is tolerated")
    func absentCount() {
        let app = Self.lines("applied hide water  58")
        let cli = Self.lines("applied hide water")
        #expect(ScriptReport.divergences(app: app, cli: cli).isEmpty,
                "an unknown count was reported as a divergence")
    }

    @Test("a statement only one binary reports is a divergence")
    func missingAltogether() {
        let app = Self.lines("applied show the protein as cartoon")
        let cli: [ScriptReport.Line] = []
        let d = ScriptReport.divergences(app: app, cli: cli)
        #expect(d.count == 1, "divergences: \(d)")
        #expect(d[0].contains("cli did not report"), "message: \(d[0])")
    }
}
