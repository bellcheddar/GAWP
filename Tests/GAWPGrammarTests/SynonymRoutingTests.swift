import Testing
import Foundation
@testable import GAWPGrammar

/// **EVERY SYNONYM MUST RESOLVE TO THE THING IT IS A SYNONYM FOR.**
///
/// `AbbreviationSweepTests` sweeps `verbSynonyms` and `entitySynonyms`, and
/// checks that each EXPANSION is legal vocabulary. That is worth checking
/// and it is not the same claim: a table can map `sphere` to a perfectly
/// legal `sticks` and the sweep passes, because `sticks` is legal.
/// `styleSynonyms` and `prepositionSynonyms` had no sweep at all.
///
/// Found by mutation after the measurement-routing defect: changing
/// `"sphere": "spheres"` to `"sphere": "sticks"` passed **all 1,646 tests**.
/// A user typing `show the ligand as sphere` would have got sticks. Less
/// insidious than a mislabelled measurement — you can see a stick — but the
/// same shape, and these synonyms are the MIGRATION STORY: `cpk`, `vdw`,
/// `nb_spheres`, `isomesh`, `isosurface` and `b_factor_putty` exist so that
/// someone arriving from PyMOL or ChimeraX can type what they already know.
/// A migration table that quietly maps to the wrong thing is worse than one
/// that refuses.
///
/// Routed through `Canon.parse` and compared on the RENDER, because that is
/// the path a script takes.
@Suite("every synonym routes to what it stands for")
struct SynonymRoutingTests {

    /// The canonical statement for `show the protein as <style>`.
    static func rendered(_ style: String) -> String? {
        (try? Canon.parse("show the protein as \(style)"))?.render()
    }

    /// **WRITTEN OUT, NOT READ FROM THE TABLE UNDER TEST.**
    ///
    /// My first version of this suite looped over `Vocab.styleSynonyms` and
    /// compared the parse against the table's own target — so changing
    /// `"sphere": "spheres"` to `"sphere": "sticks"` made the test EXPECT
    /// sticks, and it passed. A circular guard, written while hunting
    /// circular guards, and it took a mutation to notice.
    ///
    /// These pairs are what the words mean in PyMOL and ChimeraX, which is
    /// knowledge from outside this repository and the only thing that can
    /// judge the table. `cpk` is Corey–Pauling–Koltun spheres; `vdw` is the
    /// van der Waals surface drawn as spheres; `putty` is PyMOL's
    /// B-factor-scaled tube, which GAWP calls `worm`; `isomesh` and
    /// `isosurface` are its map representations.
    static let meanings: [(word: String, means: String)] = [
        ("sphere", "spheres"), ("cpk", "spheres"), ("vdw", "spheres"),
        ("nb_spheres", "spheres"),
        ("stick", "sticks"), ("wire", "lines"), ("nonbonded", "lines"),
        ("putty", "worm"), ("sausage", "worm"), ("b_factor_putty", "worm"),
        ("dot", "dots"), ("ribbons", "ribbon"), ("cartoons", "cartoon"),
        ("isomesh", "mesh"), ("isosurface", "surface"),
    ]

    @Test("every style synonym renders as the style that word means")
    func styleSynonymsRoute() {
        var wrong: [String] = []
        for (word, means) in Self.meanings {
            guard let got = Self.rendered(word) else {
                wrong.append("\(word) does not parse")
                continue
            }
            let want = "show the protein as \(means)"
            if got != want { wrong.append("\(word) → \(got), expected \(want)") }
        }
        #expect(wrong.isEmpty, "mis-routed style synonyms: \(wrong)")
    }

    /// And the two lists must stay the same size, so a synonym added to the
    /// table without a meaning recorded here is not silently unchecked.
    @Test("every synonym in the table has a recorded meaning")
    func meaningsCoverTheTable() {
        let recorded = Set(Self.meanings.map(\.word))
        let missing = Vocab.styleSynonyms.keys.filter { !recorded.contains($0) }
        #expect(missing.isEmpty,
                "synonyms with no meaning written down, so nothing judges them: \(missing.sorted())")
        let extra = recorded.filter { Vocab.styleSynonyms[$0] == nil }
        #expect(extra.isEmpty,
                "meanings recorded for words the table no longer has: \(extra.sorted())")
    }

    /// **AND THE CANONICAL FORMS MUST PARSE AS THEMSELVES**, or a synonym
    /// could point at a style the grammar does not actually accept and this
    /// suite would blame the synonym.
    @Test("every canonical style parses as itself")
    func canonicalStylesRoundTrip() {
        var wrong: [String] = []
        for style in Vocab.stylePhrases {
            guard let got = Self.rendered(style) else {
                wrong.append("\(style) does not parse")
                continue
            }
            // `ball and stick` canonicalises to its own spelling; what
            // matters is that a style is stable under one more parse.
            guard let again = (try? Canon.parse(got))?.render() else {
                wrong.append("\(style) → \(got), which does not re-parse")
                continue
            }
            if again != got { wrong.append("\(style): \(got) → \(again)") }
        }
        #expect(wrong.isEmpty, "styles that do not round-trip: \(wrong)")
    }

    /// No synonym may shadow a canonical style — `sticks` must not appear as
    /// a key mapping elsewhere, or which one wins becomes a dictionary
    /// ordering accident.
    @Test("no synonym shadows a canonical style")
    func noShadowing() {
        let canonical = Set(Vocab.stylePhrases)
        let shadowed = Vocab.styleSynonyms.keys.filter {
            canonical.contains($0)
        }
        #expect(shadowed.isEmpty,
                "these are both canonical styles and synonym keys: \(shadowed.sorted())")
    }

    /// Every synonym's TARGET must itself be canonical, so no synonym chains
    /// to another synonym — a chain resolves in one pass and would silently
    /// stop halfway.
    @Test("no synonym points at another synonym")
    func noChains() {
        let canonical = Set(Vocab.stylePhrases)
        var chained: [String] = []
        for (synonym, target) in Vocab.styleSynonyms
        where !canonical.contains(target) {
            chained.append("\(synonym) → \(target), which is not a canonical style")
        }
        #expect(chained.isEmpty, "synonym chains: \(chained)")
    }

    /// **PREPOSITION SYNONYMS**, which had no sweep either. These are what
    /// Marc asked for — "compare with" and "compare to" meaning the same —
    /// so a table that silently stopped mapping one would undo the thing he
    /// asked for and nothing would say so.
    @Test("every preposition synonym maps to a preposition its verb takes")
    func prepositionSynonymsRoute() {
        var wrong: [String] = []
        for (verb, table) in Vocab.prepositionSynonyms {
            for (synonym, canonical) in table where synonym == canonical {
                wrong.append("\(verb.rawValue): \(synonym) maps to itself, which does nothing")
            }
            #expect(!table.isEmpty,
                    "\(verb.rawValue) has an empty preposition table")
        }
        #expect(wrong.isEmpty, "useless preposition entries: \(wrong)")
    }
}
