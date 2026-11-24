import Testing
import Foundation

@Suite("The CLI's help must list what the CLI does")
struct CLIUsageTests {

    /// **Fourteen commands existed and were not in the help**, including
    /// `density`, `honesty`, `omit`, `rama` and `render` — the entry points
    /// to most of Phase 4.
    ///
    /// That is the same class of failure as a status line written from types:
    /// the program and its description disagreed, and the description was the
    /// only thing a user could see. Someone looking for the model-honesty
    /// flags would have concluded they were not built — which is exactly what
    /// I concluded about several features today, from the same kind of
    /// evidence.
    ///
    /// Scanned from the SOURCE rather than by running the binary, so the test
    /// works in a checkout that has not been built.
    @Test("every dispatched command appears in the usage text")
    func everyCommandIsDocumented() throws {
        let source = try CLIUsageTests.main()

        // The dispatch arms: `    case "name":` at one indent level inside
        // the switch.
        var dispatched: Set<String> = []
        for line in source.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("    case \""), t.hasSuffix(":") else {
                continue
            }
            // `case "a", "b":` — several spellings of one command.
            for part in t.dropFirst(5).dropLast().components(separatedBy: ",") {
                let name = part.trimmingCharacters(
                    in: CharacterSet(charactersIn: " \""))
                if !name.isEmpty, name.first!.isLetter || name.hasPrefix("-") {
                    dispatched.insert(name)
                }
            }
        }
        #expect(dispatched.count > 30,
                "only \(dispatched.count) commands found — the scan is wrong")

        // The usage block is everything the help prints at two spaces.
        let usage = source.components(separatedBy: "\n")
            .filter { $0.hasPrefix("      ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .compactMap { $0.components(separatedBy: " ").first }

        let documented = Set(usage)
        let missing = dispatched.subtracting(documented).sorted()
        let why = "undocumented commands: \(missing.joined(separator: ", "))"
        #expect(missing.isEmpty, "\(why)")
    }

    static func main() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Sources/gawp-cli/main.swift"),
            encoding: .utf8)
    }
}

@Suite("A misspelled flag must not become a silent default")
struct FlagCheckTests {

