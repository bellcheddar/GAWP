// ForeignCommandTests.swift — PyMOL and ChimeraX lines, read as GAWP.
import Testing
@testable import GAWPGrammar

/// **A LINE IN ANOTHER VIEWER'S LANGUAGE COMES BACK AS GAWP'S OWN.**
///
/// The interpreter's contract, each clause of which has a test below:
///
///   1. A line that is PyMOL or ChimeraX comes back as GAWP sentences that
///      PARSE — the interpreter never returns text GAWP cannot say.
///   2. A line that is English comes back nil, so nothing a user could
///      type before 2026-12-30 changes meaning.
///   3. A recognised command with no GAWP sentence behind it is REFUSED,
///      in words that name the dialect — never handed to the English
///      parser, which is how `select /E` came to select nothing silently.
///   4. Selection algebra keeps its meaning: `around` leaves the reference
///      set out, `within` keeps it, `byres` widens to residues, and a
///      union inside a distance test becomes a named step rather than a
///      sentence that parses two ways.
@Suite("another viewer's commands")
struct ForeignCommandTests {

    static let settingCases: [(String, [String])] = [
        ("set ray_shadows, 0", ["show atoms without shadows"]),
        ("set ray_trace_mode, 0", ["show atoms without outlines"]),
        ("clip slab, 20", ["clip the view to 20 angstroms"]),
        ("lighting shadows false", ["show atoms without shadows"]),
        ("lighting full", ["show atoms with shadows"]),
        ("lighting simple", ["show atoms with three point lighting",
                             "show atoms without shadows"]),
        ("graphics silhouettes false", ["show atoms without outlines"]),
        ("set silhouettes false", ["show atoms without outlines"]),
        ("clip off", ["clip nothing"]),
        ("~clip", ["clip nothing"]),
        ("select clear", ["select nothing"]),
        ("get_chains", ["list the chains"]),
        ("info chains", ["list the chains"]),
    ]

    private func read(_ line: String) throws -> [String]? {
        try ForeignCommand.read(line)?.sentences
    }

    // MARK: PyMOL

    @Test("PyMOL commands become GAWP sentences", arguments: [
        ("show sticks, resn ATP", ["show ATP as sticks"]),
        ("show spheres, name MN", ["show atoms named MN as spheres"]),
        ("show_as sticks, organic", ["show the ligand as sticks"]),
        ("as cartoon", ["show everything as cartoon"]),
        ("hide everything, solvent", ["hide the water"]),
        ("hide (hydro)", ["hide hydrogens"]),
        ("color red, chain E", ["colour chain E in red"]),
        ("color salmon, resn ATP and elem C",
         ["colour atoms of element C in ATP in salmon"]),
        ("util.cbag", ["colour everything with green carbons"]),
        ("util.cbac('resn ATP')",
         ["colour ATP with cyan carbons"]),
        ("spectrum b", ["colour everything by B-factor"]),
        ("select atp, resn ATP", ["select ATP", "call that atp"]),
        ("select nterm, resi 1-10",
         ["select residues from 1 to 10", "call that nterm"]),
        ("select fuzzy, b > 10",
         ["select atoms with B-factor above 10", "call that fuzzy"]),
        ("select allstrs, ss H+S",
         ["select helices and sheets", "call that allstrs"]),
        ("select resi 72 and chain E", ["select residue 72 in chain E"]),
        ("zoom resn ATP", ["look at ATP"]),
        ("turn y, -45", ["turn the view -45 degrees about y"]),
        ("view side, store", ["save the view as side"]),
        ("view side, recall", ["restore the view side"]),
        ("get_area chain E", ["compute SASA of chain E"]),
        ("dss", ["compute secondary structure"]),
        ("cealign 1ubq, 1ubi", ["align 1ubi to 1ubq"]),
        ("print cmd.get_fastastr('chain E')",
         ["show the sequence of chain E"]),
        ("png 1atp.png, width=10cm, dpi=300, ray=1",
         ["export 1atp.png 10 cm wide at 300 dpi"]),
        ("isomesh mesh1, map, 1.0, resn ATP, carve=1.6",
         ["show the map around ATP at 1 sigma as mesh carved at 1.6 Å"]),
        ("set cartoon_transparency, 0.5",
         ["make the cartoon 50% transparent"]),
        ("label resn ATP, name", ["label ATP by atom name"]),
    ] as [(String, [String])])
    func pymol(_ line: String, _ want: [String]) throws {
        let got = try read(line)
        #expect(got == want, "\(line) read as \(got ?? ["nothing"])")
    }

