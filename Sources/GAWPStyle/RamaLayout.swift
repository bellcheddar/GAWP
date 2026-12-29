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
/// The two axes were made independent on 2026-12-25, on Marc's ruling of
/// 2026-12-23: *"ramachandran doesnt need to be square"*. That filled the
/// panel and stretched the plot with it.
///
/// **SQUARE AGAIN, 2026-12-29, AND THE LIST TAKES THE LEFTOVER.** Measured
/// in the README's own picture, the plot box was 445 x 1179 px: φ and ψ
/// both run −180 to 180 and one of them was drawn 2.65 times the length of
/// the other. The counts were right -- residues are classified from their
/// angles, not their pixels -- but the picture matched no Ramachandran
/// plot in print, and the stretch pushed the caption and the outlier list
/// off the bottom of the panel. Shown the measurement, Marc chose *"Square,
/// list fills the rest"*, which supersedes the earlier ruling.
///
/// What the 2026-12-25 fix was right about still holds: a preference does
/// not get to leave half the panel black. So the square takes the smaller
/// dimension and the OUTLIER LIST goes wherever the leftover is -- under
/// the caption in a tall panel, beside the plot in a short wide one.
public enum RamaLayout {
    /// The gutter the −180/180 labels and the axis names live in.
    public static let axisGutter: CGFloat = 26

    /// The φ row under the plot: one line of tick labels and the 2 pt
    /// that separates it from the square.
    public static let axisRow: CGFloat = 14

    /// Below this a plot is unreadable; it clips rather than vanishing,
    /// which is the honest failure of the two.
    public static let floor: CGFloat = 60

    /// The least leftover worth giving the list: two rows under a heading
    /// when it sits below, one residue name when beside.
    ///
    /// 60 and not 90: the collapsed panel the fourth report was about is
    /// 270 x 205, its square is 169 pt and the strip beside it is 67. At
    /// 90 that strip stayed black, which is the complaint this file opens
    /// with. A name fits in it; a name with its angles does not, so below
    /// `listFullWidth` the rows drop the angles rather than wrap them.
    public static let listMinHeight: CGFloat = 40
    public static let listMinWidth: CGFloat = 60
    public static let listFullWidth: CGFloat = 130

    /// Where everything in the Ramachandran tab goes.
    public struct Arrangement: Equatable, Sendable {
        /// The side of the square the points are drawn in. φ and ψ get
        /// the same length, always.
        public let side: CGFloat
        /// Height for the outlier list under the caption; 0 when the
        /// leftover is not below.
        public let listBelow: CGFloat
        /// Width for the outlier list beside the plot; 0 when the
        /// leftover is not beside.
        public let listBeside: CGFloat
    }

    /// - Parameters:
    ///   - space: what the panel proposed.
    ///   - caption: the caption's own measured height, reported back up
    ///     by the overlay.
    ///   - gap: the stack's spacing.
    public static func arrange(in space: CGSize,
                               caption: CGFloat,
                               gap: CGFloat) -> Arrangement {
        // What a square could have of each dimension: the width less the
        // ψ gutter, the height less the φ row and the caption under it.
        let width = space.width - axisGutter
        let height = space.height - axisRow - gap - caption
        let side = max(floor, min(width, height))
        // The leftover is in one dimension or the other, never both: the
        // square has used up the smaller one.
        let below = height - side - gap
        let beside = width - side - gap * 2
        if below >= listMinHeight {
            return Arrangement(side: side, listBelow: below, listBeside: 0)
        }
        if beside >= listMinWidth {
            return Arrangement(side: side, listBelow: 0, listBeside: beside)
        }
        return Arrangement(side: side, listBelow: 0, listBeside: 0)
    }
}
