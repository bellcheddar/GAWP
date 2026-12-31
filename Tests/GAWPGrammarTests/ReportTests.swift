import Testing
import Foundation
@testable import GAWPGrammar

/// A `Report` is a question, and the grammar's part is to know one when it
/// sees one — and nothing that only looks like one.
@Suite("a question about the program or the file is a sentence")
struct ReportTests {

    @Test("every way of asking is written the one way", arguments: [
        ("show the version", "show the version"),
        ("report the version", "show the version"),
        ("what is the version", "show the version"),
        ("get the view matrix", "show the view matrix"),
        ("show the view matrix", "show the view matrix"),
        ("list the saved views", "show the views"),
        ("list the views", "show the views"),
        ("list the color names", "show the colours"),
        ("list the colours", "show the colours"),
        ("show the colors", "show the colours"),
        ("list the alternate locations", "show the alternate locations"),
        ("show the altlocs", "show the alternate locations"),
        ("list the assemblies", "show the assemblies"),
        ("tell me the version", "show the version"),
    ] as [(String, String?)])
    func asked(_ said: String, _ expected: String?) throws {
        guard let expected else {
            #expect(throws: (any Error).self) { try Canon.parse(said) }
            return
        }
        let st = try Canon.parse(said)
        #expect(st.render() == expected)
        #expect(Report.kind(of: st) != nil)
        // And the canonical line is read back as itself.
        #expect(try Canon.parse(st.render()).render() == expected)
    }

    /// `list the chains` is a count, a view is a camera, and a report with
    /// a clause is not a report.
    @Test("what only looks like a report is left alone", arguments: [
        ("list the chains", "count the chains"),
        ("save the view as front", "save the view as front"),
        ("show the ligand", "show the ligand"),
    ])
    func notAReport(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected)
        #expect(Report.kind(of: st) == nil)
    }

    @Test("a report with a clause is not a report")
    func noClauses() throws {
        // Whatever these become, they are not answered as the version.
        for said in ["show the version as sticks",
                     "show the version of the ligand",
                     "hide the version"] {
            if let st = try? Canon.parse(said) {
                #expect(Report.kind(of: st) == nil, "\(said)")
            }
        }
    }

    /// The translators wrote these sentences before GAWP could say them.
    @Test("another viewer's command reaches the same sentence", arguments: [
        ("get_view", "show the view matrix"),
        ("view list", "show the views"),
        ("color list", "show the colours"),
        ("altlocs list", "show the alternate locations"),
        ("sym #1", "show the assemblies"),
        ("version", "show the version"),
        ("measure center :ATP", "measure the centre of mass of ATP"),
    ])
    func foreign(_ command: String, _ expected: String) throws {
        let read = try #require(try ForeignCommand.read(command))
        #expect(read.sentences.last == expected, "\(read.sentences)")
    }
}

/// What the 2026-12-30 pass over the remaining corpus fixed in passing.
@Suite("small sentences, and two selections that were wrong")
struct SmallSentenceTests {

    /// **`residues 50 and 70 to 85` SELECTED TWO RESIDUES.** The list
    /// stopped at `to`, which was read as `align`'s target clause; the
    /// line round-tripped and said nothing.
    @Test("a range inside a residue list is every residue in it", arguments: [
        ("select residues 50 and 70 to 73",
         "select residues 50, 70, 71, 72 and 73"),
        ("select residues 70 to 72 and 50",
         "select residues 70, 71, 72 and 50"),
        ("show residues 10 to 12, 50 and 70 to 71",
         "show residues 10, 11, 12, 50, 70 and 71"),
        // And what worked before still does.
        ("select residues 70 to 85", "select residues from 70 to 85"),
        ("select residues 50 and 72", "select residues 50 and 72"),
        ("select residues 50, 72 and 80", "select residues 50, 72 and 80"),
    ])
    func rangeInAList(_ said: String, _ expected: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == expected)
        #expect(st.modifiers.isEmpty, "a clause was made of the range")
        #expect(try Canon.parse(st.render()).render() == expected)
    }

    @Test("a range in a list is bounded and runs upward")
    func rangeIsBounded() {
        for said in ["select residues 5 and 90 to 70",
                     "select residues 5 and 1 to 5000"] {
            #expect(throws: (any Error).self, "\(said)") {
                try Canon.parse(said)
            }
        }
    }

    /// **`select model 12` WAS READ AS PYMOL**, whose `model` names an
    /// object: it became `select 12`, which is residue 12.
    @Test("a model number is GAWP's own, and a model name is PyMOL's")
    func modelNumber() throws {
        #expect(try Canon.parse("select model 12").render()
                    == "select model 12")
        #expect(try Canon.parse("hide model 1").render() == "hide model 1")
        #expect(try Canon.parse("select model 1atp").render()
                    == "select 1atp")
    }

    @Test("PyMOL's object switch is a show or a hide of everything",
          arguments: [("disable the object", "hide atoms"),
                      ("enable the object", "show atoms"),
                      ("hide the object", "hide atoms")])
    func object(_ said: String, _ expected: String) throws {
        #expect(try Canon.parse(said).render() == expected)
    }

    @Test("a list of bonds is what measure prints", arguments: [
        "list the hydrogen bonds", "list the hydrogen bonds in the log",
        "report the h-bonds",
    ])
    func bonds(_ said: String) throws {
        // `in atoms` is the scope `Canon` supplies, and says it supplied.
        #expect(try Canon.parse(said).render()
                    == "measure hydrogen bonds in atoms")
    }

    /// A rename is a second name, in two lines: the translators may write
    /// two, and a typed sentence may not.
    @Test("another viewer's rename gives the atoms a second name")
    func rename() throws {
        let pymol = try #require(try ForeignCommand.read("set_name 1atp, kinase"))
        #expect(pymol.sentences == ["select atoms of 1atp",
                                    "call the selection kinase"])
        let chimerax = try #require(try ForeignCommand.read("rename #1 kinase"))
        #expect(chimerax.sentences == ["select model 1",
                                       "call the selection kinase"])
        #expect(throws: (any Error).self) {
            try Canon.parse("rename the model to kinase")
        }
    }
}

