import Testing
@testable import GAWPGrammar
@testable import GAWPStyle

/// **UNDO IS DROPPING THE LAST LINE AND REPLAYING, AND `help` IS GENERATED.**
///
/// Marc asked for both on 2026-11-27, having declined both the day before:
/// with the tool rail gone and typing the only way in, a person's first
/// minute is a blank command bar, and their first mistake has no way back.
@Suite("undo, redo and help")
struct UndoRedoAndHelpTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    private func workspace(_ lines: [String]) throws -> ScriptWorkspace {
        var w = ScriptWorkspace()
        for l in lines { _ = w.append(try Canon.parse(l)) }
        return w
    }

    /// **THERE IS NOTHING TO INVERT.** §1 makes the script the state and §6
    /// promises replay gives an identical figure, so dropping the line and
    /// replaying IS the undo. The test is that the scene after an undo is
    /// the scene the shorter script builds — not that some inverse was
    /// applied correctly.
    @Test("undo leaves exactly the scene the shorter script builds")
    func undoIsReplay() throws {
        let lines = [
            "load 1atp",
            "show the protein as cartoon",
            "colour the protein by chain",
            "colour the protein deep blue",
        ]
        var w = try workspace(lines)
        let undone = w.undoLast()
        #expect(undone?.render() == "colour the protein in deep blue",
                "undid \(undone?.render() ?? "nothing")")
        #expect(w.cards.count == 3)

        // The scene replay gives, against the scene built from the first
        // three lines alone.
        var afterUndo = JournalledScene()
        for c in w.cards { afterUndo.apply(c.statement) }
        var fromScratch = JournalledScene()
        for l in lines.dropLast() {
            fromScratch.apply(try Canon.parse(l))
        }
        #expect(afterUndo.scene.script == fromScratch.scene.script,
                "replay gave \(afterUndo.scene.script)")
    }

    /// **A `load` IS NOT UNDONE.** Dropping it would leave a structure on
    /// screen that the script does not name — state with no statement behind
    /// it, which is the one thing §1 forbids outright.
    @Test("a load is not undone, and the menu does not claim it can")
    func aLoadStays() throws {
        var w = try workspace(["load 1atp"])
        #expect(w.canUndo == false)
        #expect(w.undoLast() == nil)
        #expect(w.cards.count == 1, "the load was taken out anyway")

        // With something after it, that something undoes and the load stays.
        var w2 = try workspace(["load 1atp", "show the protein as cartoon"])
        #expect(w2.canUndo)
        #expect(w2.undoLast() != nil)
        #expect(w2.canUndo == false)
        #expect(w2.cards.count == 1)
    }

    @Test("nothing to undo in an empty script")
    func emptyScript() {
        var w = ScriptWorkspace()
        #expect(w.canUndo == false)
        #expect(w.undoLast() == nil)
    }

    /// Undo then redo is the script it started with, which is the property
    /// that makes the pair safe to use on a figure you care about.
    @Test("undo then redo is where you were")
    func undoThenRedo() throws {
        let lines = ["load 1atp", "show the protein as cartoon",
                     "colour the protein by chain"]
        var w = try workspace(lines)
        let before = w.cards.map(\.line)
        guard let undone = w.undoLast() else {
            Issue.record("nothing was undone")
            return
        }
        #expect(w.cards.map(\.line) != before)
        _ = w.append(undone)
        #expect(w.cards.map(\.line) == before,
                "after redo the script is \(w.cards.map(\.line))")
    }

    /// **A NEW STATEMENT CLEARS THE REDO STACK.** A redo applied after the
    /// script has moved on would put a line back into a figure it was never
    /// part of. Checked at the source, because the stack lives in the view.
    @Test("a new statement clears the redo stack")
    func submitClearsRedo() throws {
        let src = try Self.app()
        guard let r = src.range(of: "private func submit(_ statement: String)")
        else {
            Issue.record("the app has no submit(_:)")
            return
        }
        // **THE FUNCTION, NOT THE FIRST 600 CHARACTERS.**
        //
        // This read `.prefix(600)`, and on 2026-11-28 a comment added at the
        // top of `submit` pushed the line it looks for past that window: the
        // test failed while the code was correct. A fixed byte window is a
        // test of the formatting, which `AppSurfaceTests` has its own
        // warning about — so the body is taken to the next declaration
        // instead, which is what "in `submit`" actually means.
        let rest = src[r.upperBound...]
        let end = rest.range(of: "\n    private func ")?.lowerBound
            ?? rest.endIndex
        let body = String(rest[..<end])
        #expect(body.contains("redoStack.removeAll()"),
                "a new statement does not clear the redo stack")
    }

    /// **⌘Z IS WIRED, and to the replay rather than to a second path.**
    @Test("the menu items reach the replay")
    func theMenuItems() throws {
        let src = try Self.app()
        #expect(src.contains("CommandGroup(replacing: .undoRedo)"),
                "SwiftUI's own greyed-out Undo is still in the Edit menu")
        for (item, key) in [("Undo", "keyboardShortcut(\"z\")"),
                            ("Redo", "modifiers: [.command, .shift]")] {
            guard let r = src.range(of: "Button(\"\(item)\")") else {
                Issue.record("there is no \(item) item")
                continue
            }
            let body = String(src[r.upperBound...].prefix(200))
            #expect(body.contains(key), "\(item) is not on its shortcut")
        }
        // And both go through the replay the script editor already uses.
        for f in ["private func undoLastStatement()",
                  "private func redoLastStatement()"] {
            guard let r = src.range(of: f) else {
                Issue.record("\(f) does not exist")
                continue
            }
            let body = String(src[r.upperBound...].prefix(1400))
            #expect(body.contains("rebuildFromScript()"),
                    "\(f) does not replay the script")
        }
    }

    // MARK: help

    /// **GENERATED, NOT WRITTEN.** Every sentence help offers comes from
    /// `MenuCatalogue`, which `MenuCatalogueTests` runs through
    /// `Canon.parse` — so help cannot suggest a sentence the grammar
    /// refuses. This is the check that keeps it that way.
    @Test("every sentence help offers actually parses")
    func helpSuggestsOnlyRealSentences() throws {
        var offered: [String] = []
        for text in ["help", "?", "help colour", "help water", "help protein",
                     "help select"] {
            let lines = try #require(Help.lines(for: text))
            offered += lines
        }
        for line in offered {
            let t = line.trimmingCharacters(in: .whitespaces)
            // The prose lines are not sentences; the indented ones are.
            guard line.hasPrefix("  "), !t.isEmpty else { continue }
            let parses = (try? Canon.parse(t)) != nil
            #expect(parses, "help offers `\(t)`, which does not parse")
        }
    }

    @Test("help lists every verb, so a verb added tomorrow appears today")
    func helpListsTheVerbs() throws {
        let lines = try #require(Help.lines(for: "help")).joined(separator: " ")
        for verb in Verb.allCases {
            #expect(lines.contains(verb.canonical),
                    "help does not mention `\(verb.canonical)`")
        }
        #expect(lines.contains("\(Verb.allCases.count) verbs"),
                "help does not count the verbs it lists")
    }

    /// `help <word>` answers with the sentences that word appears in, which
    /// is more use than a definition: somebody typing it wants to know what
    /// they can say next.
    @Test("help on a word gives sentences with that word in")
    func helpOnAWord() throws {
        let colour = try #require(Help.lines(for: "help colour"))
        #expect(colour.contains { $0.contains("colour the protein by chain") },
                "got \(colour)")
        // Whole words only: `help c` must not match every sentence with a c.
        let c = try #require(Help.lines(for: "help c"))
        #expect(c.first?.contains("no sentences") == true, "got \(c)")
        // **`help spin` NOW DEMONSTRATES IT, 2026-11-28.** This asserted
        // the apology — "`spin` is one of GAWP's verbs, and no example
        // sentence here uses it yet" — which was the honest answer while
        // the menus were help's only source and the menus name seven of
        // the twenty-six verbs. `MenuCatalogue.examples` supplies the other
        // nineteen, so the branch this line was testing is now reached only
        // by a verb with no example at all.
        let spin = try #require(Help.lines(for: "help spin"))
        #expect(spin.contains { $0.contains("spin about y for 10 seconds") },
                "got \(spin)")
        #expect(spin.first?.contains("no example sentence") != true,
                "help spin still apologises: \(spin)")
    }

    /// **AND THE HELP MENU REACHES IT.** SwiftUI's default Help item opens
    /// a help book GAWP does not ship: it was in the menu bar, and it did
    /// nothing. The conventional place a Mac user looks now types the thing
    /// a GAWP user would type.
    ///
    /// **IT OPENS THE PAGE NOW.** Marc, 2026-12-03: *"clicking this
    /// should replace the splash screen with a single page of
    /// documentation"*. It used to type `help` into the script, which
    /// wrote a card of text into the figure's own record — and help is
    /// not something the figure did. All three ways in (this menu, the
    /// splash's link and the canvas's link) set the one `showingHelp`,
    /// so none of them can drift from the others.
    @Test("the Help menu types the sentence")
    func theHelpMenu() throws {
        let src = try Self.app()
        #expect(src.contains("CommandGroup(replacing: .help)"),
                "SwiftUI's own Help item is still in the menu bar")
        guard let r = src.range(of: "Button(\"What You Can Say\")") else {
            Issue.record("there is no Help item")
            return
        }
        let body = String(src[r.upperBound...].prefix(200))
        #expect(body.contains("showingHelp = true"),
                "the Help item does not open the help page")
        // And the page is reachable from the canvas too, which is the
        // half a menu item cannot cover.
        #expect(src.contains("HelpPage(theme:"),
                "nothing in the app draws the help page")
    }

    /// **IT IS NOT A VERB AND MUST NOT BECOME ONE.** `help` changes nothing
    /// and writes no line, so putting it in the grammar would add a word to
    /// the decoding automaton for something that is not a statement about a
    /// molecule.
    @Test("help is not in the grammar, and is answered before the parser")
    func helpIsNotAVerb() {
        #expect(!Verb.allCases.contains { $0.canonical == "help" })
        #expect(throws: GrammarError.self) { try Canon.parse("help") }
        let echo = CommandLayer.compile("help")
        #expect(echo.lines.isEmpty, "help compiled to \(echo.lines)")
        guard case .answered(let text)? = echo.problem else {
            Issue.record("help came back as \(String(describing: echo.problem))")
            return
        }
        #expect(text.contains("driven by sentences"))
        // And a sentence that merely CONTAINS the word is not help.
        #expect(Help.lines(for: "show the helper") == nil)
        #expect(Help.lines(for: "select helix 3") == nil)
    }
}

