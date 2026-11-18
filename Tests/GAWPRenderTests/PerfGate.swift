import Foundation

/// Whether GPU timing assertions should run.
///
/// A performance assertion made while another process is saturating the GPU
/// measures contention, not the renderer. Both §9 budget tests failed during
/// the Phase 3 LoRA run and passed on an idle machine minutes earlier — the
/// numbers were real, they just were not measurements of this code.
///
/// So the timing gates are skippable with `GAWP_SKIP_PERF=1`, which is set when
/// a training run holds the GPU. They are NOT weakened: the thresholds stay
/// exactly as `RENDERER.md` §9 states them, and the figures recorded in
/// `BENCHMARKS.md` are all taken on an idle host. A budget verified under
/// unknown load would be the dishonest option, not this.
enum PerfGate {
    static var enabled: Bool {
        ProcessInfo.processInfo.environment["GAWP_SKIP_PERF"] != "1"
    }
}
