import Testing
import Foundation
@testable import GAWPGrammar

/// **THREE VERBS THE PARSER HALF-KNEW · 2026-12-18**
///
/// `render` and `find` were both listed beside `show`, `display` and `draw`
/// in two of `Parser`'s own rewrite rules and were not verbs at all, so
/// `render the ligand as sticks` answered *"render" is not one of the 27
/// verbs* while `render only the ligand` was split into two statements by a
/// rule that had already decided it was a show-verb.
@Suite("render, view and find, and the words they did not take")
struct VerbSynonymsTests {

    // MARK: render

    @Test("render is show", arguments: [
        ("render the ligand as sticks", "show the ligand as sticks"),
        ("render the protein as cartoon", "show the protein as cartoon"),
    ])
    func renderIsShow(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want, "\(said) → \(st.render())")
    }

    /// **THE TWO RULES THAT ALREADY NAMED THE WORD.** Both must still fire,
    /// because both are the evidence that the synonym belonged here.
    @Test("the show-me drop still applies to render")
    func renderKeepsTheMeDrop() throws {
        let st = try Canon.parse("render me the ligand")
        #expect(st.render() == "show the ligand",
                "the indirect object survived: \(st.render())")
    }

    @Test("the two-statement split still applies to render")
    func renderKeepsTheSplit() {
        #expect(throws: (any Error).self) {
            _ = try Canon.parse("render only the ligand")
        }
    }

    // MARK: view

    @Test("view is look at")
    func viewIsLookAt() throws {
        let a = try Canon.parse("view the ligand")
        let b = try Canon.parse("look at the ligand")
        #expect(a.render() == b.render(),
                "one meaning, two renders: \(a.render()) / \(b.render())")
    }

    /// **`view` IS ALSO THE CAMERA NOUN**, and these three sentences are
    /// what makes the synonym safe: the table is consulted at verb position
    /// only. Asserted rather than reasoned about, because reasoning about a
    /// word the language already claims is what the `around` revert cost.
    @Test("the camera noun is untouched", arguments: [
        "turn the view 90 degrees about y",
        "zoom the view to 19.8 angstroms",
    ])
    func viewTheNounSurvives(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said) → \(st.render())")
    }

    /// **A SYNONYM MUST NOT RE-EXPAND A VERB A REWRITE ALREADY REPLACED.**
    ///
    /// `Parser` captures `first` before its rewrite block, so after
    /// `rewriteCameraLeniency` turns `view from the top` into `look along
    /// the y axis` the stale capture still said `view` — and the synonym
    /// expansion overwrote the `look` the rewrite had just written, giving
    /// `look at along the y axis`. Latent until `view` entered the table,
    /// because every earlier synonym was a word no rewrite consumed.
    ///
    /// Asserted here as well as in `CameraLeniencyTests`, which is where it
    /// was caught, because that suite is about the camera and this is about
    /// the interaction — the next word added to the synonym table is the
    /// one that would break it again.
    @Test("a rewritten verb is not expanded a second time", arguments: [
        ("view from the top", "look along the y axis"),
        ("view from the bottom", "look along the y axis"),
        ("view from the front", "look along the z axis"),
        ("view from the side", "look along the x axis"),
    ])
    func rewrittenVerbIsNotReexpanded(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want, "\(said) → \(st.render())")
        #expect(!st.render().contains("look at along"),
                "the stale verb was expanded over the rewrite: \(st.render())")
    }

    // MARK: find — two verbs, chosen by the grammar's own list

    @Test("find names a measurement", arguments: [
        "find hydrogen bonds to the ligand",
        "find polar contacts to the ligand",
        "find interactions with the ligand",
    ])
    func findMeasures(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .measure, "\(said) → \(st.render())")
    }

    /// **THE INVERTED CASE, AND THE REASON THE FIRST IMPLEMENTATION WAS
    /// WRONG.** "Try `measure`, fall back to `select`" sent `find the
    /// ligand` to `measure the ligand` — which PARSES, because the grammar
    /// takes any object and the kind check lives in `MeasureDispatch`, and
    /// then refuses at execution. Reversing it is no better: `select
    /// clashes` parses too, as a literal name.
    @Test("find names a selection", arguments: [
        ("find the ligand", "select the ligand"),
        ("find residues near ATP", "select residues within 5 Å of ATP"),
    ])
    func findSelects(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .select, "\(said) → \(st.render())")
        #expect(st.render() == want, "\(said) → \(st.render())")
    }

    @Test("an articled measurement is still a measurement")
    func findArticledMeasurement() throws {
        let st = try Canon.parse(
            "find the distance between residue 45 and residue 184")
        #expect(st.verb == .measure, "\(st.render())")
    }

    // MARK: a measurement with no sides at all

    @Test("a bare two-sided measurement measures within everything",
          arguments: ["measure clashes", "measure hydrogen bonds",
                      "find clashes"])
    func bareMeasurementDefaults(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render().hasSuffix(" in atoms"),
                "no selection was supplied: \(st.render())")
        #expect(!st.supplied.isEmpty,
                "the user was not told: \(st.supplied)")
    }

    /// A measurement that named its scope, and the one-sided kinds that
    /// need no scope, are untouched.
    @Test("scoped and one-sided measurements are unchanged", arguments: [
        "measure clashes in the protein",
        "measure the centre of mass of the ligand",
        "measure the radius of gyration of the protein",
    ])
    func scopedMeasurementsUntouched(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said) → \(st.render())")
        #expect(st.supplied.isEmpty,
                "a complete sentence was noted: \(st.supplied)")
    }

    // MARK: the list the grammar publishes

    /// **THE EIGHT PLIP KINDS WERE IMPLEMENTED AND UNPUBLISHED FOR SIX
    /// DAYS.** `MeasureKind` has had them since Marc asked on 2026-12-12 and
    /// `measure salt bridges between X and Y` drew the whole time, but
    /// `Vocab.measureKinds` — which feeds `OnDeviceTranslator`'s prompt,
    /// `Continuations` and the decoding `Automaton` — did not list them, so
    /// nothing could lead a user to one: `gawp-cli allowed measure` offered
    /// 440 continuations and not one of them.
    @Test("the grammar publishes every PLIP kind", arguments: [
        "interactions", "salt bridges", "metal coordination",
        "halogen bonds", "water bridges", "π-stacking", "π-cation",
    ])
    func plipKindsArePublished(_ kind: String) {
        #expect(Vocab.measureKinds.contains(kind),
                "the grammar does not tell anyone \(kind) exists")
    }

    /// Each one parses in the sentence the list promises, so the list is
    /// not advertising what the parser refuses — the inverse of the defect
    /// it was fixing.
    @Test("every published kind parses in a two-sided sentence")
    func publishedKindsParse() throws {
        for kind in Vocab.measureKinds where !["phi", "psi", "omega"].contains(kind) {
            let said = "measure \(kind) between the ligand and the protein"
            #expect((try? Canon.parse(said)) != nil,
                    "the grammar publishes a kind it cannot parse: \(said)")
        }
    }
}
