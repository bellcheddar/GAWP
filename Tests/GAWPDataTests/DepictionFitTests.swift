import Testing
import Foundation
@testable import GAWPData

/// **"RESIZE SO IT FITS THE PANEL."**
///
/// Marc's third complaint about the ligand card, and the one that needs no
/// decision about shipping depiction data. The drawing was pinned at 150 pt
/// tall: measured on 2026-12-08 with `--tab ligand --expand`, the card was
/// 248×150 in a 1400×900 window, with several hundred points of the open
/// panel empty beneath it.
///
/// `Placement.scale` IS the bond length in points, so "bigger" is
/// arithmetic here rather than an opinion about a screenshot.
@Suite("the depiction fits the space it is given")
struct DepictionFitTests {
    static func structure(_ name: String) throws -> ChemComponent {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(contentsOf: root
            .appendingPathComponent("fixtures/ccd/\(name).cif"),
            encoding: .utf8)
        let parsed = try ChemComponent.read(text: text)
        return try #require(parsed)
    }

    static func layout(_ name: String) throws -> LigandDepiction.Layout {
        LigandDepiction.place(try structure(name))
    }

    /// **IT HELPS A SQUARE MOLECULE AND NOT A WIDE ONE**, which is
    /// the whole of why the fixed height was wrong.
    ///
    /// Measured in the 248 pt panel, bond length in points:
    ///
    ///     ATP  aspect 1.79   234 -> 239   1.02x
    ///     HEM  aspect 1.14   146 -> 235   1.61x
    ///     1N1  aspect 1.95   232 -> 232   1.00x
    ///
    /// ATP and 1N1 are wider than 248:150 and were already limited by
    /// the width, so nothing moves. Haem is nearly square and lost a
    /// third of its size to a height nobody chose for it. Asserted as
    /// two different claims rather than one `>=` that both satisfy by
    /// changing nothing.
    @Test("a square molecule gains and a wide one does not")
    func gainsWhereTheHeightBound() throws {
        func scales(_ code: String) throws -> (fixed: Double,
                                               fitted: Double) {
            let drawn = try Self.layout(code)
            let width = 248.0
            return (drawn.placement(inWidth: width, height: 150,
                                    inset: 16).scale,
                    drawn.placement(
                        inWidth: width,
                        height: width / drawn.contentAspect + 32,
                        inset: 16).scale)
        }
        let hem = try scales("HEM")
        #expect(hem.fitted > hem.fixed * 1.4, """
            haem is nearly square and gained only \\
            \\(String(format: "%.2f", hem.fitted / hem.fixed))x: \\
            \\(String(format: "%.0f", hem.fixed)) pt a bond to \\
            \\(String(format: "%.0f", hem.fitted))
            """)
        for code in ["ATP", "1N1"] {
            let w = try scales(code)
            #expect(w.fitted >= w.fixed, "\\(code) got SMALLER")
            #expect(w.fitted < w.fixed * 1.1, """
                \\(code) is wider than the card and was already \\
                limited by the width, so it should be about \\
                unchanged: it moved \\
                \\(String(format: "%.2f", w.fitted / w.fixed))x
                """)
        }
    }

    /// **AND THE TWO AXES STAY ON ONE SCALE.** `placement`'s own comment
    /// records the day they did not: ATP's horizontal bonds were drawn
    /// exactly twice its vertical ones and its angles were out by up to
    /// 35°. Asking for an aspect ratio must not reintroduce that.
    @Test("one scale for both axes, whatever the card's shape")
    func oneScale() throws {
        let drawn = try Self.layout("ATP")
        for (w, h) in [(248.0, 150.0), (248.0, 420.0), (600.0, 200.0),
                       (120.0, 600.0)] {
            let place = drawn.placement(inWidth: w, height: h, inset: 16)
            // Two bonds of equal length in the layout must be equal on
            // screen. The scale is a single number, so this is really
            // asking that it stays one — asserted because the regression
            // it guards against was two numbers.
            let a = place.point(0, 0), b = place.point(1, 0)
            let c = place.point(0, 0), d = place.point(0, 1)
            let dx = (b.x - a.x).magnitude, dy = (d.y - c.y).magnitude
            #expect(abs(dx - dy) < 1e-6, """
                in a \(Int(w))×\(Int(h)) card one unit across is \
                \(String(format: "%.3f", dx)) pt and one unit down is \
                \(String(format: "%.3f", dy))
                """)
        }
    }

    /// A ratio of nought or infinity lays out nothing at all, so the
    /// degenerate drawings are clamped to shapes a card can be.
    @Test("a lone atom and a straight molecule still have a shape")
    func degenerate() throws {
        for code in ["ATP", "HEM", "1N1"] {
            let a = try Self.layout(code).contentAspect
            #expect(a >= LigandDepiction.Layout.narrowest
                    && a <= LigandDepiction.Layout.widest,
                    "\(code) asked for an aspect of \(a)")
            #expect(a.isFinite && a > 0, "\(code) asked for \(a)")
        }
    }
}
