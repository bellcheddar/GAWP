import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **`count` INSIDE A SCRIPT, WHERE `it` AND `the selection` MEAN
/// SOMETHING.**
///
/// Until 2026-12-29 every test of `CountDispatch` handed it one statement
/// and a structure, which is the one case that worked. In a script, `count
/// atoms in selection` printed nothing at all — see `ScriptContext`. These
/// run the statement where it is written.
@Suite("a count, where it is written")
struct ScriptContextTests {

    static let kinase: Structure = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        // A fixture that will not read is a broken checkout, not a case.
        return try! MMCIFReader().read(contentsOf: url)
    }()

    /// The number the LAST line of a script counts, as written, or nil
    /// when it has no answer. "336 atoms" → "336".
    static func last(_ lines: [String]) throws -> String? {
        let statements = try lines.map { try Canon.parse($0) }
        let value = CountDispatch.evaluate(
            statements[statements.count - 1], in: kinase,
            after: Array(statements.dropLast()))?.value
        return value?.split(separator: " ").first.map(String.init)
    }

    @Test("the selection is what the last select came to")
    func theSelection() throws {
        #expect(try Self.last(["select atoms named CA in chain E",
                               "count atoms in selection"]) == "336")
    }

    /// The control: with nothing before it there is nothing selected, and
    /// the answer is nil rather than every atom or zero.
    @Test("and with nothing selected there is no answer")
    func nothingSelected() throws {
        #expect(try Self.last(["count atoms in selection"]) == nil)
        #expect(try Self.last(["select the ligand", "select nothing",
                               "count atoms in selection"]) == nil)
    }

    @Test("a pronoun is what the last statement was about")
    func thePronoun() throws {
        #expect(try Self.last(["select atoms named CA in chain E",
                               "show the ligand as sticks",
                               "count atoms in it"]) == "31")
    }

    /// The name holds what `that` was WHEN it was given, not what it is
    /// when the name is used.
    @Test("a name keeps the atoms it was given")
    func aGivenName() throws {
        let script = ["select atoms named CA in chain E",
                      "call that the trace",
                      "select the ligand"]
        #expect(try Self.last(script + ["count the trace"]) == "336")
        #expect(try Self.last(script + ["count atoms in the trace"]) == "336")
        #expect(try Self.last(script + ["count atoms in selection"]) == "31")
    }

    /// **`residues in selection` ARE WHOLE RESIDUES.** 336 Cα atoms belong
    /// to 336 residues of 2,777 atoms. The filter used to intersect, which
    /// gave 336 back — `atoms in selection` under another name.
    @Test("residues in a selection of atoms are the whole residues")
    func wholeResidues() throws {
        let script = ["select atoms named CA in chain E",
                      "select residues in selection"]
        #expect(try Self.last(script + ["count atoms in selection"]) == "2777")
    }

    @Test("and chains in it are the whole chain")
    func wholeChains() throws {
        let whole = try Self.last(["select chain E", "count atoms in selection"])
        let grown = try Self.last(["select atoms named CA in residue 72",
                                   "select chains in selection",
                                   "count atoms in selection"])
        #expect(whole != nil && grown == whole,
                "chain E is \(whole ?? "nil"), grown from one atom \(grown ?? "nil")")
    }

    /// The control for the two above: `atoms in selection` still
    /// intersects, so the expansion is the noun's doing.
    @Test("atoms in a selection are still only those atoms")
    func atomsStayAtoms() throws {
        #expect(try Self.last(["select atoms named CA in chain E",
                               "select atoms in selection",
                               "count atoms in selection"]) == "336")
    }

    /// `in selection` and `in the selection` are one phrase. The second
    /// answered "nothing in this structure is called 'the selection'".
    @Test("the article does not change what a selection is")
    func theArticle() throws {
        #expect(try Self.last(["select the ligand",
                               "count atoms in the selection"]) == "31")
    }
}

/// **A SCOPE IS READ, OR THE ANSWER SAYS IT WAS NOT.**
@Suite("compute, over what the sentence names")
struct ComputeScopeTests {

    static func run(_ line: String) throws -> ComputeDispatch.Result? {
        ComputeDispatch.evaluate(try Canon.parse(line),
                                 in: ScriptContextTests.kinase)
    }

