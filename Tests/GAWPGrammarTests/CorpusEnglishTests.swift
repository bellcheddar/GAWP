import Testing
@testable import GAWPGrammar

/// `ParserCorpusEnglish.swift`: each sentence is one somebody else's
/// documentation uses, and each expected line is a sentence GAWP already
/// had, with a behaviour and a check of its own. What is pinned here is
/// only which sentence it is read as.
@Suite("documentation English is read as a sentence GAWP already has")
struct CorpusEnglishTests {

    @Test("the sentence is the one GAWP writes", arguments: [
        ("color by chainbows", "colour chain by rainbow"),
        ("show the B-factor putty", "show the protein as worm"),
        ("open the sequence viewer for chain E",
         "show the sequence of chain E"),
        ("find the crystal contacts", "show the symmetry mates"),
        ("use the cartoon ray trace mode with black outlines",
         "show atoms with outlines"),
        ("select the nucleic acid backbone",
         "select the backbone of the nucleic acid"),
        ("show dots on the ligand", "show the ligand as dots"),
        ("show the surface only around the ligand",
         "show atoms within 5 Å of the ligand as surface"),
        ("show the density only near the model",
         "show the map with 2 Å carve around the atoms"),
        ("measure the RMSD without fitting", "compare the two structures"),
        ("show the backbone atoms along with the ribbon",
         "show the backbone as sticks"),
        ("set the center of rotation to the ligand", "look at the ligand"),
        ("show the density fit along the chain", "colour the protein by RSCC"),
        ("measure the solvent accessible surface area excluding the solvent",
         "compute SASA of the atoms not in the water"),
        ("show the protein only in cartoon mode",
         "show the protein as cartoon"),
        ("show the interfaces between the chains", "show the interface"),
        ("save just the waters to a file", "export the water as pdb"),
        ("the model disappeared, bring it back into view", "look at atoms"),
        ("measure the distance between atom NZ of residue 72 and atom O1B "
         + "of ATP",
         "measure the distance between atoms named NZ in residue 72 and "
         + "atoms named O1B in ATP"),
        ("select the atoms near the ions but not the ions themselves",
         "select the atoms within 5 Å of the ions not in the ions"),
    ])
    func reads(_ said: String, _ expected: String) throws {
        #expect(try Canon.parse(said).render() == expected)
    }

    /// `within 4.8 Å of the ligand and the ions` is the ligand's
    /// neighbourhood, and the ions: 148 atoms of 1ATP where near-either
    /// is 153. So `or` is not folded into `and`; each side gets its own
    /// neighbourhood at the distance that was said once.
    /// The measurement draws its bonds and reports the atoms at their
    /// ends, so "and show the atoms involved" asks for what it gives.
    @Test("finding the hydrogen bonds of something measures them",
          arguments: [
        "find H-bonds for the ligand and show the atoms involved",
        "find the hydrogen bonds of the ligand",
        "find hbonds to the ligand",
    ])
    func hydrogenBonds(said: String) throws {
        let want = try Canon.parse("measure hydrogen bonds to the ligand")
        #expect(try Canon.parse(said).render() == want.render(), "\(said)")
        #expect(want.verb == .measure)
    }

    @Test("near either is two neighbourhoods at the one distance")
    func nearEither() throws {
        #expect(try Canon.parse(
            "select the atoms within 4.8 Å of the ligand or the ions")
            .render()
            == "select the atoms within 4.8 Å of the ligand and atoms "
             + "within 4.8 Å of the ions")
    }

    /// The rules above are for the shapes they name. A sentence beside
    /// one of them means what it meant.
    @Test("the sentences beside them are untouched", arguments: [
        ("show the ligand as sticks", "show the ligand as sticks"),
        ("select atoms within 5 Å of the ligand",
         "select atoms within 5 Å of the ligand"),
        ("measure the distance between the ligand and the protein",
         "measure the distance between the ligand and the protein"),
        ("find the ligand", "select the ligand"),
        ("show the interface", "show the interface"),
        ("save the view as front", "save the view as front"),
    ])
    func untouched(_ said: String, _ expected: String) throws {
        #expect(try Canon.parse(said).render() == expected)
    }

    /// A complaint with no request after it is not a sentence.
    @Test("a complaint alone is still refused")
    func complaintAlone() {
        #expect(throws: (any Error).self) {
            try Canon.parse("the model disappeared")
        }
    }
}

