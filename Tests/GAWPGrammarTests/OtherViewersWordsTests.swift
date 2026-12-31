import Testing
@testable import GAWPGrammar

/// **THE WORDS OF TWO OTHER VIEWERS, AND WHAT GAWP SAYS FOR THEM.**
///
/// `ParserOtherViewers.swift` was written against the odd-numbered English
/// sentences of `docs-775` (the EN rows of `ml/eval/corpus.txt`). A rule tested only on the sentence
/// it was written for is a lookup table, so **none of the sentences here
/// is in that corpus**: each exercises a rule on words the rule's author
/// had not seen when writing it.
///
/// Each expectation is a canonical line that was then RUN against 1ATP —
/// the corpus harness scores a sentence by whether GAWP did it, and a
/// rewrite into a line that parses and does nothing is the one kind of
/// progress this file must not record. The three that failed that way
/// while this was being written are named beside their tests.
@Suite("other viewers' words")
struct OtherViewersWordsTests {

    func render(_ s: String) throws -> String { try Canon.parse(s).render() }

    @Test("a noun another viewer uses is the noun GAWP has", arguments: [
        ("show the inhibitor as sticks", "show the ligand as sticks"),
        ("colour the substrate in orange", "colour the ligand in orange"),
        ("select the organic molecules", "select the small molecules"),
        ("hide the inorganic ions", "hide the metals"),
        ("show the coil as tube", "show loops as tube"),
        ("select the backbone atoms", "select the backbone"),
        ("show the crystal packing", "show the symmetry mates"),
        ("colour the surface by coulombic potential",
         "colour the surface by electrostatics"),
        ("colour the protein by temperature factor",
         "colour the protein by B-factor"),
        ("select the alpha carbons", "select atoms named CA"),
        ("hide the sulfate ions", "hide SO4"),
    ])
    func nouns(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// `the model`, `the complex`, `the structure`: in a viewer with one
    /// structure these are everything. In OBJECT position only — `the
    /// structure factor` and `the model panel` are other things.
    @Test("the whole model is every atom", arguments: [
        ("show the complex as cartoon", "show atoms as cartoon"),
        ("colour the structure in grey", "colour atoms in grey"),
        ("hide the model", "hide atoms"),
    ])
    func wholeModel(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("and a noun that only starts like one is left to be refused")
    func notAWholeModel() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("show the model panel")
        }
    }

