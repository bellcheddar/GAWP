import Testing
import Foundation
import CoreGraphics
import simd
import GAWPGrammar
@testable import GAWPRender
@testable import GAWPStyle
import GAWPData

/// **WHAT THE SCRIPT SAID ABOUT THE FURNITURE IS WHAT IS DRAWN.**
///
/// `FurnitureTests` shows the sentences are read and `FurnitureSceneTests`
/// that the scene holds them. Neither says a bar came out the length that
/// was asked for, and a length read by nothing is the commonest defect this
/// repository has: so these read pixels, and the SVG's own numbers.
@Suite("the furniture a script asks for is the furniture drawn")
struct FurnitureDrawnTests {

    /// Dark pixels in a rectangle of a BGRA buffer whose row 0 is the TOP.
    static func ink(_ pixels: [UInt8], _ w: Int, x: Range<Int>,
                    rows: Range<Int>) -> Int {
        var n = 0
        for y in rows {
            for xx in x where pixels[(y * w + xx) * 4 + 1] < 128 { n += 1 }
        }
        return n
    }

    // MARK: the scale bar

    /// A stated length is that length on the page — twice the ångströms,
    /// twice the pixels — and the label says the number.
    @Test("a bar of a stated length is that long")
    func statedLength() throws {
        let ppa = 4.0   // points per ångström
        func drawn(_ å: Double?) throws -> (length: Double, label: String) {
            let layout = ScaleBarRenderer.layout(
                width: 600, scale: 1, pointsPerAngstrom: ppa, asked: å)
            guard case .drawn(_, let length, _, let label) = layout else {
                Issue.record("\(String(describing: å)): \(layout)")
                throw CancellationError()
            }
            return (length, label)
        }
        let ten = try drawn(10), twenty = try drawn(20), odd = try drawn(2.5)
        #expect(abs(ten.length - 40) < 1e-9, "\(ten)")
        #expect(abs(twenty.length - 80) < 1e-9, "\(twenty)")
        #expect(ten.label == "10 Å")
        #expect(twenty.label == "20 Å")
        // Not `3 Å`: a 2.5 Å bar labelled 3 is the wrong-distance bar,
        // written by the label instead of the rule.
        #expect(odd.label == "2.5 Å", "\(odd.label)")
        #expect(abs(odd.length - 10) < 1e-9)
        // And with nothing asked it is the 1-2-5 step it always was.
        let round = try drawn(nil)
        #expect(round.label == "20 Å", "96 pt at 4 pt/Å fits 20: \(round)")
    }

    /// **NOT SHORTENED TO FIT.** A 500 Å bar on a figure 150 Å across is
    /// not drawn, and the caller is handed the sentence that says so.
    @Test("a bar that cannot be the length asked is not drawn, and says so")
    func doesNotFit() {
        let long = ScaleBarRenderer.layout(
            width: 600, scale: 1, pointsPerAngstrom: 4, asked: 500)
        guard case .tooLong(let å, let length, let room) = long else {
            Issue.record("\(long)")
            return
        }
        #expect(å == 500)
        #expect(length == 2000)
        #expect(room < 600)
        #expect(long.sentence(asked: true, unit: "px").contains("NOT DRAWN"))
        #expect(!long.isDrawn)

        let short = ScaleBarRenderer.layout(
            width: 600, scale: 1, pointsPerAngstrom: 4, asked: 0.5)
        guard case .tooShort = short else {
            Issue.record("\(short)")
            return
        }
        #expect(short.sentence(asked: true, unit: "px").contains("NOT DRAWN"))

        var pixels = [UInt8](repeating: 255, count: 600 * 200 * 4)
        let before = pixels
        ScaleBarRenderer.draw(into: &pixels, width: 600, height: 200,
                              pointsPerAngstrom: 4, dpi: 72, asked: 500,
                              ground: Palette.white)
        #expect(pixels == before, "a bar that does not fit drew something")
    }

