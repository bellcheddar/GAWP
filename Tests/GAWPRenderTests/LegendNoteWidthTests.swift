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