    @Test("the camera, by other names", arguments: [
        ("focus the view on ATP", "look at ATP"),
        ("bring the ligand into view", "look at the ligand"),
        ("bring everything back into view", "look at atoms"),
        ("rotate the model 30 degrees about x",
         "turn the view 30 degrees about x"),
        ("rotate the model", "spin"),
        ("rock the protein", "spin the protein"),
        ("zoom to show everything", "look at atoms"),
        ("zoom to fit the ligand", "look at the ligand"),
        ("fit everything in the view", "look at atoms"),
        ("fit chain I in the window", "look at chain I"),
        ("orient the molecule", "look at atoms"),
        ("center the view", "look at atoms"),
        ("zoom on the whole structure", "look at atoms"),
        ("rotate the molecule around x", "spin about x"),
        ("rock the model back and forth", "spin"),
        ("stop rotating", "spin nothing"),
        ("store the view as front", "save the view as front"),
        ("recall the view front", "use the front view"),
    ])
    func camera(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// `bring the ligand into view` was `look at atoms` for a day: the
    /// rule matched the frame and discarded what was in it.
    @Test("what is brought into view is what was named")
    func bringNamesItsObject() throws {
        #expect(try render("bring chain I into view") == "look at chain I")
    }

    @Test("a view stored without a name is given one, and told", arguments: [
        "store the current view", "store the view",
    ])
    func storedViewIsNamed(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "save the view as stored")
        #expect(st.supplied.contains { $0.contains("stored") },
                "\(st.supplied)")
    }

    @Test("a decoration switched on, by its other spellings", arguments: [
        ("enable ambient occlusion", "show atoms with ambient occlusion"),
        ("turn the shadows on", "show atoms with shadows"),
        ("switch on outlines", "show atoms with outlines"),
    ])
    func switches(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// OFF WAS REFUSED, and this suite asserted so until 2026-12-30:
    /// `show atoms without shadows` parsed, printed *not applied in v1*
    /// and left the figure identical to the pixel. Marc ruled the form be
    /// built; the scene now takes the pass off, and these spellings reach
    /// it. `AddDecorationTests` holds the rest.
    @Test("and switched off, by every spelling", arguments: [
        ("turn off the shadows", "show atoms without shadows"),
        ("turn the shadows off", "show atoms without shadows"),
        ("disable outlines", "show atoms without outlines"),
        ("switch off ambient occlusion",
         "show atoms without ambient occlusion"),
    ])
    func off(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("a selection, said the long way round", arguments: [
        ("hide everything except the ligand", "hide atoms not in the ligand"),
        ("select chain E excluding residue 125",
         "select chain E not in residue 125"),
        ("select the protein other than chain I",
         "select the protein not in chain I"),
        ("select residues around ATP within 6 Å",
         "select residues within 6 Å of ATP"),
        ("select atoms closer than 3 Å to the ligand",
         "select atoms within 3 Å of the ligand"),
        ("select residues farther than 12 Å from ATP",
         "select residues more than 12 Å from ATP"),
        ("show chain E in cartoon style", "show chain E as cartoon"),
        // To GAWP's own noun, which includes the atoms every conformer
        // shares. This row read `atoms with altloc B` for a day — a filter
        // that does not exist, so the selection was every atom — and was
        // checked on a structure with no alternate locations.
        ("select the alternate conformation B", "select conformer B"),
        ("select conformer B", "select conformer B"),
    ])
    func selections(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("an element or an atom name, of a thing", arguments: [
        ("colour the nitrogens of ATP in blue",
         "colour atoms of element N in ATP in blue"),
        ("select the ligand oxygens", "select atoms of element O in the ligand"),
        ("select the histidine nitrogens", "select atoms of element N in HIS"),
        ("select the CB atoms of chain E", "select atoms named CB in chain E"),
        ("select atom OG of residue 53", "select atoms named OG in residue 53"),
    ])
    func elementsAndNames(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// **THE REGRESSION THE OTHER CORPUS CAUGHT.** `all oxygen atoms` is a
    /// sentence fable-323 has had since it was written, and the rule above
    /// turned it into `atoms of element O in atoms` — which parses, and
    /// selects nothing. The corpus this file was tuned on does not contain
    /// it; the one it was not tuned on does.
    @Test("an element of everything names no thing", arguments: [
        ("select all oxygen atoms", "select atoms of element O"),
        ("select all carbon atoms", "select atoms of element C"),
        ("select every nitrogen", "select atoms of element N"),
    ])
    func elementOfEverything(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("a measurement asked for with another verb", arguments: [
        ("report the distance between residue 72 and ATP",
         "measure the distance between residue 72 and ATP"),
        ("show the distance from ATP to residue 72",
         "measure the distance between ATP and residue 72"),
        ("compute the radius of gyration", "measure the radius of gyration"),
        ("calculate the centre of mass of the protein",
         "measure the centre of mass of the protein"),
    ])
    func measurements(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// `measure the RMSD between 1ubi and 1ubq` answered *GAWP does not
    /// compute an RMSD yet* while `compare 1ubi to 1ubq` printed `RMSD
    /// 0.09 Å over 76 CA atoms`. The number existed under a verb nobody
    /// asking for an RMSD says.
    @Test("an RMSD between two things is a comparison", arguments: [
        ("measure the RMSD between 1crn and mutant", "compare 1crn to mutant"),
        ("what is the rmsd between chain A and chain B",
         "compare chain A to chain B"),
        ("calculate the RMSD between 1ubi and 1ubq", "compare 1ubi to 1ubq"),
    ])
    func rmsdIsCompare(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// The control: an RMSD with one side has nothing to compare, and is
    /// not turned into a comparison of a thing with nothing.
    @Test("and an RMSD of one thing is not")
    func rmsdOfOneThing() {
        let got = try? render("measure the RMSD of chain A")
        #expect(got?.hasPrefix("compare") != true, "\(got ?? "refused")")
    }

    /// `STYLE.md` §6's rigs are decorations. `lighting soft` is another
    /// viewer's word for light from everywhere and no key light.
    @Test("a lighting rig asked for as a setting", arguments: [
        ("use flat lighting", "show atoms with flat lighting"),
        ("set the lighting to dramatic", "show atoms with dramatic lighting"),
        ("switch to rim lighting", "show atoms with rim lighting"),
        ("use three-point lighting", "show atoms with three point lighting"),
        ("use soft lighting", "show atoms with ambient occlusion"),
    ])
    func lightingRigs(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// The control: a rig GAWP does not have is not given one. It reads
    /// as a style sheet that does not exist, and the run says so.
    @Test("and a rig GAWP does not have is not mapped onto one that it has")
    func unknownRig() {
        let got = try? render("use moody lighting")
        #expect(got?.contains("with") != true, "\(got ?? "refused")")
    }

    @Test("a rainbow, and a colour for each chain", arguments: [
        ("rainbow the protein", "colour the protein by rainbow"),
        ("colour chain E as a rainbow", "colour chain E by rainbow"),
        ("colour each chain differently", "colour the protein by chain"),
        ("give each chain a different colour", "colour the protein by chain"),
    ])
    func rainbows(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("what other viewers build, GAWP shows", arguments: [
        ("generate the unit cell", "show the unit cell"),
        ("build the symmetry mates", "show the symmetry mates"),
        ("write the coordinates", "export the structure"),
        ("run dssp", "compute secondary structure"),
        ("swap residue 72 to alanine", "mutate residue 72 to alanine"),
        ("set the contour level to 1.5", "show the map at 1.5 sigma"),
        ("render a 600 dpi image", "export at 600 dpi"),
    ])
    func buildIsShow(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    // ── a selection, extended ───────────────────────────────────────────

    @Test("a selection is extended to its residues or its chains", arguments: [
        ("extend the selection to whole residues",
         "select residues in selection"),
        ("expand the selection to complete residues",
         "select residues in selection"),
        ("expand the selection to whole chains", "select chains in selection"),
    ])
    func extendTheSelection(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    // ── found by running the corpus, not by reading it ──────────────────

    /// The camera rule is for everything. A thing that is named is still
    /// looked at as itself, and `fit` with two structures is an alignment.
    @Test("the camera rule leaves a named thing and an alignment alone",
          arguments: [
        ("zoom on the ligand", "look at the ligand"),
        ("orient the protein", "look at the protein"),
        ("fit 1ubi to 1ubq", "align 1ubi to 1ubq"),
    ])
    func cameraLeavesTheRest(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("a style, where it is near something", arguments: [
        ("show the surface within 8 Å of ATP",
         "show residues within 8 Å of ATP as surface"),
        ("show the sticks around the ligand",
         "show residues within 5 Å of the ligand as sticks"),
    ])
    func styleNearSomething(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// `only` asks for the rest of the surface to go as well, which one
    /// line does not say. Whatever this is read as, it is not the plain
    /// rule's answer with the word dropped.
    @Test("and with `only` it is not the same sentence")
    func styleOnlyNear() {
        let got = try? render("show the surface only around the ligand")
        #expect(got != "show residues within 5 Å of the ligand as surface",
                "\(got ?? "refused")")
    }

    @Test("an area is the accessible surface area, computed", arguments: [
        ("get the area of the ligand", "compute SASA of the ligand"),
        ("report the surface area of chain E", "compute SASA of chain E"),
        ("calculate the solvent accessible surface area of the protein",
         "compute SASA of the protein"),
    ])
    func area(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// The control: `get` with an accession is still a fetch.
    @Test("and `get` with an accession still loads it")
    func getStillLoads() throws {
        #expect(try render("get 1ubq") == "load 1ubq")
    }

    @Test("coordinates saved in a format are the structure, exported",
          arguments: [
        ("save the coordinates as a PDB file", "export the structure as pdb"),
        ("write the molecule as pdb", "export the structure as pdb"),
    ])
    func coordinates(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("a list of atom names repeats its head", arguments: [
        ("select atoms named CA, CB and CG",
         "select atoms named CA and atoms named CB and atoms named CG"),
        ("select atoms named N, CA, C or O",
         "select atoms named N and atoms named CA and atoms named C and atoms named O"),
    ])
    func atomNameList(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// With anything after the list the head is NOT repeated: the tail
    /// would attach to the last name alone, and `atoms named CA` on its
    /// own is every alpha carbon in the structure.
    @Test("and a list with a tail is not widened")
    func atomNameListWithATail() {
        let got = try? render("select atoms named CA, CB in residue 72")
        #expect(got?.contains("atoms named CA and") != true,
                "\(got ?? "refused")")
        // Since 2026-12-31 the tail goes to every name, under `select`.
        #expect(got == "select atoms named CA in residue 72 "
                    + "and atoms named CB in residue 72",
                "\(got ?? "refused")")
        // Under a verb that takes a clause the tail may be the clause, so
        // the list is left alone and no name is widened.
        let shown = try? render("show atoms named CA, CB in residue 72 "
                                + "as spheres")
        #expect(shown?.contains("atoms named CA and") != true,
                "\(shown ?? "refused")")
    }

    @Test("small words for things GAWP has", arguments: [
        ("make the cartoon half transparent",
         "show the cartoon, 50% transparent"),
        ("select the residue ATP", "select ATP"),
        ("save a scene called overview", "save the view as overview"),
        ("save the scene as overview", "save the view as overview"),
        ("set the style back to sticks", "show atoms as sticks"),
        ("measure the phi and psi of residue 72",
         "measure the dihedral of residue 72"),
        ("use the default lighting", "show atoms with three point lighting"),
        ("colour the protein surface by hydrophobicity",
         "colour the surface by hydrophobicity"),
        // Under `show` the same words are a style said after its noun.
        ("show the protein surface", "show the protein as surface"),
        ("show the beta carbons", "show atoms named CB"),
    ])
    func smallWords(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// GAWP's own `save` sentences are not another viewer's.
    @Test("and GAWP's own save sentences are read as themselves", arguments: [
        ("save the view as front", "save the view as front"),
        ("save the session", "save the session"),
    ])
    func ownSaves(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("an alignment's atoms, said with `using`", arguments: [
        ("superpose 1ubi onto 1ubq using the alpha carbons",
         "align 1ubi to 1ubq by their CA atoms"),
        ("align 1ubi to 1ubq using the backbone",
         "align 1ubi to 1ubq by their backbone atoms"),
        // The clause GAWP already had is not translated on the way in.
        ("align 1ubi to 1ubq by their alpha carbons",
         "align 1ubi to 1ubq by their alpha carbons"),
        ("align 1ubi to 1ubq by their backbone atoms",
         "align 1ubi to 1ubq by their backbone atoms"),
    ])
    func alignUsing(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    /// `show a white background` was `colour the background in show a in
    /// white`: the verbless rule took any sentence ending in the word.
    @Test("a verb in front of a background is not part of its colour",
          arguments: [
        ("show a white background", "colour the background in white"),
        ("use a black background", "colour the background in black"),
        ("white background", "colour the background in white"),
    ])
    func backgroundLeadIns(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }

    @Test("and another verb's sentence is not turned into a colour")
    func exportIsNotAColour() {
        let got = try? render("export with transparent background")
        #expect(got?.hasPrefix("colour") != true, "\(got ?? "refused")")
    }

    // ── naming a thing in one sentence ──────────────────────────────────

    /// `name residues 50 to 55 the glycine loop` is a selection and a name
    /// for it. To a script that is two lines and the error says which;
    /// `CommandLayer` runs both for someone typing.
    @Test("naming an object is two statements, and names both")
    func namingIsTwoStatements() {
        do {
            _ = try Canon.parse("name chain I the inhibitor peptide")
            Issue.record("it parsed as one statement")
        } catch GrammarError.meansTwoStatements(_, let first, let second) {
            #expect(first == "select chain I")
            #expect(second == "call the selection the inhibitor peptide")
        } catch {
            Issue.record("\(error)")
        }
    }

    // ── what the rules must leave alone ─────────────────────────────────

    @Test("sentences GAWP already had are untouched", arguments: [
        ("show the ligand as sticks", "show the ligand as sticks"),
        ("hide the water", "hide the water"),
        ("select chain E", "select chain E"),
        ("spin the protein around x", "spin the protein about x"),
        ("measure the distance between ATP and residue 72",
         "measure the distance between ATP and residue 72"),
        ("colour the protein by chain", "colour the protein by chain"),
        ("show residues within 5 Å of the ligand as sticks",
         "show residues within 5 Å of the ligand as sticks"),
    ])
    func untouched(_ said: String, _ expected: String) throws {
        #expect(try render(said) == expected)
    }
}

/// **THREE POINTS AND FOUR.** The grammar side of `Measure.angle` and
/// `Measure.dihedral`; the arithmetic is tested in `AngleAndDihedralTests`.
@Suite("an angle is between three and a dihedral between four")
struct ListBetweenTests {

    func operands(_ s: String) throws -> [String] {
        try Canon.parse(s).modifiers
            .first { $0.kind == .betweenAnd }?.operands ?? []
    }

    @Test("an angle takes three operands")
    func angleTakesThree() throws {
        let said = "measure the angle between residue 45, residue 72 and residue 184"
        #expect(try operands(said) == ["residue 45", "residue 72", "residue 184"])
        #expect(try Canon.parse(said).render() == said)
    }

    @Test("a dihedral takes four, however the list is punctuated", arguments: [
        "measure the dihedral between residue 45, residue 46, residue 47 and residue 48",
        "measure the dihedral between residue 45 and residue 46 and residue 47 and residue 48",
        "measure the torsion between residue 45, residue 46, residue 47, residue 48",
    ])
    func dihedralTakesFour(_ said: String) throws {
        let got = try operands(said)
        #expect(got.count == 4, "\(got)")
    }

    /// **A DISTANCE STILL HAS TWO ENDS.** The list reading is for the two
    /// nouns that need it; `between X and Y and Z` after a distance is
    /// what it always was.
    @Test("a distance keeps two operands")
    func distanceKeepsTwo() throws {
        #expect(try operands("measure the distance between ATP and residue 72")
                == ["ATP", "residue 72"])
    }

    /// Two operands after `angle` still PARSE, as two — the engine then
    /// says an angle needs three, which is a better answer than a parser
    /// error about a comma.
    @Test("two operands after an angle are still two")
    func twoAfterAnAngle() throws {
        #expect(try operands("measure the angle between residue 45 and residue 72")
                == ["residue 45", "residue 72"])
    }

    /// **AND THE DECODER CAN STILL GET THERE.** `between A, B` with no
    /// third is a statement awaiting one. Were it an error, constrained
    /// decoding would treat every three-point angle as unreachable — the
    /// defect the `between` clause's own comment records for two.
    @Test("a list that has not finished is a prefix, not an error", arguments: [
        "measure the angle between residue 45",
        "measure the angle between residue 45, residue 72 and",
    ])
    func unfinishedListIsViable(_ said: String) {
        let words = said.split(separator: " ").map(String.init)
        #expect(Continuations.viability(of: words) == .viablePrefix, "\(said)")
    }
}
