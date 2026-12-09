/// **WHEN A SETTLING STEP IS SPECKLE SOMEBODY CAN SEE.**
///
/// `--dragtest` probes the screen through a settle and reads a grain figure
/// off each frame it finds. Deciding which of those readings is a defect is
/// three rules, and every one of them was added because the check had gone
/// red on something nobody could see:
///
/// 1. **Grainier than the finished picture by a tenth.** The defect this
///    exists for measured 6.90 against 3.91 settled, 1.77×, held still for
///    a few hundred milliseconds — longer to look at it rather than
///    shorter.
/// 2. **In two consecutive readings.** The loop polls the accumulator's
///    count and probes the screen as separate reads, so one reading can
///    catch a frame part-written. On 2026-12-08 that produced 4.15 against
///    3.09 settled in one reading and 3.22 against 3.13 the next run.
///    Speckle worth reporting lasts; a single spike is printed, not gated.
/// 3. **And half a grain unit above it in absolute terms**, which is the
///    rule added on 2026-12-09 and the reason this type exists. See
///    `floor`.
///
/// It lives in `GAWPStyle` rather than beside the harness that calls it
/// because `GAWPApp` has no test bundle, so a rule written there cannot be
/// shown to fire. `RefinementSteps` is here for the same reason.
public enum SettleSpeckle {
    /// A grain reading taken off the screen at a known sample count.
    public struct Reading: Sendable, Equatable {
        public let samples: Int
        public let grain: Double
        public init(samples: Int, grain: Double) {
            self.samples = samples
            self.grain = grain
        }
    }

    /// Grainier than the settled picture by this much, as a ratio.
    public static let ratio: Double = 1.10

    /// **AND BY THIS MUCH IN ABSOLUTE GRAIN, because a ratio alone ranks
    /// the scenes backwards.**
    ///
    /// Measured on 2026-12-09, same build, three scenes:
    ///
    ///     scene          worst  settled  ratio  excess
    ///     1UBQ cartoon    4.85     4.49  1.08×   +0.36
    ///     1ATP            8.05     7.64  1.05×   +0.41
    ///     1UBQ surface    1.06     0.94  1.13×   +0.11
    ///
    /// The ratio rule failed the surface and passed the other two, and the
    /// surface carries a THIRD of their absolute speckle. A solvent surface
    /// is smooth, so its settled grain is a quarter of a cartoon's and the
    /// same small transient is a larger fraction of it.
    ///
    /// **The transient is `denoiseBelow`, and it cannot be removed.** The
    /// filter stops strengthening at eight samples — deliberately, because
    /// past eight it is no nearer the truth — so between eight samples and
    /// about thirty the accumulated mean is necessarily noisier than the
    /// converged one. Grain rises from the heavily filtered first frames to
    /// a hump there and then averages down. Flattening the hump means
    /// filtering further from the truth, which this project measured and
    /// rejected on the same day: 3.00 grain against 3.42 is smoother AND
    /// further from the structure.
    ///
    /// Measured with the crossfade effectively off (`fadeSeconds` 0.0001)
    /// as well — 1.06 at 15 samples either way — so the fade did not cause
    /// the hump and build 69 has it too, unmeasured.
    ///
    /// The floor sits between what is unavoidable and what was reported:
    ///
    ///     +0.11  the surface hump                      not gated
    ///     +0.41  the 1ATP hump                         not gated
    ///     +1.06  2026-12-08's part-written frame        gated
    ///     +2.99  the real defect, 6.90 against 3.91     gated
    ///
    /// 0.5 is roughly the geometric middle of that gap rather than a value
    /// shaved past the case in hand: the nearest thing it excuses is 0.41
    /// and the nearest it still catches is 1.06.
    public static let floor: Double = 0.5

    /// The worst reading that breaks every rule above, or `nil`.
    ///
    /// - Parameters:
    ///   - readings: every grain reading of the settle, in the order taken.
    ///   - settled: the converged picture's own grain.
    ///   - handover: the frame the gesture left, if it is known. It is made
    ///     by the drag path at a drag's resolution and is reported on its
    ///     own line; gating it here would gate something nobody asked for,
    ///     and a first version of this rule did, at 1.21×.
    public static func persistent(
        in readings: [Reading],
        settled: Double,
        handover: Double? = nil
    ) -> Reading? {
        let steps = readings.drop {
            guard let h = handover else { return false }
            return abs($0.grain - h) <= 0.005
        }
        var runStart: Reading?
        var worst: Reading?
        for r in steps where r.samples < 256 {
            guard exceeds(r.grain, settled: settled) else {
                runStart = nil
                continue
            }
            if let first = runStart {
                let worseOfTwo = max(first.grain, r.grain)
                if worseOfTwo > (worst?.grain ?? 0) {
                    worst = Reading(samples: r.samples, grain: worseOfTwo)
                }
            } else {
                runStart = r
            }
        }
        return worst
    }

    /// One reading against both thresholds, with neither standing alone.
    public static func exceeds(_ grain: Double, settled: Double) -> Bool {
        grain > settled * ratio && grain - settled > floor
    }
}
