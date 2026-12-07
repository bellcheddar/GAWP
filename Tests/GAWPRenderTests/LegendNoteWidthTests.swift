import Testing
import Foundation
@testable import GAWPRender
@testable import GAWPStyle

@Suite("The legend box fits its own note · §4 rule ②")
struct LegendNoteWidthTests {

    private func legend(note: String) -> Legend {
        Legend(title: "chain",
               entries: [Legend.Entry(label: "A", colour: Palette.all[0].colour),
                         Legend.Entry(label: "B", colour: Palette.all[1].colour)],
               note: note)
    }

    /// **A NOTE THAT SAYS HALF A SENTENCE IS WORSE THAN NO NOTE.**
    ///
    /// The width came from the entry labels and the title and never from
    /// the note, so the chain legend's own note fitted by luck and a note
    /// one word longer ran off the box and stopped mid-word. Found by
    /// adding `charge-relay triad is a motif, not a chain` to it and
    /// looking at the picture: the reader saw `— charge-rela`.
    @Test("a long note widens the box instead of being cut")
    func theNoteIsMeasured() throws {
        let short = try #require(LegendRenderer.measurement(
            legend(note: "short"), width: 2000, height: 1200, points: 11, dpi: 144))
        let long = try #require(LegendRenderer.measurement(
            legend(note: String(repeating: "wide ", count: 20)),
            width: 2000, height: 1200, points: 11, dpi: 144))
        #expect(long.chipWidth > short.chipWidth, """
            a 100-character note produced a \(long.chipWidth) pt box and a \
            5-character note \(short.chipWidth) pt: the note is not being \
            measured, so the long one is being cut
            """)
    }

    /// **AND IT MUST NOT COST THE LEGEND ITS LIFE.**
    ///
    /// `measurement` returns nil — no legend at all — for a chip wider
    /// than half the viewport. Letting the note widen the box without a
    /// ceiling would trade a clipped note for a missing key, and §4
    /// rule ② is that a property-coloured figure without one is
    /// uninterpretable. The note is the junior partner: it gets cut
    /// before the key disappears.
    @Test("an absurd note never removes the legend")
    func theNoteNeverRemovesTheLegend() throws {
        let m = LegendRenderer.measurement(
            legend(note: String(repeating: "immensely verbose ", count: 60)),
            width: 900, height: 700, points: 11, dpi: 144)
        let drawn = try #require(m, """
            a long note suppressed the legend entirely; the note is \
            allowed to be cut, the key is not allowed to vanish
            """)
        #expect(drawn.chipWidth < 900 * 0.5, """
            the box grew to \(drawn.chipWidth) pt in a 900 pt viewport, \
            past the half-width the guard enforces
            """)
    }
}

@Suite("The exported legend carries its note · §7 provenance")
struct LegendNoteDrawnTests {

    private func legend(note: String?) -> Legend {
        Legend(title: "chain",
               entries: [Legend.Entry(label: "A", colour: Palette.all[0].colour),
                         Legend.Entry(label: "B", colour: Palette.all[1].colour)],
               note: note)
    }

    /// **THE NOTE HAD NO ROW TO BE DRAWN IN, because nothing drew it.**
    ///
    /// The viewport has its own legend in SwiftUI and shows the note.
    /// `paint` — which is what BOTH exports go through, the raster one
    /// and the vector one — drew the title and the entries and stopped,
    /// so an exported figure carried a key with no sentence under it.
    /// Measured on an exported SVG: the file held `cross-brace zinc
    /// module` as a `<text>` element and nothing of the note at all.
    @Test("a legend with a note is one row taller than one without")
    func theNoteIsGivenARow() throws {
        let without = try #require(LegendRenderer.measurement(
            legend(note: nil), width: 2000, height: 1200,
            points: 11, dpi: 144))
        let with = try #require(LegendRenderer.measurement(
            legend(note: "restarts at each chain"), width: 2000,
            height: 1200, points: 11, dpi: 144))
        #expect(with.chipHeight > without.chipHeight, """
            \(with.chipHeight) pt with a note and \(without.chipHeight) pt \
            without: the note has no row, so drawing it puts it on top of \
            the bottom entry
            """)
    }

    /// A note short enough is left exactly alone.
    @Test("a note that fits is not touched")
    func aFittingNoteIsUnchanged() throws {
        let m = try #require(LegendRenderer.measurement(
            legend(note: "restarts at each chain"), width: 2000,
            height: 1200, points: 11, dpi: 144))
        let note = "restarts at each chain"
        #expect(LegendRenderer.fit(note, to: m.chipWidth - m.gap * 2,
                                   font: m.font) == note,
                "a note the box was measured to hold was cut anyway")
    }

    /// **AND ONE THAT CANNOT FIT SAYS SO.** The box may not exceed half
    /// the figure, because `measurement` returns nil above that and the
    /// figure loses its key entirely. A note longer than the ceiling is
    /// therefore cut — but it ends in an ellipsis, so the reader can see
    /// that it was. A note that stops mid-word without saying so is the
    /// defect the measurement above exists to prevent.
    @Test("a note too long for the ceiling is cut visibly")
    func anOverlongNoteEndsInAnEllipsis() throws {
        let m = try #require(LegendRenderer.measurement(
            legend(note: "x"), width: 2000, height: 1200,
            points: 11, dpi: 144))
        let long = String(repeating: "wide ", count: 60)
        let cut = LegendRenderer.fit(long, to: m.chipWidth - m.gap * 2,
                                     font: m.font)
        #expect(cut.hasSuffix("\u{2026}"),
                "the note was cut with no sign of it: \(cut)")
        #expect(cut.count < long.count,
                "nothing was cut from a note that cannot fit")
    }
}
