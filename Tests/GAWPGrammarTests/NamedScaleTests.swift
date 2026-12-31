import Testing
@testable import GAWPGrammar

/// PyMOL's `spectrum b, blue_white_red, chain E` has been written as
/// `colour chain E by B-factor from blue to white to red` since the PyMOL
/// reader was built, and refused for it: the sentence did not exist.
@Suite("a continuous scale takes the colours the script names")
struct NamedScaleTests {

    @Test("the colours ride on the property clause", arguments: [
        ("colour the protein by B-factor from blue to red",
         ["B-factor", "blue", "red"]),
        ("colour chain E by B-factor from blue to white to red",
         ["B-factor", "blue", "white", "red"]),
        ("colour the protein by occupancy from light blue to dark red",
         ["occupancy", "light blue", "dark red"]),
    ])
    func operands(said: String, want: [String]) throws {
        let st = try Canon.parse(said)
        let m = try #require(st.modifiers.first { $0.kind == .byProperty })
        #expect(m.operands == want, "\(said)")
        #expect(st.render() == said, "\(said)")
    }

    @Test("`through` and `via` are read as `to`")
    func through() throws {
        let want = "colour the protein by B-factor from blue to white to red"
        for said in ["colour the protein by B-factor from blue through "
                        + "white to red",
                     "colour the protein by B-factor from blue via white "
                        + "to red"] {
            #expect(try Canon.parse(said).render() == want, "\(said)")
        }
    }

    @Test("a palette said in words is the same sentence")
    func palette() throws {
        let said = "color the residues by their B-factors with a blue "
            + "white red spectrum"
        #expect(try Canon.parse(said).render()
                    == "colour the residues by B-factor from blue to white to red")
        // Without the noun it is not a palette, and is left as it was.
        let outline = "colour the ligand by element with a red outline"
        let got = try? Canon.parse(outline).render()
        #expect(got?.contains("from") != true, "\(got ?? "refused")")
    }

    @Test("a range of numbers is still a range")
    func range() throws {
        let said = "colour the protein by B-factor from 10 to 50"
        let st = try Canon.parse(said)
        let m = try #require(st.modifiers.first { $0.kind == .byProperty })
        #expect(m.operands == ["B-factor", "10", "50"])
        #expect(st.render() == said)
    }

    @Test("one colour is not a scale", arguments: [
        "colour the protein by B-factor from blue",
        "colour the protein by B-factor from blue to",
    ])
    func oneColour(said: String) {
        #expect((try? Canon.parse(said)) == nil, "\(said)")
    }

    @Test("PyMOL's spectrum palette is this sentence", arguments: [
        ("spectrum b, blue_white_red, chain E",
         "colour chain E by B-factor from blue to white to red"),
        ("spectrum b, blue_red, chain E",
         "colour chain E by B-factor from blue to red"),
    ])
    func pymol(said: String, want: String) throws {
        let reading = try #require(try ForeignCommand.read(said))
        #expect(reading.sentences == [want], "\(said)")
        #expect(try Canon.parse(want).render() == want)
    }
}