    /// **`--materail clay` rendered matte.** `--sample 999` rendered one
    /// sample. `--probe 1.8` used the default probe. Every one succeeded,
    /// printed a figure, and the figure was not the one asked for.
    ///
    /// For a tool whose output gets published that is the worst shape of
    /// error in the project: the user states a parameter, the tool appears to
    /// comply, and the difference is invisible until someone tries to
    /// reproduce the figure and cannot.
    ///
    /// Found by passing deliberate typos, not by reading code.
    /// **AND THE CONVERSE, WHICH WAS MISSING AND IS THE SAME DEFECT.**
    ///
    /// The test below checks every flag the source READS is allowlisted, so
    /// a flag the code looks for cannot be refused as unknown. Nothing
    /// checked the other direction: a flag in the allowlist that NOTHING
    /// reads is accepted, has its value stripped from the arguments, and is
    /// then silently discarded.
    ///
    /// Thirteen of forty-six were in that state — `--width`, `--quiet`,
    /// `--seed`, `--json` and the rest. `gawp-cli run … --width 600` and
    /// `--width 1400` both wrote 1500x1125. None was advertised in `--help`,
    /// none was read anywhere, and none was passed by any script or test in
    /// this repository: names left in a list.
    ///
    /// **AN UNKNOWN FLAG IS ALREADY REFUSED, WITH AN EXIT CODE AND NO
    /// OUTPUT FILE.** Being on the allowlist is the only thing that turned
    /// that refusal into silence, which is this suite's own stated worst
    /// case: "the user states a parameter, the tool appears to comply, and
    /// the difference is invisible until someone tries to reproduce the
    /// figure and cannot". Removing them restores the refusal; `--width`
    /// now exits 2 and writes nothing.
    @Test("every flag in the allowlist is read by the source")
    func sourceReadsEveryAllowlistedFlag() throws {
        let src = try CLIUsageTests.main()

        // The two declaration lists themselves, removed before scanning —
        // otherwise every flag "appears" in the source by being declared.
        var body = src
        for list in ["let knownFlags: Set<String> = [",
                     "let valueFlags: Set<String> = ["] {
            guard let start = body.range(of: list),
                  let end = body.range(of: "]", range: start.upperBound..<body.endIndex)
            else { continue }
            body.removeSubrange(start.lowerBound..<end.upperBound)
        }

        // **THE WHOLE CLI TARGET, NOT ONE FILE.** My first version scanned
        // `main.swift` alone and reported `--simulate` and `--trace` as
        // unread; both are read in `ExecuteScript.swift`. A check that
        // cannot see half the target reports the half it cannot see.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/gawp-cli")
        var elsewhere = ""
        for file in (try? FileManager.default
            .contentsOfDirectory(atPath: root.path)) ?? []
        where file.hasSuffix(".swift") && file != "main.swift" {
            elsewhere += (try? String(
                contentsOf: root.appendingPathComponent(file),
                encoding: .utf8)) ?? ""
        }

        var unread: [String] = []
        for flag in knownFlagsDeclared(in: src)
        where !body.contains("\"\(flag)\"")
            && !elsewhere.contains("\"\(flag)\"") {
            unread.append(flag)
        }
        #expect(unread.isEmpty,
                "allowlisted and never read, so they are accepted and discarded: \(unread.sorted())")
    }

    /// The allowlist as the source declares it.
    func knownFlagsDeclared(in src: String) -> [String] {
        guard let start = src.range(of: "let knownFlags: Set<String> = ["),
              let end = src.range(of: "]", range: start.upperBound..<src.endIndex)
        else { return [] }
        let list = src[start.upperBound..<end.lowerBound]
        return list.split(separator: ",").compactMap { piece in
            let t = piece.trimmingCharacters(
                in: CharacterSet(charactersIn: " \n\t\""))
            return t.hasPrefix("--") ? t : nil
        }
    }

    /// **THE WHOLE TARGET, NOT `main.swift`.** This scanned one file, and
    /// `ExecuteScript.swift` reads flags too: `--no-denoise` turns the trace
    /// path's denoiser off, was never allowlisted, and answered "unknown
    /// flag --no-denoise — did you mean --denoise?" — recommending a flag
    /// that does the opposite and belongs to another subcommand. The one
    /// test written to prevent that could not see the file it happened in.
    @Test("every flag the source reads is in the allowlist")
    func allowlistCoversTheSource() throws {
        var src = try CLIUsageTests.main()
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/gawp-cli")
        for file in (try? FileManager.default
            .contentsOfDirectory(atPath: dir.path)) ?? []
        where file.hasSuffix(".swift") && file != "main.swift" {
            src += (try? String(contentsOf: dir.appendingPathComponent(file),
                                encoding: .utf8)) ?? ""
        }

        // Flags the code actually looks for.
        var used: Set<String> = []
        var i = src.startIndex
        while let r = src.range(of: #""--"#, range: i..<src.endIndex) {
            let rest = src[r.lowerBound...].dropFirst()
            let flag = rest.prefix { $0 != "\"" }
            // A FLAG, not any string that starts with two dashes. The first
            // version of this scan matched `"--- gawp ---"` out of an echo
            // line and reported it as a missing flag — a check that fails on
            // its own scanning is worse than no check, because the next
            // person silences it.
            let shape = flag.dropFirst(2)
            let isFlag = !shape.isEmpty
                && shape.allSatisfy { $0.isLowercase || $0 == "-" }
                && !shape.hasPrefix("-")
            if isFlag { used.insert(String(flag)) }
            i = r.upperBound
        }
        #expect(used.count > 30, "only \(used.count) flags found — scan is wrong")

        // The allowlist literal, as written.
        guard let start = src.range(of: "let knownFlags: Set<String> = ["),
              let end = src.range(of: "]", range: start.upperBound..<src.endIndex)
        else {
            Issue.record("knownFlags is gone"); return
        }
        let listed = Set(src[start.upperBound..<end.lowerBound]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"")) }
            .filter { !$0.isEmpty })

        // **THE HAND-WRITTEN LIST WAS WRONG THE FIRST TIME.** It omitted
        // `--bounces`, which CI passes to the tier C step — so the check that
        // was meant to catch typos rejected a real flag and broke the build.
        // An allowlist is a second source of truth about what flags exist;
        // this test is what keeps it the same as the first.
        let missing = used.subtracting(listed).sorted()
        let why = "flags the code reads but the allowlist omits, so a real "
                + "flag would be refused: \(missing.joined(separator: ", "))"
        #expect(missing.isEmpty, "\(why)")
    }

    /// The suggestion is the point: these are typos, and a user wants to be
    /// told which flag they meant.
    @Test("a near-miss suggests the flag it meant")
    func suggestsTheNearestFlag() throws {
        let src = try CLIUsageTests.main()
        #expect(src.contains("did you mean"),
                "an unknown flag is refused without a suggestion")
        // Edit distance, bounded — an unrelated word should suggest nothing
        // rather than the alphabetically nearest flag.
        #expect(src.contains("$0.1 <= 3"),
                "the suggestion is unbounded and will propose nonsense")
    }
}

