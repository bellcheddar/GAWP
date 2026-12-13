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
        #expect(app.contains("MenuCatalogue.select")
                && app.contains("MenuCatalogue.show")
                && app.contains("MenuCatalogue.colour"),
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
