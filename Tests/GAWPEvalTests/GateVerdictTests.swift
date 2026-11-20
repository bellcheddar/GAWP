import Testing
import Foundation
@testable import GAWPEval

/// A GATE THAT DID NOT RUN IS NOT A GATE THAT PASSED.
///
/// `Report.allPassed` read `gates.allSatisfy { $0.n == 0 || $0.passed }` and so
/// **excused a gate with no cases**, even though `Gate.passed` deliberately
/// returns `false` for `n == 0` a few dozen lines above it. The per-gate line
/// printed `— no cases` rather than `PASS`, so the report was honest; the
/// verdict and the exit code were not.
///
/// Measured before the fix: `gawp-cli eval` on a single bucket's predictions
/// printed **ALL GATES PASS** and exited **0** with four of seven gates at
/// `n=0  — no cases`.
///
/// This matters more than an empty file, which was always caught — `eval`
/// exits 2 on "no scoreable rows". The dangerous case is the one that scores
/// SOME gates and not others, because it looks like a successful run.
/// `ml/train/ship.sh` documents its reliance on "`gawp-cli eval` exits
/// non-zero when a gate fails", and `run_gates.sh` runs under `set -e`, so a
/// partially-scored run was indistinguishable from a clean pass — on the one
/// claim a v1 sign-off rests on.
@Suite("A gate with no cases is not a pass")
struct GateVerdictTests {

    static func gate(_ name: String, value: Double, n: Int) -> Eval.Gate {
        Eval.Gate(name: name, value: value, threshold: 0.99,
                  higherIsBetter: true, n: n)
    }

    static func report(_ gates: [Eval.Gate]) -> Eval.Report {
        Eval.Report(gates: gates, silentWrongExamples: [], invalidExamples: [],
                    mask: Eval.MaskAnalysis(), stylingOnlyExamples: [])
    }

    @Test("a gate with zero cases does not pass on its own")
    func zeroCaseGateDoesNotPass() {
        #expect(!Self.gate("empty", value: 1.0, n: 0).passed,
                "a gate scoring nothing reported itself as passed")
    }

    @Test("one zero-case gate fails the whole verdict")
    func oneZeroCaseGateFailsTheReport() {
        let r = Self.report([
            Self.gate("grammar validity", value: 1.0, n: 644),
            Self.gate("exact match", value: 0.0, n: 0),
        ])
        #expect(!r.allPassed,
                "a report with a gate that scored nothing claimed ALL GATES PASS")
        #expect(r.text.contains("GATES FAILED"), "verdict line was wrong")
    }

    /// And it says WHICH, so the failure does not leave a reader comparing
    /// columns to work out why.
    @Test("the failure names the gates that scored nothing")
    func theFailureNamesThem() {
        let r = Self.report([
            Self.gate("grammar validity", value: 1.0, n: 644),
            Self.gate("exact match", value: 0.0, n: 0),
            Self.gate("held-out family", value: 0.0, n: 0),
        ])
        #expect(r.gatesWithoutCases == ["exact match", "held-out family"],
                "named \(r.gatesWithoutCases)")
        #expect(r.text.contains("scored no cases: exact match, held-out family"),
                "the report did not name them")
    }

    /// The passing path is unchanged: gates with cases that meet their
    /// thresholds still pass, so this did not buy strictness by breaking the
    /// verdict it is meant to protect.
    @Test("a fully scored, passing report still passes")
    func realPassStillPasses() {
        let r = Self.report([
            Self.gate("grammar validity", value: 1.0, n: 644),
            Self.gate("exact match", value: 0.995, n: 700),
        ])
        #expect(r.allPassed, "a clean run no longer passes")
        #expect(r.text.contains("ALL GATES PASS"), "verdict line was wrong")
        #expect(r.gatesWithoutCases.isEmpty, "\(r.gatesWithoutCases)")
    }
}
