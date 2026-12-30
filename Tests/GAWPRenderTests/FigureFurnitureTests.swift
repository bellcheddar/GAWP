// FigureFurnitureTests.swift — what you compose is what exports.
import Testing
import Foundation
import simd
import CoreGraphics
@testable import GAWPRender
import GAWPStyle
import GAWPData

/// **THE PROMISE §7 MAKES, AND THE THREE THINGS THAT BROKE IT.**
///
/// `STYLE.md` §7 is "what you compose is what exports" and §8 says in as
/// many words that "labels and measurement lines export as true vectors".
/// Fable's audit of 2026-11-25 found that the labels did and the
/// measurement lines and the scale bar did not: both were drawn by SwiftUI
/// over the Metal view and by nothing at all on the way out.
///
/// I had closed INTERFACE.md's open item 8 that same morning with
/// "measurements are drawn on the figure". They were drawn in the VIEWPORT.
/// The distinction is the whole of this file.
@Suite("the figure's own furniture reaches the file")
struct FigureFurnitureTests {

    /// **INK FOLLOWS THE FIGURE'S GROUND, NOT THE APP'S THEME.**
    ///
    /// Marc's seventh ruling of 2026-11-25. All five things that belong to
    /// the figure were drawn in `Theme` colours, so an app in dark mode put
    /// a dark legend box and dark measurement text onto a white figure.
    @Test("ink is decided by the ground, in both directions")
    func inkFollowsTheGround() {
        let white = Palette.white
        let black = Palette.black
        #expect(FigureInk.grey(on: white) < 0.3, "dark ink on a white figure")
        #expect(FigureInk.grey(on: black) > 0.7, "light ink on a black figure")
        #expect(!FigureInk.isDark(white))
        #expect(FigureInk.isDark(black))
    }

    /// **THE TEST `background != "white"` WOULD HAVE PASSED.**
    ///
    /// That was the rule at three call sites, and it stopped being right
    /// the moment the language could say `colour the background in light
    /// grey`: a light grey is not white, so it counted as dark and got
    /// light ink — white text on a pale grey figure. Lightness decides now.
    @Test("a pale ground that is not white still takes dark ink")
    func paleIsNotDark() throws {
        let pale = try ColourParser.parse("light grey")
        #expect(!FigureInk.isDark(pale),
                "light grey counted as dark, so its furniture would be drawn in white on a pale figure")
        let deep = try ColourParser.parse("grey 20%")
        #expect(FigureInk.isDark(deep))
    }

    /// The bar's length comes from the camera, so it measures the figure
    /// rather than an assumption about it. A degenerate camera draws
    /// nothing rather than a bar of no length with a label beside it.
    @Test("a scale bar with no scale is not drawn")
    func degenerateBar() {
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let before = pixels
        ScaleBarRenderer.draw(into: &pixels, width: 100, height: 100,
                              pointsPerAngstrom: 0, ground: Palette.white)
        #expect(pixels == before, "a zero scale drew something")
    }

    /// **THE LINES LAND WHERE THE PLACER PUT THEM**, with the y flip a
    /// bitmap needs. The app draws into SwiftUI, whose y grows downward; a
    /// `CGContext` over a pixel buffer has y growing upward. A line drawn
    /// without the flip is mirrored about the middle of the figure, which
    /// looks entirely plausible and connects the wrong atoms.
    @Test("a measurement line marks the figure, in the right half of it")
    func linesLand() {
        let w = 200, h = 200
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        // A line across the TOP of the figure in screen coordinates.
        let placed = [MeasurementLines.Placed(
            ax: 0.2, ay: 0.1, bx: 0.8, by: 0.1, text: "9.9 Å", depth: 0)]
        MeasurementRenderer.draw(placed, into: &pixels, width: w, height: h,
                                 points: 7, dpi: 72, ground: Palette.white)
        func dark(inRows rows: Range<Int>) -> Int {
            var n = 0
            for y in rows {
                for x in 0..<w where pixels[(y * w + x) * 4 + 1] < 128 { n += 1 }
            }
            return n
        }
        let top = dark(inRows: 0..<(h / 2))
        let bottom = dark(inRows: (h / 2)..<h)
        #expect(top > 0, "nothing was drawn at all")
        #expect(top > bottom,
                "the line landed in the bottom half (\(top) vs \(bottom) marked pixels): the y flip is wrong and every measurement is mirrored")
    }

    /// **AND IN THE VECTOR FILE, which is the format §8's promise is about
    /// and the one that had neither.**
    ///
    /// `STYLE.md` §8: *"labels and measurement lines export as true
    /// vectors"*. `FigureFurniture` was written into the raster exporter on
    /// 2026-11-25 and reached `VectorFigure` through nobody, so a PNG of a
    /// measured figure stated the distance and the PDF of the same script
    /// stated nothing — and said nothing about stating nothing.
    ///
    /// Asserted by RENDERING THE PDF and looking at its pixels, not by
    /// inspecting the call: a PDF whose content stream holds a path nobody
    /// can see would satisfy any weaker check.
    @Test("a PDF carries the measurement line and the scale bar")
    func vectorCarriesTheFurniture() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-furniture-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        // A line across the TOP of the figure in screen coordinates, as the
        // raster test uses, so the two can be compared directly.
        let placed = [MeasurementLines.Placed(
            ax: 0.2, ay: 0.1, bx: 0.8, by: 0.1, text: "9.9 Å", depth: 0)]
        try VectorExport.writePDF(
            raster: nil, rasterWidth: 0, rasterHeight: 0,
            facets: [], legend: nil,
            widthMillimetres: 89, heightMillimetres: 66.75,
            measurements: placed, pointsPerAngstrom: 4,
            barÅngströms: nil, title: nil,
            ground: Palette.white, provenance: nil, to: url.path)

        let doc = try #require(CGPDFDocument(url as CFURL))
        let page = try #require(doc.page(at: 1))
        let media = page.getBoxRect(.mediaBox)
        let w = Int(media.width.rounded()), h = Int(media.height.rounded())
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: base, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return }
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
            ctx.drawPDFPage(page)
        }
        func dark(x: Range<Int>, y: Range<Int>) -> Int {
            var n = 0
            for row in y {
                for col in x where pixels[(row * w + col) * 4 + 1] < 128 {
                    n += 1
                }
            }
            return n
        }
        // The page is y-up here as it is in the writer, so the measurement
        // across the top of the SCREEN is in the top rows of the render.
        let line = dark(x: 0..<w, y: 0..<(h / 2))
        #expect(line > 0, "the PDF carries no measurement line")
        // And the bar, bottom right, where §2 puts it.
        let bar = dark(x: (w / 2)..<w, y: (h * 3 / 4)..<h)
        #expect(bar > 0, "the PDF carries no scale bar")
    }

    /// Nothing to draw draws nothing, rather than opening a context and a
    /// font for an empty list on every export.
    @Test("no measurements, no marks")
    func quiet() {
        var pixels = [UInt8](repeating: 255, count: 50 * 50 * 4)
        let before = pixels
        MeasurementRenderer.draw([], into: &pixels, width: 50, height: 50,
                                 ground: Palette.white)
        #expect(pixels == before)
    }
}
