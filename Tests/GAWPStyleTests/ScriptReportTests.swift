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

    /// **A STATEMENT SAID TWICE IS TWO LINES**, 2027-01-01. The reports
    /// were keyed by statement and the first kept, so a script asking the
    /// same thing before and after a change was compared on the first
    /// asking alone: this pair read "3 statements agree".
    @Test("a repeated statement is compared each time it is said")
    func repeated() {
        let app = ScriptReport.parse("""
            said     count the atoms near it  354
            said     count the atoms near it  354
            said     count the atoms near it  354
            """)
        let cli = ScriptReport.parse("""
            said     count the atoms near it  354
            said     count the atoms near it  171
            said     count the atoms near it  354
            """)
        #expect(app.count == 3 && cli.count == 3,
                "parsed \(app.count) and \(cli.count) lines")
        let d = ScriptReport.divergences(app: app, cli: cli)
        #expect(d.count == 1, "divergences: \(d)")
        #expect(d.first?.contains("2nd") == true, "message: \(d)")
        #expect(d.first?.contains("354") == true
                    && d.first?.contains("171") == true, "message: \(d)")
        #expect(ScriptReport.divergences(app: cli, cli: cli).isEmpty)
        // One binary saying it twice and the other once is a divergence.
        let once = ScriptReport.parse("said     count the atoms near it  354")
        #expect(ScriptReport.divergences(app: app, cli: once).count == 2)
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

/// **The geometry comparison: whether the two binaries built the same scene.**
///
/// A PIXEL comparison was tried first and measures the wrong thing. The
/// CLI's export adds a legend and a scale bar and frames for a journal
/// column; the app renders a viewport. Two figures of the same molecule in
/// the same colour differed by 18% of pixels — verified by rendering both
/// and looking at them, which is the only way that question gets settled.
///
/// What must agree is what was BUILT. Both binaries reach it through
/// `SceneRenderer.build`, and a style applied to the wrong selection or a
/// ramp scaled to the wrong range moves these numbers.
@Suite("the geometry comparison")
struct GeometryReportTests {

    static let same = ScriptReport.Geometry(
        atoms: 660, visible: 0, ribbonTriangles: 19200, colours: 0)

    @Test("it round-trips")
    func roundTrip() {
        let back = try! #require(
            ScriptReport.Geometry.parse(Self.same.rendered))
        #expect(back == Self.same, "parsed: \(back)")
    }

    @Test("identical geometries do not diverge")
    func identical() {
        #expect(ScriptReport.divergences(app: Self.same, cli: Self.same).isEmpty,
                "identical geometries diverged")
    }

    /// **A DIFFERENT PRIMARY IS NOT A DIFFERENT FIGURE, and I asserted the
    /// opposite here first.**
    ///
    /// The sweep reported "app 683 atoms, cli 660" and I recorded it as the
    /// two binaries drawing different molecules. They were not: after a
    /// second `load` the app makes the new structure primary and the CLI
    /// keeps the first, and each composes the other as a peer — so both
    /// figures contain the same 1343 atoms. The count was bookkeeping and
    /// the comparison was reading one half of it.
    ///
    /// Every number is a total over primary AND peers now, and this test
    /// asserts the correction rather than the claim it replaced.
    @Test("a different primary with the same total does not diverge")
    func differentPrimarySameFigure() {
        let app = ScriptReport.Geometry(atoms: 683, visible: 0,
                                        ribbonTriangles: 38400, colours: 0,
                                        composedAtoms: 660)
        let cli = ScriptReport.Geometry(atoms: 660, visible: 0,
                                        ribbonTriangles: 38400, colours: 0,
                                        composedAtoms: 683)
        #expect(ScriptReport.divergences(app: app, cli: cli).isEmpty,
                "two figures of the same 1343 atoms were reported as different")
    }

    /// **And a genuinely different figure still is one.** Without this the
    /// correction above would read as "totals never diverge".
    @Test("a different total is a divergence")
    func differentTotal() {
        let app = ScriptReport.Geometry(atoms: 683, visible: 0,
                                        ribbonTriangles: 38400, colours: 0,
                                        composedAtoms: 0)
        let cli = ScriptReport.Geometry(atoms: 660, visible: 0,
                                        ribbonTriangles: 38400, colours: 0,
                                        composedAtoms: 683)
        let d = ScriptReport.divergences(app: app, cli: cli)
        #expect(d.contains { $0.contains("atoms in the figure") },
                "divergences: \(d)")
    }

    @Test("a different colour count is a divergence")
    func differentColours() {
        let app = ScriptReport.Geometry(atoms: 660, visible: 0,
                                        ribbonTriangles: 19200, colours: 3)
        #expect(ScriptReport.divergences(app: app, cli: Self.same).count == 1,
                "the colour count was not compared")
    }

    /// **ONE SIDE NOT REPORTING IS ITSELF A FAILURE**, not a pass. The first
    /// version of the CLI's report sat beside the raster render call and
    /// emitted nothing for a two-structure script, because the composed path
    /// renders elsewhere — so parity compared one geometry against none and
    /// would have said nothing was wrong.
    @Test("one side reporting nothing is a divergence")
    func oneSidedIsAFailure() {
        #expect(!ScriptReport.divergences(app: Self.same, cli: nil).isEmpty,
                "a missing geometry passed silently")
        #expect(ScriptReport.divergences(app: nil, cli: nil).isEmpty,
                "two absent geometries should be no comparison, not a failure")
    }
}