    /// `of X` is inside the OBJECT, not a modifier, and was not read: the
    /// ligand, chain E and everything all printed 15,573 Å².
    @Test("`of` names a scope, and the number is that scope's")
    func ofIsAScope() throws {
        let all = try #require(try Self.run("compute SASA"))
        let ligand = try #require(try Self.run("compute SASA of the ligand"))
        #expect(ligand.scope == "the ligand")
        #expect(ligand.summary.contains("over the ligand"), "\(ligand.summary)")
        #expect(ligand.summary != all.summary
                    .replacingOccurrences(of: "everything", with: "the ligand"),
                "the ligand's area is the whole structure's: \(ligand.summary)")
    }

    /// A scope that names nothing used to fall back to every atom and
    /// print the scope's name beside that number.
    @Test("a scope that names nothing is not the whole structure")
    func aScopeOfNothing() throws {
        let r = try #require(try Self.run("compute SASA of the foo"))
        #expect(r.summary.contains("NOT RUN"), "\(r.summary)")
        #expect(!r.summary.contains("Å²"), "\(r.summary)")
    }

    @Test("the surface area is the accessible one")
    func surfaceArea() throws {
        let r = try #require(try Self.run(
            "compute the surface area of the protein"))
        #expect(r.summary.hasPrefix("SASA "), "\(r.summary)")
        #expect(r.scope == "the protein")
    }
}

/// **THE DEFAULT AN INTERACTION IMPLIES, AND WHAT A REPORT MAY SAY.**
@Suite("what a statement implies, and what is said of it")
struct ImpliedAndSaidTests {

    /// `hydrogen bonds to the ligand` is `between the ligand and atoms not
    /// in the ligand`. The implied line took the second operand and wrote
    /// `show sidechains touching atoms not in the ligand as sticks`, which
    /// the engine refuses.
    @Test("the residues an interaction is to are the ones at the ligand")
    func impliedPartner() throws {
        let st = try Canon.parse(
            "measure hydrogen bonds between the ligand and atoms not in the ligand")
        #expect(LoadDefaults.impliedLines(for: st)
                == ["show sidechains touching the ligand as sticks"])
        // The control: a named far side is still the far side.
        let named = try Canon.parse(
            "measure hydrogen bonds between the protein and the ligand")
        #expect(LoadDefaults.impliedLines(for: named)
                == ["show sidechains touching the ligand as sticks"])
    }

    static func notices(_ line: String) throws -> [UnappliedStatements.Notice] {
        let s = ScriptContextTests.kinase
        let engine = SelectionEngine(structure: s)
        return UnappliedStatements.forEmptyResolution(
            statements: [try Canon.parse(line)],
            resolve: { _, object, _ in
                do { return .count(try engine.resolve(object).count) }
                catch let e as SelectionError { return .refused(e.description) }
                catch { return .count(1) }
            })
    }

    /// Each of these printed *not applied — … is not an atom selection*
    /// directly above the renderer's line saying it had been drawn.
    @Test("a thing the renderer draws is not reported as not applied", arguments: [
        "show the unit cell", "show the map", "hide the map",
        "show the ramachandran",
    ])
    func drawnThingsAreNotNoticed(_ line: String) throws {
        let got = try Self.notices(line)
        #expect(got.isEmpty, "\(got)")
    }

    /// `show the surface, 50% transparent` printed *not applied — 'the
    /// surface' is not an atom selection* above `transparent the surface
    /// at 50%`.
    @Test("a style made transparent is not reported as not applied")
    func transparentStyle() throws {
        let got = try Self.notices("show the surface, 50% transparent")
        #expect(got.isEmpty, "\(got)")
        // The control: the same object WITHOUT the transparency is still
        // a sentence about no atoms, and still says so.
        let empty = try Self.notices("show residue 9999, 50% transparent")
        #expect(!empty.isEmpty, "an empty selection made transparent was not noticed")

        // And a style that is coloured: `colour the surface by
        // hydrophobicity` printed the same false line above `colour by
        // hydrophobicity → 4 distinct over 3070 atoms`.
        let coloured = try Self.notices("colour the surface by hydrophobicity")
        #expect(coloured.isEmpty, "\(coloured)")
        let sharpened = try Self.notices("sharpen the map")
        #expect(sharpened.isEmpty, "\(sharpened)")
        // The control: colouring something that is not there still says so.
        let absent = try Self.notices("colour residue 9999 by hydrophobicity")
        #expect(!absent.isEmpty, "an empty selection that was coloured was not noticed")
    }

    /// `hide`, with nothing after it, ran and printed nothing.
    @Test("a bare verb says it named nothing", arguments: [
        "show", "hide", "colour", "label", "select",
    ])
    func bareVerb(_ line: String) throws {
        let got = try Self.notices(line)
        #expect(got.count == 1, "\(got)")
        #expect(got.first?.reason.contains("names nothing") == true,
                "\(got)")
    }

    /// The control: a clause with no object is about what is on screen,
    /// and is not told it named nothing.
    @Test("and a clause with no object is a different sentence")
    func clauseWithNoObject() throws {
        let got = try Self.notices("show, 50% transparent")
        #expect(!got.contains { $0.reason.contains("names nothing") },
                "\(got)")
    }

    /// The control: a selection that really is empty is still noticed.
    @Test("and an empty selection still is")
    func emptyIsStillNoticed() throws {
        let n = try Self.notices("show residue 9999 as sticks")
        #expect(n.count == 1 && !n[0].alreadySo, "\(n)")
    }

    /// 1ATP's assembly is its deposited chains: `show the biological
    /// assembly` asks for what is on screen.
    @Test("an assembly already on screen is already so, not unapplied")
    func assemblyIsAlreadySo() throws {
        let n = try Self.notices("show the biological assembly")
        #expect(n.count == 1 && n[0].alreadySo, "\(n)")
        let line = UnappliedStatements.lines(n).first ?? ""
        #expect(line.contains("already so —"), "\(line)")
        #expect(!line.contains("not applied"), "\(line)")
        // Hiding it is a different sentence, and is not "already so".
        let hidden = try Self.notices("hide the biological assembly")
        #expect(hidden.allSatisfy { !$0.alreadySo }, "\(hidden)")
    }
}

