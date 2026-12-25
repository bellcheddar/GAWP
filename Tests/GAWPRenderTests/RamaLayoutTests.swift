import Testing
import CoreGraphics
@testable import GAWPStyle

/// **THE FOURTH REPORT OF THE RAMACHANDRAN NOT FILLING ITS PANEL.**
///
/// Marc, 2026-12-25: *"Ramachandran is still NOT filling the panel; this
/// is the 4th time I have reported this."*
///
/// Three fixes shipped before this one and none of them had a test,
/// because the arithmetic lived inside a `GeometryReader` in a view in an
/// executable target where nothing could call it. Each was checked by
/// looking at the panel EXPANDED, which is the state where it was right.
@Suite struct RamaLayoutTests {
    static let caption: CGFloat = 18
    static let gap: CGFloat = 8

    /// **THE DEFECT ITSELF: WIDTH MUST NOT DEPEND ON HEIGHT.**
    ///
    /// The old `min(width, height - caption - gap)` tied them together,
    /// so a short panel got a narrow plot and left the rest of the column
    /// black. A tall panel and a short one are offered the same width and
    /// must use all of it.
    @Test func widthIsIndependentOfHeight() {
        let column: CGFloat = 270
        let short = RamaLayout.plot(in: CGSize(width: column, height: 200),
                                    caption: Self.caption, gap: Self.gap)
        let tall = RamaLayout.plot(in: CGSize(width: column, height: 1100),
                                   caption: Self.caption, gap: Self.gap)
        #expect(short.width == tall.width,
                "a short panel got \(short.width) pt of a \(column) pt column and a tall one got \(tall.width); the width must not follow the height")
        #expect(short.width == column,
                "the plot used \(short.width) pt of the \(column) pt column it was offered")
    }

    /// Measured in the real window on 2026-12-25: a 1200x1000 window with
    /// the rama tab sharing the column gave a ~130 pt plot in a ~270 pt
    /// column. That exact shape must not come back.
    @Test func theCollapsedPanelFillsItsColumn() {
        let box = RamaLayout.plot(in: CGSize(width: 270, height: 205),
                                  caption: Self.caption, gap: Self.gap)
        #expect(box.width > 200,
                "the collapsed panel's plot is \(box.width) pt wide in a 270 pt column — this is the 130 pt square again")
    }

    /// The height still grows with the panel, which is what the THIRD fix
    /// bought. A width fix that cost the height would be the same defect
    /// facing the other way.
    @Test func heightStillFollowsThePanel() {
        let short = RamaLayout.plot(in: CGSize(width: 270, height: 205),
                                    caption: Self.caption, gap: Self.gap)
        let tall = RamaLayout.plot(in: CGSize(width: 270, height: 1100),
                                   caption: Self.caption, gap: Self.gap)
        #expect(tall.height > short.height + 500,
                "an expanded panel's plot is \(tall.height) pt against \(short.height) collapsed; the height stopped growing")
    }

    /// A panel squeezed to nothing clips rather than vanishing.
    @Test func neitherDimensionCollapses() {
        let box = RamaLayout.plot(in: CGSize(width: 0, height: 0),
                                  caption: 400, gap: 40)
        #expect(box.width >= RamaLayout.floor && box.height >= RamaLayout.floor,
                "a squeezed panel gave \(box.width) x \(box.height)")
    }
}
