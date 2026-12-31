import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("the scene holds the colours a script names for a scale")
struct NamedScaleSceneTests {

    func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { _ = s.apply(try Canon.parse(l)) }
        return s
    }

    @Test("named colours are held under the statement's key")
    func held() throws {
        let s = try scene(["colour the protein by B-factor from blue "
                           + "to white to red"])
        #expect(s.colourRampHues["the protein"] == ["blue", "white", "red"],
                "\(s.colourRampHues)")
        #expect(s.colourSchemes["the protein"] == "B-factor",
                "\(s.colourSchemes)")
        #expect(s.colourRanges["the protein"] == nil, "\(s.colourRanges)")
    }

    @Test("a range of numbers is a range, and names no colours")
    func numbers() throws {
        let s = try scene(["colour the protein by B-factor from 10 to 50"])
        #expect(s.colourRanges["the protein"] == 10...50)
        #expect(s.colourRampHues.isEmpty, "\(s.colourRampHues)")
    }

    @Test("saying the property again without colours takes them off")
    func cleared() throws {
        let s = try scene(["colour the protein by B-factor from blue to red",
                           "colour the protein by B-factor"])
        #expect(s.colourRampHues.isEmpty, "\(s.colourRampHues)")
    }

    @Test("a continuous ramp takes the colours, evenly spaced")
    func ramp() throws {
        let blue = try ColourParser.parse("blue")
        let white = try ColourParser.parse("white")
        let red = try ColourParser.parse("red")
        let r = try #require(Ramps.bFactor.inColours(
            [blue, white, red], named: ["blue", "white", "red"]))
        #expect(r.stops.map(\.t) == [0, 0.5, 1])
        #expect(r.stops.map(\.colour) == [blue, white, red])
        #expect(r.units == Ramps.bFactor.units)
        #expect(r.name == Ramps.bFactor.name)
    }

    @Test("bands and categories keep their colours: they are the meaning")
    func notContinuous() throws {
        let two = [try ColourParser.parse("blue"),
                   try ColourParser.parse("red")]
        #expect(Ramps.pLDDT.inColours(two, named: ["blue", "red"]) == nil)
        #expect(Ramps.categorical.inColours(two,
                                            named: ["blue", "red"]) == nil)
        #expect(Ramps.bFactor.inColours([two[0]], named: ["blue"]) == nil)
    }
}
