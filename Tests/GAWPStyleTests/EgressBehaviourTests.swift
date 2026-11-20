import Testing
import Foundation

/// R7, ASSERTED BY BEHAVIOUR RATHER THAN BY READING THE SOURCE.
///
/// `ScriptExecutionTests.noNetworkInExecution` greps ONE file —
/// `Sources/gawp-cli/ExecuteScript.swift` — for `URLSession`, `dataTask`,
/// `https://` and `Fetcher(`. That is a reasonable guard and it is why this
/// one exists rather than replacing it: script execution is **not confined to
/// that file.** It calls into the command layer, the renderer and the data
/// layer, and networking reachable through any of those would leave
/// `ExecuteScript.swift` clean and the guard green.
///
/// ### The version of this test I nearly shipped could not fail
///
/// My first draft ran a script with the egress ledger redirected and asserted
/// the ledger never appeared, with a `fetch` as its positive control. The
/// control passed, the negative passed, and **the negative was vacuous.**
///
/// `ExecuteScript`'s `load` resolves through `locateStructure`, which searches
/// the committed fixtures and nothing else. It has no path to the `Fetcher`
/// at all, so no script can write an egress entry whatever it contains — and
/// the control proved the ledger works for the `fetch` SUBCOMMAND, a path the
/// negative test never exercises. A positive control in the wrong place is
/// worse than none, because it looks like diligence.
///
/// So the assertion here is the one that can actually fail: **a script whose
/// `load` names something not in the fixtures must fail LOUDLY.** Wire a
/// fetcher into `load` and this test goes green-to-red immediately, because
/// the unknown accession would start resolving.
@Suite("R7 — script execution reaches no network")
struct EgressBehaviourTests {

    /// Whichever configuration is built, preferring debug as `swift test` does.
    static var binary: String? {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let fm = FileManager.default
        for c in [".build/debug/gawp-cli", ".build/release/gawp-cli"] {
            let p = root.appendingPathComponent(c).path
            if fm.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Runs the binary with the ledger redirected, and reports the ledger's
    /// line count — `nil` when no ledger was created at all.
    static func ledgerLines(after args: [String], ledger: URL) throws -> Int? {
        let bin = try #require(Self.binary,
                               "no gawp-cli built — this would assert nothing")
        try? FileManager.default.removeItem(at: ledger)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        p.currentDirectoryURL = root
        var env = ProcessInfo.processInfo.environment
        env["GAWP_EGRESS_LEDGER"] = ledger.path
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard let text = try? String(contentsOf: ledger, encoding: .utf8) else {
            return nil
        }
        return text.split(separator: "\n").filter { !$0.isEmpty }.count
    }

    static func tmp(_ name: String) -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("gawp-egress-\(name)-\(UUID().uuidString)")
    }

    /// Bounds what the ledger proves: it records the `fetch` subcommand's
    /// egress. That is a real property, but it is NOT evidence about script
    /// execution, which never reaches this code.
    @Test("the ledger records the fetch subcommand's egress")
    func theLedgerWorksForFetch() throws {
        let ledger = Self.tmp("control")
        let n = try Self.ledgerLines(
            after: ["fetch", "rcsb", "1ubq", "--air-gap"], ledger: ledger)
        // If this fails, the negative test below is meaningless, which is
        // exactly why it is a test and not a comment.
        #expect(n != nil, "the egress ledger was not written at all")
        #expect((n ?? 0) >= 1, "ledger had \(n ?? 0) entries")
        try? FileManager.default.removeItem(at: ledger)
    }

    /// Runs the binary and returns (exit status, stderr).
    static func runScript(_ body: String, export: Bool) throws -> (Int32, String) {
        let bin = try #require(Self.binary,
                               "no gawp-cli built — this would assert nothing")
        let script = Self.tmp("s").appendingPathExtension("gawp")
        try body.write(to: script, atomically: true, encoding: .utf8)
        let out = Self.tmp("o").appendingPathExtension("png")
        let err = Self.tmp("e").appendingPathExtension("txt")
        FileManager.default.createFile(atPath: err.path, contents: nil)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = export
            ? ["run", script.path, "--export", "nature-single", "--out", out.path]
            : ["run", script.path]
        p.currentDirectoryURL = root
        p.standardOutput = FileHandle.nullDevice
        p.standardError = try FileHandle(forWritingTo: err)
        try p.run()
        p.waitUntilExit()
        let text = (try? String(contentsOf: err, encoding: .utf8)) ?? ""
        let madeFigure = FileManager.default.fileExists(atPath: out.path)
        for u in [script, out, err] {
            try? FileManager.default.removeItem(at: u)
        }
        return (madeFigure ? -99 : p.terminationStatus, text)
    }

    /// THE FALSIFIABLE ONE. `load` reaches only the committed fixtures, so an
    /// accession that is not among them cannot resolve. If a fetcher were
    /// ever wired into script execution, this accession would start resolving
    /// and the test would fail — which is the whole point of writing it this
    /// way round rather than asserting an absence.
    @Test("a script load that is not a committed fixture fails loudly")
    func unknownAccessionCannotResolve() throws {
        let (status, err) = try Self.runScript("""
            load 9XYZ
            show the protein as cartoon
            export at 900x700 as png
            """, export: true)
        #expect(err.contains("9XYZ NOT FOUND"),
                "stderr did not name the failed load: \(err.prefix(120))")
        #expect(err.contains("nothing loaded"),
                "R2: the failure was not loud: \(err.prefix(120))")
        #expect(status == 2, "exited \(status), so a failed load looked like success")
    }

    /// And the fixtures DO resolve, so the test above fails for the right
    /// reason — absence of a network path, not a `load` that never works.
    @Test("a committed fixture resolves, so the guard above is not vacuous")
    func committedFixtureResolves() throws {
        let (status, err) = try Self.runScript("""
            load fixtures/cif/1ubq.cif
            hide water
            show the protein as cartoon
            export at 900x700 as png
            """, export: true)
        #expect(!err.contains("NOT FOUND"), "\(err.prefix(120))")
        #expect(status == -99, "no figure was written; exit was \(status)")
    }
}
