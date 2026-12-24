import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **A plain `gawp-cli run script.gawp` said nothing about what it had not
/// applied.**
///
/// The notices lived inside `executeScript`, which runs only when `--out` is
/// given, so a script containing `spin the protein` -- which a still figure
/// cannot do -- was answered:
///
///     ok — 2 statements, locale en-GB, 0 frozen
///
/// With `--export` the same script printed "spin not applied". Running
/// WITHOUT an export is how someone checks a script before committing it,
/// and that was the silent run. Same shape as the 111-of-117 silent spec
/// examples earlier in this audit: a report behind a flag nobody passes when
/// they are only looking.
@Suite("statements a still run cannot apply")
struct UnappliedStatementsTests {

    static func parse(_ lines: [String]) -> [Statement] {
        lines.compactMap { try? Canon.parse($0) }
    }

    @Test("a spin in a still script is reported")
    func spinReported() {
        let n = UnappliedStatements.forStill(
            statements: Self.parse(["load 1ubq", "spin the protein"]))
        #expect(n.count == 1, "notices: \(n)")
        #expect(n.first?.verb == "spin", "verb: \(String(describing: n.first))")
    }

    /// **THE CONTROL.** Without this, "reports a spin" would pass just as
    /// happily if the function reported everything.
    @Test("a script with no spin is quiet")
    func quietOtherwise() {
        let n = UnappliedStatements.forStill(statements: Self.parse([
            "load 1ubq", "show the protein as cartoon",
            "colour the protein by chain", "measure the distance between "
            + "residue 10 of chain A and residue 20 of chain A"]))
        #expect(n.isEmpty, "a still script with nothing animated reported: \(n)")
    }

    /// Reported ONCE however many times it is asked for: a notice repeated
    /// per line is noise on a long script.
    @Test("two spins are one notice")
    func deduplicated() {
        let n = UnappliedStatements.forStill(statements: Self.parse([
            "spin the protein", "spin the protein"]))
        #expect(n.count == 1, "notices: \(n)")
    }

    /// A caller that CAN animate gets nothing, which is what lets the app
    /// share this rule rather than own a second copy that could disagree.
    @Test("an animating caller is told nothing")
    func animatingIsSilent() {
        let n = UnappliedStatements.forStill(
            statements: Self.parse(["spin the protein"]), animating: true)
        #expect(n.isEmpty, "the app was told its own spin would not apply: \(n)")
    }

    /// **THE STALE MESSAGE.** The reason used to read "the Timeline
    /// workspace is post-v1 (BUILD.md §4)", which was true when written and
    /// false from the day trajectories landed -- the same stale honesty as
    /// the rail's "lasso: not built" note that outlived the lasso being
    /// built. A sentence a user believes and acts on is worse wrong than
    /// absent.
    @Test("the reason does not claim the Timeline is unbuilt")
    func noStaleTimelineClaim() {
        let n = UnappliedStatements.forStill(
            statements: Self.parse(["spin the protein"]))
        let reason = n.first?.reason ?? ""
        #expect(!reason.contains("post-v1"),
                "the spin notice still calls the Timeline post-v1: \(reason)")
        #expect(reason.contains("viewport") || reason.contains("movie"),
                "the notice does not say where a spin DOES work: \(reason)")
    }

    @Test("the printed line names the verb and the reason")
    func formatted() {
        let lines = UnappliedStatements.lines(
            UnappliedStatements.forStill(
                statements: Self.parse(["spin the protein"])))
        #expect(lines.count == 1, "lines: \(lines)")
        #expect(lines.first?.hasPrefix("spin") == true, "lines: \(lines)")
        #expect(lines.first?.contains("not applied") == true, "lines: \(lines)")
    }
}