/// **WHAT THE COMMAND BAR TAKES THAT A SCRIPT LINE DOES NOT.**
@Suite("typed sentences that are more than one line")
struct TypedExpansionTests {

    func lines(_ said: String) -> [String] {
        CommandLayer.compile(said, cameraDistance: 40).lines
    }

    @Test("two sentences joined by `and` are two lines", arguments: [
        ("hide the water and show the ligand as sticks",
         ["hide the water", "show the ligand as sticks"]),
        ("select chain E and colour it in blue",
         ["select chain E", "colour it in blue"]),
    ])
    func joinedByAnd(_ said: String, _ expected: [String]) {
        #expect(lines(said) == expected)
    }

    /// **AN `and` INSIDE A SENTENCE IS NOT A JOIN.** The split is tried
    /// only where the right side opens with a verb, and only after the
    /// whole line has failed.
    @Test("an `and` that belongs to the sentence stays in it", arguments: [
        ("measure the distance between ATP and residue 72",
         ["measure the distance between ATP and residue 72"]),
        ("measure hydrogen bonds between the protein and the ligand",
         ["measure hydrogen bonds between the protein and the ligand"]),
    ])
    func andInsideASentence(_ said: String, _ expected: [String]) {
        #expect(lines(said) == expected)
    }

    @Test("a half that does not compile sinks the whole sentence")
    func oneBadHalf() {
        let echo = CommandLayer.compile("hide the water and frobnicate it",
                                        cameraDistance: 40)
        #expect(echo.lines.isEmpty, "\(echo.lines)")
        #expect(echo.problem != nil)
    }

