// MenuCatalogueTests.swift — every menu item says something the grammar reads.
import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("the menu bar speaks the grammar")
struct MenuCatalogueTests {

    /// **A MENU ITEM THAT NAMES AN UNPARSEABLE SENTENCE IS A DEAD ITEM**, and
    /// nobody finds out until a user clicks it. Since §1 makes every click a
    /// way of TYPING, the catalogue can be checked the same way typing is.
    @Test("every menu item's sentence parses")
    func everySentenceParses() {
        #expect(!MenuCatalogue.all.isEmpty)
        for c in MenuCatalogue.all {
            let parsed = try? Canon.parse(c.sentence)
            #expect(parsed != nil,
                    "\"\(c.title)\" would submit \"\(c.sentence)\", which does not parse")
        }
    }

    /// And it renders back as itself or as its canonical form — a sentence
    /// that parses to something ELSE would put a line in the script the user
    /// did not ask for.
    @Test("every sentence renders to a stable canonical form")
    func rendersStably() {
        for c in MenuCatalogue.all {
            guard let once = (try? Canon.parse(c.sentence))?.render() else {
                continue
            }
            let twice = (try? Canon.parse(once))?.render()
            #expect(twice == once,
                    "\"\(c.sentence)\" renders to \"\(once)\" then \"\(twice ?? "nil")\"")
        }
    }

    /// **AND THE MENUS MUST BE BUILT FROM IT.** A catalogue nothing reads
    /// is this project's signature defect in a new place.
    @Test("the menu bar is built from the catalogue and goes through submit")
    func menusAreWired() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let app = try String(contentsOf: url, encoding: .utf8)

        for menu in ["Select", "Show", "Colour", "Measure"] {
            #expect(app.contains("CommandMenu(\"\(menu)\")"),
                    "there is no \(menu) menu, so those commands are unreachable")
        }
        #expect(app.contains("MenuCatalogue.selectTree")
                && app.contains("MenuCatalogue.showTree")
                && app.contains("MenuCatalogue.colourTree"),
                "the menus no longer read the catalogue, so the tests above cover nothing")

        // **THROUGH THE COMMAND BAR'S OWN PATH, NOT A SECOND ROUTE.** A menu
        // that changed the scene directly would be hidden state — the thing
        // §1 exists to forbid — and would not appear in the script, the
        // margin or the export.
        #expect(app.contains("statementRequested = c.sentence"),
                "a menu item no longer submits its sentence")
        #expect(app.contains("requests.statementRequested = nil"),
                "the shell no longer consumes the request, so an item fires once and sticks")
        #expect(app.contains("submit(line)"),
                "the menu's sentence no longer goes through submit")
    }

    /// No two items may carry the same shortcut, or one of them silently
    /// never fires.
    @Test("no shortcut is claimed twice")
    func shortcutsAreUnique() {
        var seen = Set<String>()
        for c in MenuCatalogue.all {
            guard let k = c.key else { continue }
            let combo = "\(k)-\(c.shift)-\(c.option)"
            #expect(!seen.contains(combo),
                    "\"\(c.title)\" reuses the shortcut \(combo)")
            seen.insert(combo)
        }
    }

    /// **⌘A AND ⌘Z BELONG TO THE SYSTEM.** Select All is the one deliberate
    /// override, because selecting everything IS what ⌘A means here. Nothing
    /// may take ⌘Z, ⌘Q, ⌘W, ⌘H or ⌘S.
    @Test("the catalogue does not steal a system shortcut")
    func leavesSystemShortcutsAlone() {
        let forbidden: Set<Character> = ["z", "q", "w", "h", "s", "x", "c", "v"]
        for c in MenuCatalogue.all {
            guard let k = c.key, !c.shift, !c.option else { continue }
            #expect(!forbidden.contains(k),
                    "\"\(c.title)\" takes ⌘\(k), which belongs to the system")
        }
    }
}

@Suite("the context menu writes sentences too")
struct ContextMenuTests {

