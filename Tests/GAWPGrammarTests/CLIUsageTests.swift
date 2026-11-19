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
    @Test("every flag the source reads is in the allowlist")
    func allowlistCoversTheSource() throws {
        let src = try CLIUsageTests.main()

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