    @Test("PyMOL's selection algebra keeps its meaning", arguments: [
        // `around` leaves the reference set out; `within` keeps it.
        ("select resn ATP around 4",
         "select atoms within 4 Å of ATP not in ATP"),
        ("select br. all within 4 of resn ATP",
         "select residues within 4 Å of ATP"),
        ("select byres (chain I around 5)",
         "select residues within 5 Å of chain I not in chain I"),
        // `not` of a union is each excluded in turn, on atoms.
        ("select resn cys and not (name O or name N or name C)",
         "select atoms in CYS not named O not named N not named C"),
        ("select chain E and not resi 125",
         "select chain E not in residue 125"),
        // A `+` list of atom names is said once for each.
        ("select name CA+CB and chain E",
         "select atoms named CA in chain E and atoms named CB in chain E"),
        // The macro, long and short.
        ("select /1atp//E/72/CA",
         "select atoms named CA in residue 72 in chain E of 1atp"),
        ("select E/72/", "select residue 72 in chain E"),
        ("select name CA and resi 70-85",
         "select atoms named CA from 70 to 85"),
    ])
    func algebra(_ line: String, _ want: String) throws {
        let got = try read(line)
        #expect(got == [want], "\(line) read as \(got ?? ["nothing"])")
    }

    // MARK: ChimeraX

    @Test("ChimeraX commands become GAWP sentences", arguments: [
        ("select /E:72@NZ",
         ["select atoms named NZ in residue 72 in chain E"]),
        ("select /E", ["select chain E"]),
        ("hide /I", ["hide chain I"]),
        ("color :lys,arg blue",
         ["colour residues named LYS, ARG in blue"]),
        ("select :lys,arg@cb",
         ["select atoms named CB in LYS and atoms named CB in ARG"]),
        ("select :ATP :< 10.5", ["select residues within 10.5 Å of ATP"]),
        ("select @nz @< 3.8",
         ["select atoms within 3.8 Å of atoms named NZ"]),
        ("select /E & ~:ATP", ["select chain E not in ATP"]),
        ("select @ca & @@bfactor>40",
         ["select atoms named CA with B-factor above 40"]),
        ("select (ligand | ions) @< 4.8",
         ["select the ligand and metals",
          "select atoms within 4.8 Å of the selection"]),
        ("select ~sel", ["select atoms not in the selection"]),
        ("style :ATP sphere", ["show ATP as spheres"]),
        ("color sel gold", ["colour the selection in gold"]),
        ("name gloop :50-55",
         ["select residues from 50 to 55", "call that gloop"]),
        ("view :ATP clip false", ["look at ATP"]),
        ("swapaa /E:72 ala", ["mutate residue 72 in chain E to ALA"]),
        ("hbonds :ATP reveal true log true",
         ["show hydrogen bonds to ATP"]),
        ("distance /E:72@NZ /E:400@O1B",
         ["measure the distance between atoms named NZ in residue 72 in "
          + "chain E and atoms named O1B in residue 400 in chain E"]),
        ("hide atoms; show ribbon",
         ["hide the atoms", "show everything as cartoon"]),
        ("style stick", ["show everything as sticks"]),
        ("save kinase.cxs", ["save the session as kinase.gawp"]),
    ] as [(String, [String])])
    func chimerax(_ line: String, _ want: [String]) throws {
        let got = try read(line)
        #expect(got == want, "\(line) read as \(got ?? ["nothing"])")
    }

    // MARK: what is left alone