/// **THE APP REFUSED A LINE AND SAID ONLY WHAT WAS TYPED.**
///
/// `CommandLayer.compile` reaches Tier 1 through `try? Canon.parse`, so the
/// parser's error is discarded at that `try?` and `.notUnderstood` carries
/// the utterance alone. Typing ordinary English at the command bar —
/// "make the protein look like a cartoon and colour it by chain" — got
///
///     refused make the protein look like a cartoon and colour it by chain
///
/// and nothing else, while `gawp-cli` ran the same text and answered
/// *"make" is not one of the 20 verbs (GRAMMAR.md §4).*
///
/// The command bar is the likeliest place a user meets a refusal, and it
/// was the surface that explained least. The parity sweep found this shape
/// for VAGUE TERMS and it was fixed one layer down; this is the
/// parse-failure half of the same thing.
///
/// A source assertion, because `GAWPApp` is an executable no test bundle
/// can import.
@Suite("a refused line says why")
struct RefusalExplainsTests {

    static func code(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("the app recovers the parser's reason for a refusal")
    func appExplainsRefusals() throws {
        let src = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("static func reason(for line: String)"),
                "the app can no longer recover why a line failed to parse")
        #expect(src.contains("if case .notUnderstood(let text) = echo.problem"),
                "the app no longer notes the reason, so a refusal is bare again")
    }

    /// **AND THE PARSER MUST STILL PRODUCE ONE.** The app's message is only
    /// as good as the error it re-parses for, so the sentence that makes
    /// this worth doing is asserted directly.
    @Test("the parser names an unknown verb and its section")
    func parserNamesTheVerb() {
        do {
            _ = try Canon.parse(
                "make the protein look like a cartoon and colour it by chain")
            Issue.record("that line should not parse")
        } catch {
            let said = "\(error)"
            #expect(said.contains("make"),
                    "the error does not name the offending word: \(said)")
            #expect(said.contains("verb"),
                    "the error does not say what was wrong: \(said)")
        }
    }
}

/// **THE OTHER SILENCE: a statement that resolved to nothing.**
///
/// Marc's ruling of 2026-11-26. `gawp-cli run dead.gawp` answered
///
///     ok — 5 statements, locale en-GB, 0 frozen
///
/// for a script in which three of the five selected no atoms. Fable measured
/// the band at **21.4% of 323 plausible sentences** — parsed, applied,
/// changed nothing, reported as success — against 36.5% that did what was
/// meant. It was the largest single group in the language and the one a user
/// cannot tell from working.
@Suite("a statement that resolved to nothing says so")
struct EmptyResolutionNoticeTests {

    /// The resolver a caller supplies, faked here: this module cannot import
    /// `GAWPData`, which is the whole reason the real one is a closure.
    private func notices(_ lines: [String],
                         counts: [String: Int] = [:],
                         refusals: [String: String] = [:])
    -> [UnappliedStatements.Notice] {
        UnappliedStatements.forEmptyResolution(
            statements: lines.compactMap { try? Canon.parse($0) },
            resolve: { _, object, _ in
                if let why = refusals[object.text] { return .refused(why) }
                // **THE DEFAULT IS EMPTY, and the first version of this
                // helper defaulted to 1.** That made
                // `kindNamingVerbsAreSkipped` — whose whole subject is what
                // happens when everything resolves to nothing — resolve
                // everything to one atom, so it passed with the verb guard
                // deleted. A test that cannot fail, caught by planting the
                // defect it exists for, which is the only way these are
                // ever caught.
                return .count(counts[object.text] ?? 0)
            })
    }

