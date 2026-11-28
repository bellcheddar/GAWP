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

/// **A STATEMENT TYPED INTO AN EMPTY WINDOW SAID `applied`.**
///
/// With no structure loaded, `show the protein as cartoon` reported
///
///     applied show the protein as cartoon
///                line: (the line says nothing)
///
/// `applied`, about a figure with no atoms in it — R2's plain prohibition,
/// a plausible wrong answer where a loud absence belongs. The cause is one
/// line: `explainEmptyResult` opens with `guard let s = structure … else
/// { return }`, so the one case whose reason is CERTAIN is the one case it
/// never spoke about.
///
/// Found on 2026-11-28 by replaying a session GAWP had saved itself, whose
/// first two lines are a load's defaults journalled ahead of the load.
/// See `V1_4.md` §6.
@Suite("an empty window says why a statement did nothing")
struct NothingLoadedTests {

    @Test("the explainer speaks before it requires a structure")
    func itSpeaksWithNoStructure() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = src.range(of: "private func explainEmptyResult") else {
            Issue.record("explainEmptyResult is gone")
            return
        }
        let rest = src[r.upperBound...]
        // The no-structure branch must come BEFORE the guard that needs one,
        // which is the whole of the fix.
        let branch = rest.range(of: "structure == nil")
        let needs = rest.range(of: "guard let s = structure")
        guard let branch, let needs else {
            Issue.record("no `structure == nil` branch in explainEmptyResult")
            return
        }
        #expect(branch.lowerBound < needs.lowerBound,
                "the no-structure branch sits after the guard that returns on it")
    }

    /// **AND IT NAMES THE WAY OUT.** A refusal that does not say what to do
    /// instead is half a message; `load 1ubq` and File ▸ Open are the two
    /// routes, and both are in it.
    @Test("it says how to make the line work")
    func itNamesTheWayOut() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // **ANCHORED ON THE WHOLE PHRASE.** "no structure is loaded" occurs
        // three times in this file — a renderer reason and a record refusal
        // come first — so the short anchor found someone else's message and
        // failed on it.
        guard let r = src.range(of: "changed nothing yet: no structure is ") else {
            Issue.record("the no-structure message is gone")
            return
        }
        let near = String(src[r.lowerBound...].prefix(400))
        #expect(near.contains("load 1ubq"), "it does not say how to load one")
        #expect(near.contains("File ▸ Open"), "it names only the typed route")
        // **AND ITS PREDICTION IS TRUE, which took a real fix.** `show the
        // protein as spheres` then a load of 1crn rendered a ribbon until
        // `applyLoadDefaults` stopped writing over statements the author had
        // already made. It now renders spheres, so the message says the line
        // takes effect on load — and `DefaultsRespectScriptTests` is what
        // keeps that true.
        #expect(near.contains("takes effect as soon as one is there"),
                "the message no longer says what happens on load")
        #expect(!near.contains("will work as written"),
                "the wording that was measured false is back")
    }

    /// **`load` ITSELF IS EXEMPT**, because a load with no structure loaded
    /// is the normal case and the statement that fixes it.
    @Test("a load is not told that nothing is loaded")
    func loadIsExempt() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = src.range(of: "structure == nil") else {
            Issue.record("no no-structure branch")
            return
        }
        let branch = String(src[r.lowerBound...].prefix(500))
        #expect(branch.contains("st.verb != .load"),
                "a `load` would be told that nothing is loaded, which is the statement that loads something")
    }
}

/// **⌘S WROTE A SCRIPT WHOSE FIRST TWO LINES WERE DEAD.**
///
/// `saveSession` and the crash copy both read `scene.scene.script`, the
/// append-only journal. A load's opening look is applied inside the load's
/// own handling, so the journal reads
///
///     show the protein as cartoon
///     colour the protein by rainbow
///     load "…/1crn.cif"
///
/// and replaying what GAWP itself wrote prints "(the line says nothing)"
/// twice. The figure survived only because `load` re-applies the defaults —
/// §1 held by luck rather than by the script.
///
/// `--printscript` has printed both sources side by side since it was
/// written, and calls the cards "the file that would be saved". It was
/// right. See `V1_4.md` §6.
@Suite("a saved session is the window's script, not the journal")
struct SavedSourceTests {

