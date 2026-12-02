import Testing
import Foundation

/// EVERY BUILD.md TASK IS COVERED BY SOMETHING NAMED HERE.
///
/// `BUILD.md` states an acceptance criterion for each of its 65 tasks. 45 are
/// named directly in an audit script, which runs the binary every CI pass and
/// asserts against its output — the right instrument for behaviour.
///
/// The other 20 are covered by a test or by a recorded measurement, and that
/// is correct: a GPU timing on this host is measured once and written down,
/// and re-running it every CI pass would be slow and flaky. But until this
/// file existed, **that claim lived only in prose.** A reader running the
/// audits saw 20 unnamed tasks and had to take my word for the rest.
///
/// So the mapping is explicit below and checked. If a task's cover
/// disappears — a test renamed, a BENCHMARKS entry rewritten — this fails and
/// names the task. The point is not to prove the criteria are MET; the tests
/// and measurements do that. The point is that no task can quietly end up
/// with nothing watching it.
@Suite("Every BUILD.md acceptance has a cover")
struct AcceptanceCoverageTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Tasks not named in an audit script, each with what covers it.
    ///
    /// A test name, or a phrase that must appear in `BENCHMARKS.md`. Both are
    /// greppable, which is the whole point: a cover that cannot be checked is
    /// a cover nobody can rely on.
    static let covers: [String: Cover] = [
        "1.0":  .ciItself("`swift build` and `swift test` ARE the CI run"),
        "1.10": .test("OfEntityTests"),
        "2.5":  .benchmark("35k atoms × 60 instances"),
        "2.6":  .benchmark("2.6 — \"no judder at variable refresh.\""),
        "2.7":  .test("picking stays exact at two million atoms"),
        "2.8":  .test("changing colours reuses the same GPU buffers"),
        // §2's 0.7× was reversed on 2026-12-02 and the number this
        // names changed with it. The STRING has to appear verbatim in a
        // test source, so it is the expectation and nothing else.
        "2.12": .test("RenderTier.interactive.resolutionScale == 1.0"),
        "2.14": .test("workspace tabs appear only when there is data for them"),
        "2.15": .test("the depth ramp inverts between the two themes"),
        "2.16": .benchmark("task 2.16: the §9 raster line, measured"),
        "3.3":  .g3("corpus identifiers — G3 gate"),
        "3.4":  .g3("PyMOL conversion rate — G3 gate"),
        "3.6":  .g3("train/eval leakage hash — G3 gate"),
        "3.7":  .benchmark("epochs"),
        "3.8":  .benchmark("task 3.8: the first gate reading"),
        "3.9":  .decisionLog("Ship bf16, not 4-bit"),
        "3.10": .test("no state change without a script line"),
        "3.11": .test("reorder"),
        "3.12": .test("the rendered stamp is §7's format exactly"),
        "3.13": .g3("multi-step authoring — G3 gate"),
    ]

    enum Cover {
        /// A test whose NAME contains this string.
        case test(String)
        /// A phrase that must appear in BENCHMARKS.md.
        case benchmark(String)
        /// Recorded in a spec decision log.
        case decisionLog(String)
        /// Behind the G3 gates, which the release review covers.
        case g3(String)
        /// The CI run is itself the acceptance.
        case ciItself(String)
    }

    static func allTaskNumbers() throws -> [String] {
        let build = try String(contentsOf: root.appendingPathComponent("BUILD.md"),
                               encoding: .utf8)
        var out: [String] = []
        for line in build.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("|") else { continue }
            let cells = t.split(separator: "|").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let first = cells.first,
                  first.contains("."),
                  Double(first) != nil,
                  cells.count >= 3 else { continue }
            out.append(first)
        }
        return out
    }

    static func auditText() throws -> String {
        var s = ""
        for f in ["scripts/phase4-audit.sh", "scripts/phase123-audit.sh",
                  "scripts/ci.sh"] {
            s += (try? String(contentsOf: root.appendingPathComponent(f),
                              encoding: .utf8)) ?? ""
        }
        return s
    }

    /// Every task is either in an audit script or has a cover declared above.
    @Test("no task is left with nothing watching it")
    func everyTaskHasACover() throws {
        let tasks = try Self.allTaskNumbers()
        // BUILD.md states 65. The floor was `>= 60`, so five tasks could
        // have been dropped from the table and this guard — the one whose
        // whole job is that no task goes unwatched — would have passed.
        #expect(tasks.count >= 65, "parsed only \(tasks.count) tasks")
        let audits = try Self.auditText()
        var orphans: [String] = []
        for t in tasks where !audits.contains(t) {
            if Self.covers[t] == nil { orphans.append(t) }
        }
        let why = "tasks with neither an audit check nor a declared cover: "
            + "\(orphans)"
        #expect(orphans.isEmpty, "\(why)")
    }

    /// And every declared cover resolves: the test name exists in the suite,
    /// or the phrase is in BENCHMARKS.md.
    ///
    /// This is the half that matters. A mapping nobody checks rots exactly
    /// like a comment nobody checks — which this project has now found three
    /// times in one day.
    @Test("every declared cover actually exists")
    func everyCoverResolves() throws {
        let bench = try String(
            contentsOf: Self.root.appendingPathComponent("BENCHMARKS.md"),
            encoding: .utf8)
        // Every test source, concatenated, so a test name can be found by
        // grep without running the suite.
        var testSource = ""
        let e = FileManager.default.enumerator(
            atPath: Self.root.appendingPathComponent("Tests").path)
        while let f = e?.nextObject() as? String {
            guard f.hasSuffix(".swift") else { continue }
            // THIS FILE IS EXCLUDED, OR THE GUARD MATCHES ITSELF.
            //
            // Every cover name is written in the map above, so searching all
            // of `Tests/` finds each one in THIS source — and the test
            // passes no matter what the rest of the suite contains. Proved
            // by replacing a cover with "a test name that does not exist
            // anywhere": it passed, because by then the string existed here.
            //
            // I had already found and fixed this exact shape today, in
            // `EnumCaseReachabilityTests`, where the fix was to strip
            // comments so its own doc comment could not match. Same mistake,
            // same session, two hours apart.
            guard !f.hasSuffix("AcceptanceCoverageTests.swift") else {
                continue
            }
            testSource += (try? String(
                contentsOf: Self.root.appendingPathComponent("Tests/\(f)"),
                encoding: .utf8)) ?? ""
        }
        var broken: [String] = []
        for (task, cover) in Self.covers {
            switch cover {
            case .test(let name):
                if !testSource.contains(name) { broken.append("\(task): \(name)") }
            case .benchmark(let phrase):
                if !bench.contains(phrase) { broken.append("\(task): \(phrase)") }
            case .decisionLog, .g3, .ciItself:
                continue   // prose covers, asserted in RELEASE_REVIEW.md §5b
            }
        }
        #expect(broken.isEmpty, "covers that no longer resolve: \(broken)")
    }
}
