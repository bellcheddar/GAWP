import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE ONE ITEM ON `V1_3.md` §3 THAT LOSES A USER'S WORK.**
///
/// *"⌘S writes a file. Nothing auto-saves, and a crash loses the session —
/// the script is in the window and nowhere else until somebody presses
/// ⌘S."* Recorded 2026-11-27, built 2026-11-28 on Marc's *"complete the
/// list"*.
///
/// Every rule is tested against a temporary directory rather than the
/// container, because the point of putting `SessionRecovery` in `GAWPStyle`
/// is that the rules are checkable without launching the app — and the app
/// is the one place they cannot be checked.
@Suite("the script survives a crash")
struct SessionRecoveryTests {

    private func tempBase() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-recovery-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url,
                                                 withIntermediateDirectories: true)
        return url
    }

    /// Written, and read back as the same statements.
    @Test("a script written is a script recovered")
    func roundTrip() throws {
        let base = tempBase()
        let lines = ["load 1ubq",
                     "show the protein as cartoon",
                     "colour the protein by rainbow"]
        #expect(SessionRecovery.write(lines, in: base))
        let back = SessionRecovery.read(in: base)
        #expect(back == lines, "recovered \(back ?? [])")
    }

    /// **NOTHING TO RECOVER IS NOT AN EMPTY RECOVERY.** Nil and `[]` are
    /// different answers: one means nothing was lost, the other means
    /// something was and could not be read.
    @Test("an empty base recovers nothing at all")
    func nothingToRecover() {
        #expect(SessionRecovery.read(in: tempBase()) == nil)
    }

    /// **AN EMPTY SCRIPT REMOVES THE FILE.** An empty window means the
    /// session is gone on purpose, and offering to recover work that is not
    /// missing is how a safety net becomes noise.
    @Test("an empty script clears a file that was there")
    func anEmptyScriptClears() throws {
        let base = tempBase()
        #expect(SessionRecovery.write(["load 1ubq"], in: base))
        #expect(SessionRecovery.read(in: base) != nil)
        #expect(SessionRecovery.write([], in: base) == false)
        #expect(SessionRecovery.read(in: base) == nil,
                "the file survived an empty script")
    }

    /// Saving deliberately, or accepting a recovery, removes it.
    @Test("clearing removes the file")
    func clearing() throws {
        let base = tempBase()
        #expect(SessionRecovery.write(["load 1ubq"], in: base))
        SessionRecovery.clear(in: base)
        #expect(SessionRecovery.read(in: base) == nil)
    }

    /// **A LINE THAT WILL NOT PARSE DOES NOT COST THE OTHERS.** A recovery
    /// file is best-effort by definition: a window holding one bad line
    /// should still have the other twenty recoverable.
    @Test("one unparseable line does not lose the script")
    func oneBadLine() throws {
        let base = tempBase()
        let lines = ["load 1ubq", "flibbertigibbet the protein",
                     "show the protein as cartoon"]
        #expect(SessionRecovery.write(lines, in: base))
        let back = try #require(SessionRecovery.read(in: base))
        #expect(back == ["load 1ubq", "show the protein as cartoon"],
                "recovered \(back)")
    }

    /// **WHAT THE USER IS TOLD NAMES THE STRUCTURE.** "A session was
    /// recovered" is not information; the question anyone has is whether it
    /// is the session they care about.
    @Test("the description names the structure and the count")
    func theDescription() {
        let said = SessionRecovery.describe(
            ["load 1ubq", "show the protein as cartoon"])
        #expect(said.contains("1ubq"), "\(said)")
        #expect(said.contains("2 statement"), "\(said)")
        // And a session with nothing loaded says so rather than naming
        // nothing at all.
        let empty = SessionRecovery.describe(["colour the background in white"])
        #expect(empty.contains("no structure"), "\(empty)")
    }

    /// **THE FILE IS A `.gawp` SCRIPT**, which is the whole design: §1 makes
    /// the script the state, so recovery is opening a script and both
    /// binaries already read it. A recovery format of its own would be a
    /// second record of the same thing.
    @Test("the file is a script, readable by the parser that writes it")
    func theFileIsAScript() throws {
        let base = tempBase()
        _ = SessionRecovery.write(["load 1ubq", "show the protein as cartoon"],
                                  in: base)
        let url = SessionRecovery.fileURL(in: base)
        #expect(url.pathExtension == "gawp", "\(url.lastPathComponent)")
        let text = try String(contentsOf: url, encoding: .utf8)
        let script = try Script.parse(text)
        #expect(script.statements.count == 2, "\(text)")
    }
}

/// **AN INSTRUMENT RUN IS NOT A SESSION.**
///
/// The gate launches the app with `--script`, `--frametest`, `--screenshot`
/// and `--storeshot` several times a run, and every one of those left a
/// recovery file behind — so the next person to open GAWP would be told "an
/// unsaved session from last time is still here" about a session that was a
/// test. Found by looking in the container after a gate run, which is the
/// only place it shows: no test can see it and no screenshot contains it.
@Suite("a test run leaves no session behind")
struct RecoveryFlagsTests {

    /// The flags are listed in the app, and the guard reads them.
    @Test("the write is skipped under an instrument flag")
    func instrumentRunsWriteNothing() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = src.range(of: "private func writeRecovery()") else {
            Issue.record("the recovery write is gone")
            return
        }
        let rest = src[r.upperBound...]
        let end = rest.range(of: "\n    private func ")?.lowerBound
            ?? rest.endIndex
        let body = String(rest[..<end])
        #expect(body.contains("instrumentFlags"),
                "an instrument run still writes a recovery file")
        #expect(body.contains("CommandLine.arguments"),
                "nothing reads the flags the app was launched with")
    }

    /// **AND THE LIST COVERS THE FLAGS THE GATE ACTUALLY USES.** A list
    /// that missed one would leave the file behind on exactly the runs that
    /// happen most.
    @Test("every flag the gate launches the app with is in the list")
    func theListCoversTheGate() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let ci = try AppSurfaceTests.code(at: "scripts/ci.sh")
        for flag in ["--script", "--frametest", "--screenshot", "--storeshot"] {
            guard ci.contains(flag) else { continue }
            // One interpolated literal: a `Comment` is not a `String`,
            // and `+` on two literals is not one either. Seventh time
            // tonight, hence the note.
            #expect(src.contains("\"\(flag)\""),
                    "the gate launches with \(flag) and the app does not treat it as an instrument run")
        }
    }
}
