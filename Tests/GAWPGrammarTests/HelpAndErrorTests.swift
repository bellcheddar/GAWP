import Testing
import Foundation

@Suite("BUILD.md 1.15 — each subcommand has --help")
struct HelpAndErrorTests {

    /// WHICHEVER BINARY EXISTS, and loud when neither does.
    ///
    /// This pointed only at `.build/RELEASE/gawp-cli` while `swift test`
    /// builds `.build/DEBUG/`. Every test here then hit
    /// `guard FileManager.default.fileExists(...) else { return }` and passed
    /// having run nothing.
    ///
    /// MEASURED, not reasoned: moving the release binary aside and running
    /// this target gave **112 tests in 25 suites passed** — no failure, no
    /// visible skip. On any machine that had not happened to make a release
    /// build, every subcommand's `--help` contract was unasserted and green.
    ///
    /// Debug comes first because that is what `swift test` produces; CI builds
    /// release before it tests, so it finds either.
    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static var binary: String {
        let fm = FileManager.default
        for c in [".build/debug/gawp-cli", ".build/release/gawp-cli"] {
            let p = root.appendingPathComponent(c).path
            if fm.isExecutableFile(atPath: p) { return p }
        }
        return root.appendingPathComponent(".build/debug/gawp-cli").path
    }

    static func run(_ args: [String]) -> (out: String, status: Int32) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        guard (try? p.run()) != nil else { return ("", -1) }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(data: d, encoding: .utf8) ?? "", p.terminationStatus)
    }

    /// **Ten of twenty-nine subcommands answered `--help`.** The rest read it
    /// as an ARGUMENT: `canon --help` reported *"--help is not one of the 19
    /// verbs"*, and every file-taking subcommand tried to OPEN a file called
    /// `--help`.
    ///
    /// 1.15's acceptance is "each has `--help` and a test". This is the test,
    /// and it covers all of them rather than the one I happened to try.
    @Test("every subcommand answers --help", arguments: [
        "canon", "parse", "run", "diff", "validate", "convert", "automaton",
        "cif", "mtz", "map", "select", "measure", "compare", "align",
        "dssp", "sasa", "rama", "honesty", "bonds", "fetch", "connectors",
        "palette", "ramps", "regenerate", "resolve",
    ])
    func everySubcommandAnswersHelp(_ cmd: String) throws {
        // NOT A SKIP ANY MORE. "Skip rather than fail, because a missing
        // binary is not the thing under test" was reasonable until the path
        // turned out to name a configuration this run does not build — and
        // then the skip WAS the thing under test, silently.
        try #require(FileManager.default.isExecutableFile(atPath: Self.binary),
                     "\(Self.binary) not executable — every assertion below would pass unrun")
        let r = Self.run([cmd, "--help"])
        let why = "\(cmd) --help → \(r.out.prefix(90))"
        #expect(r.out.contains("usage") || r.out.contains("gawp-cli"),
                "\(why)")
        #expect(r.status == 0, "\(cmd) --help exited \(r.status)")
    }

    /// **A missing file printed an `NSError` dump with the absolute path.**
    ///
    ///     error: Error Domain=NSCocoaErrorDomain Code=260 "The file “x.cif”
    ///     couldn’t be opened …" UserInfo={NSFilePath=/Users/…/GAWP/x.cif, …}
    ///
    /// Two faults at once: the sentence a user needs is buried in framework
    /// detail, and a pasted error report carries someone's home directory
    /// layout — from a tool whose design is careful about what leaves the
    /// machine.
    @Test("a missing file is one readable sentence, with no absolute path")
    func missingFileReadsAsASentence() throws {
        try #require(FileManager.default.isExecutableFile(atPath: Self.binary),
                     "\(Self.binary) not executable — the assertions below would pass unrun")
        let r = Self.run(["cif", "/tmp/gawp-does-not-exist-9a7f.cif"])
        #expect(!r.out.contains("NSCocoaErrorDomain"), "\(r.out.prefix(120))")
        #expect(!r.out.contains("UserInfo"), "\(r.out.prefix(120))")
        // Hoisted: `#expect` takes a `Comment?`, so a `+` concatenation
        // does not compile. Fourth time today I have written one.
        let leaked = "an absolute path leaked: \(r.out.prefix(120))"
        #expect(!r.out.contains("/Users/"), "\(leaked)")
        // And it still says WHICH file, by name.
        #expect(r.out.contains("gawp-does-not-exist-9a7f.cif"),
                "\(r.out.prefix(120))")
    }

    /// GAWP's own errors describe themselves and must not be reworded by the
    /// Cocoa branch.
    @Test("a grammar error is unchanged")
    func grammarErrorUnchanged() throws {
        try #require(FileManager.default.isExecutableFile(atPath: Self.binary),
                     "\(Self.binary) not executable — the assertions below would pass unrun")
        let r = Self.run(["canon", "show the protein as banana"])
        #expect(r.out.contains("Expected a style"), "\(r.out.prefix(90))")
    }
}

