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
        // **ANCHORED ON THE FUNCTION, not on `structure == nil`.** That
        // phrase now appears first in the script report's verdict line,
        // several thousand lines earlier, so the window opened on the wrong
        // code and the test failed about prose it was not looking at.
        guard let f = src.range(of: "private func explainEmptyResult"),
              let r = src.range(of: "structure == nil",
                                range: f.upperBound..<src.endIndex) else {
            Issue.record("no no-structure branch in explainEmptyResult")
            return
        }
        let branch = String(src[r.lowerBound...].prefix(600))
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
        #expect(b.contains("notOverwriting:"),
                "nothing suppresses a default the script already states")
    }

    /// **THE MATCHING ITSELF IS NOT TESTED HERE.** It moved into
    /// `Defaults.scriptLines(notOverwriting:)` when the other three callers
    /// turned up, and `SharedDefaultsMatcherTests` exercises it by calling
    /// it — which is better than reading this file for the name of a local
    /// variable. These two assertions failed when the code moved, which is
    /// the right outcome for a test tied to an implementation detail: what
    /// this suite checks now is that the app is WIRED to the matcher, and
    /// the behaviour is checked where the behaviour lives.
    @Test("the load path takes the lines the matcher allows")
    func takesTheAllowedLines() throws {
        let b = try body()
        #expect(b.contains("look.emit"),
                "the load path does not apply the matcher's own list")
        #expect(b.contains("look.kept"),
                "the suppressed defaults are not announced")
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

/// **ONE MATCHER, FOUR CALLERS** — the whole of why this is a function.
///
/// `Defaults.scriptLines` had four call sites: `gawp-cli`'s runner, which
/// suppressed a colliding style default and was right; the app's load path,
/// which suppressed nothing and so wrote over the author's statements; and
/// the two scene builders behind the snapshot panel and the store
/// screenshot, which applied the defaults ON TOP of the script they had
/// just replayed.
///
/// I fixed the load path alone first. Built-but-not-wired, in a fix ten
/// minutes old, and found by grepping for the other callers rather than
/// assuming there was one. See `V1_4.md` §6b.
@Suite("the suppression is one function, not a check per caller")
struct SharedDefaultsMatcherTests {

    /// Reads one `Defaults.scriptLines(` call's argument list, from after
    /// the opening paren to the one that balances it.
    static func argumentList(after text: String) -> String? {
        var depth = 1, out = ""
        for ch in text {
            if ch == "(" { depth += 1 }
            if ch == ")" { depth -= 1; if depth == 0 { return out } }
            out.append(ch)
        }
        return nil
    }