/// **`undo`, `redo` AND `pan left` AS WORDS A USER TYPES, 2026-11-28.**
///
/// ⌘Z and ⇧⌘Z have worked since 1.3 and the menu says so; typing the word
/// the menu shows you answered *"'undo' is not one of the 26 verbs"*. §4's
/// verb list stays closed, and for a better reason than that it is closed: a
/// verb writes a statement into the script, and `undo` changes the SCRIPT. A
/// line reading `undo` in a figure's own recipe would be a statement about
/// editing rather than about a molecule.
///
/// So all three are resolved in `submit` — the function a typed line and a
/// menu click both reach — and `gawp-cli` still refuses them in a FILE,
/// which is correct rather than an oversight: `Script.parse` throws on
/// `undo`, so no `.gawp` file can contain one.
@Suite("the words that are not verbs reach their action")
struct TypedActionTests {

    /// The interception is in `submit`, and it is before the redo stack is
    /// cleared — otherwise typing `redo` would clear what it was about to
    /// put back.
    @Test("undo and redo are intercepted before the redo stack is cleared")
    func interceptedEarly() throws {
        let src = try UndoRedoAndHelpTests.app()
        let submitAt = try #require(
            src.range(of: "private func submit(_ statement: String) {"))
        let tail = src[submitAt.upperBound...]
        let undoAt = try #require(tail.range(of: "undoLastStatement()"),
                                  "submit does not reach undo")
        let clearAt = try #require(tail.range(of: "redoStack.removeAll()"),
                                   "submit no longer clears the redo stack")
        #expect(undoAt.lowerBound < clearAt.lowerBound,
                "`redo` clears the stack it is about to read from")
    }

    /// `pan left` is resolved through the shared arithmetic rather than a
    /// second copy of it in the app.
    @Test("the app resolves a pan through CommandLayer")
    func panGoesThroughTheLibrary() throws {
        let src = try UndoRedoAndHelpTests.app()
        #expect(src.contains("CommandLayer.relativePan("),
                "the app no longer uses the shared pan arithmetic")
        #expect(src.contains("FrameCounter.shared.cameraTarget = "),
                "nothing publishes the camera target the pan needs")
    }

    /// **AND A FILE CANNOT CONTAIN ONE.** This is what makes the app's
    /// interception safe: the words never reach a script.
    @Test("a script cannot contain undo, redo or a relative pan")
    func filesRefuseThem() {
        for line in ["undo", "redo", "pan left"] {
            #expect((try? Canon.parse(line)) == nil,
                    "`\(line)` parses, so a .gawp file could contain it")
        }
    }
}