@Suite("A number in a document is a claim")
struct DocumentedCountTests {

    /// **The README read "637 tests green" when there were 1,111.**
    ///
    /// Wrong by 474, in the most-read file in the repository, for long enough
    /// that I had read past it several times today. A count in prose rots the
    /// moment the suite grows, and nothing was watching it.
    ///
    /// This test does not pin the number — pinning it would make every new
    /// test a two-file change, and a guard that annoys gets deleted. It pins
    /// the ORDER OF MAGNITUDE, which is what makes the claim false rather
    /// than merely stale: 637 against 1,111 is a different story about the
    /// project, and a four-figure count read as three figures is the kind of
    /// error a reader acts on.
    @Test("the README's test count is not wildly out of date")
    func readmeCountIsPlausible() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let readme = try String(
            contentsOf: root.appendingPathComponent("README.md"),
            encoding: .utf8)
        // The claimed figure, as written: "1,111 tests green".
        guard let m = readme.range(of: #"([0-9],)?[0-9]{3} tests green"#,
                                   options: .regularExpression) else {
            Issue.record("the README no longer states a test count")
            return
        }
        let claimed = Int(readme[m]
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " tests green", with: "")) ?? 0
        // Four figures, because the suite passed a thousand today and will
        // not shrink below it without someone deleting tests on purpose.
        let why = "the README claims \(claimed) tests"
        #expect(claimed >= 1000, "\(why)")
    }
}

/// **THE SCRIPT THAT WRITES THE NUMBER MUST REFUSE A WRONG ONE.**
///
/// `readmeCountIsPlausible` above is the safety net and it worked: on
/// 2026-11-28 `cite-counts.sh` ran while the gate was running its own
/// suite, parsed a PARTIAL log, and wrote `**55 tests green**` into the
/// README — four figures down to two. The gate caught it.
///
/// But a test that catches it afterwards is the wrong place for the only
/// check: by then the wrong number is in the document a reader sees first.
/// The script refuses now, and these assert that it does.
@Suite("the count is refused before it is published")
struct CiteCountGuardTests {

    private func script() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("scripts/cite-counts.sh"),
            encoding: .utf8)
    }

    @Test("a count below a thousand is refused, not written")
    func lowCountRefused() throws {
        let s = try script()
        #expect(s.contains("-lt 1000"),
                "nothing stops a two-figure count reaching the README")
        #expect(s.contains("REFUSED"),
                "the refusal does not say it refused")
    }

    /// **AND A DROP IS REFUSED TOO.** 55 is obviously wrong; 1,900 against
    /// 2,218 is not obvious and is the same failure. Tests do not vanish
    /// without somebody deleting them, so a fall of more than 5% is a
    /// question rather than a new figure.
    @Test("a large drop is refused")
    func dropRefused() throws {
        let s = try script()
        #expect(s.contains("95 / 100"),
                "a count that dropped by a third would be published")
        #expect(s.contains("GAWP_CITE_FORCE"),
                "there is no way to publish a genuine reduction")
    }

    /// The guard must read the figure already in the documents, or it has
    /// nothing to compare against.
    @Test("it compares against the figure already published")
    func comparesAgainstCurrent() throws {
        let s = try script()
        #expect(s.contains("RELEASE_REVIEW.md"),
                "the guard has no previous figure to compare with")
    }
}