    /// **THE POSITIVE CONTROL, because the check above cannot be inverted
    /// in the source.** Deleting `notOverwriting:` from a real call site
    /// does not compile — it selects the other overload, which returns
    /// `[String]` rather than `OpeningLook` — so breaking the app on
    /// purpose cannot prove this matcher is able to fail. A call site
    /// written here can.
    ///
    /// It matters because the matcher this replaced was a 400-character
    /// window, and on 2026-12-23 it failed on four untouched call sites
    /// because one argument was added above the token. It was measuring
    /// the formatting.
    @Test("the matcher fails on a call site that lacks the guard")
    func theMatcherCanFail() throws {
        let guarded = "chainCount: 1, isPredicted: false, "
            + "hasWater: true, notOverwriting: script.statements)"
        let bare = "chainCount: 1, isPredicted: false, hasWater: true)"
        let long = String(repeating: "subject: \"the protein\", ", count: 40)
        #expect(Self.argumentList(after: guarded)?
            .contains("notOverwriting:") == true)
        #expect(Self.argumentList(after: bare)?
            .contains("notOverwriting:") == false,
                "the matcher passed a call with no guard at all")
        #expect(Self.argumentList(after: long + guarded)?
            .contains("notOverwriting:") == true,
                "the matcher lost the token behind \(long.count) characters of other arguments, which is the defect of 2026-12-23")
        #expect(Self.argumentList(after: "no closing paren here") == nil,
                "an unbalanced call read as though it were complete")
    }

    @Test("every caller passes what the script already states")
    func everyCallerUsesIt() throws {
        for file in ["Sources/GAWPApp/GAWPApp.swift",
                     "Sources/gawp-cli/ExecuteScript.swift"] {
            let src = try AppSurfaceTests.code(at: file)
            // **EACH CALL SITE, NOT A TOTAL.** This counted every
            // `notOverwriting:` in the file against every
            // `Defaults.scriptLines(`, so any OTHER function taking that
            // argument broke it — `LoadDefaults.impliedLines`, which
            // suppresses itself exactly the same way, failed a test about
            // a function it does not call. A count is not the claim; the
            // claim is that no scriptLines call is missing its guard.
            let sites = src.components(separatedBy: "Defaults.scriptLines(")
                .dropFirst()
            guard !sites.isEmpty else { continue }
            for (n, after) in sites.enumerated() {
                // **TO THE CALL'S OWN CLOSING PAREN, NOT 400 CHARACTERS.**
                // A fixed window is a measurement of the FORMATTING, and on
                // 2026-12-23 it broke on four call sites at once because
                // `hasWater:` was added above `notOverwriting:` and pushed
                // it past the edge. The argument list ends where its
                // parenthesis balances, so that is where this reads to, and
                // the claim survives an argument being added.
                var depth = 1
                var window = ""
                for ch in after {
                    if ch == "(" { depth += 1 }
                    if ch == ")" { depth -= 1; if depth == 0 { break } }
                    window.append(ch)
                }
                #expect(depth == 0,
                        "\(file): call \(n + 1) to Defaults.scriptLines has no balanced closing paren, so this test read the wrong text")
                #expect(window.contains("notOverwriting:"),
                        "\(file): call \(n + 1) to Defaults.scriptLines does not suppress what the script already states")
            }
        }
    }

    /// **AND THE MATCHER IS KEYED ON VERB AND SUBJECT.** The CLI's old rule
    /// suppressed the style default for ANY show-with-style anywhere in the
    /// script, so a script styling `the ligand` silently lost the protein's
    /// own opening style.
    @Test("a style on one subject does not suppress another's default")
    func keyedPerSubject() throws {
        let one = try Canon.parse("show the ligand as sticks")
        let look = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                        subject: "the protein",
                                        notOverwriting: [one])
        #expect(look.emit.contains("show the protein as cartoon with shadows"),
                "styling the ligand suppressed the protein's style default")
        #expect(look.kept.isEmpty, "something was kept out: \(look.kept)")
    }

    @Test("a style on the same subject does suppress it")
    func keyedOnTheSameSubject() throws {
        let one = try Canon.parse("show the protein as spheres")
        let look = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                        subject: "the protein",
                                        notOverwriting: [one])
        #expect(!look.emit.contains("show the protein as cartoon with shadows"),
                "the default would overwrite the author's own style")
        // And it is REPORTED as kept out, not just absent — the caller
        // announces this list, and an empty one would announce nothing.
        #expect(look.kept == ["show the protein as cartoon with shadows"],
                "kept: \(look.kept)")
        // And only that one: the colour default is untouched.
        #expect(look.emit.contains(where: { $0.hasPrefix("colour ") }),
                "the colour default went with it")
    }

    /// **MUTATION TEST.** With an empty `stated`, nothing is suppressed —
    /// which is the pre-fix behaviour and proves the filter is what does the
    /// work rather than something else upstream.
    @Test("nothing stated suppresses nothing")
    func emptyStatedSuppressesNothing() throws {
        let with = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                        subject: "the protein",
                                        notOverwriting: [])
        let without = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                           subject: "the protein")
        #expect(with.emit == without, "an empty horizon changed the defaults")
        #expect(with.kept.isEmpty, "nothing stated, yet something kept out")
    }
}

/// **A SCRIPT'S OWN FROZEN RECORDS MUST SURVIVE BEING OPENED.**
///
/// `openScript` re-runs each statement as `statement.render()` — the LINE,
/// without the indented `->` bindings beneath it — so opening a published
/// figure's script dropped its records and `frozenResolution` wrote new ones
/// with today's stamp. The record that says what the figure MEANT, replaced
/// by what the resolver thinks now, silently. §6 exists to prevent exactly
/// that: *"replay uses the frozen binding — identical figure, forever."*
///
/// This is §6 for the RECORD. Whether the frozen ATOMS are what gets drawn
/// is a separate question that `V1_4.md` §9 puts to Marc, because the
/// existing code stopped short of it deliberately.
@Suite("an opened script keeps the records it arrived with")
struct ReplayBindingTests {

