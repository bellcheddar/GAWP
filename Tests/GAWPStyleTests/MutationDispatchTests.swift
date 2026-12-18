import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **THE FIGURE CLAIMED A MUTANT AND SHOWED WILD TYPE · 2026-12-18**
///
/// `.mutate` was in `GAWPApp.swift` three times and in `ExecuteScript.swift`
/// not once, so a `mutate` line in a script was written into the figure's
/// own provenance record and never applied to a single atom.
@Suite("mutate, applied once for every path")
struct MutationDispatchTests {

    private func structure() throws -> Structure {
        try StructureFile.read(
            contentsOf: URL(fileURLWithPath: "fixtures/cif/1atp.cif"))
    }

    /// **THE ATOMS HAVE TO MOVE.** 1atp residue 45 is ARG; to ALA is seven
    /// heavy atoms out and one in. Asserted on the COUNT, because a report
    /// that says it happened is exactly what the defect produced.
    @Test("it replaces the atoms, not just the report")
    func atomsActuallyChange() throws {
        let wild = try structure()
        let st = try Canon.parse("mutate residue 45 to alanine")
        let out = MutationDispatch.apply([st], to: wild)
        #expect(out.changed, "nothing was applied: \(out.refusals)")
        #expect(out.structure.atomCount < wild.atomCount,
                "ARG→ALA removes atoms; \(wild.atomCount) became \(out.structure.atomCount)")
        #expect(out.applied.count == 1, "expected one summary: \(out.applied)")
    }

    /// **THE CONTROL FOR THE SHAPE OF THE DEFECT.** A statement that is not
    /// a mutation must leave the structure alone — and the report must not
    /// claim otherwise.
    @Test("a statement that is not a mutation changes nothing")
    func onlyMutations() throws {
        let wild = try structure()
        let out = MutationDispatch.apply(
            [try Canon.parse("colour the protein blue")], to: wild)
        #expect(!out.changed, "a colour statement mutated the structure")
        #expect(out.structure.atomCount == wild.atomCount,
                "the atom count moved: \(out.structure.atomCount)")
        #expect(out.applied.isEmpty && out.refusals.isEmpty,
                "nothing was asked, so nothing should be reported")
    }

    /// **A SUBSTITUTION OF THE SAME SIZE CHANGES NO COUNT**, which is the
    /// guard the app learned on 2026-11-29: `changed` must come from what
    /// was DONE, never from arithmetic.
    @Test("changed is what was done, not an atom count")
    func changedIsNotACount() throws {
        let wild = try structure()
        let out = MutationDispatch.apply(
            [try Canon.parse("mutate residue 45 to arginine")], to: wild)
        #expect(out.changed,
                "ARG→ARG is still a mutation that ran: \(out.refusals)")
        #expect(out.structure.atomCount == wild.atomCount,
                "same residue, same size — the count cannot be the signal")
    }

    /// A residue that is not there is a refusal, not a silent no-op.
    @Test("an absent residue is refused aloud")
    func absentResidueRefused() throws {
        let wild = try structure()
        let out = MutationDispatch.apply(
            [try Canon.parse("mutate residue 9999 to alanine")], to: wild)
        #expect(!out.changed, "a residue that is not there was mutated")
        #expect(out.refusals.count == 1,
                "the refusal has to be said: \(out.refusals)")
        #expect(out.structure.atomCount == wild.atomCount,
                "a refused mutation must leave the atoms alone")
    }

    /// Mutations apply in order from the structure given, so re-running a
    /// script is idempotent and dropping a line undoes it.
    @Test("two mutations both land")
    func twoMutations() throws {
        let wild = try structure()
        let out = MutationDispatch.apply(
            [try Canon.parse("mutate residue 45 to alanine"),
             try Canon.parse("mutate residue 46 to alanine")], to: wild)
        #expect(out.applied.count == 2, "expected two: \(out.applied)")
        #expect(out.structure.atomCount < wild.atomCount,
                "neither mutation reached the coordinates")
    }
}
