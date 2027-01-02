import Testing
@testable import GAWPGrammar

/// The English for measuring what is selected, and the near-misses that
/// must stay what they were.
@Suite("Measuring the selected atoms, as English")
struct SelectedAtomsGrammarTests {

    @Test("pick, then ask", arguments: [
        ("measure the angle between three atoms", "measure the angle of it"),
        ("report the bond angle", "measure the angle of it"),
        ("show the angle between the selected atoms", "measure the angle of it"),
        ("measure the angle of the selection", "measure the angle of it"),
        ("report the torsion angle", "measure the dihedral of it"),
        ("measure the dihedral between four atoms", "measure the dihedral of it"),
        ("measure the torsion of the selection", "measure the dihedral of it"),
        ("measure the distance between two atoms", "measure the distance of it"),
        ("measure the distance between the selected atoms",
         "measure the distance of it"),
    ])
    func rewritten(_ said: String, _ want: String) throws {
        #expect(try Canon.parse(said).render() == want)
    }

    @Test("a measurement that names its atoms is not touched", arguments: [
        "measure the angle",
        "measure the dihedral of residue 45",
        "measure the distance between the ligand and residue 72",
        "measure the angle between residue 72, residue 73 and residue 74",
    ])
    func untouched(_ said: String) throws {
        #expect(try Canon.parse(said).render() == said)
    }

    @Test("two words for one quantity are the quantity")
    func twoWords() throws {
        #expect(try Canon.parse("measure the dihedral angle of residue 45")
            .render() == "measure the dihedral of residue 45")
        #expect(try Canon.parse(
            "measure the bond angle between residue 1, residue 2 and residue 3")
            .render()
            == "measure the angle between residue 1, residue 2 and residue 3")
    }
}