    static func app() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **THE VERB NEXT TO ITS OBJECT.** Fable's fourth finding: "Show as"
    /// and "Colour by" sit at the far right, the longest pointer trip from
    /// the molecule, and nothing says what they will act on. A right-click
    /// menu puts the same verbs about 20 pt from the thing they act on, and
    /// NAMES that thing in each title.
    @Test("right-clicking the figure offers verbs that name their object")
    func contextMenuNamesItsObject() throws {
        let app = try Self.app()
        #expect(app.contains(".contextMenu { viewportContextMenu }"),
                "the viewport has no context menu")
        guard let r = app.range(of: "private var viewportContextMenu") else {
            Issue.record("the context menu is gone")
            return
        }
        let body = String(app[r.lowerBound...].prefix(1800))
        #expect(body.contains("sceneState.selected ?? fallback"),
                "the menu does not act on the selection when there is one")
        // And the fallback is the polymer the structure HAS. Hardcoding
        // "the protein" wrote `show the protein as cartoon` on a duplex,
        // which selects nothing — caught by the context-bar test that has
        // guarded exactly this since `LoadDefaults.polymerSubject` existed.
        #expect(body.contains("structure.map(LoadDefaults.polymerSubject)"),
                "the menu assumes a protein instead of asking the structure")
        #expect(body.contains("Show \\(subject) As"),
                "the menu's titles no longer name their object")
        // §1: every route writes a sentence.
        #expect(body.contains("onStatement(\"show \\(subject) as"),
                "the context menu changes the scene without a statement")
        #expect(!body.contains("scene.apply"),
                "the context menu reaches into the scene directly")
    }

    /// Every shape it can build must parse. Checked with a real subject and
    /// with a residue phrase, which is what a selection actually looks like.
    @Test("every sentence the context menu can build parses")
    func contextSentencesParse() {
        let subjects = ["the protein", "the ligand",
                        "residue 10 of chain A", "residues 20 to 40 of chain E"]
        let styles = ["cartoon", "ribbon", "sticks", "spheres",
                      "surface", "lines"]
        let ramps = ["by chain", "by element", "by secondary structure",
                     "by B-factor", "by rainbow"]
        for s in subjects {
            for style in styles {
                let line = "show \(s) as \(style)"
                #expect((try? Canon.parse(line)) != nil, "\(line) does not parse")
            }
            for ramp in ramps {
                let line = "colour \(s) \(ramp)"
                #expect((try? Canon.parse(line)) != nil, "\(line) does not parse")
            }
            for verb in ["hide", "look at"] {
                let line = "\(verb) \(s)"
                #expect((try? Canon.parse(line)) != nil, "\(line) does not parse")
            }
        }
    }
}

/// **THE MENU BAR SAID `the protein` TO A DNA DUPLEX.**
///
/// 24 catalogue items name `the protein`. On 1BNA, a B-DNA dodecamer,
/// every one of them answered "`the protein` selects no atoms" and
/// changed nothing — so Show ▸ Protein as Cartoon did nothing at all on
/// a nucleic-acid entry. The app now substitutes
/// `LoadDefaults.polymerSubject` into menu sentences, which the tool
/// rail had been doing all along.
@Suite("a menu sentence still parses with the polymer it is given")
struct PolymerSubjectSubstitutionTests {

    @Test("every protein item parses for nucleic acid too")
    func substitutionParses() throws {
        var checked = 0
        for c in MenuCatalogue.all where c.sentence.contains("the protein") {
            let swapped = c.sentence.replacingOccurrences(
                of: "the protein", with: "the nucleic acid")
            checked += 1
            #expect(throws: Never.self,
                    "`\(swapped)` fails, so \(c.title) refuses on DNA") {
                _ = try Canon.parse(swapped)
            }
        }
        // **THE POSITIVE CONTROL.** A loop over an empty list passes
        // every assertion in it, so the count is asserted too: this
        // caught nothing unless it actually ran.
        #expect(checked >= 20,
                "only \(checked) name `the protein`; test now vacuous")
    }
}

