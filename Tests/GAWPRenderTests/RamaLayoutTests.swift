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
///
/// **AND THE FIFTH, WHICH WAS THE OPPOSITE COMPLAINT — 2026-12-29.** The
/// fourth fix made the axes independent and these tests held it there:
/// width independent of height, height following the panel. All four were
/// green over a plot drawn 445 x 1179 px, φ and ψ at 2.65 to 1, with the
/// caption and the outlier list pushed off the bottom. Shown the
/// measurement Marc chose *"Square, list fills the rest"*.
///
/// So what is held now is BOTH halves: the plot is square at every panel
/// shape, and no shape leaves a strip of the panel with nothing in it —
/// the leftover goes to the list, below when the panel is tall and beside
/// when it is short and wide. The collapsed 270 x 205 case is the one the
/// fourth report was about, and it is still here.

@Suite struct RamaLayoutTests {
    static let caption: CGFloat = 18
    static let gap: CGFloat = 4

    static func fit(_ w: CGFloat, _ h: CGFloat) -> RamaLayout.Arrangement {
        RamaLayout.arrange(in: CGSize(width: w, height: h),
                           caption: caption, gap: gap)
    }

    /// One number for both axes: there is no height to get wrong.
    @Test func thePlotIsSquareAtEveryShape() {
        for (w, h) in [(270.0, 205.0), (270.0, 1100.0), (304.0, 640.0),
                       (900.0, 300.0), (120.0, 120.0)] {
            let a = Self.fit(w, h)
            #expect(a.side <= w - RamaLayout.axisGutter + 0.5
                    || a.side == RamaLayout.floor,
                    "a \(w) x \(h) panel got a \(a.side) pt plot, wider than its column")
            #expect(a.side <= h || a.side == RamaLayout.floor,
                    "a \(w) x \(h) panel got a \(a.side) pt plot, taller than the panel")
        }
    }

    /// The expanded panel: bound by the width, so the leftover is below.
    @Test func aTallPanelPutsTheListBelow() {
        let a = Self.fit(270, 1100)
        #expect(a.side == 270 - RamaLayout.axisGutter,
                "the plot is \(a.side) pt in a 270 pt column; it should use all of the width a square can")
        #expect(a.listBelow > 700,
                "\(a.listBelow) pt for the list under an 1100 pt panel's \(a.side) pt plot — this is the stretch's black space")
        #expect(a.listBeside == 0,
                "the list was put beside a plot that already fills the width")
    }

    /// The collapsed panel, which is what the fourth report was about: a
    /// square bound by the height, and the width beside it NOT left empty.
    @Test func aShortWidePanelPutsTheListBeside() {
        let a = Self.fit(270, 205)
        let used = RamaLayout.axisGutter + a.side + a.listBeside
        #expect(a.listBeside >= RamaLayout.listMinWidth,
                "a 270 x 205 panel's \(a.side) pt plot has \(a.listBeside) pt for the list beside it — this is the 130 pt square with half the column black again")
        #expect(used > 270 - 3 * Self.gap,
                "plot and list use \(used) pt of a 270 pt column")
        #expect(a.listBelow == 0,
                "the list was put below a plot that already fills the height")
    }

    /// Leftover too thin for a row is left alone rather than given a list
    /// nobody could read.
    @Test func aNearSquarePanelGetsNoList() {
        let a = Self.fit(270, 290)
        #expect(a.listBelow == 0 && a.listBeside == 0,
                "a near-square panel got a list in \(a.listBelow) pt of height or \(a.listBeside) pt of width")
    }

    /// The caption is measured and reported back up; a taller one takes
    /// its height from the plot only when the plot is bound by height.
    @Test func theCaptionComesOutOfTheHeight() {
        let one = RamaLayout.arrange(in: CGSize(width: 270, height: 205),
                                     caption: 15, gap: Self.gap)
        let three = RamaLayout.arrange(in: CGSize(width: 270, height: 205),
                                       caption: 45, gap: Self.gap)
        #expect(one.side - three.side == 30,
                "a caption 30 pt taller moved the plot by \(one.side - three.side) pt")
    }

    @Test func nothingCollapses() {
        let a = RamaLayout.arrange(in: CGSize(width: 0, height: 0),
                                   caption: 400, gap: 40)
        #expect(a.side >= RamaLayout.floor,
                "a squeezed panel gave a \(a.side) pt plot")
        #expect(a.listBelow == 0 && a.listBeside == 0,
                "a squeezed panel was given a list")
    }
}
