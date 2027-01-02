import Foundation
import Testing
@testable import GAWPMigrate
import GAWPGrammar

/// 2027-01-01. `load figure.pml` went to the structure reader. A line
/// that names a script is now that script's statements, in the text,
/// before anything runs.
@Suite("A script that names a script runs it in that line's place")
struct ScriptInclusionTests {

    /// Files by name, none on disk.
    static func reader(_ files: [String: String]) -> ScriptInclusion.Reader {
        { name, _ in files[name].map { ($0, "/mem/" + name) } }
    }

    static func statements(_ text: String) throws -> [String] {
        try Script.parse(text).statements.map { $0.render() }
    }

    @Test("a GAWP script's statements take the line's place, in order")
    func gawp() throws {
        let r = try ScriptInclusion.expand("""
            load 1ubq
            load style.gawp
            hide the water
            """, read: Self.reader(["style.gawp": """
            # how this lab draws things
            show the protein as cartoon
            colour the protein by chain
            """]))
        #expect(try Self.statements(r.text) == [
            "load 1ubq", "show the protein as cartoon",
            "colour the protein by chain", "hide the water",
        ])
        #expect(r.included == [ScriptInclusion.Included(
            name: "style.gawp", language: "GAWP", statements: 2, skipped: [])])
        #expect(r.missing.isEmpty)
        // The file's own comment travels, and the seam is marked.
        #expect(r.text.contains("# how this lab draws things"))
        #expect(r.text.contains("# style.gawp: 2 statements from a GAWP script, run in its place"))
        #expect(r.text.contains("# end of style.gawp"))
    }

    @Test("another viewer's script is translated, and what was not is said")
    func pymol() throws {
        let r = try ScriptInclusion.expand("@fig.pml", read: Self.reader(["fig.pml": """
            fetch 1atp
            show sticks, resn ATP
            color yellow, resn ATP and elem C
            set_view (1,0,0,0,1,0,0,0,1,0,0,-100,0,0,0,100,200,0)
            """]))
        #expect(try Self.statements(r.text) == [
            "load 1atp", "show ATP as sticks with yellow carbons",
        ])
        let file = try #require(r.included.first)
        #expect(file.language == "PyMOL" && file.statements == 2)
        #expect(file.skipped.count == 1 && file.skipped[0].contains("set_view"),
                "\(file.skipped)")
        #expect(file.describing
                == "fig.pml: 2 statements translated from PyMOL, run in its place, 1 line not translated")
        #expect(r.text.contains("# not translated: set_view"))
    }

    @Test("a script named inside a named script is run too, and counted in it")
    func nested() throws {
        let r = try ScriptInclusion.expand("load outer.gawp", read: Self.reader([
            "outer.gawp": "load 1ubq\nload inner.cxc\nhide the water",
            "inner.cxc": "cartoon",
        ]))
        #expect(r.included.map(\.name) == ["outer.gawp", "inner.cxc"])
        #expect(r.included[0].statements == 3, "\(r.included)")
        #expect(r.included[1].language == "ChimeraX")
        #expect(try Self.statements(r.text).first == "load 1ubq")
        #expect(try Self.statements(r.text).last == "hide the water")
    }

    @Test("a script that is not there leaves its line, and is named")
    func missing() throws {
        let text = "load 1ubq\nload gone.pml\nhide the water"
        let r = try ScriptInclusion.expand(text, read: Self.reader([:]))
        #expect(r.text == text)
        #expect(r.missing == ["gone.pml"])
        #expect(r.included.isEmpty)
    }

    @Test("a script that runs itself is refused, directly and through another")
    func cycles() {
        #expect(throws: ScriptInclusion.Failure.runsItself(["a.gawp", "a.gawp"])) {
            try ScriptInclusion.expand("load a.gawp", key: "/mem/a.gawp",
                                       read: Self.reader(["a.gawp": "load a.gawp"]))
        }
        #expect(throws: ScriptInclusion.Failure.runsItself(["a.gawp", "b.gawp", "a.gawp"])) {
            try ScriptInclusion.expand("load b.gawp", key: "/mem/a.gawp",
                                       read: Self.reader([
                                           "a.gawp": "load b.gawp",
                                           "b.gawp": "load a.gawp",
                                       ]))
        }
        // The same script twice in a row is not a loop.
        #expect(throws: Never.self) {
            try ScriptInclusion.expand("load s.gawp\nload s.gawp",
                                       read: Self.reader(["s.gawp": "hide the water"]))
        }
    }

    @Test("a structure, a comment and a continued line are left alone")
    func untouched() throws {
        let text = """
            # load style.gawp
            load 1ubq.cif
            load 1atp
            show the protein as cartoon
              -> the protein = A/1-76 [frozen 2027-01-01]
            """
        let r = try ScriptInclusion.expand(text, read: Self.reader(["style.gawp": "hide the water"]))
        #expect(r.text == text)
        #expect(r.included.isEmpty && r.missing.isEmpty)
    }

    @Test("which statements name a script", arguments: [
        ("load fig.pml", "fig.pml"), ("load \"my fig.cxc\"", "my fig.cxc"),
        ("load SETUP.GAWP", "SETUP.GAWP"),
    ])
    func named(_ said: String, _ name: String) throws {
        #expect(ScriptInclusion.scriptNamed(by: try Canon.parse(said)) == name)
    }

    @Test("and which do not", arguments: ["load 1ubq", "load 1ubq.cif", "hide the water"])
    func notNamed(_ said: String) throws {
        #expect(ScriptInclusion.scriptNamed(by: try Canon.parse(said)) == nil)
    }

    /// The committed fixture, found the way `gawp-cli run` finds it.
    @Test("the fixture is found under fixtures/pml and runs five statements")
    func fixture() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let r = try ScriptInclusion.expand(
            "run the script 1atp.pml", read: ScriptInclusion.reader(roots: [root]))
        #expect(r.included.first?.statements == 5, "\(r.included) \(r.missing)")
        #expect(try Self.statements(r.text).first == "load 1atp")
    }
}

/// The reader dropped "and elem C" when there was no `show` to fold the
/// colour into, and never found one unless the selection was NAMED.
@Suite("A carbon-only colour is never widened to the whole selection")
struct PymolCarbonOnlyTests {

    static func lines(_ pml: String) throws -> [String] {
        try GAWPMigrate.fromPymol(pml).script
            .split(separator: "\n").map(String.init)
            .filter { !$0.hasPrefix("#") && !$0.isEmpty }
    }

    @Test("with nothing shown, it is said as the atoms it is")
    func alone() throws {
        #expect(try Self.lines("fetch 1atp\ncolor yellow, resn ATP and elem C")
                == ["load 1atp", "colour atoms of element C in ATP in yellow"])
    }

    @Test("after a show of the same selection written out, it folds")
    func folds() throws {
        #expect(try Self.lines("""
            fetch 1atp
            show sticks, resn ATP
            color yellow, resn ATP and elem C
            """) == ["load 1atp", "show ATP as sticks with yellow carbons"])
    }

    /// Inversion: the whole selection coloured is still the whole.
    @Test("a colour with no carbon clause is the whole selection")
    func whole() throws {
        #expect(try Self.lines("fetch 1atp\ncolor yellow, resn ATP")
                == ["load 1atp", "colour ATP in yellow"])
    }
}
