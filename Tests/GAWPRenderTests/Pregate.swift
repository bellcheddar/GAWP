import Foundation
import Testing

/// **WHICH SUITES `scripts/pregate.sh` LEAVES OUT, AND WHY IT IS SAFE.**
///
/// Four suites in this bundle are GPU-bound and hold the suite's wall clock:
/// 1,008 s across the eight bundles on 24 cores, 613 s of the same work on
/// ONE core, because they thrash against each other. They are the whole
/// reason a full gate takes twenty minutes.
///
/// `pregate.sh` sets `GAWP_FAST=1` and skips them, so a change can be asked
/// the cheap question — does it compile, do the unit tests still hold — in
/// about two minutes instead of twenty.
///
/// **A SKIPPED TEST IS A TEST THAT DOES NOT RUN**, which is the failure mode
/// this repository keeps finding in its own guards. Three things stop that
/// becoming a hole:
///
///  · `ci.sh` REFUSES to start with `GAWP_FAST` set, by name, so the gate
///    can never silently measure less than it claims.
///  · `ci.sh` compares the test total against the exact figure in
///    `RELEASE_REVIEW.md`, so a run missing these would fail on the count
///    even if the refusal were removed.
///  · `pregate.sh` prints what it skipped on every run, pass or fail.
enum Pregate {
    static let isFast = ProcessInfo.processInfo.environment["GAWP_FAST"] != nil

    static let reason: Comment = """
        GPU-bound: these four suites are 1,008 s of the suite's wall clock. \
        `scripts/ci.sh` runs them and refuses to start with GAWP_FAST set.
        """
}