    /// The pixels, because `layout` and `draw` could disagree: the rule is
    /// exactly as long as the layout said, where it said.
    @Test("the rule in the buffer is the length the layout gave")
    func ruleIsInTheBuffer() throws {
        let w = 600, h = 200
        for å in [10.0, 20.0] {
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            ScaleBarRenderer.draw(into: &pixels, width: w, height: h,
                                  pointsPerAngstrom: 4, dpi: 72, asked: å,
                                  ground: Palette.white)
            guard case .drawn(_, let length, let x, _) =
                    ScaleBarRenderer.layout(width: CGFloat(w), scale: 1,
                                            pointsPerAngstrom: 4, asked: å)
            else { Issue.record("no layout for \(å)"); return }
            // The rule sits one margin (7 pt × 1.6) above the bottom edge
            // and is 1.6 px thick: find the row that has it.
            let rows = (h - 14)..<(h - 9)
            let from = Int(x.rounded()), to = Int((x + length).rounded())
            let inside = Self.ink(pixels, w, x: (from + 1)..<(to - 1),
                                  rows: rows)
            let left = Self.ink(pixels, w, x: 0..<(from - 2), rows: rows)
            #expect(inside >= to - from - 2,
                    "\(å) Å: \(inside) dark pixels along a \(to - from) px rule")
            #expect(left == 0, "\(å) Å: ink to the left of the rule")
        }
    }

    // MARK: the title

    @Test("a title is centred at the top, in the figure's ink")
    func titleIsDrawn() throws {
        let w = 600, h = 300
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        TitleRenderer.draw("Kinase with ATP", into: &pixels, width: w,
                           height: h, dpi: 72, ground: Palette.white)
        let top = Self.ink(pixels, w, x: 0..<w, rows: 0..<30)
        let rest = Self.ink(pixels, w, x: 0..<w, rows: 30..<h)
        #expect(top > 100, "\(top) dark pixels is not fifteen glyphs")
        #expect(rest == 0, "the title drew outside the top band")
        let leftHalf = Self.ink(pixels, w, x: 0..<(w / 2), rows: 0..<30)
        let share = Double(leftHalf) / Double(top)
        #expect(share > 0.35 && share < 0.65,
                "\(Int(share * 100))% of the title is left of centre")

        // And on a dark ground it is light, not black on black.
        var dark = [UInt8](repeating: 0, count: w * h * 4)
        for i in stride(from: 3, to: dark.count, by: 4) { dark[i] = 255 }
        TitleRenderer.draw("Kinase with ATP", into: &dark, width: w,
                           height: h, dpi: 72, ground: Palette.black)
        var light = 0
        for y in 0..<30 {
            for x in 0..<w where dark[(y * w + x) * 4 + 1] > 128 { light += 1 }
        }
        #expect(light > 100, "a title on black was drawn in the dark ink")
    }

    /// **NOT WRAPPED AND NOT SHRUNK.**
    @Test("a title wider than the figure is not drawn, and says so")
    func titleTooWide() {
        let words = String(repeating: "a very long title ", count: 12)
        let layout = TitleRenderer.layout(words, width: 300, height: 200,
                                          scale: 1)
        guard case .tooWide(let width, let room) = layout else {
            Issue.record("\(layout)")
            return
        }
        #expect(width > room)
        #expect(layout.sentence(words, unit: "px").contains("NOT DRAWN"))
        var pixels = [UInt8](repeating: 255, count: 300 * 200 * 4)
        let before = pixels
        TitleRenderer.draw(words, into: &pixels, width: 300, height: 200,
                           dpi: 72, ground: Palette.white)
        #expect(pixels == before, "a title that does not fit drew something")
        #expect(TitleRenderer.layout("  ", width: 300, height: 200, scale: 1)
                    == .empty)
    }

    // MARK: the vector file

    /// §8's promise is about the vector file, and it is the one that had
    /// no scale bar until 2026-11-25. So the SVG's own numbers.
    @Test("the SVG carries the title and a rule of the stated length")
    func svgCarriesBoth() throws {
        let path = SVGExportTests.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let svg = try SVGExportTests.write(
            pointsPerAngstrom: 4, barÅngströms: 10,
            title: "Kinase with ATP", to: path)
        #expect(svg.contains(">Kinase with ATP</text>"),
                "the title is not text in the SVG")
        #expect(svg.contains("width=\"40\""),
                "no 40 pt rule for a 10 Å bar at 4 pt/Å")
        #expect(svg.contains(">10 Å</text>"))

        let none = try SVGExportTests.write(
            pointsPerAngstrom: 4, barÅngströms: nil, title: nil, to: path)
        #expect(!none.contains("Kinase"))
        #expect(none.contains(">20 Å</text>"),
                "with no length asked the bar is the round one")
    }

    /// End to end: the script's words, through the scene and the shared
    /// vector writer the app and the CLI both call.
    @Test("a script's furniture reaches the vector figure")
    func scriptReachesTheFigure() throws {
        let cartoon = "show the protein as cartoon"
        guard let plain = try VectorFigureTests.figure(
            [cartoon], container: .svg) else { return }
        #expect(plain.layers.title == nil)
        #expect(plain.layers.scaleBar?.isDrawn == true,
                "the helper's default is a bar")

        let hidden = try #require(try VectorFigureTests.figure(
            [cartoon, "hide the scale bar", "hide the legend"],
            container: .svg))
        #expect(hidden.layers.scaleBar == nil, "a hidden bar was laid out")
        #expect(!hidden.layers.legendText, "a hidden legend was written")
        let hiddenSVG = String(decoding: hidden.bytes, as: UTF8.self)
        #expect(!hiddenSVG.contains(" Å</text>"), "a hidden bar is in the file")

        let asked = try #require(try VectorFigureTests.figure(
            [cartoon, "show a 5 Å scale bar",
             "label the figure as Ubiquitin"], container: .svg))
        guard case .drawn(let å, _, _, let label)? = asked.layers.scaleBar
        else {
            Issue.record("\(String(describing: asked.layers.scaleBar))")
            return
        }
        #expect(å == 5)
        #expect(label == "5 Å")
        #expect(asked.layers.title?.isDrawn == true)
        let svg = String(decoding: asked.bytes, as: UTF8.self)
        #expect(svg.contains(">Ubiquitin</text>"))
        #expect(svg.contains(">5 Å</text>"))

        // A title with no words is the structure's name.
        let named = try #require(try VectorFigureTests.figure(
            [cartoon, "label the figure"], container: .svg))
        #expect(String(decoding: named.bytes, as: UTF8.self)
                    .contains(">1UBQ</text>"))
    }

    // MARK: the arrow

    /// An arrow comes down onto what it points at, and stops short of it.
    @Test("an arrow is drawn above its anchor, pointing at it")
    func arrowIsDrawn() {
        let w = 300, h = 300
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        // The anchor, in CoreGraphics' y-up space: the middle.
        let tip = CGPoint(x: 150, y: 150)
        LabelRenderer.draw(
            [LabelRenderer.Placed(text: LabelContent.arrowGlyph, at: tip,
                                  arrow: true)],
            into: &pixels, width: w, height: h, points: 10, dpi: 72)
        // Row 0 is the top, so "above the anchor" is rows 0..<150.
        let above = Self.ink(pixels, w, x: 0..<w, rows: 0..<150)
        let below = Self.ink(pixels, w, x: 0..<w, rows: 150..<h)
        #expect(above > 60, "\(above) dark pixels is not an arrow")
        #expect(below == 0, "the arrow covers what it points at")
        // On the anchor's own column, and wider at the head than the shaft.
        let head = Self.ink(pixels, w, x: 0..<w, rows: 136..<143)
        let shaft = Self.ink(pixels, w, x: 0..<w, rows: 116..<123)
        #expect(head > shaft, "head \(head) px, shaft \(shaft) px")
        let off = Self.ink(pixels, w, x: 0..<140, rows: 0..<h)
            + Self.ink(pixels, w, x: 160..<w, rows: 0..<h)
        #expect(off == 0, "the arrow is not over its anchor")
    }

    /// `show atoms with label size 14` reaches the glyphs: the drawer is
    /// handed the scene's size, and twice the points is about four times
    /// the ink. The arrow grows with it, being a label.
    @Test("a larger label size is larger type, and a larger arrow")
    func labelSizeReachesTheGlyphs() {
        let w = 600, h = 300
        func ink(_ points: Double, arrow: Bool) -> Int {
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            LabelRenderer.draw(
                [LabelRenderer.Placed(text: "ATP355",
                                      at: CGPoint(x: 300, y: 100),
                                      arrow: arrow)],
                into: &pixels, width: w, height: h, points: points, dpi: 72)
            return Self.ink(pixels, w, x: 0..<w, rows: 0..<h)
        }
        for arrow in [false, true] {
            let usual = ink(7, arrow: arrow), large = ink(14, arrow: arrow)
            #expect(usual > 0)
            #expect(Double(large) > 2.5 * Double(usual),
                    "arrow \(arrow): \(usual) px at 7 pt, \(large) at 14")
        }
    }

    /// `colour the labels in red` reaches the glyphs, and the arrow with
    /// them: the pixels that were the usual near-black are green, and
    /// none were green before. Green, because it is the one channel that
    /// is in the same place whichever way round the buffer's bytes are.
    /// The halo stays white — it is what keeps any ink readable over the
    /// model, and is not the script's to colour.
    @Test("a label colour is the colour of the glyphs and the arrow")
    func labelColourReachesTheGlyphs() {
        let w = 600, h = 300
        func drawn(_ colour: (r: Float, g: Float, b: Float)?,
                   arrow: Bool) -> (green: Int, dark: Int) {
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            LabelRenderer.draw(
                [LabelRenderer.Placed(text: "ATP355",
                                      at: CGPoint(x: 300, y: 100),
                                      arrow: arrow)],
                into: &pixels, width: w, height: h, points: 14, dpi: 72,
                colour: colour)
            var green = 0, dark = 0
            for p in stride(from: 0, to: pixels.count, by: 4) {
                let (a, g, c) = (Int(pixels[p]), Int(pixels[p + 1]),
                                 Int(pixels[p + 2]))
                if g - max(a, c) > 80 { green += 1 }
                if a < 110, g < 110, c < 110 { dark += 1 }
            }
            return (green, dark)
        }
        for arrow in [false, true] {
            let usual = drawn(nil, arrow: arrow)
            let asked = drawn((0, 0.6, 0), arrow: arrow)
            #expect(usual.green == 0 && usual.dark > 20,
                    "arrow \(arrow): usual \(usual)")
            #expect(asked.dark == 0, "arrow \(arrow): asked \(asked)")
            #expect(Double(asked.green) > 0.8 * Double(usual.dark),
                    "arrow \(arrow): \(asked.green) green, \(usual.dark) usual")
        }
    }

    /// Within its own length of the top edge there is no above.
    @Test("an arrow near the top edge comes up from below")
    func arrowFlips() {
        let w = 300, h = 300
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let tip = CGPoint(x: 150, y: 285)   // 15 px under the top edge
        LabelRenderer.draw(
            [LabelRenderer.Placed(text: "↓", at: tip, arrow: true)],
            into: &pixels, width: w, height: h, points: 10, dpi: 72)
        let above = Self.ink(pixels, w, x: 0..<w, rows: 0..<15)
        let below = Self.ink(pixels, w, x: 0..<w, rows: 15..<h)
        #expect(above == 0, "the arrow's tail ran off the page")
        #expect(below > 60, "no arrow was drawn")
    }

    /// The label loop's own function: an arrow is one note at the centre of
    /// what it names, flagged as an arrow, and readable as a glyph by a
    /// drawer that has only type.
    @Test("an arrow is one note, at the centre of its atoms")
    func arrowNote() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let sel = try SelectionEngine(structure: s).resolve(
            try #require(Canon.parse("select ATP").object))
        let atoms = Array(sel.atomIndices)
        guard case .notes(let notes) = LabelContent.notes(
            .arrow, atoms: atoms, in: s) else {
            Issue.record("not notes")
            return
        }
        #expect(notes.count == 1)
        #expect(notes.first?.arrow == true)
        #expect(notes.first?.text == LabelContent.arrowGlyph)
        // And words are not an arrow.
        guard case .notes(let text) = LabelContent.notes(
            .text("ATP"), atoms: atoms, in: s) else { return }
        #expect(text.first?.arrow == false)
    }
}
