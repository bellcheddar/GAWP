// SequenceRowGeometryTests.swift — what the panel draws is what a click selects.
import Testing
import Foundation
@testable import GAWPStyle

/// **THE ASSERTION NOTHING WAS MAKING.**
///
/// The sequence panel drew its colour band, its glyphs and its ruler in three
/// loops and hit tested clicks in a fourth place. Three were window-relative
/// and the band and the ruler were not, so a windowed panel drew residue 50
/// where a click reads `window.lowerBound + 50`. Marc found it from the
/// outside: *"in the ruler i clicked on residue 50 and residue 81 is
/// selected"* — the window began at column 31.
///
/// Every one of those four paths was individually readable and correct-looking.
/// What was missing was a test that put them together, which is what this is:
/// for every column in a window, the hit test must return the column the
/// drawing put under the pointer.
@Suite("What the sequence panel draws is what a click selects")
struct SequenceRowGeometryTests {

    /// Windows worth checking: the whole chain, a window at the start, one in
    /// the middle, one at the end, and the single-column degenerate case.
    static let windows: [(ClosedRange<Int>, Int)] = [
        (0...349, 350),      // the whole chain
        (0...149, 350),      // a window at the start
        (31...180, 350),     // the window Marc's bug was in
        (200...349, 350),    // a window at the end
        (17...17, 350),      // one column
        (0...0, 1),          // a one-residue chain
    ]

    @Test("every column's centre hit tests back to that column",
          arguments: windows)
    func centresRoundTrip(_ w: (ClosedRange<Int>, Int)) {
        let (shown, columns) = w
        for width in [320.0, 900.0, 1440.0] as [CGFloat] {
            for i in shown {
                let x = SequenceRowGeometry.centreX(ofColumn: i, shown: shown,
                                               width: width)
                let got = SequenceRowGeometry.column(atX: x, shown: shown,
                                                columns: columns, width: width)
                #expect(got == i,
                        "at \(width) pt, column \(i) is drawn at x=\(x) and a click there selects \(got.map(String.init) ?? "nothing")")
            }
        }
    }

    /// The leading edge belongs to its own cell too — a click one pixel
    /// inside the left of a cell must not land on its neighbour.
    @Test("a cell's leading edge belongs to that cell", arguments: windows)
    func leadingEdges(_ w: (ClosedRange<Int>, Int)) {
        let (shown, columns) = w
        let width: CGFloat = 900
        for i in shown {
            let x = SequenceRowGeometry.leadingX(ofColumn: i, shown: shown,
                                            width: width) + 0.01
            #expect(SequenceRowGeometry.column(atX: x, shown: shown,
                                          columns: columns, width: width) == i,
                    "the left edge of column \(i) selects its neighbour")
        }
    }

    /// **A CLICK CANNOT LAND OUTSIDE THE WINDOW.** Selecting a residue the
    /// user cannot see is the failure mode this geometry exists to prevent,
    /// and the right-hand edge is where an off-by-one would show it.
    @Test("a click never escapes the window", arguments: windows)
    func staysInWindow(_ w: (ClosedRange<Int>, Int)) {
        let (shown, columns) = w
        let width: CGFloat = 900
        for x in [0.0, 0.5, width / 2, width - 1, width, width + 50] as [CGFloat] {
            guard let got = SequenceRowGeometry.column(atX: x, shown: shown,
                                                  columns: columns,
                                                  width: width) else {
                Issue.record("no column at x=\(x)")
                continue
            }
            #expect(shown.contains(got),
                    "x=\(x) selected column \(got), outside the shown range \(shown)")
            #expect(got < columns, "column \(got) is past the end of the chain")
        }
    }

    /// The window's width, never the chain's. Dividing by the chain keeps the
    /// cells unreadable and draws only the window's fraction of the row.
    @Test("the cell width is the window's share of the row")
    func cellWidthIsTheWindows() {
        #expect(SequenceRowGeometry.cellWidth(shown: 0...149, width: 900) == 6)
        #expect(SequenceRowGeometry.cellWidth(shown: 31...180, width: 900) == 6)
        #expect(SequenceRowGeometry.cellWidth(shown: 0...349, width: 900) < 6)
        // Degenerate widths do not divide by zero.
        #expect(SequenceRowGeometry.cellWidth(shown: 0...0, width: 900) == 900)
        #expect(SequenceRowGeometry.column(atX: 10, shown: 0...9, columns: 0,
                                      width: 900) == nil)
        #expect(SequenceRowGeometry.column(atX: 10, shown: 0...9, columns: 10,
                                      width: 0) == nil)
    }

    /// **AND THE PANEL USES IT, all four paths.** A geometry nothing calls
    /// is a geometry that cannot be wrong and cannot help either; the bug
    /// this replaces was four correct-looking copies.
    @Test("the panel has no second copy of the mapping")
    func noSecondCopy() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        for call in ["SequenceRowGeometry.column(atX:", "SequenceRowGeometry.centreX(",
                     "SequenceRowGeometry.leadingX(", "SequenceRowGeometry.cellWidth("] {
            #expect(src.contains(call),
                    "the panel no longer uses \(call); it has its own copy of the mapping again")
        }
        // The expressions the four copies were written as.
        #expect(!src.contains("CGFloat(i - shown.lowerBound) * w"),
                "a hand-written cell position is back in the panel")
        #expect(!src.contains("size.width / CGFloat(max(1, shown.count))"),
                "a hand-written cell width is back in the panel")
    }
}
