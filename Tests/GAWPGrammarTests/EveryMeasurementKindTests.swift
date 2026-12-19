// EveryMeasurementKindTests.swift — `show hydrogen bonds` is a measurement, for every kind.
import Testing
@testable import GAWPGrammar

/// **`show <KIND>` IS `measure <KIND>`, AND THE LIST IS THE GRAMMAR'S OWN.**
///
/// `rewriteShowAMeasurement` held seven hand-written spellings covering three
/// kinds. The eight PLIP kinds added to `Vocab.measureKinds` on 2026-12-19 did
/// not reach it, so `show hydrogen bonds` was refused by name while `show salt
/// bridges` parsed as a show of a thing CALLED "salt bridges" and failed at
/// execution with *nothing in this structure is called 'salt bridges'*. Two
/// lists that had to agree and did not — the second instance in one day.
///
/// It reads `Vocab.measureKinds` filtered by `Canon.twoSidedMeasure` now, which
/// is the function that already answers this question for the `measure`
/// default. A kind added to the vocabulary reaches both at once.
@Suite("show a measurement, for every kind the grammar has")
struct EveryMeasurementKindTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    /// Every two-sided kind, taken from the vocabulary rather than listed
    /// here — a list in a test is the third copy of the thing that was wrong.
    @Test("every two-sided kind is reachable through `show`")
    func everyKind() throws {
        // Asserted as the CLAIM — a measurement of that kind over the whole
        // structure — rather than as one exact string. `buried area`
        // canonicalises with its article, `measure the buried area in
        // atoms`, and an exact-string expectation failed it while the rule
        // was working: the test was measuring the spelling, not the meaning.
        var missed: [String] = []
        for kind in Vocab.measureKinds where Canon.twoSidedMeasure(kind) {
            guard let st = try? Canon.parse("show \(kind)") else {
                missed.append("\(kind) (refused)")
                continue
            }
            let line = st.render()
            if st.verb != .measure || !line.contains(kind)
                || !line.hasSuffix(" in atoms") {
                missed.append("\(kind) → \(line)")
            }
        }
        #expect(missed.isEmpty,
                "`show <kind>` is not a measurement for: \(missed.sorted())")
    }

    /// **AND IT IS A DEFAULT NOW, NOT A REFUSAL.** This was
    /// `GrammarError.measurementNeedsTwo` until 2026-12-19, whose message
    /// said GAWP "will not choose" the two sides. Marc's
    /// `default-not-refusal` ruling chose them — the whole structure, with a
    /// note — so refusing the `show` spelling while obeying the `measure`
    /// one was two answers to one question.
    @Test("the bare form takes the default and says so", arguments: [
        "show hydrogen bonds", "show contacts", "show clashes",
        "display contacts", "show h-bonds",
    ])
    func theDefaultAndItsNote(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .measure, "`\(said)` is not a measurement")
        #expect(st.render().hasSuffix(" in atoms"),
                "`\(said)` → `\(st.render())`")
        #expect(st.supplied.contains { $0.contains("no selection was named") },
                "the supplied subject must be reported: \(st.supplied)")
    }

    /// The abbreviations people type, which no vocabulary table holds and
    /// which are therefore still written out in the rule.
    @Test("the abbreviations still route", arguments: [
        "show h-bonds", "show hbonds", "show h bonds", "show hydrogen bond",
    ])
    func abbreviations(_ said: String) throws {
        #expect(try render(said) == "measure hydrogen bonds in atoms",
                "\(said)")
    }

    /// With both sides named, nothing is supplied and nothing is reported.
    @Test("naming both sides supplies nothing")
    func bothSidesNamed() throws {
        let st = try Canon.parse(
            "show hydrogen bonds between the protein and the ligand")
        #expect(st.render()
                    == "measure hydrogen bonds between the protein and the ligand",
                "\(st.render())")
        #expect(st.supplied.isEmpty,
                "nothing was supplied, so nothing should be reported: \(st.supplied)")
    }

    /// **THE KINDS THAT ARE NOT TWO-SIDED MUST NOT BE TOUCHED.** A radius of
    /// gyration is not drawn as a line between two things, and `show the
    /// radius of gyration` is a different question. This is the filter
    /// `Canon.twoSidedMeasure` exists for, and asserting it here is what
    /// stops a later edit from widening the rule to every kind.
    @Test("a one-sided measurement is not rewritten", arguments: [
        "radius of gyration", "centre of mass", "distance", "angle",
        "dihedral", "rmsd",
    ])
    func oneSidedIsUntouched(_ kind: String) {
        #expect(!Canon.twoSidedMeasure(kind),
                "`\(kind)` must not be treated as two-sided")
    }

    /// Entities that READ like measurements and are not. `the disulfides` is
    /// a real noun in §5 with its own geometry; turning it into a measurement
    /// would take a selection away from the user.
    @Test("entity nouns are untouched", arguments: [
        ("show the disulfides", "show the disulfides"),
        ("show the ss bonds", "show the disulfides"),
        ("show the protein as cartoon", "show the protein as cartoon"),
        ("show the waters", "show the water"),
    ])
    func entitiesAreUntouched(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }
}
