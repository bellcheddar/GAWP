import Testing
@testable import GAWPGrammar

/// The fourth size a figure has one of, 2027-01-01: the weight of a
/// map's lines, in points.
@Suite("the weight of a map's lines is a number on the figure")
struct MeshWidthGrammarTests {

    @Test("said in GAWP", arguments: [
        ("show atoms with mesh width 0.5", "show atoms with mesh width 0.5"),
        ("set the mesh width to 1 pt", "show atoms with mesh width 1"),
        ("set mesh width 0.3 points", "show atoms with mesh width 0.3"),
        ("make the mesh lines thinner", "show atoms with mesh width 0.12"),
        ("make the mesh thinner", "show atoms with mesh width 0.12"),
        ("make the mesh lines finer", "show atoms with mesh width 0.12"),
        ("make the map lines thicker", "show atoms with mesh width 0.48"),
        ("make the density mesh thicker", "show atoms with mesh width 0.48"),
    ])
    func said(said: String, means: String) throws {
        #expect(try Canon.parse(said).render() == means)
    }

    @Test("and no number says which it was read as")
    func supplied() throws {
        let st = try Canon.parse("make the mesh lines thinner")
        #expect(st.supplied.contains {
            $0.contains("0.12 pt") && $0.contains("0.24")
                && $0.contains("mesh line")
        }, "\(st.supplied)")
        #expect(try Canon.parse("show atoms with mesh width 0.12")
            .supplied.isEmpty)
    }

    /// `lines` alone is atoms drawn as lines, which have no weight to
    /// set: this must not quietly thin a map that was not named.
    @Test("lines that are not a map's are not a map's")
    func notTheMap() {
        #expect(throws: (any Error).self) {
            try Canon.parse("make the lines thinner")
        }
        #expect(FigureSize.meshWidth.isMeant(by: ["make", "lines", "thinner"])
                == false)
    }

    @Test("a weight nobody would call a mesh is refused", arguments: [
        "show atoms with mesh width 9", "show atoms with mesh width 0.01",
        "show atoms with mesh width",
    ])
    func refused(said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }

    /// PyMOL's 1 is its usual and GAWP's usual is 0.24 pt. Read as
    /// points, `0.5` would be TWICE the usual weight for someone who
    /// asked for half.
    @Test("PyMOL's width is in PyMOL's lines")
    func pymol() throws {
        let r = try #require(try ForeignCommand.read("set mesh_width, 0.5"))
        #expect(r.dialect == "PyMOL")
        #expect(try r.sentences.map { try Canon.parse($0).render() }
                == ["show atoms with mesh width 0.12"])
        #expect(r.notes.contains { $0.contains("0.12 pt") }, "\(r.notes)")
        let two = try #require(try ForeignCommand.read("set mesh_width, 2"))
        #expect(try two.sentences.map { try Canon.parse($0).render() }
                == ["show atoms with mesh width 0.48"])
    }
}