    private func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// **THE WINDOW WAS `openScript` AND A 2,000-CHARACTER PREFIX**, and on
    /// 2026-12-17 it went red because the replay was split out of
    /// `openScript` into `replayScript` so that a figure dropped on the
    /// canvas runs through the same path a `.gawp` file does. Nothing the
    /// test is about had changed; the function it was reading had been
    /// renamed out from under it and the prefix now ran into a doc comment.
    ///
    /// Two corrections. The window is the function that actually does the
    /// collecting, FOUND BY NAME rather than assumed — and it ends where the
    /// next declaration begins instead of at a magic character count, so
    /// adding a paragraph of comment above the loop cannot break it again.
    /// `tests-that-measure-the-source` has four of these; this is the fifth.
    @Test("the records are collected before any statement runs")
    func collectedFirst() throws {
        let src = try app()
        guard let body = Self.functionBody(named: "replayScript", in: src)
        else {
            Issue.record("replayScript is gone — the replay moved again")
            return
        }
        guard let fill = body.range(of: "replayBindings["),
              let run = body.range(of: "compile()") else {
            Issue.record("the replay no longer collects the bindings")
            return
        }
        #expect(fill.lowerBound < run.lowerBound,
                "the bindings are collected after the statements have run")
    }

    /// The text of a function's body: from its `{` to the matching `}`.
    ///
    /// Braces are counted rather than a fixed prefix taken, so the window is
    /// the function and nothing else — not the comment of whatever is
    /// declared after it, which is what broke the version above.
    static func functionBody(named name: String, in src: String) -> String? {
        guard let decl = src.range(of: "func \(name)(") else { return nil }
        let chars = Array(src[decl.lowerBound...])
        guard let open = chars.firstIndex(of: "{") else { return nil }
        var depth = 0
        for i in open..<chars.count {
            if chars[i] == "{" { depth += 1 }
            if chars[i] == "}" {
                depth -= 1
                if depth == 0 { return String(chars[open...i]) }
            }
        }
        return nil
    }

    /// **AND THE RESOLVER CONSULTS THEM FIRST.** After the text guard would
    /// be too late: a published binding can name a term this app would not
    /// freeze at all today, and the guard returns nil for those.
    @Test("frozenResolution prefers a carried record")
    func resolverPrefersTheRecord() throws {
        let src = try app()
        guard let r = src.range(of: "private func frozenResolution") else {
            Issue.record("frozenResolution is gone")
            return
        }
        let body = String(src[r.upperBound...].prefix(1800))
        guard let carried = body.range(of: "replayBindings["),
              let guardText = body.range(of: "text.contains(\"cofactor\")") else {
            Issue.record("frozenResolution does not consult the carried records")
            return
        }
        #expect(carried.lowerBound < guardText.lowerBound,
                "the carried record is checked after the text guard, which returns nil first")
    }

    /// **AND THEY ARE CLEARED AFTERWARDS.** A record belongs to the script
    /// that arrived, not to the session: a statement typed later must
    /// resolve freshly, or the figure would be frozen to a file the user
    /// opened an hour ago.
    /// Same window fault as `collectedFirst`, and the same repair — plus one
    /// of its own: the guard was a bare `return`, so if `openScript` were
    /// ever renamed this test would PASS by checking nothing. A guard that
    /// cannot fail, in the test beside the one that just failed for a
    /// reason it could not report.
    @Test("the records are cleared when the script has run")
    func clearedAfter() throws {
        let src = try app()
        guard let body = Self.functionBody(named: "replayScript", in: src)
        else {
            Issue.record("replayScript is gone — the replay moved again")
            return
        }
        #expect(body.contains("replayBindings = [:]"),
                "the carried records outlive the script that brought them")
    }
}