    /// These are GAWP's own sentences, or English it already reads. Each
    /// begins with a word one of the dialects also uses as a command.
    /// **TRANSLATED INTO SENTENCES GAWP ALREADY HAD.** The first build
    /// wrote `show the figure without shadows`, `make the material shiny`
    /// and `clip the view to a slab of 20 Å` — sentences that parse as an
    /// object called by that name and do nothing. The second corpus's
    /// dead band is where they showed up.
    @Test("a setting becomes the sentence GAWP has for it",
          arguments: ForeignCommandTests.settingCases)
    func settings(_ line: String, _ expected: [String]) throws {
        let got = try read(line)
        #expect(got == expected,
                "\(line) → \(got ?? ["nil"])")
    }

    /// PyMOL's fog has no counterpart, so switching it off is answered
    /// and not translated: there is nothing for GAWP to do.
    /// **THE PROJECTION WAS DECLINED UNTIL 2027-01-01, WITH THE TRUE
    /// REASON.** A sentence for it was written and removed on 2026-12-30:
    /// the path tracer overrode the camera's flag, so the default figure
    /// was in perspective whatever a script said, and a line that claimed
    /// otherwise would have been the first translation here that lied.
    /// The tracer draws what the script states now
    /// (`OrthographicViewTests` measures it), so the sentence is said.
    @Test("a projection is the sentence for it", arguments: [
        ("set orthoscopic, 1", "use the orthographic view"),
        ("set orthoscopic, 0", "use the perspective view"),
        ("camera ortho", "use the orthographic view"),
    ])
    func projection(_ line: String, _ want: String) throws {
        #expect(try ForeignCommand.read(line)?.sentences == [want])
    }

    /// Both viewers' `move` shifts the model on the screen. GAWP's
    /// sentence moves the view, so the amount changes sign — and a
    /// translation that kept it would send the figure the wrong way.
    @Test("a move is a pan of the view, the other way", arguments: [
        ("move x, 5", "pan the view by -5 angstroms along x"),
        ("move z, 10", "pan the view by -10 angstroms along z"),
        ("move x 5", "pan the view by -5 angstroms along x"),
        ("move y -3", "pan the view by 3 angstroms along y"),
    ])
    func moveIsAPan(_ line: String, _ expected: String) throws {
        let r = try #require(try ForeignCommand.read(line))
        #expect(r.sentences == [expected], "\(line) → \(r.sentences)")
        // And the sentence it wrote is one GAWP reads.
        let st = try Canon.parse(expected)
        #expect(st.verb == .pan)
    }

    @Test("a setting GAWP is already in is answered, not translated")
    func alreadySo() throws {
        let reading = try #require(try ForeignCommand.read("set depth_cue, 0"))
        #expect(reading.sentences.isEmpty)
        #expect(reading.notes.contains { $0.contains("no depth cueing") },
                "notes: \(reading.notes)")
        #expect(throws: ForeignLineRefused.self) {
            try ForeignCommand.read("set depth_cue, 1")
        }
    }

    @Test("English is not claimed", arguments: [
        "show the ligand as sticks",
        "show the protein as cartoon",
        "hide the water",
        "hide the protein",
        "colour chain E in red",
        "color the ligand by element",
        "select residues within 5 Å of ATP",
        "select residues 1, 2, 3 in chain E",
        "select chain E",
        "label the ligand",
        "zoom in",
        "zoom the view to 20 angstroms",
        "turn the view 90 degrees about x",
        "align 1ubi to 1ubq",
        "save the view as side",
        "save the session",
        "load 1atp",
        "fetch 1atp",
        "measure the distance between ATP and residue 72",
        "measure the angle between A, B and C",
        "set the background to white",
        "view the ligand",
        "center on the ligand",
        "delete the water",
        "show",
        "close",
        // Found by running fable-323 through the first build: five
        // sentences whose first word is also a PyMOL command.
        "draw the protein as ribbons",
        "orient the protein",
        "remove the labels",
        "remove the waters",
        "rock",
        "split the chains",
        "tile the models",
        "style the ligand as sticks",
        "surface the protein",
        "enable shadows",
        "fit the model into the map",
        // `rename the model to kinase` left this list on 2026-12-31: it is
        // still not ChimeraX, and it is now read as English that is two
        // statements. `EnglishStepsTests` holds it.
        "rename the view to front",
        // Found by the unit suite: lines GAWP writes into its own
        // scripts, which ChimeraX also means something by.
        "hide atoms",
        "show atoms",
        "hide cartoons",
        "select ions",
        "select solvent",
        "colour red, the protein",
        "deselect the protein",
        "stop the ligand",
    ])
    func english(_ said: String) throws {
        let got = try read(said)
        #expect(got == nil,
                "\(said) was claimed as a foreign line: \(got ?? [])")
    }

    // MARK: refusals

    @Test("a command with no GAWP sentence is refused by name", arguments: [
        ("iterate resn ATP, print(name)", "PyMOL"),
        ("alter chain E and resi 72, resn='ALA'", "PyMOL"),
        // `mplay` was here until 2027-01-01, when Marc's `down-the-list`
        // decision had the movie built: it is `spin` now
        // (`MovieTimelineGrammarTests`). Keyframes are still refused.
        ("mview store", "PyMOL"),
        ("set ambient, 0.4", "PyMOL"),
        // `alt A+""` is `conformer A` since 2027-01-01
        // (`PyMOLAltGrammarTests`); the labelled atoms alone are still
        // not something GAWP selects, and this row is that sentence now.
        ("select altconf, alt A", "PyMOL"),
        ("molmap #2 10", "ChimeraX"),
        // `coulombic protein` itself is a sentence since 2026-12-31; an
        // option that changes the calculation is still not.
        ("coulombic protein dielectric 10", "ChimeraX"),
        ("select down", "ChimeraX"),
        ("select @@idatm_type", "ChimeraX"),
        ("volume #1 level 0.9", "ChimeraX"),
    ])
    func refused(_ line: String, _ dialect: String) {
        #expect(throws: ForeignLineRefused.self,
                "\(line) was not refused") {
            _ = try ForeignCommand.read(line)
        }
        do {
            _ = try ForeignCommand.read(line)
        } catch let r as ForeignLineRefused {
            #expect(r.dialect == dialect,
                    "\(line) was refused as \(r.dialect)")
            #expect(!r.why.isEmpty, "\(line) was refused with no reason")
        } catch {
            Issue.record("\(line) threw \(error)")
        }
    }

    /// The contract's first clause, over every line above: whatever the
    /// interpreter returns, GAWP's parser takes.
    @Test("every sentence returned parses")
    func returnedSentencesParse() throws {
        let lines = [
            "show sticks, resn ATP", "select act_site, byres atp around 3.5",
            "select /E@n,ca,c,o", "select helix & :arg,lys",
            "select :cys@sg & ~disulfide", "util.chainbow",
            "distance pol_cont, resn ATP, chain E, mode=2",
            "angle a1, E/72/CA, E/72/CB, E/72/CG",
            "measure sasa /E & ~solvent", "surface zone #1 near :ATP dist 8",
        ]
        for line in lines {
            let got = try #require(try ForeignCommand.read(line),
                                   "\(line) was not read")
            for s in got.sentences {
                #expect((try? Parser.statement(s)) != nil,
                        "\(line) became \(s), which does not parse")
            }
        }
    }

    /// A script holds GAWP's sentences, whatever was typed into it.
    @Test("a script records the translation")
    func scriptRecordsGAWP() throws {
        let script = try Script.parse(
            "load 1atp\nselect site, byres resn ATP around 4\n"
            + "show sticks, site\n")
        let text = script.text
        #expect(!text.contains("byres"), "the script kept PyMOL: \(text)")
        #expect(text.contains("select residues within 4 Å of ATP not in ATP"),
                "the script lost the selection: \(text)")
        #expect(text.contains("call that the site"),
                "the script lost the name: \(text)")
        #expect(script.statements.count == 4,
                "expected 4 statements, got \(script.statements.count)")
    }

    /// A mixed `and`/`or` with no parentheses is read one way, and says so.
    @Test("precedence is stated, not assumed")
    func precedenceIsStated() throws {
        let r = try #require(try ForeignCommand.read(
            "select x, chain E and resn LYS or resn ARG"))
        #expect(r.notes.contains { $0.contains("binding tighter") },
                "no note about precedence: \(r.notes)")
    }
}
