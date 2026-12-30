import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **A frozen record is a dated claim, and the app used to overwrite it.**
///
/// `annotate` and `measure` write their resolution into the script with a
/// stamp, and §6 gives exactly one way to update one: `re-resolve`. The CLI
/// has honoured that since Phase 3. The app DISPLAYED frozen bindings — it
/// counted them in the script workspace and listed them on the card — and
/// never read them, recomputing every annotation and measurement from the
/// current structure. A script carrying a frozen value therefore showed a
/// different number beside the line that stated it, with nothing saying
/// which was which.
@Suite("frozen records stand until re-resolved")
struct FrozenRecordTests {

    static func statement(_ line: String) throws -> Statement {
        try Canon.parse(line)
    }

    /// An annotation is keyed by its NAME, because that is what the user
    /// typed and what `re-resolve the hydrophobic patch` names.
    @Test("an annotation's subject is its name")
    func annotationSubject() throws {
        let st = try Self.statement(
            "annotate residues from 44 to 50 of chain A as the hydrophobic patch")
        #expect(FrozenRecords.subject(of: st) == "the hydrophobic patch",
                "subject: \(FrozenRecords.subject(of: st))")
    }

    @Test("anything else is keyed by its object")
    func measureSubject() throws {
        let st = try Self.statement(
            "measure the distance between residue 10 of chain A and residue 30 of chain A")
        #expect(!FrozenRecords.subject(of: st).isEmpty,
                "a measurement has no subject to re-resolve")
    }

    /// THE PRE-PASS. A `re-resolve` line sits AFTER the statement it refers
    /// to, so gathering these as the script runs would leave the earlier
    /// line's stale binding in the figure.
    @Test("re-resolved subjects are collected from the whole script")
    func prePass() throws {
        let lines = ["load 1ubq",
                     "annotate residue 76 of chain A as the C-terminus",
                     "re-resolve the C-terminus"]
        let statements = try lines.map { try Self.statement($0) }
        let set = FrozenRecords.reResolved(in: statements)
        #expect(set.contains("the c-terminus"), "collected: \(set)")
    }

    /// `re-resolve the model`, where nothing is frozen under that name,
    /// ran in the CLI and printed nothing. What it answers to is counted
    /// here, so "nothing" is a thing the CLI can be told.
    @Test("a re-resolve that names nothing frozen holds nothing")
    func heldByNothing() throws {
        var annotated = try Self.statement(
            "annotate residue 76 of chain A as the C-terminus")
        annotated.bindings.append(FreezeBinding(
            subject: "the C-terminus", resolution: "1 residue",
            stamp: "2020-01-01"))
        let frozen = [annotated,
                      try Self.statement("re-resolve the model"),
                      try Self.statement("re-resolve the C-terminus")]
        #expect(frozen.count == 3, "statements: \(frozen.count)")
        #expect(!frozen[0].bindings.isEmpty,
                "the control is not frozen, so this test measures nothing")
        #expect(FrozenRecords.held(by: frozen[1], in: frozen).isEmpty)
        // The control: the same script, asked by the name that IS frozen.
        #expect(FrozenRecords.held(by: frozen[2], in: frozen).count == 1)
        // And a line that is not a re-resolve releases nothing at all.
        #expect(FrozenRecords.held(by: frozen[0], in: frozen).isEmpty)
    }

    /// A statement with NO bindings is not frozen — there is nothing to
    /// stand on, and treating it as frozen would stop the app computing at
    /// all.
    @Test("a statement with no bindings is not frozen")
    func noBindingsIsNotFrozen() throws {
        let st = try Self.statement("annotate residue 76 of chain A as the tip")
        #expect(!FrozenRecords.isFrozen(st, reResolved: []),
                "a statement with no frozen binding was treated as frozen")
    }

    /// WITH a binding and no re-resolve, it stands.
    @Test("a bound statement is frozen until re-resolved")
    func boundIsFrozen() throws {
        var st = try Self.statement(
            "annotate residue 76 of chain A as the C-terminus")
        st.bindings.append(FreezeBinding(subject: "the C-terminus",
                                         resolution: "1 residue",
                                         stamp: "2026-11-22"))
        #expect(FrozenRecords.isFrozen(st, reResolved: []),
                "a frozen binding was ignored, so the app would recompute it")
        #expect(!FrozenRecords.isFrozen(st, reResolved: ["the c-terminus"]),
                "`re-resolve` did not release the freeze")
    }

    /// THE NOTE NAMES THE REMEDY. A reader told only that a number is frozen
    /// has a fact they cannot act on.
    @Test("the note says how to update it")
    func noteNamesTheRemedy() throws {
        var st = try Self.statement(
            "annotate residue 76 of chain A as the C-terminus")
        st.bindings.append(FreezeBinding(subject: "the C-terminus",
                                         resolution: "1 residue",
                                         stamp: "2026-11-22"))
        let text = FrozenRecords.note(for: st)
        #expect(text.contains("frozen"), "\(text)")
        #expect(text.contains("re-resolve"),
                "the note does not name the verb that updates it: \(text)")
        #expect(text.contains("1 residue"),
                "the frozen value itself is not shown: \(text)")
    }
}
