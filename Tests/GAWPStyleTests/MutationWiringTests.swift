import Testing
import Foundation
import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE TWO THINGS THE APP HAS TO GET RIGHT ABOUT `mutate`.**
///
/// It is the one verb in GAWP that changes coordinates, which §1 allows only
/// because the change has a statement behind it. Two wiring defects would
/// take that away, and one of them was real:
///
/// 1. The atoms must be a FUNCTION of the script — re-derived from the file
///    and its `mutate` lines — or a mutation outlives its own statement the
///    first time somebody presses ⌘Z.
/// 2. The viewport must reload its geometry when the atoms change. It keyed
///    on the structure's ID, and a mutation does not change the id: measured
///    on the first end-to-end run, the card reported the mutation, the atom
///    count rose 327 → 334, and the figure went blank.
@Suite("mutate is wired to the script, not to a moment")
struct MutationWiringTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("the sentence parses and renders canonically", arguments: [
        ("mutate residue 45 of chain A to alanine",
         "mutate residue 45 of chain A to alanine"),
        ("mutate residue 45 to ALA", "mutate residue 45 to ALA"),
        ("mutate residue 22 of chain A to tryptophan",
         "mutate residue 22 of chain A to tryptophan"),
    ])
    func theSentence(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .mutate)
        #expect(st.render() == want, "rendered as \(st.render())")
        // The target rides as a `to` modifier, which is the clause `align X
        // to Y` already used — not a second spelling of the same idea.
        let to = st.modifiers.first { $0.kind == .toTarget }
        #expect(to != nil, "no `to` modifier: \(st.modifiers)")
    }

    /// **THE OBJECT IS AN ATOM SELECTION**, so a `mutate` that resolves to
    /// nothing is reported like any other dead end. The exhaustive switch in
    /// `Verb.objectIsNotAnAtomSelection` forced this decision when the verb
    /// was added, which is why that switch is exhaustive.
    @Test("a mutate that selects nothing is a reportable dead end")
    func deadEndsAreReported() throws {
        #expect(Verb.mutate.objectIsNotAnAtomSelection == false)
        let st = try Canon.parse("mutate residue 999 of chain Q to alanine")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [st], resolve: { _, _, _ in .count(0) })
        #expect(notices.count == 1, "a mutation that touched nothing was silent")
    }

    /// **THE ATOMS ARE RE-DERIVED FROM THE FILE.** Checked at the source,
    /// because the alternative — mutating in place — is invisible until
    /// somebody undoes a mutation and the residue stays changed.
    @Test("the structure is a function of the script's mutate lines")
    func derivedFromTheScript() throws {
        let src = try Self.app()
        guard let r = src.range(of: "private func applyMutations()") else {
            Issue.record("the app does not derive its atoms from the script")
            return
        }
        let body = String(src[r.upperBound...].prefix(2600))
        // From the file's own atoms, every time.
        #expect(body.contains("guard let pristine"),
                "applyMutations does not start from the file's own atoms")
        #expect(body.contains("to: pristine"),
                "the mutations are not replayed from the original")
        #expect(body.contains("MutationDispatch.apply"),
                "it does not apply the script's mutate lines")
        // And a replay re-derives them: an edit or an undo must not leave a
        // mutation in the coordinates.
        guard let rebuild = src.range(of: "private func rebuildFromScript()")
        else {
            Issue.record("there is no replay")
            return
        }
        let replay = String(src[rebuild.upperBound...].prefix(1200))
        #expect(replay.contains("applyMutations()"),
                "a script replay leaves the mutated coordinates in place")
    }

    /// **THE SAME PROPERTY, ASKED OF THE CODE RATHER THAN OF ITS
    /// SPELLING.** The test above greps the app for `to: pristine` because
    /// `GAWPApp` is an executable no test target can import. That is the
    /// fifth source-text check in this repository and it broke, as they all
    /// do, on an edit that changed nothing it cared about: the body used to
    /// read `var current = pristine` and the mutation arithmetic moved into
    /// `MutationDispatch` on 2026-12-18.
    ///
    /// **The extraction is what makes the real question askable.** Replaying
    /// from the original means applying the same lines twice lands in the
    /// same place, and dropping a line undoes it — neither of which a
    /// substring can tell you, and both of which are the actual promise.
    @Test("replaying from the original is idempotent, and dropping a line undoes it")
    func replayIsIdempotent() throws {
        let wild = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: "fixtures/cif/1atp.cif"))
        let one = try Canon.parse("mutate residue 45 to alanine")
        let two = try Canon.parse("mutate residue 46 to alanine")

        let once = MutationDispatch.apply([one, two], to: wild)
        let again = MutationDispatch.apply([one, two], to: wild)
        #expect(once.structure.atomCount == again.structure.atomCount,
                "replaying the same script landed somewhere else")

        // Dropping the second line must undo it, not keep it.
        let dropped = MutationDispatch.apply([one], to: wild)
        #expect(dropped.structure.atomCount > once.structure.atomCount,
                "removing a mutate line left its mutation in the atoms")
        #expect(dropped.structure.atomCount < wild.atomCount,
                "the remaining mutation stopped being applied too")
    }

    /// **THE VIEWPORT KEYS ON THE ATOMS, NOT ON THE FILE'S NAME.**
    @Test("the geometry upload is keyed on a revision")
    func keyedOnRevision() throws {
        let src = try Self.app()
        #expect(src.contains("onChange(of: structureRevision)"),
                "the viewport does not reload when the atoms change")
        #expect(!src.contains("onChange(of: structure.map(\\.id) ?? \"\")"),
                "the viewport still keys its upload on the structure's id, which a mutation does not change")
        // And the counter is bumped where the atoms change, in both places.
        guard let refresh = src.range(of: "private func refresh(_ s: Structure)")
        else {
            Issue.record("there is no shared refresh after an atom change")
            return
        }
        // **THE WHOLE FUNCTION, NOT A FIXED NUMBER OF CHARACTERS.** This
        // read the 400 characters after the signature, so the check moved
        // out of its own window the moment three lines were added above the
        // bump — green for months, then red for a change that had nothing
        // to do with it. A window measured in characters is a test of the
        // file's layout, not of its behaviour.
        let after = src[refresh.upperBound...]
        let end = after.range(of: "\n    }")
        let body = String(end.map { after[..<$0.lowerBound] } ?? after.prefix(400))
        #expect(body.contains("structureRevision += 1"),
                "refresh does not bump the revision")
    }

    /// The app can RUN it. A verb the app cannot run reports "`mutate` is
    /// not applied in the viewport — it runs in a script", which for this
    /// verb would be the exact inversion of the truth.
    @Test("the app lists mutate among the verbs it runs")
    func theAppRunsIt() throws {
        let src = try Self.app()
        guard let r = src.range(of: "private func reportUnrunVerbs") else {
            Issue.record("there is no unrun-verb reporter")
            return
        }
        // The list is above the reporter, so search the whole file for the
        // entry and the reporter for the message.
        #expect(src.contains(".mutate,"),
                "mutate is not in the list of verbs the app runs")
        // **THE WHOLE FUNCTION, not a 600-character window.** The window
        // was 600 and the export branch grew by a sentence on 2026-11-27 —
        // `export the ligand as pdb` needed ⌘E described as writing
        // coordinates rather than the figure — which pushed the message
        // past the end and failed a check about what the reporter SAYS over
        // where in the file it says it.
        //
        // The window is still a window and not the whole file, because the
        // string occurs six times in this target: five of them are comments
        // recording the verbs that have each reported it wrongly at some
        // point — `spin`, `annotate`, `turn`, `pan` and `count` — and only
        // the sixth is the message. Searching the file would pass on a
        // comment about a message that no longer exists.
        let body = String(src[r.upperBound...].prefix(2000))
        #expect(body.contains("not applied in the viewport"),
                "the reporter no longer says what it reports")
    }
}
