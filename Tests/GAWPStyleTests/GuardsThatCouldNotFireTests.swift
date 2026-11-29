import Testing
import Foundation
@testable import GAWPStyle

/// **THREE GUARDS IN THE APP THAT COULD NOT FIRE, and one default
/// expression that fired far too often.**
///
/// All four came out of fable's end-to-end review of 2026-11-29, and all
/// four are the same shape: a check written against a proxy for the thing it
/// meant to ask about. `GAWPApp` is an executable target no test bundle can
/// import, so these are read off the source — the same instrument that found
/// them.
@Suite("the app's guards ask about what happened")
struct GuardsThatCouldNotFireTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// **A `load` THAT FAILED LEFT ITS LINE IN THE SCRIPT.** Fable's A12.
    ///
    /// The card is appended before the load runs, so the defaults it causes
    /// sit behind it. When the load then failed — a missing file, an
    /// accession no host had, air-gap mode — the script went on asserting
    /// `load 2rh1` with nothing loaded, the margin showed it and ⌘S wrote
    /// it. §1 makes the script the state, and a line that did not happen is
    /// not state.
    @Test("a failed load takes its line back out")
    func failedLoadWithdrawsItsLine() throws {
        let src = try Self.app()
        #expect(src.contains("private func withdrawLoad("),
                "a refused load leaves its line in the script again")
        #expect(src.contains("enum LoadOutcome"),
                "the load paths no longer report whether they loaded anything, so the caller cannot know what to withdraw")
        #expect(src.contains("if outcome == .failed {"),
                "the run no longer checks whether its load worked")
        // THE REBUILD IS THE POINT. A withdrawal that left the journal
        // alone would be this project's signature defect in a new place:
        // GAWP keeps the script twice.
        let withdrawal = src.range(of: "private func withdrawLoad(")
        #expect(withdrawal != nil)
        if let withdrawal {
            let body = src[withdrawal.lowerBound...].prefix(1400)
            #expect(body.contains("rebuildFromScript()"),
                    "the card goes and the journal keeps the line, which is the two script sources repaired one at a time")
        }
    }

    /// **THE MUTATION RESTORE COMPARED ATOM COUNTS**, and a substitution of
    /// the same size changes none. So undoing `mutate residue 45 of chain A
    /// to LEU` on an ILE left the mutated residue in the coordinates with no
    /// line in the script accounting for it.
    @Test("undoing a same-size mutation restores the file's atoms")
    func sameSizeMutationIsRestored() throws {
        let src = try Self.app()
        #expect(src.contains("mutationsApplied"),
                "the restore is inferred from a number again")
        #expect(!src.contains("structure?.atomCount != pristine.atomCount"),
                "the atom-count comparison is back, and it cannot see a substitution of the same size")
    }

    /// **`@State private var engine: Engine? = Engine()`.** A default
    /// expression is re-evaluated on every initialisation of the view
    /// struct, and this one builds an `ImpostorRenderer`, a
    /// `MetalLayerHost`, an `AccumulationPass` and a `SurfaceRaymarch`,
    /// each compiling Metal pipelines. The app built and discarded a
    /// complete renderer to answer a keystroke.
    @Test("the renderer is built once per process")
    func theEngineIsBuiltOnce() throws {
        let src = try Self.app()
        #expect(!src.contains("var engine: Engine? = Engine()"),
                "the engine's default expression compiles Metal pipelines on every body of every ancestor view")
        #expect(src.contains("static func shared() -> Engine?"),
                "nothing caches the engine, so it is built per view init")
    }

    /// **`re-resolve` SAID IT HAD REPLACED A RECORD AND HAD NOT.** Three
    /// places hold one — the pre-pass set, the records the file brought, and
    /// the cards ⌘S writes — and releasing two of the three would be the
    /// same defect in a new place.
    @Test("re-resolve releases every place a record is held")
    func reResolveReleasesAllThree() throws {
        let src = try Self.app()
        guard let start = src.range(of: "private func reResolve(") else {
            Issue.record("`re-resolve` no longer has an implementation")
            return
        }
        let body = String(src[start.lowerBound...].prefix(2200))
        #expect(body.contains("reResolved.insert("),
                "the pre-pass set is not updated, so a rebuild still treats the subject as frozen")
        #expect(body.contains("replayBindings.removeValue"),
                "the record the file brought stays, and `frozenResolution` hands the stale one straight back")
        #expect(body.contains("script.release(subject:"),
                "the card keeps its record, which is what ⌘S writes")
        #expect(body.contains("rebuildFromScript()"),
                "nothing recomputes, so `re-resolve` releases a record and replaces it with nothing")
    }

    /// **AN `annotate` IN THE APP FROZE NOTHING INTO THE SCRIPT**, while
    /// `gawp-cli` has frozen every one since Phase 3. One record builder
    /// now, in `GAWPData`, so the two binaries cannot describe the same
    /// annotation differently.
    @Test("both binaries write an annotation's record the same way")
    func oneRecordBuilder() throws {
        let app = try Self.app()
        let cli = try AppSurfaceTests.code(
            at: "Sources/gawp-cli/ExecuteScript.swift")
        #expect(app.contains("AssertedAnnotation.frozenRecord("),
                "the app writes no frozen record for an annotation, so the amber row never appears and `re-resolve` has nothing to replace")
        #expect(cli.contains("AssertedAnnotation.frozenRecord("),
                "the CLI builds the record inline again, which is how the two binaries came to disagree about one figure")
    }
}
