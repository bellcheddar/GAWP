import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **`re-resolve` IS THE ONE VERB §6 GIVES FOR UPDATING A FROZEN RECORD,
/// AND IT SAID IT HAD AND HAD NOT.**
///
/// The app printed "its frozen value is replaced" and left the record on the
/// card, the stale number in the margin and the old residues in the figure.
/// The verb whose whole purpose is to correct an out-of-date answer was
/// itself giving a plausible wrong one, which is R2 at its sharpest.
///
/// And it could not have worked, because the four side-effect runners took
/// `[String]`: a line is text, text carries no bindings, so
/// `FrozenRecords.isFrozen` was vacuously false everywhere in the app and
/// every frozen measurement and annotation was recomputed on open — the
/// defect `FrozenRecords.swift` exists to prevent. Both from fable's
/// end-to-end review, 2026-11-29.
@Suite("a frozen record can be released and replaced")
struct ReResolveTests {

    static func frozen(_ line: String, _ resolution: String) throws
        -> Statement {
        var st = try Canon.parse(line)
        st.bindings = [FreezeBinding(subject: nil, resolution: resolution,
                                     stamp: "2020-01-01")]
        return st
    }

    @Test("releasing a subject drops its record and names the cards")
    func releaseDropsTheRecord() throws {
        var w = ScriptWorkspace()
        _ = w.append(try Canon.parse("load 1ubq"))
        let id = w.append(try Self.frozen(
            "annotate residue 76 of chain A as the C-terminus",
            "v1 · 1 residue(s): GLY76/A"))
        #expect(w.cards.last?.bindings.count == 1,
                "the card did not take the record in the first place")
        let touched = w.release(subject: "the c-terminus")
        #expect(touched == [id], "released: \(touched), expected [\(id)]")
        #expect(w.cards.last?.bindings.isEmpty == true,
                "the record survived its own release, which is the state `re-resolve` left the script in")
    }

    /// The key is `FrozenRecords.subject`, so a record cannot be released
    /// under one spelling and frozen under another.
    @Test("another subject's record is left alone")
    func releaseIsSpecific() throws {
        var w = ScriptWorkspace()
        _ = w.append(try Self.frozen(
            "annotate residue 76 of chain A as the C-terminus",
            "v1 · 1 residue(s): GLY76/A"))
        let touched = w.release(subject: "the binding site")
        #expect(touched.isEmpty, "released someone else's record: \(touched)")
        #expect(w.cards.first?.bindings.count == 1,
                "an unrelated subject's record was dropped")
    }

    @Test("a fresh record replaces the released one rather than joining it")
    func freezeReplaces() throws {
        var w = ScriptWorkspace()
        let id = w.append(try Self.frozen(
            "annotate residue 76 of chain A as the C-terminus",
            "v1 · 1 residue(s): GLY76/A"))
        try w.freeze(id, to: [FreezeBinding(subject: nil,
                                            resolution: "v2 · 1 residue(s): ALA76/A",
                                            stamp: "2026-11-29")])
        #expect(w.cards[0].bindings.count == 1,
                "two records for one question: \(w.cards[0].bindings.count)")
        #expect(w.cards[0].bindings.first?.resolution.contains("v2") == true,
                "the stale record is the one that stayed")
    }

    /// A SCRIPT'S OWN RECORDS SURVIVE THE ROUND TRIP, which is the premise
    /// the app's runners now rely on: the statement carries the record, the
    /// line never did.
    @Test("a saved script's records reach its statements and its text")
    func recordsRoundTrip() throws {
        let text = """
        load 1ubq
        annotate residue 76 of chain A as the C-terminus
           -> v1 · 1 residue(s): GLY76/A [2020-01-01]
        """
        let parsed = try Script.parse(text)
        let annotate = parsed.statements.first { $0.verb == .annotate }
        #expect(annotate?.bindings.count == 1,
                "the file's record did not reach the statement")
        #expect(FrozenRecords.isFrozen(annotate!, reResolved: []),
                "a record read from a file is not treated as frozen, so the app recomputes it and shows a different number")
        #expect(!FrozenRecords.isFrozen(annotate!,
                                        reResolved: ["the c-terminus"]),
                "`re-resolve` did not release it")
        #expect(parsed.text.contains("v1 · 1 residue(s): GLY76/A"),
                "saving the script stripped the record it arrived with")
    }

    /// **A LINE CANNOT BE FROZEN**, which is why the runners take statements.
    @Test("a statement parsed from text carries no record")
    func textCarriesNoRecord() throws {
        let line = "annotate residue 76 of chain A as the C-terminus"
        let st = try Canon.parse(line)
        #expect(st.bindings.isEmpty,
                "text now carries bindings, which would make the runners' old `[String]` signature sound")
        #expect(!FrozenRecords.isFrozen(st, reResolved: []),
                "a bare line is reported frozen, which would stop the app computing anything at all")
    }
}
