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
            // Each expansion must itself be a verb the parser opens with,
            // OR the first word of one.
            //
            // **THE SECOND HALF WAS MISSING AND IT REJECTED A CORRECT
            // SYNONYM.** `name` expands to `call`, which is right — `name
            // that the active site` parses and renders as `call that the
            // active site` — but `call` is not an opening on its own,
            // because §4 gives the verb only as the two-word phrases `call
            // that` and `call those`. The sweep therefore reported a working
            // abbreviation as broken, and the fix it was asking for would
            // have been to delete it.
            //
            // The claim the sweep is making is that the expansion is legal
            // VOCABULARY, and the first word of a legal phrase is. Checked
            // against the opening set rather than against a list, so a verb
            // added as a phrase is covered without anyone remembering this.
            let openings = Set(Continuations.allowed(after: []))
            let isPhraseHead = openings.contains { $0.hasPrefix(full + " ") }
            // **AND AN EXPANSION CAN BE A WHOLE STATEMENT.** `deselect`
            // means `select nothing`, which is not an opening and not the
            // head of one — it is a complete sentence, and the synonym
            // table expands a word into TOKENS, so there is nothing
            // stopping it being more than a verb. The sweep's claim is that
            // the expansion is legal vocabulary; for this shape, legal
            // means it parses.
            //
            // **AND THE FIRST-WORD CHECK WAS ITSELF TOO NARROW**, for the
            // same reason `isPhraseHead` had to exist. `reset` expands to
            // `look at everything`, whose first word is `look` — not an
            // opening, because the opening is the phrase `look at`. So the
            // sweep rejected a synonym that parses perfectly, and the fix
            // it was asking for would again have been to delete it.
            //
            // The first word must be an opening OR the head of one, which
            // is exactly the test two lines above. What settles it either
            // way is that the whole expansion parses.
            let head = full.split(separator: " ").first.map(String.init) ?? ""
            let headIsLegal = openings.contains(head)
                || openings.contains { $0.hasPrefix(head + " ") }
            let isWholeStatement = full.contains(" ")
                && headIsLegal
                && (try? Canon.parse(full)) != nil
            guard openings.contains(full) || isPhraseHead || isWholeStatement
            else {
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
        #expect(asVerb == "hide the water", "\(asVerb)")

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
        #expect(out == "hide the water more than 5 Å from the ligand", "\(out)")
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
