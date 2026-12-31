import Testing
import Foundation
import Metal
import GAWPGrammar
import GAWPData
@testable import GAWPRender
@testable import GAWPStyle

/// **THE MESH IS DRAWN IN THE COLOUR THE SCRIPT GAVE IT.**
///
/// `colour the map in red` parsed, was reported as a colour statement
/// that could not find its atoms, and three renders of the map — no
/// colour, blue, red — differed by 0.00000. The colour a contour is drawn
/// in is the fourth float of each of its vertices, so that is what is
/// read here: not that a field was set, which `MapColourSceneTests` pins,
/// but that the thing drawn carries it.
@Suite("a map's mesh carries the colour a script gave it")
struct MapColourDrawnTests {

    /// The palette slots the map's vertices carry, after these lines.
    func slots(_ lines: [String]) throws -> (Set<Float>, [String]) {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var said: [String] = []
        let state = try SceneRenderer.build(
            scene: scene,
            structure: try SurfaceMeshGoldenTests.structure("1crn"),
            device: device,
            map: try MapIsosurfaceTests.map(),
            mapSigma: scene.mapSigma,
            notify: { said.append($0) })
        let mesh = try #require(state.mapMesh)
        var out = Set<Float>()
        var k = 3
        while k < mesh.vertices.count {
            out.insert(mesh.vertices[k])
            k += 8
        }
        return (out, said)
    }

    @Test("with no colour said it is the convention's blue")
    func convention() throws {
        let (plain, _) = try slots(["show the map"])
        #expect(plain == [Float(MapContourColour.slot(
            MapContourColour.twoFoFc))], "\(plain)")
        // And saying the convention changes nothing.
        let (blue, _) = try slots(["show the map", "colour the map in blue"])
        #expect(blue == plain, "\(blue) \(plain)")
    }

    @Test("a colour said is the colour drawn", arguments: [
        "red", "light orange", "dark grey", "green",
    ])
    func drawn(_ colour: String) throws {
        let (plain, _) = try slots(["show the map"])
        let (got, said) = try slots(["show the map",
                                     "colour the map in \(colour)"])
        #expect(got.count == 1, "\(got)")
        #expect(got != plain, "\(colour): \(got) is the convention's slot")
        #expect(said.contains("colour    the map in \(colour)"), "\(said)")
        // The slot an atom of that colour would have.
        let parsed = try ColourParser.parse(colour)
        #expect(got == [Float(SceneRenderer.paletteIndex(
            for: parsed, named: colour))], "\(got)")
    }

    @Test("two colours are two different meshes")
    func differ() throws {
        let (red, _) = try slots(["show the map", "colour the map in red"])
        let (green, _) = try slots(["show the map",
                                    "colour the map in green"])
        #expect(red != green, "\(red) \(green)")
    }

    /// Green above and red below is what a difference map says. One
    /// colour over both would say less, so it is declined out loud and
    /// the pair is drawn.
    @Test("a difference map keeps its pair and says so")
    func difference() throws {
        let (plain, _) = try slots(["show the difference map at 1 sigma"])
        let (got, said) = try slots(["show the difference map at 1 sigma",
                                     "colour the map in light orange"])
        #expect(got == plain, "\(got) \(plain)")
        #expect(said.contains { $0.contains("NOT APPLIED") }, "\(said)")
    }

    /// The colour loop no longer hears about the map at all.
    @Test("nothing is said about a selection that is not atoms")
    func noComplaint() throws {
        let (_, said) = try slots(["show the map as mesh in red"])
        #expect(!said.contains { $0.contains("not an atom selection") },
                "\(said)")
    }
}