@Suite("the map is coloured by the sentences that colour atoms")
struct MapColourSentenceTests {

    @Test("every spelling is one statement about the map", arguments: [
        ("color the map tan", "colour the map in light orange"),
        ("color the mesh blue", "colour the map in blue"),
        ("colour the density in red", "colour the map in red"),
        // PyMOL: the name `isomesh` gave its mesh.
        ("color blue, mesh1", "colour the map in blue"),
    ])
    func reads(_ said: String, _ expected: String) throws {
        #expect(try Canon.parse(said).render() == expected)
    }

    /// A PyMOL name that is not a mesh is still an object's name.
    @Test("a name that is not a mesh is not the map")
    func otherNames() throws {
        #expect(try Canon.parse("color blue, chain E").render()
                    == "colour chain E in blue")
    }

    /// Green and red is what a difference map is drawn in, so the clause
    /// is dropped; another pair is not the convention and is refused.
    @Test("green and red is the convention, and only that pair")
    func differencePair() throws {
        #expect(try Canon.parse(
            "show the difference map at 3 sigma in green and red").render()
            == "show the difference map at 3 sigma")
        #expect(throws: (any Error).self) {
            try Canon.parse(
                "show the difference map at 3 sigma in blue and yellow")
        }
    }
}

@Suite("a label's colour is asked for as a setting or as a colour")
struct LabelColourSentenceTests {

    @Test("every spelling is `colour the labels in …`", arguments: [
        ("set the label color to black", "colour the labels in black"),
        ("set the label colour to dark blue",
         "colour the labels in dark blue"),
        ("set label_color, black", "colour the labels in black"),
        ("color the labels red", "colour the labels in red"),
        ("colour the labels in red", "colour the labels in red"),
    ])
    func reads(_ said: String, _ expected: String) throws {
        #expect(try Canon.parse(said).render() == expected)
    }
}

@Suite("English that is several statements is written as the steps")
struct EnglishStepsTests {

    @Test("a list inside another clause is the named steps", arguments: [
        ("select the arginines and lysines in helices",
         ["select residues named ARG and LYS",
          "call the selection the named residues",
          "select the helices in the named residues"]),
        ("select the sidechains of the phenylalanines and tyrosines",
         ["select residues named PHE and TYR",
          "call the selection the named residues",
          "select the sidechains in the named residues"]),
        ("select the CA atoms of residues 50 and 70 to 85",
         ["select residues 50 and 70 to 85",
          "call the selection the listed residues",
          "select atoms named CA in the listed residues"]),
        ("select the atoms within 3.8 Å of the lysine NZ atoms",
         ["select residues named LYS",
          "call the selection the named residues",
          "select atoms named NZ in the named residues",
          "call the selection the named atoms",
          "select atoms within 3.8 Å of the named atoms"]),
        ("rename the model to kinase",
         ["select atoms", "call the selection kinase"]),
        ("select the aromatic ring carbons of the phenylalanines and tyrosines",
         ["select residues named PHE and TYR",
          "call the selection the named residues",
          "select atoms named CG, CD1, CD2, CE1, CE2 and CZ "
            + "in the named residues"]),
    ])
    func steps(said: String, want: [String]) throws {
        let reading = try ForeignCommand.read(said)
        #expect(reading?.sentences == want, "\(said)")
        #expect(reading?.dialect == "English", "\(said)")
        // Every step is a sentence the parser takes on its own.
        for s in want { _ = try Canon.parse(s) }
    }

    @Test("one statement is left to the parser", arguments: [
        "select the ligand", "select the helices in chain E",
        "select the arginines", "select residues 50 and 70 to 85",
        "select the sidechains of chain E", "rename the view to front",
        "select atoms within 4 Å of the ligand",
    ])
    func alone(said: String) throws {
        #expect(try ForeignCommand.read(said) == nil, "\(said)")
    }
}