/// **THE TREES, walked to the bottom.**
///
/// Proposal 1 nests nouns under verbs, so an item can sit three
/// submenus deep. A test over a flat array would check the top level
/// and declare the menu sound.
@Suite("every sentence a menu tree can write is a sentence")
struct MenuTreeTests {

    @Test("every command in every tree parses")
    func everyTreeCommandParses() throws {
        var checked = 0
        for c in MenuCatalogue.treeCommands {
            checked += 1
            #expect(throws: Never.self, "`\(c.sentence)` for \(c.title)") {
                _ = try Canon.parse(c.sentence)
            }
        }
        #expect(checked > 60, "only \(checked) walked; the tree lost items")
    }

    /// **A TEMPLATE IS NOT A SENTENCE, SO IT IS CHECKED AS A SHAPE.**
    /// `select residues with B-factor above ____` cannot parse and must
    /// not be asked to. What has to hold is that filling the blank
    /// makes a sentence — otherwise the menu teaches a line that fails
    /// the moment the user completes it, which is worse than refusing.
    @Test("every fill-in becomes a sentence when its blank is filled")
    func everyTemplateCompletes() throws {
        let fillings = ["30", "1.5", "129"]
        var checked = 0
        for t in MenuCatalogue.treeTemplates {
            #expect(t.contains("____"), "`\(t)` has no blank to fill")
            // One of the fillings must work: they are a number in
            // different guises, which is what every blank here wants.
            let ok = fillings.contains { f in
                (try? Canon.parse(t.replacingOccurrences(of: "____",
                                                         with: f))) != nil
            }
            #expect(ok, "`\(t)` parses with no filling tried")
            checked += 1
        }
        #expect(checked >= 2, "only \(checked) templates; test is vacuous")
    }

    /// **THE MENU'S NAME IS THE FIRST WORD OF THE LINE IT WRITES.**
    /// That is proposal 1's entire promise, and it is the one thing a
    /// reorganisation can quietly break by filing an item in the
    /// nearest-looking place.
    @Test("a verb menu only writes its own verb")
    func verbMenusKeepTheirPromise() throws {
        for (name, entries) in MenuCatalogue.trees
        where name != "Recipes" {
            let verb = name.lowercased()
            for c in entries.flatMap(\.commands) {
                let first = c.sentence.split(separator: " ").first ?? ""
                // Hide is Show's other half and says so in a submenu
                // named Hide; count answers a number like measure does.
                let allowed = [verb, "hide", "count"]
                #expect(allowed.contains(String(first)),
                        "\(name) ▸ \(c.title) writes `\(c.sentence)`")
            }
        }
    }
}

/// **HELP TEACHES WHAT THE MENUS CAN SAY — ALL OF IT.**
///
/// The catalogue was spelled out by hand in four places: `all`,
/// `Help.everySentence`, `Help.examples` and `HelpContent.catalogue`.
/// The sixty-odd sentences the menu trees added reached the menu bar
/// and none of Help, and nothing failed: every existing test asked
/// whether a catalogued sentence parses, and none asked whether Help
/// had heard of it.
@Suite("help teaches the sentences the menus write")
struct HelpKnowsTheTreesTests {

    @Test("a sentence only the trees have is still taught")
    func treeOnlySentenceIsTaught() throws {
        // `select the helices` exists nowhere but `selectTree`.
        let lines = try #require(Help.lines(for: "help helices"))
            .joined(separator: " ")
        #expect(lines.contains("select the helices"),
                "help for `helices` said: \(lines)")
    }

    /// **THE CONTROL.** `mentions` matches whole words, so a help system
    /// that answered every query with every sentence would pass the test
    /// above and teach nothing.
    @Test("help still refuses a word the language does not have")
    func unknownWordStillRefused() throws {
        let lines = try #require(Help.lines(for: "help unicorn"))
            .joined(separator: " ")
        #expect(lines.contains("no sentences"), "said: \(lines)")
    }

    /// Every group the menu bar draws is a group Help reads. A fifth
    /// array added to the bar and not to `groups` is the old defect
    /// returning.
    @Test("every menu group reaches help")
    func everyGroupReachesHelp() {
        let taught = Set(Help.everySentence())
        for (name, entries) in MenuCatalogue.trees {
            for c in entries.flatMap(\.commands) {
                #expect(taught.contains(c.sentence),
                        "\(name) ▸ \(c.title) writes `\(c.sentence)`, which help has never heard of")
            }
        }
    }
}

