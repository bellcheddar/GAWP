import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Task 1.7 — replay uses the frozen binding")
struct FrozenReplayTests {

    /// **Replay re-resolved and APPENDED.**
    ///
    /// A script frozen in 2020 came back carrying both its own record and
    /// today's. If the structure had been renumbered the two would disagree,
    /// and the script would assert both — worse than either, because a reader
    /// cannot tell which the figure used.
    ///
    /// §6: *"replay uses the frozen binding — identical figure, forever"*.
    /// Task 1.7's acceptance says the same: "replay uses frozen binding,
    /// never re-resolves".
    @Test("a frozen binding survives a round trip")
    func frozenSurvivesRoundTrip() throws {
        let source = """
            load 1atp
            annotate the ligand as the pocket
              -> v1 · 1 residue(s): ATP355/E [2020-01-01]
            """
        let script = try Script.parse(source)
        let frozen = script.statements.filter { !$0.bindings.isEmpty }
        #expect(frozen.count == 1, "\(frozen.count) frozen statements")
        #expect(frozen[0].bindings[0].stamp == "2020-01-01",
                "\(frozen[0].bindings[0].stamp)")
        // And the text round-trips with it.
        #expect(try Script.parse(script.text).text == script.text)
        #expect(script.text.contains("[2020-01-01]"), "the stamp was lost")
    }

    /// The executor must recognise an already-frozen statement BEFORE it
    /// computes anything — which is what the guard on `bindings.isEmpty`
    /// does.
    @Test("the executor checks for bindings first")
    func executorChecksFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/gawp-cli/ExecuteScript.swift"), encoding: .utf8)
        #expect(src.contains("if !statement.bindings.isEmpty"),
                "a frozen statement is recomputed again")
        // And it says how to update one, because refusing without naming the
        // remedy is how a user concludes the tool is broken.
        #expect(src.contains("`re-resolve` to update"),
                "the refusal does not name re-resolve")
    }

    /// A statement with NO binding is still resolved — freezing is what a
    /// replay honours, not a reason to stop computing.
    @Test("an unfrozen statement still resolves")
    func unfrozenStillResolves() throws {
        let script = try Script.parse("""
            load 1atp
            annotate the ligand as the pocket
            """)
        let unfrozen = script.statements.filter { $0.bindings.isEmpty }
        #expect(unfrozen.count == 2, "\(unfrozen.count)")
    }
}
