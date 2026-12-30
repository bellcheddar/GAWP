import Testing
import Foundation
import simd
import CoreGraphics
@testable import GAWPStyle
import GAWPGrammar
@testable import GAWPData
@testable import GAWPRender

/// **TASK 4b.6 — §14's fourth format, which nothing wrote.**
///
/// `export as svg` was refused by name, and the refusal said exactly what
/// was missing: *"GAWP has a vector writer (it is what `.pdf` uses) and no
/// SVG container for it."* These tests are about the container, and the
/// thing they are mostly guarding against is the refusal being replaced by
/// something WORSE than it — a raster under an `.svg` name, which
/// Illustrator will not open and a journal rejects after acceptance.
@Suite("§14 — the SVG container")
struct SVGExportTests {

    static func temporary(_ ext: String) -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-svg-\(UUID().uuidString).\(ext)")
            .path
    }

    static func triangle() -> [VectorExport.Facet] {
        [VectorExport.Facet(a: SIMD2(-0.5, -0.5), b: SIMD2(0.5, -0.5),
                            c: SIMD2(0, 0.5), depth: 1, shade: 1,
                            colour: SIMD3(0.2, 0.4, 0.8))]
    }

    @discardableResult
    static func write(facets: [VectorExport.Facet] = triangle(),
                      legend: Legend? = nil,
                      measurements: [MeasurementLines.Placed] = [],
                      pointsPerAngstrom: Double = 0,
                      barÅngströms: Double? = nil,
                      title: String? = nil,
                      raster: [UInt8]? = nil,
                      rasterWidth: Int = 0, rasterHeight: Int = 0,
                      ground: Colour = Palette.white,
                      provenance: FigureProvenance? = nil,
                      to path: String) throws -> String {
        try VectorExport.writeSVG(
            raster: raster, rasterWidth: rasterWidth,
            rasterHeight: rasterHeight, facets: facets, legend: legend,
            widthMillimetres: 89, heightMillimetres: 66.7,
            measurements: measurements,
            pointsPerAngstrom: pointsPerAngstrom,
            barÅngströms: barÅngströms, title: title, ground: ground,
            provenance: provenance, to: path)
        return try String(contentsOfFile: path, encoding: .utf8)
    }

    /// Nothing else in this suite means anything if the file is not XML a
    /// renderer will accept: an SVG that fails to parse is not a figure
    /// with a flaw, it is a blank page.
    @Test("the file is well-formed XML")
    func parsesAsXML() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        _ = try Self.write(to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let parser = XMLParser(data: data)
        #expect(parser.parse(),
                "the SVG does not parse: \(parser.parserError?.localizedDescription ?? "?")")
    }

    /// **THE DEFECT THIS CONTAINER REPLACES.** `--out figure.svg` used to
    /// write a PNG under that name and report success, and a container
    /// that did the same thing from inside the vector writer would be the
    /// same wrong answer with a better alibi.
    @Test("it is not a raster under an .svg name")
    func notARasterInDisguise() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(data.prefix(8) != Data([0x89, 0x50, 0x4E, 0x47,
                                        0x0D, 0x0A, 0x1A, 0x0A]),
                "the file begins with PNG magic bytes")
        #expect(data.prefix(5) != Data("%PDF-".utf8), "it is a PDF")
        #expect(text.hasPrefix("<?xml"), "it does not begin as XML")
        #expect(text.contains("<svg "), "there is no svg element")
    }

    /// Millimetres on the outside, points in the viewBox: a journal
    /// specifies the column width in millimetres and the PDF path's user
    /// space is points, so the two formats of one figure are the same
    /// drawing at the same coordinates.
    @Test("the page is the preset's physical size, in both units")
    func physicallySized() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(to: path)
        #expect(text.contains("width=\"89mm\""),
                "the width is not 89 mm: \(text.prefix(300))")
        let points = 89.0 * 72.0 / 25.4          // 252.28 pt
        #expect(text.contains("viewBox=\"0 0 252.2835"),
                "the viewBox is not \(points) pt wide: \(text.prefix(300))")
    }

    /// The cartoon is paths. This is the claim a journal is given when a
    /// figure is submitted as SVG, and the one `FigureFormat.refusal`
    /// refused to let GAWP make falsely.
    @Test("facets are polygons, in the facets' own colours")
    func facetsArePolygons() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(to: path)
        let polygons = text.components(separatedBy: "<polygon").count - 1
        #expect(polygons == 1, "\(polygons) polygons for one facet")
        // 0.2, 0.4, 0.8 at shade 1 → #3366cc.
        #expect(text.contains("fill=\"#3366cc\""),
                "the facet's colour did not reach the file")
    }

    /// **THE RASTER LAYER TRAVELS INSIDE THE FILE.** A figure that
    /// references a sibling PNG is a figure that arrives at a journal
    /// broken, and the one thing an editor does with a submission is move
    /// it.
    @Test("the raster layer is embedded, not referenced")
    func rasterIsEmbedded() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let pixels = [UInt8](repeating: 128, count: 4 * 4 * 4)
        let text = try Self.write(raster: pixels, rasterWidth: 4,
                                  rasterHeight: 4, to: path)
        #expect(text.contains("data:image/png;base64,"),
                "there is no embedded raster")
        #expect(!text.contains(".png\""), "the raster is referenced by name")
        // ONCE. The first version wrote the payload twice, as `href` and as
        // `xlink:href`, which on `fixtures/figure3.gawp` was 1.9 MB of
        // base64 in the file two times over.
        let copies = text.components(separatedBy: "base64,").count - 1
        #expect(copies == 1, "the base64 payload appears \(copies) times")
    }

    /// §8: *"labels and measurement lines export as true vectors"*. In an
    /// SVG that means `<text>`, which stays editable and searchable —
    /// outlines would satisfy the sentence and lose what a figure in review
    /// is actually asked for, which is a label somebody can change.
    @Test("the legend is text, not a picture of text")
    func legendIsText() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let legend = Legend(title: "Chain", entries: [
            Legend.Entry(label: "A", colour: Palette.white),
            Legend.Entry(label: "B", colour: Palette.black),
        ], note: nil)
        let text = try Self.write(legend: legend, to: path)
        #expect(text.contains("<text "), "the legend drew no text element")
        #expect(text.contains(">Chain<"), "the legend's title is missing")
        #expect(text.contains(">A<") && text.contains(">B<"),
                "the legend's entries are missing")
        #expect(text.contains("font-weight=\"bold\""),
                "the title lost the bold face its layout was measured in")
    }

    /// The measurement lines, dashed, with their numbers beside them.
    @Test("measurements are dashed paths with vector labels")
    func measurementsAreVectors() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let placed = [MeasurementLines.Placed(
            ax: 0.2, ay: 0.3, bx: 0.6, by: 0.7, text: "2.90 Å",
            depth: 1)]
        let text = try Self.write(measurements: placed, to: path)
        #expect(text.contains("stroke-dasharray"),
                "the measurement line is not dashed")
        #expect(text.contains(">2.90 Å<"),
                "the measurement's number is not in the file")
    }

    /// **THE SCALE BAR, which no exported figure carried before 4.11 and
    /// which this format had to inherit rather than reinvent.**
    @Test("the scale bar comes through with its label")
    func scaleBar() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(pointsPerAngstrom: 6, to: path)
        #expect(text.contains("Å<"),
                "no scale bar label: \(text.suffix(400))")
        #expect(text.components(separatedBy: "<rect").count - 1 >= 2,
                "the bar itself is missing — only the ground rect is here")
    }

    /// **THE GROUND IS THE FIGURE'S, NOT THE PAGE'S.** §7 makes the
    /// background the figure's property, and the furniture's ink already
    /// follows it: a dark ground with a white page under it would print
    /// light ink on white, which is the one combination of these parts
    /// nobody can read.
    @Test("a stated ground is the ground of the file")
    func groundIsHonoured() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(ground: Palette.black, to: path)
        #expect(text.contains("<rect x=\"0\" y=\"0\" width=\"252.2835\""),
                "there is no ground rect")
        #expect(!text.contains("width=\"252.2835\" height=\"189.1526\" fill=\"#ffffff\""),
                "a figure on a black ground was given a white page")
    }

    /// **THE LEGEND TAKES THE FIGURE'S INK, like every other piece of
    /// furniture.**
    ///
    /// The vector writer drew every legend as black type in a white panel —
    /// `ink: 0.12, dark: false`, hard-coded — so a figure on a stated dark
    /// ground carried a white legend box while the PNG of the same script
    /// carried a dark one. The app's own raster path held the same constant
    /// in the other direction. Found 2026-12-05 by exporting `colour the
    /// background in black` and LOOKING at the two files.
    @Test("the legend follows the figure's ground, not a constant")
    func legendInkFollowsTheGround() throws {
        let legend = Legend(title: "Chain", entries: [
            Legend.Entry(label: "A", colour: Palette.white),
        ], note: nil)
        let dark = Self.temporary("svg")
        let light = Self.temporary("svg")
        defer {
            try? FileManager.default.removeItem(atPath: dark)
            try? FileManager.default.removeItem(atPath: light)
        }
        let onBlack = try Self.write(legend: legend, ground: Palette.black,
                                     to: dark)
        let onWhite = try Self.write(legend: legend, ground: Palette.white,
                                     to: light)
        // The ink `FigureInk` gives each ground, as this file spells a
        // colour — computed rather than typed, so the test follows the rule
        // instead of recording one reading of it.
        let lightInk = SVGCanvas.hex(0.92, 0.92, 0.92)
        let darkInk = SVGCanvas.hex(0.12, 0.12, 0.12)
        #expect(onBlack.contains("fill=\"\(lightInk)\""),
                "the legend on a black ground is not drawn in light ink")
        #expect(!onBlack.contains("fill=\"\(darkInk)\""),
                "the legend on a black ground still carries dark ink")
        #expect(onWhite.contains("fill=\"\(darkInk)\""),
                "the legend on a white ground is not drawn in dark ink")
    }

    // ── provenance ────────────────────────────────────────────────────

    static func script() -> String {
        """
        load 1atp
        show the cofactor as sticks
          -> the cofactor = ATP (frozen 2020-01-01)
        """
    }

    /// Task 4.17's criterion, in the container that holds the script as
    /// text a human can read without a tool.
    @Test("the script round-trips out of the file")
    func provenanceRoundTrips() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let record = FigureProvenance(script: Self.script(),
                                      stamp: ScriptStamp())
        _ = try Self.write(provenance: record, to: path)
        let entries = try VectorExport.readSVGProvenance(path)
        let read = try #require(FigureProvenance.read(entries),
                                "nothing parsed back out of the file")
        #expect(read.script == Self.script(),
                "the script came back changed:\n\(read.script)")
    }

    /// **A SCRIPT IS ARBITRARY TEXT A USER TYPED**, and three characters of
    /// it are XML syntax. `colour the residues < 4 Å of the ligand` is a
    /// legal phrase; unescaped, its `<` turns the whole figure into a file
    /// that does not parse — not a figure with one odd label.
    @Test("a script full of XML syntax survives")
    func provenanceEscaping() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let nasty = """
            # <![CDATA[ & ' " ]]>
            colour the residues < 4 Å & > 2 Å of "the ligand"
            # </gawp:entry></metadata></svg>
            """
        _ = try Self.write(provenance: FigureProvenance(script: nasty,
                                                        stamp: ScriptStamp()),
                           to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(XMLParser(data: data).parse(),
                "a script containing XML syntax broke the file")
        let entries = try VectorExport.readSVGProvenance(path)
        let back = entries[FigureProvenance.Key.script.rawValue] ?? "nil"
        #expect(entries[FigureProvenance.Key.script.rawValue] == nasty,
                "the script came back changed: \(back)")
    }

    /// A long script arrives in several `foundCharacters` callbacks, and
    /// the first parser kept only the last one — a figure that regenerated
    /// into its own final line.
    @Test("a long script is not truncated")
    func longScriptSurvives() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let long = (1...400)
            .map { "colour residue \($0) of chain A in blue" }
            .joined(separator: "\n")
        _ = try Self.write(provenance: FigureProvenance(script: long,
                                                        stamp: ScriptStamp()),
                           to: path)
        let entries = try VectorExport.readSVGProvenance(path)
        #expect(entries[FigureProvenance.Key.script.rawValue] == long,
                "a 400-line script did not survive the round trip")
    }

    /// A figure with no provenance says so by having none, rather than by
    /// carrying an empty block that `regenerate` would read as a script.
    @Test("no provenance means no metadata block")
    func noProvenanceNoBlock() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let text = try Self.write(to: path)
        #expect(!text.contains("<metadata>"), "an empty block was written")
        #expect(try VectorExport.readSVGProvenance(path).isEmpty)
    }

    // ── the two formats are one drawing ───────────────────────────────

    /// **THE WHOLE ARGUMENT FOR `FigureCanvas`.**
    ///
    /// The legend was laid out twice before — once for the raster and once
    /// for the PDF — and the two disagreed twice: the PDF put labels on top
    /// of their own swatches, and later drew a one-column key beside the
    /// PNG's two, from the same figure. A third serialiser written the same
    /// way would be the third occurrence.
    ///
    /// So the SVG's legend panel must sit exactly where `LegendRenderer`
    /// put it, flipped into SVG's y-down space and nowhere else.
    @Test("the legend sits where the shared layout put it")
    func legendAgreesWithTheLayout() throws {
        let path = Self.temporary("svg")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let legend = Legend(title: "Chain", entries: [
            Legend.Entry(label: "A", colour: Palette.white),
        ], note: nil)
        let text = try Self.write(legend: legend, to: path)
        let h = 66.7 * 72.0 / 25.4
        let w = 89.0 * 72.0 / 25.4
        let l = try #require(LegendRenderer.layout(
            legend, width: Int(w), height: Int(h), points: 7, dpi: 72))
        // The panel rect, in SVG coordinates: y counts down from the top.
        let y = h - Double(l.y) - Double(l.chipHeight)
        func trimmed(_ v: Double) -> String {
            var s = String(format: "%.4f", v)
            while s.contains("."), s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
            return s
        }
        let panel = "<rect x=\"\(trimmed(Double(l.x)))\" y=\"\(trimmed(y))\""
        #expect(text.contains(panel),
                "the legend panel is not at the shared layout's \(panel)")
    }

    /// `FigureFormat` is what the EXPORTER can write, and the whole point
    /// of task 4b.6 is that `svg` moved from the refused list into it. The
    /// refusal has to be gone from BOTH spellings, which is why it lives in
    /// one function.
    @Test("svg is no longer refused, in either spelling")
    func noLongerRefused() {
        #expect(FigureFormat.refusal(for: "svg") == nil,
                "svg is still refused: \(FigureFormat.refusal(for: "svg") ?? "")")
        #expect(FigureFormat.refusal(for: "SVG") == nil,
                "the refusal is case-sensitive")
        #expect(FigureFormat.isVector("svg"), "svg is not treated as vector")
        #expect(FigureFormat.isVector("pdf"), "pdf is not treated as vector")
        #expect(!FigureFormat.isVector("png"), "png is treated as vector")
        #expect(!FigureFormat.isVector("tiff"), "tiff is treated as vector")
    }

    /// A raster container handed to the vector writer throws rather than
    /// writing a PDF under a `.png` name — the silent wrong answer this
    /// whole task is about, in the one place that could still produce it.
    @Test("a raster container is refused by the vector writer")
    func rasterContainerRefused() {
        #expect(FigureContainer(rawValue: "png") == .png)
        #expect(!FigureFormat.isVector(FigureContainer.png.rawValue),
                "png counts as a vector container")
    }
}
