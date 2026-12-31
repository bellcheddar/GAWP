import Testing
import GAWPGrammar
@testable import GAWPStyle

/// `colour the map in blue` was journalled as a selection's colour under
/// the key `the map`, which the colour loop could not resolve, and the
/// mesh stayed the blue it always is.
@Suite("the contour's colour is the scene's, not a selection's")
struct MapColourSceneTests {

    func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { _ = s.apply(try Canon.parse(l)) }
        return s
    }

    @Test("a colour statement about the map sets the map's colour")
    func set() throws {
        let s = try scene(["show the map", "colour the map in red"])
        #expect(s.mapColour == "red")
        #expect(s.colours["the map"] == nil,
                "\(s.colours) — a selection colour for a thing with no atoms")
    }

    @Test("so does the colour clause of the statement that shows it")
    func onShow() throws {
        let s = try scene(["show the map as mesh in light orange"])
        #expect(s.mapColour == "light orange")
        #expect(s.colours["the map"] == nil, "\(s.colours)")
    }

    @Test("nobody saying a colour leaves the convention")
    func convention() throws {
        let s = try scene(["show the map"])
        #expect(s.mapColour == nil)
        let lobe = try #require(MapLegend.of(s)?.kinds.first?.lobes.first)
        #expect(lobe.hue == MapContourColour.twoFoFc)
    }

    /// The legend's swatch is the colour the mesh is drawn in, read from
    /// the same field.
    @Test("the legend's swatch follows the colour")
    func legend() throws {
        let plain = try scene(["show the map"])
        let red = try scene(["show the map", "colour the map in red"])
        let a = try #require(MapLegend.of(plain)?.kinds.first?.lobes.first)
        let b = try #require(MapLegend.of(red)?.kinds.first?.lobes.first)
        #expect(b.hue == "red")
        #expect(a.colour != b.colour, "\(a.colour) \(b.colour)")
    }

    @Test("an atom selection's colour is still a selection's colour")
    func atoms() throws {
        let s = try scene(["colour the ligand in red"])
        #expect(s.mapColour == nil)
        #expect(s.colours["the ligand"] == "red")
    }

    @Test("a map colour is not reported as a statement that did nothing")
    func notUnapplied() throws {
        let st = try Canon.parse("colour the map in red")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [st]) { _, _, _ in .refused("not atoms") }
        #expect(notices.isEmpty, "\(notices)")
    }
}

@Suite("a label's colour is the scene's, not a selection's")
struct LabelColourSceneTests {

    func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { _ = s.apply(try Canon.parse(l)) }
        return s
    }

    @Test("a colour statement about the labels sets their colour")
    func set() throws {
        let s = try scene(["label the ligand", "colour the labels in red"])
        #expect(s.labelColour == "red")
        #expect(s.colours["the labels"] == nil, "\(s.colours)")
        // The label is still there: colouring is not hiding.
        #expect(!s.labelled.isEmpty)
    }

    @Test("nobody saying a colour leaves the usual ink")
    func usual() throws {
        #expect(try scene(["label the ligand"]).labelColour == nil)
    }

    @Test("a label colour is not reported as a statement that did nothing")
    func notUnapplied() throws {
        let st = try Canon.parse("colour the labels in red")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [st]) { _, _, _ in .refused("not atoms") }
        #expect(notices.isEmpty, "\(notices)")
    }
}