    @Test("an empty selection is reported, a full one is not")
    func emptyIsReported() {
        // The keys are the CANONICAL object text, which is what the real
        // resolver is handed: `select the lysines` canonicalises to `select
        // residues named LYS`, and keying this on what the user typed was a
        // second way the first draft of this test lied to itself.
        let out = notices(["select the lysines", "select atoms named ZZ9"],
                          counts: ["residues named LYS": 112,
                                   "atoms named ZZ9": 0])
        #expect(out.count == 1,
                "expected one notice, got \(out.map(\.reason))")
        #expect(out[0].verb == "select")
        #expect(out[0].reason.contains("atoms named ZZ9"),
                "the notice does not name what selected nothing: \(out[0].reason)")
        #expect(!out[0].reason.contains("LYS"),
                "a selection of 112 atoms was reported as empty")
    }

    @Test("the engine's own reason is passed through, not replaced")
    func refusalIsQuoted() {
        let out = notices(["hide the catalytic triad"],
                          refusals: ["the catalytic triad":
                                        "'the catalytic triad' is a vague term (GRAMMAR.md §6)"])
        #expect(out.count == 1)
        #expect(out[0].reason.contains("vague term"),
                "the engine's sentence was dropped: \(out[0].reason)")
    }

    /// **THE VERBS THIS MUST NOT SECOND-GUESS.** `compute the solvent
    /// accessible surface` names a KIND, not a selection, and `load 1ubq`
    /// names a file. Resolving either gives nothing and would print a reason
    /// for a question nobody asked — which is precisely the regression that
    /// scoping `surface` fixed in the parser earlier the same day.
    @Test("a verb whose object names a kind is left alone")
    func kindNamingVerbsAreSkipped() {
        let out = notices(["compute the solvent accessible surface",
                           "load 1ubq",
                           "measure the distance from CA 10 to CA 20",
                           "export the figure"],
                          counts: [:])   // everything resolves to nothing
        #expect(out.isEmpty,
                "a kind-naming verb was reported: \(out.map(\.reason))")
    }

    /// The prefix says "not applied"; the reason must not say it again.
    @Test("the sentence reads once, not twice")
    func noDoubledOutcome() {
        let out = UnappliedStatements.lines(
            notices(["select atoms named ZZ9"],
                    counts: ["atoms named ZZ9": 0]))
        #expect(out.count == 1)
        #expect(out[0].contains("not applied"))
        #expect(!out[0].contains("changed nothing"),
                "the outcome is stated twice: \(out[0])")
    }
}

/// **THE REPORT'S OWN COLUMN, WRITTEN AND READ BY ONE NUMBER.**
///
/// `rendered` pads the verdict to a fixed width and `parse` drops the same
/// count. They were 9 and 8 for one commit: every parsed line kept a leading
/// space, no statement matched its twin in the other binary, and the gate
/// reported `show the ligand as spheres` as "the app did not report it at
/// all". The binaries agreed; the reader of their reports did not.
@Suite("a report round-trips through its own parser")
struct ScriptReportRoundTripTests {

    @Test("every verdict word round-trips, statement and count intact")
    func roundTrips() {
        for outcome in ScriptReport.Outcome.allCases {
            let line = ScriptReport.Line(
                outcome: outcome,
                statement: "show the ligand as spheres",
                atoms: 31)
            let back = ScriptReport.parse(line.rendered)
            #expect(back.count == 1,
                    "\(outcome.rawValue) parsed to \(back.count) line(s)")
            guard let got = back.first else { continue }
            #expect(got.statement == "show the ligand as spheres",
                    "\(outcome.rawValue) gave `\(got.statement)` — a leading space means the widths disagree")
            #expect(got.outcome == outcome, "\(outcome.rawValue) became \(got.outcome.rawValue)")
            #expect(got.atoms == 31, "\(outcome.rawValue) lost its count")
        }
    }

    /// **THE LONGEST WORD MUST STILL LEAVE A SEPARATOR.** `recorded` is
    /// eight characters; at a width of eight it printed
    /// `recordedshow the protein…`.
    @Test("the column is wider than the longest verdict")
    func columnSeparates() {
        let longest = ScriptReport.Outcome.allCases
            .map(\.rawValue.count).max() ?? 0
        let line = ScriptReport.Line(outcome: .recorded,
                                     statement: "show water", atoms: nil)
        #expect(line.rendered.contains("recorded show"),
                "no separator after the verdict: `\(line.rendered)`")
        #expect(longest < 9, "a verdict word now fills the column: \(longest)")
    }
}

/// **THE SHELL FILTER IS A READER OF THE VERDICT ENUM TOO.**
///
/// `scripts/parity.sh` greps both binaries' reports for the verdict words
/// before comparing them. When `recorded` was added, the enum, `rendered`
/// and `parse` all learned it and that grep did not — so the app's line was
/// discarded before the comparison ran, and the gate said `show the ligand
/// as spheres` was one "the app did not report at all" when the app had
/// reported it perfectly.
///
/// A list of these words in a shell script is as much a copy of the enum as
/// any Swift, so this is the test that keeps the two in step.
@Suite("every verdict word survives the parity filter")
struct ParityFilterTests {