/// **A STYLE THE GRAMMAR TAKES IS A STYLE A MENU OFFERS.**
///
/// `MenuCatalogue.styles` was six hand-typed strings against `Style`'s
/// fourteen cases, so `worm`, `tube`, `trace`, `dots`, `mesh` and
/// `ball and stick` were sentences the app accepted and no menu named.
/// A hand-typed list cannot be wrong about itself, which is why nothing
/// caught it: every test asked whether the six parse.
@Suite("every style the renderer draws is in a menu")
struct StyleCoverageTests {

    @Test("no renderable style is missing from the menus")
    func allRenderableOffered() {
        let offered = Set(MenuCatalogue.styles)
        for st in Style.allCases where st.isRenderable {
            #expect(offered.contains(st.rawValue),
                    "`show the protein as \(st.rawValue)` draws and no menu offers it")
        }
    }

    /// **THE CONTROL.** A menu that offered everything would pass the
    /// test above and advertise two styles that answer "NOT DRAWN in v1".
    @Test("a style the renderer cannot draw is not offered")
    func unrenderableNotOffered() {
        let offered = Set(MenuCatalogue.styles)
        for st in Style.allCases where !st.isRenderable {
            #expect(!offered.contains(st.rawValue),
                    "`\(st.rawValue)` is offered and answers NOT DRAWN in v1")
        }
        // And there must BE one, or the control is vacuous.
        #expect(Style.allCases.contains { !$0.isRenderable },
                "every style is renderable, so this control proves nothing")
    }

    @Test("ball and stick reads as a menu item, not as a raw value")
    func titleCasing() {
        #expect(MenuCatalogue.menuTitle("ball and stick") == "Ball and Stick")
        #expect(MenuCatalogue.menuTitle("cartoon") == "Cartoon")
    }
}

/// **THE TWO NEW CHANNELS ARE WIRED, asserted the way the first one is.**
///
/// A recipe and a fill-in can only be exercised through the menu bar,
/// which is not in the window and cannot be clicked by a script — so
/// unlike every other surface here, neither can be photographed. These
/// read the app's source for the same three things `ContextMenuTests`
/// already reads for `statementRequested`: the channel is set, consumed,
/// and goes through `submit`.
@Suite("recipes and fill-ins reach the command layer")
struct NewMechanismWiringTests {

    static func app() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("a recipe submits each line and clears its request")
    func recipeWired() throws {
        let app = try Self.app()
        #expect(app.contains("recipeRequested = lines"),
                "nothing sets the recipe channel, so the menu items are dead")
        #expect(app.contains("requests.recipeRequested = nil"),
                "the request is never consumed, so a recipe fires once and sticks")
        #expect(app.contains("for line in lines"),
                "a recipe no longer submits its lines one at a time")
    }

    /// **A FILL-IN MUST NOT SUBMIT.** The template has a blank in it;
    /// submitting would send `… above ____` to the parser, which would
    /// rightly refuse, and the user would see a refusal for a line they
    /// never finished writing.
    @Test("a fill-in lands in the command bar and is not submitted")
    func fillInWired() throws {
        let app = try Self.app()
        #expect(app.contains("draftRequested = template"),
                "nothing sets the draft channel, so the fill-ins are dead")
        #expect(app.contains("utterance = draft"),
                "a fill-in no longer reaches the command bar's own text")
        #expect(app.contains("commandFocused = true"),
                "the cursor is never put in the bar, so the blank cannot be filled")
    }
}