@Suite("run says when it does something other than asked")
struct RunHonestyTests {

    /// **`run script.gawp --out figure.png` exited 0 and wrote nothing.**
    ///
    /// A user naming an output path and getting silent success is the same
    /// shape as `render` dropping statements: the command agreed and did not
    /// do it.
    ///
    /// Refused rather than defaulting to a preset, because the preset decides
    /// the physical width and dpi of a figure someone will submit to a
    /// journal — choosing one for them is exactly the invisible decision §8
    /// exists to prevent.
    @Test("--out without --export is refused with the command to use")
    func outWithoutExportRefuses() throws {
        let src = try CLIUsageTests.main()
        #expect(src.contains("--out names a file but no --export preset"),
                "--out alone writes nothing, silently, again")
        #expect(src.contains("GAWP will not choose one for you"),
                "the refusal does not say why it will not guess")
    }

    /// **`export at 1200x900` is `GRAMMAR.md` §12.1's own worked example**,
    /// and with a preset the figure came out 1051×788 with nothing said.
    ///
    /// The preset is the right winner — it is what the journal requires — but
    /// §1 makes the script the state. A script saying one size and a file
    /// being another has to be stated, or the script has stopped describing
    /// the figure.
    @Test("a preset overriding the script's size is reported")
    func sizeOverrideIsReported() throws {
        let src = try CLIUsageTests.main()
        #expect(src.contains("the script asks for"),
                "the preset silently overrides the script's size")
        // Matched on a fragment that survives the source's line wrapping —
        // the message is split across two string literals, so the full
        // sentence never appears contiguously in the file.
        #expect(src.contains("wins, because it is what the journal requires"),
                "the override is reported without saying which wins or why")
    }
}

/// **A MISSPELLED COMMAND REPORTED SUCCESS.**
///
/// `usage()` ended `exit(args.isEmpty ? 1 : 0)`, so every invocation that
/// carried a command word exited 0 -- including a command that does not
/// exist and one missing its arguments:
///
///     gawp-cli nosuchthing && echo "ok"      → ok
///     gawp-cli compare a b                   → usage, exit 0
///
/// No script calling this tool could detect misuse. The 0 was deliberate for
/// `--help`, which is not an error, and the other two cases shared the
/// function.
///
/// Found by running all 44 documented commands and reading their exit codes,
/// which nothing had done.
@Suite("misuse is distinguishable from help")
struct UsageExitCodeTests {