@Suite("a structure named by number is the one loaded in that place")
struct LoadedByNumberTests {

    let order = ["1ubq", "1ubi"]

    func resolved(_ said: String, _ order: [String]) throws -> String {
        LoadedByNumber.resolve(try Canon.parse(said), order: order)
            .statement.render()
    }

    @Test("model 2 is the second structure loaded", arguments: [
        ("align model 2 to model 1", "align 1ubi to 1ubq"),
        ("compare model 2 to model 1", "compare 1ubi to 1ubq"),
        ("unalign model 2", "unalign 1ubi"),
        ("align model 2 to 1ubq", "align 1ubi to 1ubq"),
        ("align model 2 to model 1 by their CA atoms",
         "align 1ubi to 1ubq by their CA atoms"),
        // The translators' lines.
        ("matchmaker #2 to #1", "align 1ubi to 1ubq"),
        ("rmsd #2@ca to #1@ca", "compare 1ubi to 1ubq"),
    ])
    func numbered(_ said: String, _ expected: String) throws {
        #expect(try resolved(said, order) == expected)
    }

    @Test("the two structures are the second onto the first", arguments: [
        ("align the two structures", "align 1ubi to 1ubq"),
        ("superimpose the two structures", "align 1ubi to 1ubq"),
        ("compare the two structures", "compare 1ubi to 1ubq"),
        ("report the RMSD between the two structures",
         "compare 1ubi to 1ubq"),
    ])
    func pair(_ said: String, _ expected: String) throws {
        let reading = LoadedByNumber.resolve(try Canon.parse(said),
                                             order: order)
        #expect(reading.statement.render() == expected)
        #expect(reading.said?.contains("1ubi") == true)
    }

    /// One loaded, or three: there is no pair to mean, and the statement
    /// goes on to be told so by whoever runs it.
    @Test("with one structure or three, nothing is guessed")
    func notTwo() throws {
        for order in [["1ubq"], ["1ubq", "1ubi", "1atp"]] {
            let reading = LoadedByNumber.resolve(
                try Canon.parse("align the two structures"), order: order)
            #expect(reading.said == nil)
            #expect(reading.statement.render() == "align the two structures")
        }
        // A number past what is loaded is left for the binary to refuse.
        #expect(try resolved("align model 3 to model 1", order)
                    == "align model 3 to 1ubq")
        #expect(LoadedByNumber.name("model 0", order: order) == nil)
    }

    /// `select model 2` is an NMR model, and a `show` is not an alignment.
    @Test("only the verbs that take a structure are read this way")
    func otherVerbs() throws {
        for said in ["select model 2", "show model 2 as cartoon",
                     "colour model 1 in red"] {
            let st = try Canon.parse(said)
            let reading = LoadedByNumber.resolve(st, order: order)
            #expect(reading.said == nil)
            #expect(reading.statement == st)
        }
    }
}

/// `show the biological assembly` draws the assembly. It was a spelling
/// of the assemblies report for a day, found only by the full suite.
@Suite("a statement that draws is not a question")
struct ReportIsNotAStatementTests {
    @Test("showing the biological assembly is not a report")
    func assembly() throws {
        let st = try Canon.parse("show the biological assembly")
        #expect(Report.kind(of: st) == nil)
        #expect(st.render() == "show the biological assembly")
        #expect(Report.kind(of: try Canon.parse("show the assemblies"))
                    == .assemblies)
    }
}
