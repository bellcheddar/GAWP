// **"⌘K IS NEVER THE ONLY ROUTE TO A FEATURE."**
//
// `INTERFACE.md` §2, which says of itself: "The rule is unchanged and it
// is the rule that matters; only what satisfies it moved." The tool rail
// and the workspace tabs were deleted and the menu bar took over the job
// of advertising what GAWP can do.
//
// It was not doing that job. Not one decoration appeared in any menu —
// not `with shadows`, not `with carbons`, not `with outlines` — and
// neither did the five §6 lighting presets, four of which had no
// sentence at all until today. A feature you can only find by already
// knowing its words is a feature the rule says must not exist.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("every lighting preset can be found without typing")
struct LightingHasAMenuRouteTests {

    /// The sentences the menus can write, flattened — the same list Help
    /// teaches from, so an item added here is taught as well as tested.
    private var sentences: [String] {
        MenuCatalogue.all.map(\.sentence)
    }

    @Test("all five §6 presets have a menu item",
          arguments: Lighting.allCases)
    func everyPresetIsInAMenu(_ l: Lighting) {
        // `ambient only` is spoken as `with ambient occlusion` — §6 pairs
        // that phrase with `clay`, and it is what a reader of figures
        // would say. Every other preset is `with <name> lighting`.
        let phrase = l == .ambientOnly
            ? "with ambient occlusion" : "with \(l.rawValue) lighting"
        #expect(sentences.contains { $0.hasSuffix(phrase) },
                "no menu item says `\(phrase)`, so the only route to \(l) is typing it")
    }

    /// The control: a menu item that cannot be said is not a menu item.
    /// `MenuCatalogueTests` asserts this for the whole catalogue; here it
    /// is asserted for the lighting items alone, so a preset renamed in
    /// §6 and not here fails on the sentence rather than on the label.
    @Test("and each of those sentences parses")
    func theLightingSentencesParse() throws {
        let lighting = sentences.filter {
            $0.contains(" lighting") || $0.contains("ambient occlusion")
        }
        #expect(lighting.count >= Lighting.allCases.count,
                "only \(lighting.count) lighting sentences for \(Lighting.allCases.count) presets")
        for s in lighting {
            #expect((try? Canon.parse(s)) != nil,
                    "the menu would submit `\(s)`, which does not parse")
        }
    }
}
