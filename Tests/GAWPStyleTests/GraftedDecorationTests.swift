// The decoration the opening default was carrying when the author's own
// line replaced it.
//
// Marc, 2026-11-29: *"all structures should be raytraced as default on
// load"*, and the sentence that asks for it is `with shadows` on the
// opening `show` line. Suppression is by verb and object, so `show the
// protein as surface` replaced that whole line and the tracing went with
// it — the figure came out flat and untraced, which is the opposite of
// the rule and is why a surface looked nothing like ChimeraX.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("a default's decoration survives the line that replaced it")
struct GraftedDecorationTests {

    private func look(_ said: [String], chains: Int = 1) throws
        -> Defaults.OpeningLook {
        Defaults.scriptLines(
            chainCount: chains, isPredicted: false,
            notOverwriting: try said.map { try Canon.parse($0) })
    }

    @Test("a surface the author asked for still traces")
    func surfaceKeepsShadows() throws {
        let l = try look(["show the protein as surface"])
        #expect(l.graft["show the protein"] == ["with shadows"],
                "got \(l.graft)")
        // And the style itself is NOT grafted: the author said surface.
        #expect(!(l.graft["show the protein"] ?? []).contains {
                    $0.contains("cartoon") },
                "the author's style was overridden: \(l.graft)")
    }

    @Test("so does a cartoon the author asked for")
    func cartoonKeepsShadows() throws {
        let l = try look(["show the protein as cartoon"])
        #expect(l.graft["show the protein"] == ["with shadows"])
    }

    /// **THE CONTROL THAT MATTERS: unless instructed otherwise.**
    @Test("saying it yourself takes it back", arguments: [
        "show the protein as surface with shadows",
        "show the protein as surface without shadows",
    ])
    func authorWins(_ said: String) throws {
        let l = try look([said])
        #expect((l.graft["show the protein"] ?? []).isEmpty,
                "`\(said)` was argued with: \(l.graft)")
    }

    /// **AND NOTHING IS GRAFTED WHERE NOTHING WAS SUPPRESSED.** A script
    /// that writes no `show` for the subject gets the whole default line,
    /// decoration and all, through `emit` — grafting it as well would
    /// apply it twice.
    @Test("an unsuppressed default grafts nothing")
    func nothingSuppressed() throws {
        let l = try look(["colour the protein by chain"])
        #expect(l.graft.isEmpty, "got \(l.graft)")
        #expect(l.emit.contains { $0.contains("with shadows") },
                "the opening line should have been emitted whole: \(l.emit)")
    }

    /// A different subject is a different key and keeps its own default.
    @Test("another subject's line is not the protein's")
    func otherSubject() throws {
        let l = try look(["show the ligand as spheres"])
        #expect(l.graft["show the ligand"] == nil, "got \(l.graft)")
        #expect(l.emit.contains { $0.contains("with shadows") })
    }
}