    private func writers() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("neither writer reads the journal")
    func noWriterReadsTheJournal() throws {
        let src = try writers()
        for name in ["private func saveSession", "private func writeRecovery"] {
            guard let r = src.range(of: name) else {
                Issue.record("\(name) is gone")
                continue
            }
            let rest = src[r.upperBound...]
            let end = rest.range(of: "\n    private ")?.lowerBound
                ?? rest.endIndex
            let body = String(rest[..<end])
            #expect(!body.contains("scene.scene.script"),
                    "\(name) still writes the journal, whose first lines are a load's defaults ahead of the load")
            #expect(body.contains("activeStatements") || body.contains("script.text()"),
                    "\(name) does not read the window's own script")
        }
    }

    /// **AND A DISABLED LINE STAYS DISABLED.** `activeStatements` is the
    /// enabled cards; `text()` writes `# off:` for the rest. A saved session
    /// that silently re-enabled a line the author switched off would be a
    /// different figure.
    @Test("the saved text keeps a switched-off line switched off")
    func offStaysOff() throws {
        let ws = try AppSurfaceTests.code(
            at: "Sources/GAWPStyle/ScriptWorkspace.swift")
        guard let r = ws.range(of: "public func text()") else {
            Issue.record("ScriptWorkspace.text() is gone")
            return
        }
        let body = String(ws[r.lowerBound...].prefix(600))
        #expect(body.contains("# off: "), "a disabled line is written as if it ran")
        #expect(body.contains("ScriptStamp"), "the §11 header is missing")
    }
}

/// **A DEFAULT DOES NOT OVERWRITE A STATEMENT THE AUTHOR MADE.**
///
/// `show the protein as spheres` followed by a load of 1crn rendered a
/// RIBBON: `applyLoadDefaults` wrote the structure's opening look over the
/// earlier line without a word, so the script said spheres and the figure
/// was a cartoon. §1 in the live direction — the script is the state, and
/// here the state disagreed with it.
///
/// Measured after the fix: `geometry atoms=327 visible=327 ribbon=0
/// colours=46` — spheres, with the colour default still applied, because
/// the script says nothing about colour. See `V1_4.md` §6b.
@Suite("the script wins over a load's opening look")
struct DefaultsRespectScriptTests {

    private func body() throws -> String {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = src.range(of: "private func applyLoadDefaults") else {
            Issue.record("applyLoadDefaults is gone")
            return ""
        }
        let rest = src[r.upperBound...]
        let end = rest.range(of: "\n    private ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    @Test("it consults the script before emitting a default")
    func itConsultsTheScript() throws {
        let b = try body()
        #expect(b.contains("activeStatements"),
                "the defaults are emitted without looking at the script")
        #expect(b.contains("alreadyStated"),
                "nothing suppresses a default the script already states")
    }

    /// **KEYED ON VERB AND SUBJECT, not on the whole line.** `show the
    /// protein as spheres` must suppress the STYLE default and leave the
    /// colour default alone — matching whole lines would suppress neither,
    /// since the default's line is `show the protein as cartoon`.
    @Test("the key is verb and subject, so only the colliding default goes")
    func keyedOnVerbAndSubject() throws {
        let b = try body()
        #expect(b.contains("st.verb.rawValue"), "the key ignores the verb")
        #expect(b.contains("lowercased()"),
                "the key is case-sensitive, so `The Protein` would collide with nothing")
    }

    /// **AND IT SAYS SO ON STDERR**, beside the `default   <line>` the
    /// emitted ones print. A suppression nobody can see is the silent state
    /// change §1 forbids, in the other direction.
    @Test("a suppressed default is announced")
    func suppressionIsAnnounced() throws {
        let b = try body()
        #expect(b.contains("kept `"), "a default vanishes without a word")
    }
}
