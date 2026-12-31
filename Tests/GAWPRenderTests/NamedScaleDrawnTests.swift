import Testing
import Foundation
import Metal
import GAWPGrammar
import GAWPData
@testable import GAWPRender
@testable import GAWPStyle

/// Not that a field was set — `NamedScaleSceneTests` pins that — but that
/// the scale the figure and its key are drawn from carries the colours.
@Suite("the figure's scale is drawn in the colours the script named")
struct NamedScaleDrawnTests {

    func built(_ lines: [String]) throws -> (Ramp?, [String]) {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var said: [String] = []
        let state = try SceneRenderer.build(
            scene: scene,
            structure: try SurfaceMeshGoldenTests.structure("1crn"),
            device: device,
            notify: { said.append($0) })
        return (state.scale, said)
    }

    @Test("the palette's scale block starts and ends on the named colours")
    func ends() throws {
        let (plain, _) = try built(["colour the protein by B-factor"])
        let (named, said) = try built(
            ["colour the protein by B-factor from blue to red"])
        let ramp = try #require(named)
        let usual = try #require(plain)
        let blue = try ColourParser.parse("blue")
        let red = try ColourParser.parse("red")
        let samples = PaletteSlots.scaleSamples(ramp)
        #expect(samples.first == blue, "\(String(describing: samples.first))")
        #expect(samples.last == red, "\(String(describing: samples.last))")
        #expect(PaletteSlots.scaleSamples(usual) != samples,
                "the named scale is the usual one")
        // The range is the data's, as it was.
        #expect(ramp.domain?.min == usual.domain?.min)
        #expect(ramp.domain?.max == usual.domain?.max)
        #expect(!said.contains { $0.contains("NOT APPLIED") }, "\(said)")
    }

    @Test("a property with no scale says so and keeps its colours")
    func categorical() throws {
        let (plain, _) = try built(["colour the protein by chain"])
        let (named, said) = try built(
            ["colour the protein by chain from blue to red"])
        #expect(named == plain)
        #expect(said.contains { $0.contains("NOT APPLIED") }, "\(said)")
    }
}