    @Test("the filter names every outcome the enum has")
    func filterCoversTheEnum() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = try String(
            contentsOf: root.appendingPathComponent("scripts/parity.sh"),
            encoding: .utf8)
        for outcome in ScriptReport.Outcome.allCases {
            #expect(script.contains(outcome.rawValue),
                    "scripts/parity.sh drops `\(outcome.rawValue)` lines")
        }
    }
}

/// **THE SECOND MODIFIER KIND NOTHING READ.** `.overFrames` and `.byAtoms`
/// are the only two of `Modifier.Kind`'s twenty-two that the whole source
/// tree mentions once, at the line that creates them. The atom one gave four
/// identical RMSDs for four different sentences; this one gives one figure
/// for four, which the measurement in `forFrameScope`'s own comment records.
@Suite("a frame scope v1 does not apply")
struct FrameScopeNoticeTests {

    static func parse(_ lines: [String]) -> [Statement] {
        lines.compactMap { try? Canon.parse($0) }
    }

    @Test("a narrowing frame scope is reported")
    func narrowingReported() {
        for line in ["colour residues by RMSF over the first 2 frames",
                     "colour residues by RMSF over the last 3 frames",
                     "compute the average structure over the open frames"] {
            let parsed = Self.parse(["load 1d3z", line])
            #expect(parsed.count == 2,
                    "`\(line)` no longer parses, so this suite is measuring a refusal rather than a silent clause")
            let n = UnappliedStatements.forFrameScope(statements: parsed)
            #expect(n.count == 1,
                    "`\(line)` produced \(n.count) notices: \(n)")
            let reason = n.first?.reason ?? ""
            #expect(reason.contains("WHOLE ensemble"),
                    "the notice does not say what the figure is actually of: \(reason)")
            // **NAMED FROM A MEASUREMENT, NOT FROM THE SPEC.** The first
            // draft said `at frame N` works. It does not: `select atoms at
            // frame 1` is refused — "a frame is a trajectory step, and v1
            // has no trajectory reader" — and `at model 1` is the form that
            // resolves, 1231 atoms of 1d3z's 12310. A notice that sends the
            // user to a refusal is the stale honesty this file's own `spin`
            // comment warns about, one message along.
            #expect(reason.contains("at model"),
                    "the notice does not name a scope that DOES work: \(reason)")
        }
    }

    /// **THE CONTROL, and it is the whole point of the rule.** `over the
    /// trajectory` is the one scope v1 honours — by being the whole of what
    /// it reads — and it is in two committed fixtures and the phase-3
    /// training data. A rule that reported it would be telling the truth
    /// about nothing and would contradict both.
    @Test("over the trajectory is not reported")
    func trajectoryIsQuiet() {
        let n = UnappliedStatements.forFrameScope(statements: Self.parse([
            "load 1d3z", "colour residues by RMSF over the trajectory",
            "show residues that moved more than 3 Å over the trajectory as sticks"]))
        #expect(n.isEmpty,
                "`over the trajectory` was reported as unapplied, which contradicts fixtures/petase_md.gawp and the training data: \(n)")
    }

    /// And a script with no frame scope at all is silent, so "reports a
    /// narrowing scope" cannot be passing because the rule reports
    /// everything.
    @Test("a script with no frame scope is quiet")
    func noScopeIsQuiet() {
        let n = UnappliedStatements.forFrameScope(statements: Self.parse([
            "load 1ubq", "show the protein as cartoon",
            "colour the protein by chain", "align 1crn to 1ubq"]))
        #expect(n.isEmpty, "a script with no `over` clause reported: \(n)")
    }

    @Test("one notice per distinct scope, however many lines ask for it")
    func deduplicated() {
        let n = UnappliedStatements.forFrameScope(statements: Self.parse([
            "colour residues by RMSF over the first 2 frames",
            "colour residues by RMSF over the first 2 frames",
            "colour residues by RMSF over the last 3 frames"]))
        #expect(n.count == 2, "notices: \(n)")
    }
}
