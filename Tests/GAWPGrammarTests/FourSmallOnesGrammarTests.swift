import Testing
@testable import GAWPGrammar

/// The last of "down the list", 2027-01-02: a label as tall as something
/// in the scene, a marker, a key the author states, and a colour with a
/// name. One sentence of the corpus each, and each a thing GAWP does.
@Suite("four small sentences")
struct FourSmallOnesGrammarTests {

    private func foreign(_ said: String, _ dialect: String) throws
        -> (lines: [String], notes: [String]) {
        let r = try #require(try ForeignCommand.read(said),
                             "\(said) was not read as \(dialect)")
        #expect(r.dialect == dialect)
        return (try r.sentences.map { try Canon.parse($0).render() },
                r.notes)
    }

    // MARK: a label's height

    @Test("a label's height is in ångströms", arguments: [
        ("show atoms with label height 1.5", "show atoms with label height 1.5"),
        ("set the label height to 2 Å", "show atoms with label height 2"),
        ("show atoms with label height 1 angstrom",
         "show atoms with label height 1"),
    ])
    func labelHeight(said: String, means: String) throws {
        #expect(try Canon.parse(said).render() == means)
    }

    /// A word has one reading. `bigger` was the label size before there
    /// was a height, and the loop that finds the size takes the LAST
    /// match: adding a fifth size after it would have moved this.
    @Test("and `bigger` is still the size in points")
    func biggerIsPoints() throws {
        #expect(try Canon.parse("make the labels bigger").render()
                == "show atoms with label size 10")
        #expect(try Canon.parse("make the labels smaller").render()
                == "show atoms with label size 5")
    }

    @Test("ChimeraX's label height is the same quantity")
    func chimeraXHeight() throws {
        #expect(try foreign("label height 1.0", "ChimeraX").lines
                == ["show atoms with label height 1"])
        #expect(throws: (any Error).self) {
            try ForeignCommand.read("label height")
        }
    }

    // MARK: a marker

    @Test("a marker is a label whose content is the place", arguments: [
        ("label the ligand with a marker", "label the ligand with a marker"),
        ("place a marker at the center of the ligand",
         "label the ligand with a marker"),
        ("put a marker on the centre of chain A",
         "label chain A with a marker"),
        ("add a marker at residue 72", "label residue 72 with a marker"),
    ])
    func marker(said: String, means: String) throws {
        #expect(try Canon.parse(said).render() == means)
    }

    // MARK: a stated key

    @Test("a key is colours and what they stand for", arguments: [
        ("show the legend with red at -10, white at 0 and blue at 10",
         "show the legend with red at -10, white at 0 and blue at 10"),
        ("show the legend with red at -10, white at 0, and blue at 10",
         "show the legend with red at -10, white at 0 and blue at 10"),
        ("show the key with blue at 0 and red at 100",
         "show the key with blue at 0 and red at 100"),
        ("show the legend with light grey at 0.5 and #3366CC at 1",
         "show the legend with light grey at 0.5 and #3366CC at 1"),
    ])
    func key(said: String, means: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == means)
        #expect(st.modifiers.count == 1)
        #expect(Furniture.statedKey(st.modifiers[0]) != nil)
    }

    @Test("and the furniture holds it until the legend is spoken of again")
    func keyState() throws {
        var state = Furniture.State()
        Furniture.apply(try Canon.parse(
            "show the legend with red at -10, white at 0 and blue at 10"),
            to: &state)
        #expect(state.legend == true)
        #expect(state.key == [
            Furniture.KeyStop(colour: "red", value: "-10"),
            Furniture.KeyStop(colour: "white", value: "0"),
            Furniture.KeyStop(colour: "blue", value: "10"),
        ])
        // `show the legend` with no key said is the figure's own again.
        Furniture.apply(try Canon.parse("show the legend"), to: &state)
        #expect(state.key == nil)
        Furniture.apply(try Canon.parse(
            "show the legend with red at 0 and blue at 1"), to: &state)
        Furniture.apply(try Canon.parse("hide the legend"), to: &state)
        #expect(state.key == nil && state.legend == false)
    }

    /// One colour at one value is not a key; it is read as it was before.
    @Test("one stop is not a key")
    func oneStop() throws {
        let st = try Canon.parse("show the legend with red at -10")
        #expect(st.modifiers.allSatisfy { Furniture.statedKey($0) == nil })
    }

    @Test("ChimeraX's listed key")
    func chimeraXKey() throws {
        let r = try foreign("key red:-10 white:0 blue:10", "ChimeraX")
        #expect(r.lines == [
            "show the legend with red at -10, white at 0 and blue at 10"])
        #expect(r.notes.contains { $0.contains("continuous bar") })
        #expect(throws: (any Error).self) {
            try ForeignCommand.read("key red:-10")
        }
    }

    // MARK: a named colour

    @Test("a colour is used as a name", arguments: [
        ("use #3366CC as sky", "use #3366CC as sky"),
        ("use red as danger", "use red as danger"),
        ("use light grey as the ground", "use light grey as the ground"),
    ])
    func named(said: String, means: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == means)
        #expect(st.verb == .use)
        #expect(st.modifiers.first?.kind == .asName)
    }

    @Test("and every other `use` is read as it was", arguments: [
        "use the Press style", "use the opening look",
    ])
    func otherUses(said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.modifiers.isEmpty, "\(st.render())")
    }

    @Test("PyMOL's set_color", arguments: [
        ("set_color mycolor, [0.2, 0.4, 0.8]", "use #3366CC as mycolor"),
        ("set_color dblue, [10, 20, 200]", "use #0A14C8 as dblue"),
        ("set_color k, [1, 1, 1]", "use #FFFFFF as k"),
        ("set_color k, [0, 0, 0]", "use #000000 as k"),
    ])
    func setColor(said: String, means: String) throws {
        #expect(try foreign(said, "PyMOL").lines == [means])
    }

    @Test("a colour is three numbers")
    func setColorRefused() {
        for bad in ["set_color k, [0.2, 0.4]", "set_color k, [0.2, 0.4, x]",
                    "set_color k, [0.2, 0.4, 300]"] {
            #expect(throws: (any Error).self, "\(bad)") {
                try ForeignCommand.read(bad)
            }
        }
    }
}