    @Test("naming an object runs as the two lines the parser named")
    func namingAnObject() {
        #expect(lines("name chain I the inhibitor peptide")
                == ["select chain I",
                    "call the selection the inhibitor peptide"])
    }

    @Test("`only` may come last", arguments: [
        "show the helices only", "show only the helices",
    ])
    func onlyLast(_ said: String) {
        #expect(lines(said) == ["hide atoms not in the helices",
                                "show the helices"])
    }

    /// ChimeraX's `zoom 2`: twice as large is half as far.
    @Test("a zoom by a factor divides the distance", arguments: [
        ("zoom 2", "zoom the view to 20 angstroms"),
        ("zoom 0.5", "zoom the view to 80 angstroms"),
        ("zoom by a factor of 4", "zoom the view to 10 angstroms"),
        ("zoom out 2 times", "zoom the view to 80 angstroms"),
    ])
    func zoomByAFactor(_ said: String, _ expected: String) {
        #expect(lines(said) == [expected])
    }

    @Test("and a factor of nothing is not a zoom", arguments: [
        "zoom 0", "zoom -2",
    ])
    func zoomByNothing(_ said: String) {
        #expect(CommandLayer.relativeZoom(said, from: 40) == nil)
    }

    // ── starting again ──────────────────────────────────────────────────

    @Test("starting again is the reset action, not a statement", arguments: [
        "start over", "start from scratch", "reset everything",
        "new session", "close the structure",
    ])
    func startingAgain(_ said: String) {
        guard case .reset? = CommandLayer.typedAction(said) else {
            Issue.record("\(said) → \(String(describing: CommandLayer.typedAction(said)))")
            return
        }
    }

    /// **A BARE `reset` IS NOT ONE OF THEM.** It has meant `look at atoms`
    /// — reset the VIEW — since the camera verbs were written, and
    /// emptying someone's session for a word that used to recentre it
    /// would be the worst available reading.
    @Test("a bare reset still only resets the view", arguments: [
        "reset", "reset the view",
    ])
    func bareResetIsTheView(_ said: String) {
        if case .reset? = CommandLayer.typedAction(said) {
            Issue.record("\(said) empties the session")
        }
    }
}


/// **A SCRIPT THAT SAYS `export` WRITES A FILE, AND THIS IS ITS NAME.**
///
/// `gawp-cli run fig.gawp --export nature-single` wrote nothing unless
/// `--out` was also given, whatever the script said. When the statement
/// was made enough, the first version returned the script's stem with no
/// extension, and the writer — which takes its format from the extension
/// — wrote a PNG called `fig`. Thirteen exports in the corpus were scored
/// silent for it, correctly.
@Suite("where a script's own export goes")
struct ImpliedExportTests {

    func path(_ body: String) throws -> String? {
        ImpliedExport.path(for: try Script.parse("load 1ubq\n" + body + "\n"),
                           scriptAt: "/work/fig.gawp")
    }

    @Test("the script's stem, in the format the statement names", arguments: [
        ("export", "/work/fig.png"),
        ("export as pdf", "/work/fig.pdf"),
        ("export as svg", "/work/fig.svg"),
        ("export at 1200x900", "/work/fig.png"),
    ])
    func stemAndFormat(_ line: String, _ expected: String) throws {
        #expect(try path(line) == expected)
    }

    @Test("every implied path has an extension the writer knows")
    func alwaysAnExtension() throws {
        for line in ["export", "export as pdf", "export as tiff",
                     "export at 600 dpi"] {
            let got = try #require(try path(line))
            let ext = (got as NSString).pathExtension
            #expect(ImpliedExport.formats.contains(ext),
                    "`\(line)` implied `\(got)`, which the writer would name by no format")
        }
    }

    /// `export with transparent background` wrote a white-ground figure
    /// and said nothing about the clause. It was refused, by the rule both
    /// binaries read, and a refused export implies no file.
    ///
    /// 2026-12-31: that clause is READ now (`TransparentGround`), so it
    /// has moved to the controls and the refused one is a clause nothing
    /// reads. The rule is the same rule.
    @Test("a clause an export does not take is refused, and writes nothing")
    func unknownExportClause() throws {
        let st = try Canon.parse("export with a drop shadow")
        let why = try #require(UnknownClause.refusal(for: st))
        #expect(why.contains("colour the background"), "\(why)")
        #expect(why.contains("with a transparent background"), "\(why)")
        #expect(try path("export with a drop shadow") == nil)
        // The controls: what an export does take, and the one clause
        // that is true of every export.
        for ok in ["export at 1200x900", "export as pdf", "export at 600 dpi",
                   "export with ray tracing",
                   "export with transparent background",
                   "export as png with a transparent background"] {
            let st = try Canon.parse(ok)
            #expect(UnknownClause.refusal(for: st) == nil,
                    "`\(ok)` was refused: \(UnknownClause.refusal(for: st) ?? "")")
        }
    }

    /// A script that writes coordinates or saves its session has not
    /// asked for a picture, and must not start getting one.
    @Test("an export of something else implies no figure", arguments: [
        "export the structure as pdb", "show the protein as cartoon",
    ])
    func notAFigure(_ line: String) throws {
        #expect(try path(line) == nil)
    }
}
