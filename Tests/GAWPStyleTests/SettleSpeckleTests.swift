import Testing
@testable import GAWPStyle

/// **THE RULE THAT DECIDES WHETHER A SETTLE SHIMMERS, in both directions.**
///
/// `--dragtest`'s grain check has gone red four times and only once on a
/// defect. Each of the other three produced a rule, and none of those rules
/// could be shown to fire, because they lived in `GAWPApp` — which has no
/// test bundle — and the only way to exercise them was to make a GPU
/// produce the frame. So the rule moved to `SettleSpeckle` and the numbers
/// from all four occasions are the cases below.
///
/// The point of pinning the ones that must NOT fire is that a check loose
/// enough to pass everything is the same as no check, and three of these
/// four readings are things nobody can see.
@Suite("a settling step that is speckle somebody can see")
struct SettleSpeckleTests {

    private func readings(_ pairs: [(Int, Double)]) -> [SettleSpeckle.Reading] {
        pairs.map { SettleSpeckle.Reading(samples: $0.0, grain: $0.1) }
    }

    /// The defect the whole check exists for: 6.90 against 3.91 settled,
    /// 1.77× and +2.99 grain, held still for a few hundred milliseconds.
    @Test("the real defect fires")
    func theRealDefectFires() {
        let found = SettleSpeckle.persistent(
            in: readings([(31, 6.90), (63, 6.85), (127, 4.20)]),
            settled: 3.91)
        #expect(found != nil, "6.90 against 3.91 settled is the defect this check was built from")
        #expect(found?.grain == 6.90)
    }

    /// 2026-12-08: one reading of 4.15 against 3.09, which the next run
    /// read as 3.22 against 3.13. A probe caught a frame part-written, and
    /// a frame nobody was shown is not speckle. It clears BOTH thresholds
    /// — 1.34× and +1.06 — so only the persistence rule stops it.
    @Test("a single part-written reading does not fire")
    func aSinglePartWrittenReadingDoesNotFire() {
        #expect(SettleSpeckle.exceeds(4.15, settled: 3.09),
                "4.15 against 3.09 breaks both thresholds, so persistence is the only thing holding it")
        let found = SettleSpeckle.persistent(
            in: readings([(19, 3.20), (63, 4.15), (127, 3.18)]),
            settled: 3.09)
        #expect(found == nil, "one reading over is a part-written frame, not something anybody can see")
    }

    /// And two of them in a row IS gated, which is the other half of that
    /// rule and the half a looser check would lose.
    @Test("the same reading twice in a row fires")
    func theSameReadingTwiceInARowFires() {
        let found = SettleSpeckle.persistent(
            in: readings([(19, 3.20), (63, 4.15), (65, 4.11), (127, 3.18)]),
            settled: 3.09)
        #expect(found?.grain == 4.15, "speckle held for two readings is speckle")
    }

    /// 2026-12-09, `1ubq --surface`: a reproducible hump at 1.13× that is
    /// +0.11 grain. It is `denoiseBelow`'s own shape — the filter stops
    /// strengthening at eight samples, so between eight and about thirty
    /// the mean is noisier than the converged one — and flattening it means
    /// filtering further from the truth.
    @Test("the surface hump does not fire, at 1.13 times and a tenth of a grain")
    func theSurfaceHumpDoesNotFire() {
        let settled = 0.94
        let found = SettleSpeckle.persistent(
            in: readings([(2, 0.89), (8, 0.97), (10, 1.00), (12, 1.05),
                          (15, 1.06), (18, 1.01), (30, 0.97), (126, 0.95)]),
            settled: settled)
        #expect(found == nil, "1.06 against 0.94 is 1.13x and +0.12 grain: the ratio alone would gate the cleanest scene in the set")
        #expect(1.06 > settled * SettleSpeckle.ratio,
                "it really does clear the ratio, so the floor is the only thing excusing it")
    }

    /// The two scenes that PASSED the ratio on the same run, with more
    /// absolute speckle than the one that failed it. This is the ranking
    /// the floor exists to fix, so it is pinned rather than described.
    @Test("the scenes the ratio ranked backwards")
    func theScenesTheRatioRankedBackwards() {
        let scenes: [(String, Double, Double)] = [
            ("1UBQ cartoon", 4.85, 4.49),
            ("1ATP", 8.05, 7.64),
            ("1UBQ surface", 1.06, 0.94),
        ]
        for (name, worst, settled) in scenes {
            #expect(!SettleSpeckle.exceeds(worst, settled: settled),
                    "\(name): \(worst) against \(settled) is the filter's hump and not a defect")
        }
        // And the surface has the LARGEST ratio with the SMALLEST excess,
        // which is the whole argument for the floor.
        #expect(1.06 / 0.94 > 4.85 / 4.49)
        #expect(1.06 - 0.94 < 4.85 - 4.49)
    }

    /// Neither threshold alone is the rule, in both directions.
    @Test("a ratio without the floor, and a floor without the ratio")
    func neitherThresholdAlone() {
        // Clears the ratio by a mile, nowhere near the floor: a very clean
        // picture whose transient is a fifth of a grain unit.
        #expect(!SettleSpeckle.exceeds(0.40, settled: 0.20),
                "2.00x of a settled 0.20 is +0.20 grain, which is not visible speckle")
        // Clears the floor, nowhere near the ratio: a very grainy picture
        // whose transient is large in absolute terms and small against it.
        #expect(!SettleSpeckle.exceeds(21.0, settled: 20.0),
                "+1.00 grain on a settled 20.0 is 1.05x, inside the readings' own spread")
        // And both together.
        #expect(SettleSpeckle.exceeds(22.5, settled: 20.0),
                "1.13x AND +2.50 grain is both")
    }

    /// The held frame the gesture left is measured and deliberately NOT
    /// gated: it is made by the drag path at a drag's resolution. A first
    /// version of this rule failed on it at 1.21×.
    @Test("the handover frame is excluded")
    func theHandoverFrameIsExcluded() {
        let held = 6.00
        let found = SettleSpeckle.persistent(
            in: readings([(1, held), (1, held), (31, 4.60), (63, 4.55)]),
            settled: 4.49, handover: held)
        #expect(found == nil, "the frame the gesture left is reported on its own line, not gated here")
        // Without the exclusion the same readings DO fire, which is what
        // makes the exclusion the thing under test rather than the numbers.
        let withoutIt = SettleSpeckle.persistent(
            in: readings([(1, held), (1, held), (31, 4.60), (63, 4.55)]),
            settled: 4.49)
        #expect(withoutIt?.grain == held, "6.00 against 4.49 is 1.34x and +1.51 grain")
    }

    /// The converged picture is legitimately grainier than the smoothed
    /// steps before it, so readings at or past 256 samples are not steps.
    @Test("the converged reading is not a settling step")
    func theConvergedReadingIsNotAStep() {
        let found = SettleSpeckle.persistent(
            in: readings([(256, 9.00), (257, 9.00)]),
            settled: 3.91)
        #expect(found == nil, "a reading at 256 samples is the finished picture, whatever its grain")
    }

    /// An empty settle decides nothing rather than crashing or passing by
    /// accident: a drag that put no frame on screen is a different failure
    /// and `--dragtest` reports it separately.
    @Test("no readings is not a failure here")
    func noReadingsIsNotAFailureHere() {
        #expect(SettleSpeckle.persistent(in: [], settled: 3.91) == nil)
    }
}
