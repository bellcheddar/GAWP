import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// `show atoms with mesh width 0.5`, 2027-01-01. Metal's line is one
/// pixel wide; a weight is made of passes. The rule first, then the
/// picture, because a rule that is right and a draw call that ignores it
/// is the commonest defect here.
@Suite("a line of a stated weight")
struct MeshStrokeTests {

    @Test("one pixel is the one pass it always was")
    func onePixel() {
        #expect(MeshStroke.passes(widthPixels: 1)
                == [MeshStroke.Pass(offset: .zero, alpha: 1)])
        // 0.25 pt at 300 dpi is 1.04 pixels: not nine draws of the map.
        #expect(MeshStroke.passes(widthPixels: 1.04).count == 1)
        #expect(MeshStroke.passes(widthPixels: 1.04)[0].alpha == 1)
    }

    @Test("lighter than a pixel is one pass at that share of the colour")
    func lighter() {
        let p = MeshStroke.passes(widthPixels: 0.5)
        #expect(p.count == 1)
        #expect(p[0].alpha == 0.5)
        #expect(p[0].offset == .zero)
        // And never nothing.
        #expect(MeshStroke.passes(widthPixels: 0)[0].alpha
                == MeshStroke.leastPixels)
    }

    @Test("heavier is rings of offsets out to half the extra width",
          arguments: [(Float(2), 9, Float(0.5)), (3, 9, 1), (4, 17, 1.5),
                      (6.25, 25, 2.625)])
    func heavier(width: Float, passes: Int, reach: Float) {
        let p = MeshStroke.passes(widthPixels: width)
        #expect(p.count == passes, "\(width) px drew \(p.count) passes")
        let far = p.map { simd_length($0.offset) }.max() ?? 0
        #expect(abs(far - reach) < 1e-4, "\(width) px reaches \(far)")
        // Centred: a heavier line is not a moved line.
        let sum = p.reduce(SIMD2<Float>.zero) { $0 + $1.offset }
        #expect(simd_length(sum) < 1e-3)
        #expect(p.allSatisfy { $0.alpha == 1 })
    }

    @Test("an absurd weight is bounded")
    func bounded() {
        #expect(MeshStroke.passes(widthPixels: 4000).count
                == MeshStroke.passes(widthPixels: MeshStroke.mostPixels).count)
    }

    @Test("a point is what the page says it is")
    func points() {
        #expect(MeshStroke.pixels(points: 0.24, dpi: 300) == 1)
        #expect(MeshStroke.pixels(points: 0.5, dpi: 144) == 1)
        var state = try? Self.build(["show atoms"]).state
        #expect(state?.linePixels(dpi: 300) == 1,
                "no weight asked for is one pixel at any resolution")
        #expect(state?.linePixels(dpi: 1200) == 1)
        state?.meshWidthPoints = 0.48
        #expect(state?.linePixels(dpi: 300) == 2)
    }

    static func build(_ lines: [String])
        throws -> (scene: SceneState, state: SceneGPUState) {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1crn.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        return (scene, state)
    }

    /// The figure with the cell box at one weight, against the same
    /// figure without the box: how many pixels the lines changed, and by
    /// how much in all.
    static func ink(_ weight: String?, base: [UInt8]?)
        throws -> (frame: [UInt8], pixels: Int, depth: Int) {
        // A cartoon in both: the box rides in the ribbon's buffer, and a
        // scene with no ribbon has nowhere to put it.
        var lines = ["show the protein as cartoon"]
        if base != nil { lines.append("show the unit cell") }
        if let weight { lines.append("show atoms with mesh width \(weight)") }
        let (_, state) = try build(lines)
        let renderer = try ImpostorRenderer()
        // ONE CAMERA FOR EVERY FRAME, framed on the figure that has the
        // box. The first version framed each scene on its own points:
        // the box moved the camera, the cartoon moved with it, and 16,151
        // "line" pixels were the cartoon — the same 16,151 at every
        // weight, which is how it was noticed.
        var camera = Camera(isOrthographic: true)
        camera.frame(points: try build(["show the protein as cartoon",
                                        "show the unit cell"]).state
            .framingPoints, aspect: 4.0 / 3.0)
        camera.distance *= 2.2
        renderer.lineWidthPixels = state.linePixels(dpi: 300)
        if base != nil {
            try #require((state.ribbon?.lineIndexCount ?? 0) == 24,
                         "the scene holds \(state.ribbon?.lineIndexCount ?? -1) line indices for a cell of twelve edges")
        }
        let f = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: state.ribbon, instances: state.instances,
            camera: camera, width: 480, height: 360,
            clear: MTLClearColorMake(1, 1, 1, 1), samples: 1)
        guard let base else { return (f.colour, 0, 0) }
        var pixels = 0, depth = 0
        for i in stride(from: 0, to: f.colour.count, by: 4) {
            let d = abs(Int(f.colour[i]) - Int(base[i]))
                + abs(Int(f.colour[i + 1]) - Int(base[i + 1]))
                + abs(Int(f.colour[i + 2]) - Int(base[i + 2]))
            if d > 24 { pixels += 1; depth += d }
        }
        return (f.colour, pixels, depth)
    }

    @Test("and the picture carries it: lighter, the same, heavier")
    func drawn() throws {
        let bare = try Self.ink(nil, base: nil).frame
        let unset = try Self.ink(nil, base: bare)
        try #require(unset.pixels > 200 && unset.pixels < 6000,
                     "the cell box drew \(unset.pixels) pixels of 172,800: twelve 1 px lines are some hundreds, so this is not measuring the box and asserted NOTHING")
        // 0.24 pt at 300 dpi is the pixel an unset figure has.
        let usual = try Self.ink("0.24", base: bare)
        #expect(usual.pixels == unset.pixels && usual.depth == unset.depth,
                "the usual weight drew \(usual.pixels) pixels and an unset figure \(unset.pixels)")
        // Four pixels wide.
        let heavy = try Self.ink("0.96", base: bare)
        #expect(Double(heavy.pixels) > Double(unset.pixels) * 2.5,
                "a 4 px line covers \(heavy.pixels) pixels and a 1 px line \(unset.pixels)")
        // Half a pixel: the same pixels, less of the colour in each.
        let light = try Self.ink("0.12", base: bare)
        #expect(light.depth > 0, "a light line is still drawn")
        #expect(Double(light.depth) < Double(unset.depth) * 0.75,
                "a half-weight line changed the picture by \(light.depth) and a whole one by \(unset.depth)")
        #expect(Double(light.pixels) < Double(unset.pixels) * 1.1)
    }
}