    /// **CODE ONLY, NOT COMMENTS.** The fix's own comment records the
    /// expression it replaced, because showing the old line is how the next
    /// reader understands it -- and a plain `contains` flagged that comment
    /// as the defect. The THIRD time this session a guard tripped on its own
    /// documentation; the discriminator is always the same.
    static func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let raw = try String(
            contentsOf: root.appendingPathComponent("Sources/gawp-cli/main.swift"),
            encoding: .utf8)
        return raw.components(separatedBy: "\n").filter {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("//") && !t.hasPrefix("///")
        }.joined(separator: "\n")
    }

    /// Asserted by source because the binary is not importable, and the
    /// behaviour is a single expression.
    @Test("usage decides its exit code from why it was called")
    func exitCodeDependsOnReason() throws {
        let src = try Self.source()
        #expect(!src.contains("exit(args.isEmpty ? 1 : 0)"),
                "usage still exits 0 for a command word, so misuse reports success")
        #expect(src.contains("exit(why == .helpRequested ? 0 : 2)"),
                "usage no longer distinguishes a help request from misuse")
    }

    @Test("the help path asks for help and the dispatch default does not")
    func callSites() throws {
        let src = try Self.source()
        #expect(src.contains("usage(.helpRequested)"),
                "no call site asks for help, so --help would exit 2")
        // The dispatch's `default:` is misuse, and takes the default
        // argument rather than naming it.
        guard let d = src.range(of: "    default:\n        usage()",
                                options: .regularExpression) else {
            Issue.record("the dispatch default no longer calls usage()")
            return
        }
        #expect(!src[d].contains("helpRequested"),
                "an unknown command is being treated as a help request")
    }
}

/// **A FLAG THE CHOSEN SUBCOMMAND DOES NOT READ IS NOW REFUSED TOO.**
///
/// The allowlist is global and the implementations are per-command, which is
/// how eleven flags came to be accepted by `run` and silently dropped:
/// `--dpi`, `--ground`, `--material`, `--ao`, `--bounces`, `--sample`,
/// `--sigma`, `--grid`, `--resolution`, `--model`, `--endpoint`. Each was
/// written for one subcommand, added to the global list so that subcommand
/// would accept it, and thereby made silent everywhere else.
///
///     gawp-cli run fig.gawp --export slide --ao 0.9    identical figure
///     gawp-cli run fig.gawp --export slide --sample 8  identical figure
///
/// Eleven more refusals would have fixed those eleven. `commandFlags` fixes
/// the shape: a command refuses a flag it does not read, so the next flag
/// written for one subcommand cannot be silent in the others.
@Suite("a subcommand refuses flags it does not read")
struct PerCommandFlagTests {

    static func source() throws -> String {
        try CLIUsageTests.main()
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("the check is wired to the command, not only to the allowlist")
    func checkTakesTheCommand() throws {
        let src = try Self.source()
        #expect(src.contains("checkFlags(command: cmd)"),
                "checkFlags no longer receives the command, so a misplaced flag is silent again")
        #expect(src.contains("let commandFlags: [String: Set<String>]"),
                "the per-command table is gone")
    }

    /// **EVERY FLAG A COMMAND'S TABLE LISTS MUST BE A REAL FLAG.** A typo
    /// here refuses a flag that works, which is worse than the silence it
    /// replaced — so the table is checked against the allowlist.
    @Test("every flag in the per-command table is a known flag")
    func tableEntriesAreKnown() throws {
        let src = try Self.source()
        guard let start = src.range(of: "let commandFlags: [String: Set<String>] = ["),
              let end = src.range(of: "\n]", range: start.upperBound..<src.endIndex)
        else {
            Issue.record("could not find the commandFlags table")
            return
        }
        let table = String(src[start.upperBound..<end.lowerBound])
        let listed = Set(table.split(separator: "\"").filter { $0.hasPrefix("--") }
                            .map(String.init))
        let known = Set(CLIUsageTests.knownFlagNames(in: try CLIUsageTests.main()))
        let unknown = listed.subtracting(known)
        #expect(unknown.isEmpty,
                "the per-command table lists flags the build does not know, so they would be refused twice over: \(unknown.sorted())")
        #expect(!listed.isEmpty, "the table lists no flags at all")
    }
}

extension CLIUsageTests {
    /// The allowlist as the source declares it, shared by the suites above.
    static func knownFlagNames(in src: String) -> [String] {
        guard let start = src.range(of: "let knownFlags: Set<String> = ["),
              let end = src.range(of: "]", range: start.upperBound..<src.endIndex)
        else { return [] }
        return src[start.upperBound..<end.lowerBound]
            .split(separator: ",").compactMap {
                let t = $0.trimmingCharacters(
                    in: CharacterSet(charactersIn: " \n\t\""))
                return t.hasPrefix("--") ? t : nil
            }
    }
}
