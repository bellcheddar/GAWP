import Testing
@testable import GAWPGrammar

/// “show the side view”, 2027-01-01. It was read as showing atoms called
/// “the side view”, which selected nothing, and “show the top view” came
/// out as `show the top the view`, which is not a sentence. The six faces
/// `view from the top` has always known, through the same table.
@Suite("a face of the structure, asked for as a view to show")
struct FaceViewTests {

    @Test("the six faces", arguments: [
        ("show the side view", "look along the x axis"),
        ("show the top view", "look along the y axis"),
        ("show the front view", "look along the z axis"),
        ("display the back view", "look along the z axis"),
        ("show a side view", "look along the x axis"),
        ("show the bottom view", "look along the y axis"),
    ])
    func face(_ pair: (String, String)) throws {
        #expect(try Canon.parse(pair.0).render() == pair.1)
    }

    /// A view somebody saved is still that view, and atoms are atoms.
    @Test("and what is not a face is left alone", arguments: [
        ("use the front view", "use the front view"),
        ("show the protein", "show the protein"),
        ("show the side chains", "show the sidechains"),
        ("show the binding view", "show the binding view"),
    ])
    func leftAlone(_ pair: (String, String)) throws {
        #expect(try Canon.parse(pair.0).render() == pair.1)
    }

    /// This asserted that `tile` was DECLINED, and only that the refusal
    /// did not name a figure with panels. Marc chose the same day to
    /// build separate objects (GRAMMAR.md §7.6), so it is a statement;
    /// what it does is `ObjectsTests`' and `ObjectsGrammarTests`'.
    @Test("tiling is a statement, and says nothing of panels")
    func tile() throws {
        let st = try Canon.parse("tile")
        #expect(st.verb == .tile)
        #expect(st.render() == "tile")
    }
}
