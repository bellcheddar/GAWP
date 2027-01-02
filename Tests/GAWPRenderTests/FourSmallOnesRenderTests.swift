import Testing
import Foundation
import Metal
import simd
import CoreGraphics
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// The four sentences of 2027-01-02, where they are drawn.
@Suite("four small sentences are in the picture")
struct FourSmallOnesRenderTests {

    static func build(_ lines: [String])
        throws -> (state: SceneGPUState, said: [String]) {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var said: [String] = []
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { said.append($0) })
        return (state, said)
    }

    static func colours(_ state: SceneGPUState) -> [UInt8] {
        let n = state.geometry.atomCount
        let p = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: max(n, 1))
        return (0..<n).map { p[$0] }
    }

    // MARK: a stated key

    @Test("the stated key is the legend, in the order said")
    func statedKey() throws {
        let (state, said) = try Self.build([
            "show the legend with red at -10, white at 0 and blue at 10"])
        let legend = try #require(state.legend)
        #expect(legend.title == "colour key")
        #expect(legend.entries.map(\.label) == ["-10", "0", "10"])
        #expect(legend.entries.map(\.colour) == [
            try ColourParser.parse("red"), try ColourParser.parse("white"),
            try ColourParser.parse("blue")])
        #expect(said.contains { $0.contains("the key the script states") },
                "\(said)")
    }

    @Test("it stands in place of the figure's own, and says which")
    func inPlaceOf() throws {
        let own = try #require(try Self.build([
            "colour the protein by secondary structure"]).state.legend)
        #expect(own.title != "colour key" && !own.entries.isEmpty,
                "the figure has no legend of its own here, so nothing was replaced and this asserted NOTHING")
        let (state, said) = try Self.build([
            "colour the protein by secondary structure",
            "show the legend with red at 0 and blue at 1"])
        #expect(state.legend?.title == "colour key")
        #expect(said.contains { $0.contains("in place of the figure's own")
            && $0.contains(own.title) }, "\(said)")
        // And `show the legend` with none stated is the figure's again.
        let back = try Self.build([
            "colour the protein by secondary structure",
            "show the legend with red at 0 and blue at 1",
            "show the legend"]).state.legend
        #expect(back?.title == own.title)
    }

    /// The first stated key looked at was red, white and blue on a white
    /// page: two swatches and a gap where the white one was.
    @Test("a swatch the colour of the page is framed, and no other is")
    func whiteSwatch() throws {
        let white = try ColourParser.parse("white")
        let red = try ColourParser.parse("red")
        #expect(LegendRenderer.vanishes(white, onPanel: 1))
        #expect(!LegendRenderer.vanishes(red, onPanel: 1))
        #expect(!LegendRenderer.vanishes(white, onPanel: 0.08),
                "white on the dark panel is the easiest swatch to see")
        func dark(_ c: Colour) -> Int {
            var px = Self.white(1200, 900)
            LegendRenderer.draw(
                Legend.stated([Legend.Entry(label: "0", colour: c)]),
                into: &px, width: 1200, height: 900, points: 7, dpi: 300)
            var n = 0
            for i in stride(from: 0, to: px.count, by: 4)
            where Int(px[i]) + Int(px[i + 1]) + Int(px[i + 2]) < 300 {
                n += 1
            }
            return n
        }
        // Against a swatch that is paler than ink and does not vanish:
        // the same title and label, so what differs is the frame.
        let pale = try ColourParser.parse("#CCCCCC")
        try #require(!LegendRenderer.vanishes(pale, onPanel: 1))
        let framed = dark(white), unframed = dark(pale)
        #expect(unframed > 0, "the legend drew no ink at all")
        // Four edges of a 36 px swatch, 2 px wide: some 280 pixels.
        #expect(framed > unframed + 150,
                "a white swatch drew \(framed) dark pixels and a pale one \(unframed)")
    }

    // MARK: a named colour

    @Test("a named colour paints what its hex paints")
    func namedColour() throws {
        let named = Self.colours(try Self.build([
            "use #3366CC as sky", "colour the ligand in sky"]).state)
        let hex = Self.colours(try Self.build([
            "colour the ligand in #3366CC"]).state)
        let neither = Self.colours(try Self.build([]).state)
        try #require(hex != neither,
                     "the hex itself painted nothing, so this compared two unpainted figures and asserted NOTHING")
        #expect(named == hex)
        // Unnamed, `in sky` is a place nobody has heard of: not a colour.
        let unnamed = Self.colours(try Self.build([
            "colour the ligand in sky"]).state)
        #expect(unnamed != hex)
    }

    // MARK: a marker

    static func white(_ w: Int, _ h: Int) -> [UInt8] {
        [UInt8](repeating: 255, count: w * h * 4)
    }

    static func changed(_ p: [UInt8]) -> Int {
        var n = 0
        for i in stride(from: 0, to: p.count, by: 4)
        where Int(p[i]) + Int(p[i + 1]) + Int(p[i + 2]) < 700 { n += 1 }
        return n
    }

    @Test("a marker is a disc on the place, the type's height across")
    func markerDisc() {
        let w = 120, h = 120
        var pixels = Self.white(w, h)
        // 7 pt at 300 dpi is 29.2 px: a disc of radius 14.6.
        LabelRenderer.draw(
            [LabelRenderer.Placed(text: LabelContent.markerGlyph,
                                  at: CGPoint(x: 60, y: 60), marker: true)],
            into: &pixels, width: w, height: h, points: 7, dpi: 300)
        let n = Self.changed(pixels)
        // The halo is stroked ON the disc's edge, 0.14 of the type wide,
        // so half of it lies over the ink: on white paper the ink that is
        // left has radius 14.6 − 2.0. (The first version of this expected
        // the whole disc, 669 pixels, and the drawing gave 532.)
        let inked = 14.6 - 29.2 * 0.14 / 2
        let disc = Double.pi * inked * inked
        #expect(Double(n) > disc * 0.85 && Double(n) < disc * 1.2,
                "the marker covers \(n) pixels; the ink inside its halo is \(Int(disc))")
        // ON the place: its centre is ink, and 25 px away is paper.
        func sum(_ x: Int, _ y: Int) -> Int {
            let i = (y * w + x) * 4
            return Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
        }
        #expect(sum(60, 60) < 200, "the centre is \(sum(60, 60))")
        for (x, y) in [(60, 30), (60, 90), (30, 60), (90, 60)] {
            #expect(sum(x, y) == 765, "(\(x), \(y)) is \(sum(x, y))")
        }
    }

    @Test("and without the flag the same note is type, not a disc")
    func notAMarker() {
        var a = Self.white(120, 120), b = Self.white(120, 120)
        LabelRenderer.draw(
            [LabelRenderer.Placed(text: "ATP", at: CGPoint(x: 60, y: 60),
                                  marker: true)],
            into: &a, width: 120, height: 120, points: 7, dpi: 300)
        LabelRenderer.draw(
            [LabelRenderer.Placed(text: "ATP", at: CGPoint(x: 60, y: 60))],
            into: &b, width: 120, height: 120, points: 7, dpi: 300)
        #expect(Self.changed(b) > 0, "the label drew nothing")
        #expect(a != b)
    }

    @Test("a marker's note sits at the centre of what is named")
    func markerNote() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1crn.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let atoms = [0, 1, 2, 3]
        guard case .notes(let notes) = LabelContent.notes(
            .marker, atoms: atoms, in: s) else {
            Issue.record("a marker made no notes"); return
        }
        #expect(notes.count == 1)
        #expect(notes[0].marker && !notes[0].arrow)
        var sum = SIMD3<Float>(repeating: 0)
        for i in atoms {
            sum += SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
        }
        #expect(simd_length(notes[0].position - sum / 4) < 1e-4)
    }
}
