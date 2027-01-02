import Testing
import GAWPGrammar
@testable import GAWPStyle

/// **THE MODEL'S SENTENCE MUST STILL BE ABOUT WHAT WAS ASKED.**
/// Marc's ruling of 2026-12-30 (`model-guard`). The first three cases
/// are the ones the measurement of 2026-12-29 recorded in `LLM.md`.
@Suite("What stands between the model's sentence and the user")
struct SuggestionGuardTests {

    private func objection(_ request: String, _ offered: String) throws -> String? {
        SuggestionGuard.objection(request: request,
                                  suggestion: [try Canon.parse(offered)])
    }

    @Test("a suggestion that does the opposite is not offered", arguments: [
        ("restore the view named side", "save the view as side"),
        ("save just the waters to a file", "hide water"),
        ("I want to hide chain A", "show chain A"),
        ("turn off the labels", "show the labels"),
        ("select the ligand", "show the ligand"),
        ("show the ligand", "select the ligand"),
        ("please export the figure", "load 1ubq"),
    ])
    func flipped(_ request: String, _ offered: String) throws {
        let why = try #require(try objection(request, offered),
                               "`\(offered)` was offered for “\(request)”")
        #expect(why.contains("the request is to"), "\(why)")
    }

    @Test("a suggestion that lost what the request named is not offered",
          arguments: [
        ("show residue 72 of chain E as sticks", "show residue 72 as sticks", "e"),
        ("colour Lys72 red", "colour residue 27 in red", "72"),
        ("show chains A and B", "show chain A", "b"),
        ("load 1ubq", "load 1atp", "1ubq"),
        ("select the CA atoms", "select the backbone", "ca"),
        ("show ATP as spheres", "show the protein as spheres", "atp"),
        ("select residues 50-60", "select residues 50 to 61", "60"),
        ("select atoms within 4 Å of the ligand",
         "select atoms within 5 Å of the ligand", "4"),
        ("label the O1B atom", "label the ligand", "o1b"),
    ])
    func lost(_ request: String, _ offered: String, _ what: String) throws {
        let why = try #require(try objection(request, offered),
                               "`\(offered)` was offered for “\(request)”")
        #expect(why.contains("`\(what)`"), "\(why)")
    }

    @Test("a faithful suggestion passes", arguments: [
        ("show residue 72 of chain E as sticks",
         "show residue 72 of chain E as sticks"),
        ("colour Lys72 red", "colour residue 72 in red"),
        ("color K72 red", "colour residue 72 in red"),
        ("select residues 50-60", "select residues 50 to 60"),
        ("select atoms within 4.0 Å of the ligand",
         "select atoms within 4 Å of the ligand"),
        ("display the sequence", "show the sequence"),
        ("show the DNA", "show the nucleic acid"),
        ("remove the waters", "hide water"),
        ("open 1ubq", "load 1ubq"),
        ("restore the view named side", "use the view side"),
        ("save this view as side", "save the view as side"),
        ("show me the distance between residue 10 and residue 20",
         "measure the distance between residue 10 and residue 20"),
        ("SHOW THE PROTEIN AS CARTOON", "show the protein as cartoon"),
        ("make it pretty", "show the protein as cartoon"),
        ("select a residue", "select residue 1"),
        ("render a 300 dpi image", "export the figure at 300dpi"),
        // Two that the first run of the guard over the recorded
        // suggestions stopped, wrongly (2027-01-02).
        ("turn off the shadows", "show atoms without shadows"),
        ("ray trace at 2400 by 2400 pixels",
         "compute a ray trace at 2400x2400"),
    ])
    func faithful(_ request: String, _ offered: String) throws {
        #expect(try objection(request, offered) == nil)
    }

    /// Said so that nobody takes the guard for more than it is: a word
    /// that is not an identifier is not checked. This is the third of the
    /// recorded wrong answers, and it still passes.
    @Test("a dropped plain word is not caught, and this says so")
    func notCaught() throws {
        #expect(try objection("hide the protein atoms", "hide the atoms") == nil)
    }

    @Test("what counts as an identifier")
    func identifiers() {
        #expect(SuggestionGuard.identifiers(
            in: "show residue 72 of chain E and the ATP as sticks")
            == ["72", "e", "atp"])
        #expect(SuggestionGuard.identifiers(in: "show the C5' atom of 1atp")
            == ["c5'", "1atp"])
        #expect(SuggestionGuard.identifiers(
            in: "export the DNA as a PDB file") == [])
        #expect(SuggestionGuard.identifiers(in: "make it look nice") == [])
        #expect(SuggestionGuard.identifiers(in: "select residues 50-60")
            == ["50", "60"])
    }

    @Test("a rendered line is handed back, or the reason is said")
    func offered() {
        var said: [String] = []
        #expect(SuggestionGuard.offered("hide water", for: "remove the waters",
                                        say: { said.append($0) }) == "hide water")
        #expect(said.isEmpty)
        #expect(SuggestionGuard.offered("save the view as side",
                                        for: "restore the view named side",
                                        say: { said.append($0) }) == nil)
        #expect(said.count == 1 && said[0].contains("not offered"))
        #expect(SuggestionGuard.offered(nil, for: "anything") == nil)
    }

    private func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { s.apply(try Canon.parse(l)) }
        return s
    }

    @Test("a suggestion that would change nothing is told from one that would")
    func doing() throws {
        let s = try scene(["show the protein as cartoon", "hide water",
                           "colour chain A in red"])
        #expect(!SuggestionGuard.changes(try Canon.parse("hide water"), in: s))
        #expect(!SuggestionGuard.changes(
            try Canon.parse("show the protein as cartoon"), in: s))
        #expect(!SuggestionGuard.changes(
            try Canon.parse("colour chain A in red"), in: s))
        #expect(SuggestionGuard.changes(try Canon.parse("show water"), in: s))
        #expect(SuggestionGuard.changes(
            try Canon.parse("show the protein as sticks"), in: s))
        #expect(SuggestionGuard.changes(
            try Canon.parse("colour chain A in blue"), in: s))
        #expect(SuggestionGuard.changes(
            try Canon.parse("hide the ligand"), in: s))
        #expect(SuggestionGuard.changes(
            try Canon.parse("select chain A"), in: s))
        #expect(SuggestionGuard.changes(
            try Canon.parse("show the legend"), in: s))
        // Not the scene's to answer: passed.
        #expect(SuggestionGuard.changes(
            try Canon.parse("measure the distance between residue 10 and residue 20"),
            in: s))
        #expect(SuggestionGuard.changes(try Canon.parse("load 1ubq"), in: s))
    }

    /// The Qwen path: `CommandLayer.compile` with a translator.
    @Test("the command layer does not pass a translation the guard refuses")
    func compile() throws {
        let request = "retrieve the old camera position known as side"
        // The translator is only asked about what the grammar cannot
        // read, so a request that parses would test nothing here.
        try #require((try? Canon.parse(request)) == nil,
                     "the grammar reads “\(request)” now; pick another")
        let flipped = CommandLayer.compile(
            request, translate: { _ in "save the view as side" },
            model: "test")
        #expect(flipped.lines.isEmpty, "\(flipped.lines)")
        #expect(flipped.notes.contains { $0.contains("is not shown") },
                "\(flipped.notes)")
        // The canonical spelling, which is all the layer takes from a model.
        let restoring = try Canon.parse("use the view side").render()
        let kept = CommandLayer.compile(
            request, translate: { _ in restoring }, model: "test")
        #expect(kept.lines == [restoring],
                "\(kept.lines) \(String(describing: kept.problem))")
    }
}
