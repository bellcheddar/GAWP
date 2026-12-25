import CoreGraphics

/// **HOW BIG THE RAMACHANDRAN PLOT IS, AS ARITHMETIC — 2026-12-25.**
///
/// Marc has reported the plot not filling its panel FOUR times. The first
/// three answers all changed a number inside `MarginView`'s own
/// `GeometryReader`, where nothing could measure them: the only check that
/// could fail was a screenshot nobody took of the state that was wrong.
/// This is the same arithmetic as a free function so a test can ask it
/// for a short wide panel and read the answer.
///
/// **WHAT THE THREE EARLIER FIXES MISSED.** The plot was a SQUARE taking
/// the smaller dimension:
///
///     side = min(width, height - caption - gap)
///
/// Every fix so far addressed the height, and with the panel expanded the
/// height is the larger dimension, so each one looked right in the state
/// it was tested in. Collapsed -- the rama tab sharing the column with
/// annotations, interactions and the model panel -- the HEIGHT is the
/// smaller dimension, so `min` threw the width away: measured in the real
/// window on 2026-12-25 at 1200x1000, a 130 pt plot in a 270 pt column,
/// with 140 pt of the width empty beside it.
///
/// The two axes are independent now. Marc settled that on 2026-12-23:
/// *"ramachandran doesnt need to be square"*. φ and ψ both run −180 to
/// 180, so a square carries equal scales and is the nicer default, but it
/// is a preference, and a preference does not get to leave half the panel
/// black.
public enum RamaLayout {
    /// The gutter the −180/180 labels and the axis names live in.
    public static let axisGutter: CGFloat = 26

    /// Below this a plot is unreadable; it clips rather than vanishing,
    /// which is the honest failure of the two.
    public static let floor: CGFloat = 60

    /// - Parameters:
    ///   - space: what the panel proposed.
    ///   - caption: the caption's own measured height, reported back up
    ///     by the overlay rather than guessed out here, which is what the
    ///     second fix got wrong at every size but the measured one.
    ///   - gap: the stack's spacing.
    /// - Returns: the width and height to hand the plot, each the full
    ///   dimension available less what the axes and caption need.
    public static func plot(in space: CGSize,
                            caption: CGFloat,
                            gap: CGFloat) -> CGSize {
        // **THE FULL WIDTH, ALWAYS.** Nothing competes with the plot for
        // horizontal room -- the panel is one column -- so there is never
        // a reason to use less of it than there is.
        let width = max(floor, space.width)
        // The height is what is left after the caption above and the φ
        // row and gaps below.
        let height = max(floor, space.height + axisGutter
                                - caption * 2 - gap * 3)
        return CGSize(width: width, height: height)
    }
}
