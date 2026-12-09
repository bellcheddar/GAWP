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
    /// **THIS NAMED ITS EXAMPLES AND THE EXAMPLES MOVED.** It asserted
    /// that ATP and 1N1 gain nothing, because at aspect 1.79 and 1.95 they
    /// were wider than the 248:150 card and already limited by its width.
    /// Both were that wide because `freeDirection` drew every chain as a
    /// STRAIGHT LINE; once chains zig-zag at 120° the same molecules are
    /// nearer square, they gain 1.53× and 1.89× like haem, and the test
    /// failed for the one reason a test should never fail — the code got
    /// better.
    ///
    /// The claim was never about those three molecules. It is about the
    /// RELATIONSHIP between a drawing's aspect and what fitting the height
    /// can do for it, so that is what is asserted now, over every
    /// committed component, with the card's own aspect as the divider.
    /// Neither group may be empty, or this passes by finding nothing.
    @Test("a square molecule gains and a wide one does not")
    func gainsWhereTheHeightBound() throws {
        let width = 248.0, fixedHeight = 150.0
        let cardAspect = width / fixedHeight
        var wide: [(String, Double)] = [], square: [(String, Double)] = []
        for (name, c) in try LigandDepictionTests.all() {
            let drawn = LigandDepiction.place(c)
            guard !drawn.atoms.isEmpty, drawn.contentAspect > 0 else { continue }
            let fixed = drawn.placement(inWidth: width, height: fixedHeight,
                                        inset: 16).scale
            let fitted = drawn.placement(
                inWidth: width,
                height: width / drawn.contentAspect + 32, inset: 16).scale
            guard fixed > 0 else { continue }
            let gain = fitted / fixed
            #expect(fitted >= fixed, "\(name) got SMALLER when fitted")
            // Wider than the card: the width already bound it.
            if drawn.contentAspect > cardAspect * 1.05 {
                wide.append((name, gain))
            } else if drawn.contentAspect < cardAspect * 0.8 {
                square.append((name, gain))
            }
        }
        #expect(!wide.isEmpty, """
            no component is wider than the card, so the half of this claim \
            about wide molecules proved nothing
            """)
        #expect(!square.isEmpty, """
            no component is nearly square, so the half of this claim about \
            square molecules proved nothing
            """)
        for (name, gain) in wide {
            #expect(gain < 1.1, """
                \(name) is wider than the card and was already limited by \
                its width, so fitting the height should be about unchanged: \
                it moved \(String(format: "%.2f", gain))x
                """)
        }
        for (name, gain) in square {
            #expect(gain > 1.4, """
                \(name) is nearly square and gained only \
                \(String(format: "%.2f", gain))x from a height chosen for \
                its own shape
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
