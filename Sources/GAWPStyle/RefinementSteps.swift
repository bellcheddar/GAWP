import Foundation

/// **HOW OFTEN A SETTLING IMAGE SHOULD BE SHOWN, which is not "every
/// frame".**
///
/// Marc, of three builds running: *"still seeing speckling/shimmering
/// artifacts after a rotation stops"*. Measured in the running app on
/// 2026-12-07, photographing a 400 × 400 patch of 1UBQ seven times a
/// second through a real release:
///
///     after the release   mean |Δ| per pixel   pixels changing > 6/255
///     0.1 s                     3.27                  27 %
///     0.5 s                     1.09                  18 %
///     1.0 s                     0.46                   6 %
///     1.5 s                     0.25                   1.2 %
///     once settled              0.000                  0.00 %
///
/// A still scene really is pixel-stable, so nothing is wrong with the
/// converged image. What the eye is given for a second and a half is a few
/// percent of pixels changing EVERY FRAME — and a changing noise pattern
/// is what reads as crawling, whatever its amplitude. The amount of noise
/// is already as low as it can be: the denoiser stops at eight samples
/// because past that it was measured moving the image further from a
/// 512-sample reference, so filtering harder makes a worse picture, not a
/// calmer one.
///
/// So the fix is not fewer samples or more filtering: it is fewer
/// SHOWINGS. The same samples are taken at the same rate; the drawable is
/// presented only when the count crosses a power of two. Nine refinements
/// instead of a hundred, each one a visible step down in noise rather than
/// a frame of crawl, and the time to convergence is unchanged because
/// nothing about the tracing changed.
public enum RefinementSteps {
    /// Samples at which a traced image is considered settled; past this
    /// the app re-presents the held image every frame, which is
    /// pixel-identical and therefore still.
    public static let settled = 256

    /// **THE FEWEST SAMPLES WORTH SHOWING.**
    ///
    /// Measured on 1UBQ through a real release, grain against the finished
    /// picture's own 4.13:
    ///
    ///     1 sample      3.68   (the held image, not the new mean)
    ///     2 samples     4.67
    ///     4 samples     5.18
    ///     8 samples     5.90   ← 1.43× the finished picture
    ///     18 samples    4.24
    ///     34 samples    4.17
    ///
    /// The first means after the camera stops are the noisiest thing the
    /// renderer ever produces, and the filter cannot bring them below the
    /// finished picture — that spike IS Marc's *"speckling after stopping
    /// the rotation"*, and showing it in held steps gives the eye longer
    /// on it than the old crawl did.
    ///
    /// **THE CAMERA HAS NOT MOVED, so the picture already on screen is a
    /// picture of this view.** The argument for always showing the first
    /// sample after a reset is about a MOVING camera, where the held
    /// image is of somewhere the camera has left; a settle is the same
    /// view getting cleaner. So the last moving frame — already smooth,
    /// already of this orientation — is held for the fifth of a second it
    /// takes to accumulate something better.
    public static let fewestWorthShowing = 16

    /// Whether a frame that takes the accumulator from `before` samples to
    /// `after` should be put on screen.
    ///
    /// **THE FIRST ONE ALWAYS SHOWS.** After a reset there is nothing on
    /// screen but the view that is gone; holding that back to wait for a
    /// doubling would leave the old picture up while the camera has
    /// already moved, which is a worse artefact than the one this fixes.
    ///
    /// **AND THE LAST ONE ALWAYS SHOWS**, so the converged image is never
    /// left waiting behind a boundary that a batch stepped over.
    /// **AND A FRAME OF A DIFFERENT VIEW ALWAYS SHOWS, which this rule
    /// got wrong in build 66 and Marc reported as "structure is not
    /// rotating at all".**
    ///
    /// The paragraph above says it: *"holding that back to wait for a
    /// doubling would leave the old picture up while the camera has
    /// already moved, which is a worse artefact than the one this fixes."*
    /// The code then did exactly that. A moving camera resets the
    /// accumulator every frame, so every frame of a drag arrives as 0 → 1
    /// samples, fell under `fewestWorthShowing`, and was not presented.
    /// **The figure did not appear to turn at all while the hand moved.**
    ///
    /// The sample count cannot answer this on its own, because the first
    /// still frame after a stop also arrives at 0 → 1 and there the old
    /// picture IS of this view — that frame is the one worth withholding.
    /// So the caller, which knows whether the camera has moved since the
    /// last frame it put on screen, says so.
    ///
    /// Every drag check in the suite compared the state before a gesture
    /// with the state after it, and the camera moved correctly in all of
    /// them. The defect existed only DURING the gesture, which is the one
    /// moment nothing looked at.
    public static func shows(from before: Int, to after: Int,
                             settleAt: Int = settled,
                             viewChanged: Bool = false) -> Bool {
        guard after > before else { return false }
        // The screen is showing a view the camera has left. Any frame of
        // the view it is on now is better than a sharp picture of
        // somewhere else, however few samples it has.
        if viewChanged { return true }
        if after >= settleAt { return true }
        // Below this the new mean is grainier than the finished picture,
        // so the frame already on screen is the better one. See
        // `fewestWorthShowing`. Reached only when the view has NOT
        // changed, so "the frame already on screen" is of this view.
        if after < fewestWorthShowing { return false }
        if before < fewestWorthShowing { return true }
        // A batch may step over several boundaries at once; it is one
        // showing either way. `bitWidth - leadingZeroBitCount` is the
        // index of the highest bit set, so this asks whether the count has
        // gained one — which is exactly "has it doubled".
        let wasAt = Int.bitWidth - before.leadingZeroBitCount
        let isAt = Int.bitWidth - after.leadingZeroBitCount
        return isAt > wasAt
    }
}
