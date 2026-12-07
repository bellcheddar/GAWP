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

    /// **A NOTE TOO WIDE FOR THE BOX GOES DOWN, NOT AWAY.** The box may
    /// not exceed half the figure — `measurement` returns nil above that
    /// and the figure loses its key — so the only direction left is down.
    /// It was cut at an ellipsis before this, which was honest and still
    /// lost the sentence.
    @Test("a note wider than the box wraps onto further rows")
    func anOverlongNoteWraps() throws {
        // Long enough to exceed the ceiling at this width, which is what
        // forces the wrap: a note the box can widen to hold stays on one
        // row, and should.
        let note = "restarts at each chain and then says a great deal more "
                 + "than one row of this box is ever going to hold, long "
                 + "past the half-figure ceiling the measurement will not "
                 + "widen beyond, so the only direction left to it is down"
        let one = try #require(LegendRenderer.measurement(
            legend(note: "short"), width: 2000, height: 1200,
            points: 11, dpi: 144))
        let many = try #require(LegendRenderer.measurement(
            legend(note: note), width: 2000, height: 1200,
            points: 11, dpi: 144))
        let wrapped = LegendRenderer.lines(
            note, to: many.chipWidth - many.gap * 2, font: many.font)
        #expect(wrapped.count > 1, "the note stayed on one row: \(wrapped)")
        #expect(wrapped.joined(separator: " ") == note,
                "wrapping changed the words: \(wrapped.joined(separator: " "))")
        #expect(many.chipHeight > one.chipHeight,
                "\(many.chipHeight) pt for \(wrapped.count) note rows and \(one.chipHeight) pt for one: the extra rows have no space and will be drawn over the entries")
    }

    /// The box is not allowed to eat the figure either: past the row
    /// limit the last row ends in an ellipsis.
    @Test("a note too long even to wrap is cut visibly")
    func anOverlongNoteEndsInAnEllipsis() throws {
        let m = try #require(LegendRenderer.measurement(
            legend(note: "x"), width: 2000, height: 1200,
            points: 11, dpi: 144))
        let long = String(repeating: "wide ", count: 200)
        let rows = LegendRenderer.lines(long, to: m.chipWidth - m.gap * 2,
                                        font: m.font)
        #expect(rows.count <= 3,
                "the note grew to \(rows.count) rows and will eat the figure")
        #expect(rows.last?.hasSuffix("\u{2026}") == true,
                "the note was cut with no sign of it: \(rows.last ?? "")")
    }
}
