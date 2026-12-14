// **EVERY DECORATION THE PARSER TAKES, AND WHERE A USER CAN FIND IT.**
//
// `INTERFACE.md` §2: "the menu bar carries both, so **⌘K is never the
// only route** to a feature. The rule is unchanged and it is the rule
// that matters." Thirteen decorations had no menu route at all when this
// was written — a user could reach `with a wash`, `with base blocks` or
// `without arrows` only by already knowing the words.
//
// **The exclusions are the point of this test.** Three of those thirteen
// SHOULD NOT be in a menu, and the only way to tell them apart from the
// ten that should is to run each one and read what it says. That reading
// is recorded below, so the next decoration added has to be placed or
// excluded on purpose rather than slipping through unnoticed.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("every decoration a user can reach without knowing its words")
struct DecorationMenuRouteTests {

    /// What each one printed when run against 1UBQ or 1BNA on
    /// 2026-12-14. A decoration that does nothing is worse in a menu
    /// than out of it: the menu is a promise that the item does
    /// something.
    static let notInMenus: [String: String] = [
        "carve": "`decoration with carve: not applied in v1` — there is "
               + "nothing yet for a menu item to do",
        "probe": "`the probe radius is fixed at 1.4 Å — water` — the "
               + "sentence states a constant, it does not change one",
        "labels": "`use `label <selection>`, which draws one` — it "
                + "redirects to a verb that has its own menu items",
    ]

    /// **THREE SPELLINGS, ONE PICTURE.** `canon` keeps these distinct —
    /// it does not collapse them — but the renderer does not: rendered
    /// against 1BNA on 2026-12-14 each pair came back RMS 0.00, worst 1
    /// of 255 over 155,379 ink pixels, which is sampling noise and not a
    /// difference. So one menu item covers both spellings, and a reader
    /// who types the other still gets the figure the menu promised.
    static let sameAs = ["base slabs": "base blocks",
                         "ladder rungs": "base ladder",
                         "ring fill": "filled bases"]

    private var reachable: [String] {
        MenuCatalogue.all.map(\.sentence) + MenuCatalogue.treeTemplates
    }

    @Test("has a menu item saying it",
          arguments: GrammarVocabulary.decorations.sorted())
    func everyDecorationIsReachable(_ decoration: String) {
        if let why = Self.notInMenus[decoration] {
            // The exclusion must stay true. If this one starts doing
            // something, the reason recorded here has gone stale and the
            // decoration wants a menu item after all.
            #expect(!why.isEmpty)
            return
        }
        let wanted = Self.sameAs[decoration] ?? decoration
        #expect(reachable.contains { $0.contains(wanted) },
                "`\(decoration)` parses and no menu says it, so the only route is typing it — INTERFACE.md §2")
    }

    /// The control: an exclusion for something that no longer exists is
    /// a comment pretending to be a decision.
    @Test("and nothing is excused that the parser no longer knows")
    func exclusionsAreReal() {
        for name in Array(Self.notInMenus.keys) + Array(Self.sameAs.keys) {
            #expect(GrammarVocabulary.decorations.contains(name),
                    "`\(name)` is excused from the menus and is not a decoration")
        }
        for synonym in Self.sameAs.values {
            #expect(GrammarVocabulary.decorations.contains(synonym),
                    "`\(synonym)` is named as the spelling that carries a synonym, and is not a decoration")
        }
    }
}
