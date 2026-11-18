import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Every abbreviation in the live tables · task 1.2")
struct AbbreviationSweepTests {

    /// Task 1.2's criterion is one worked example: `h wat >5 of lig` →
    /// `hide water more than 5 Å from the ligand`. That proves the mechanism
    /// on one path. **These sweep the actual tables**, so an abbreviation that
    /// expands to something unparseable is caught, and so that adding one is
    /// covered automatically rather than needing a test written for it — the
    /// same reason the planner's context and the `.pml` converter's article
    /// both read live vocabulary instead of carrying copies.
    @Test("every verb abbreviation expands to a usable verb")
    func verbSynonymsAllWork() throws {
        var checked = 0
        var broken: [String] = []
        for (abbrev, full) in Vocab.verbSynonyms {
            // Each expansion must itself be a verb the parser opens with.
            let openings = Set(Continuations.allowed(after: []))
            guard openings.contains(full) else {
                // `export` and `look at` are multi-word or take no object in
                // some forms; the claim is only that the EXPANSION is legal
                // vocabulary, which the opening set answers.
                broken.append("\(abbrev) → \(full) is not an opening")
                continue
            }
            checked += 1
            _ = abbrev
        }
        #expect(broken.isEmpty, "\(broken.sorted())")
        #expect(checked == Vocab.verbSynonyms.count,
                "only \(checked) of \(Vocab.verbSynonyms.count) checked")
    }

    /// The entity table, swept the same way: each expansion has to be
    /// something a noun slot accepts, or the abbreviation is a trap.
    @Test("every entity abbreviation expands to a usable entity")
    func entitySynonymsAllWork() throws {
        var broken: [String] = []
        for (abbrev, full) in Vocab.entitySynonyms {
            let line = "hide \(full)"
            if (try? Canon.parse(line)) == nil {
                broken.append("\(abbrev) → \(full): \"\(line)\" does not parse")
            }
        }
        #expect(broken.isEmpty, "\(broken.sorted())")
        #expect(Vocab.entitySynonyms.count > 10)
    }

    /// `h` IS IN BOTH TABLES — `hide` as a verb, `hydrogens` as an entity —
    /// and the two are resolved by POSITION. Worth a test of its own because a
    /// single-table lookup would silently pick one meaning and make the other
    /// unreachable, and the failure would look like a parse error on perfectly
    /// good input.
    @Test("an abbreviation that is both a verb and an entity resolves by position")
    func positionResolvesTheCollision() throws {
        #expect(Vocab.verbSynonyms["h"] == "hide")
        #expect(Vocab.entitySynonyms["h"] == "hydrogens")

        // In verb position it is `hide`.
        let asVerb = try Canon.parse("h water").render()
        #expect(asVerb == "hide water", "\(asVerb)")

        // In entity position it is `hydrogens`.
        let asEntity = try Canon.parse("hide h").render()
        #expect(asEntity == "hide hydrogens", "\(asEntity)")

        // And both at once.
        let both = try Canon.parse("h h").render()
        #expect(both == "hide hydrogens", "\(both)")
    }

    /// §2's own worked example, end to end — abbreviations, a comparator, a
    /// bare unit and an entity synonym in one line.
    @Test("the §2 worked example round-trips")
    func specExample() throws {
        let out = try Canon.parse("h wat >5 of lig").render()
        #expect(out == "hide water more than 5 Å from the ligand", "\(out)")
    }

    /// Legacy PyMOL verbs are in the verb table so a migrating user's muscle
    /// memory works. Each must land on the GAWP verb that does the equivalent
    /// thing, not merely on *some* verb.
    @Test("legacy PyMOL verbs map to their GAWP equivalents")
    func legacyVerbsMapSensibly() {
        let expected = ["fetch": "load", "open": "load", "orient": "look at",
                        "center": "look at", "centre": "look at",
                        "zoom": "look at", "ray": "export", "png": "export",
                        "super": "align", "cealign": "align"]
        for (legacy, gawp) in expected {
            let got = "\(legacy) maps to "
                    + "\(Vocab.verbSynonyms[legacy] ?? "nothing")"
            #expect(Vocab.verbSynonyms[legacy] == gawp, "\(got)")
        }
    }
}
