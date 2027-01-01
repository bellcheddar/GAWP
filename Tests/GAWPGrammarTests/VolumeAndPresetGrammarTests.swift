import Testing
@testable import GAWPGrammar

/// 2027-01-01: the sentences that ask what a molecular surface encloses,
/// and PyMOL's `ligand sites` preset.
@Suite("a volume is asked for, and a preset is answered with what it draws")
struct VolumeAndPresetGrammarTests {

    @Test("what a surface encloses", arguments: [
        ("measure the volume of the surface", "compute the volume of the polymer"),
        ("compute the volume of the ligand", "compute the volume of the ligand"),
        ("report the molecular volume of chain I", "compute the volume of chain I"),
        ("measure the enclosed volume of the protein", "compute the volume of the protein"),
        ("compute the solvent excluded volume of the ligand", "compute the volume of the ligand"),
    ])
    func volume(_ said: String, _ means: String) throws {
        #expect(try Canon.parse(said).render() == means)
        #expect(try Canon.parse(means).render() == means)
    }

    /// A map drawn as a volume is a style, and was one before this.
    @Test("a map shown as a volume is still a picture, not a number")
    func mapVolume() throws {
        #expect(try Canon.parse("show the volume of the map").render()
                == "show the map as volume")
    }

    @Test("the ligand sites preset is the pocket as sticks, and says so",
          arguments: ["apply the ligand sites preset", "use the ligand sites preset"])
    func ligandSites(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "show the pocket as sticks")
        #expect(st.supplied.contains { $0.contains("within 5 Å of the ligand") },
                "\(st.supplied)")
    }

    /// The note belongs to the preset. Said directly, the statement is
    /// the user's own and nothing was supplied.
    @Test("said directly, the statement carries no note")
    func direct() throws {
        #expect(try Canon.parse("show the pocket as sticks").supplied.isEmpty)
    }
}
