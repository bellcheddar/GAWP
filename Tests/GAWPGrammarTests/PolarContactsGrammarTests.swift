import Testing
@testable import GAWPGrammar

/// 2027-01-01. “Polar contacts” had been measured as every van der Waals
/// contact, the word "polar" read by nothing; and with no selection named
/// the sentence did not parse at all.
@Suite("polar contacts are hydrogen bonds, and say so")
struct PolarContactsGrammarTests {

    @Test("the phrase is the hydrogen-bond measurement", arguments: [
        ("find polar contacts", "measure hydrogen bonds in atoms"),
        ("show polar contacts", "measure hydrogen bonds in atoms"),
        ("measure polar contacts in the protein", "measure hydrogen bonds in the protein"),
        ("find polar contacts to the ligand",
         "measure hydrogen bonds between the ligand and atoms not in the ligand"),
        ("measure polar contacts between the ligand and the protein",
         "measure hydrogen bonds between the ligand and the protein"),
        ("find polar interactions between the ligand and the protein",
         "measure hydrogen bonds between the ligand and the protein"),
    ])
    func phrase(_ said: String, _ means: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == means)
        #expect(st.supplied.contains { $0.contains("polar contacts are PyMOL's name") },
                "nothing says the kind was changed: \(st.supplied)")
    }

    @Test("PyMOL's menu, read aloud: no water on either side", arguments: [
        "find polar contacts to other atoms excluding solvent",
        "find polar contacts to other atoms in object, excluding solvent",
        "find hydrogen bonds excluding water",
    ])
    func excludingSolvent(_ said: String) throws {
        #expect(try Canon.parse(said).render()
                == "measure hydrogen bonds between atoms not in water "
                 + "and atoms not in water")
    }

    /// Said as hydrogen bonds, nothing was changed and nothing is noted.
    @Test("hydrogen bonds asked for by name carry no such note")
    func direct() throws {
        let st = try Canon.parse("measure hydrogen bonds between the ligand and the protein")
        #expect(!st.supplied.contains { $0.contains("polar") }, "\(st.supplied)")
    }

    /// The other contacts keep their own meanings.
    @Test("the other contacts are untouched", arguments: [
        "measure contacts between the ligand and the protein",
        "measure hydrophobic contacts between the ligand and the protein",
    ])
    func others(_ said: String) throws {
        #expect(try Canon.parse(said).render() == said)
    }
}
