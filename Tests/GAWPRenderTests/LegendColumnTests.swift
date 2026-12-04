import Testing
import Foundation
@testable import GAWPRender
@testable import GAWPStyle

/// **A LONG KEY IS SHORT, NOT ABSENT.**
///
/// `LegendRenderer` measured one column and, when the chip did not fit,
/// returned — dropping the key with no word to anybody. A spike protein
/// coloured by chain exported with eighteen colours on it and nothing to
/// read them by, which is §4 rule ② exactly.
///
/// Marc, 2026-12-04: *"all eleven should be visible at all times"*. On an
/// exported figure it matters more than on screen, because nobody can
/// hover a printed page.
@Suite("the exported key flows into columns")
struct LegendColumnTests {

    static func legend(_ n: Int) -> Legend {
        Legend(title: "chain",
               entries: (0..<n).map {
                   Legend.Entry(label: "\(Character(UnicodeScalar(65 + $0 % 26)!))",
                                colour: Palette.white)
               },
               note: nil)
    }

    /// Eighteen chains at the journal's own size: it fits, and every
    /// entry is placed.
    @Test("eighteen entries fit by columning")
    func eighteenFit() throws {
        let m = try #require(
            LegendRenderer.measurement(Self.legend(18), width: 1051,
                                       height: 788, points: 7, dpi: 300),
            "eighteen chains dropped the key entirely")
        #expect(m.chipHeight < 788 * 0.8,
                "the chip is \(m.chipHeight) tall in a 788 px figure")
        #expect(m.perColumn < 18,
                "still one column of \(m.perColumn)")
        let columns = Int((18.0 / Double(m.perColumn)).rounded(.up))
        #expect(columns * m.perColumn >= 18,
                "\(columns) columns of \(m.perColumn) cannot hold 18 entries")
    }

    /// A short key is still one column — the flow must not become
    /// decoration on every figure.
    @Test("a short key stays in one column")
    func twoStayOne() throws {
        let m = try #require(
            LegendRenderer.measurement(Self.legend(2), width: 1051,
                                       height: 788, points: 7, dpi: 300))
        #expect(m.perColumn == 2, "two entries took \(m.perColumn) per column")
    }

    /// **THE RASTER AND VECTOR PATHS MEASURE ONCE.** They were two copies,
    /// and the moment one learned to column the PNG carried all eighteen
    /// chains while the PDF carried none — same figure, same button.
    @Test("layout and measurement agree")
    func onePlace() throws {
        let legend = Self.legend(18)
        let m = try #require(
            LegendRenderer.measurement(legend, width: 1051, height: 788,
                                       points: 7, dpi: 300))
        let l = try #require(
            LegendRenderer.layout(legend, width: 1051, height: 788,
                                  points: 7, dpi: 300),
            "the vector path drops a key the raster path draws")
        #expect(l.perColumn == m.perColumn,
                "layout says \(l.perColumn) per column, measurement \(m.perColumn)")
        #expect(l.columnWidth == m.columnWidth)
        #expect(l.chipHeight == m.chipHeight)
    }
}
