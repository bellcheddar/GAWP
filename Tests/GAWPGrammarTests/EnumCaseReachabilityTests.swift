import Testing
import Foundation
@testable import GAWPGrammar

/// A CASE WITH NO PRODUCER IS THE SMALLEST VERSION OF "A TYPE IS NOT A
/// FEATURE".
///
/// `ReachabilityTests` inventories public TYPES and cross-references the
/// modules that import them — the instrument that found nine Phase 4 tasks
/// with no path from the language to them. It does not see enum cases, and
/// `Modifier.Kind.fromDirection` sat unproduced since Phase 1 because of it:
/// §4's table gives `look at NOUN [from DIRECTION]`, and nothing could build
/// that modifier.
///
/// I had declined to automate the type inventory on the grounds that "a guard
/// written by the same reasoning that missed the bug is worth less than the
/// finding itself". That still holds for the inventory. This is different: the
/// finding came first, by hand, and this test is written against it.
@Suite("Every enum case has a producer")
struct EnumCaseReachabilityTests {

    static var sourceRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources")
    }

    /// Every `.swift` file under `Sources`, comments stripped.
    ///
    /// STRIPPED, because a case named only in the comment explaining why it
    /// is unimplemented would otherwise count as produced — and this file's
    /// own doc comment names `fromDirection` three times.
    static func allCode() throws -> String {
        var out = ""
        let e = FileManager.default.enumerator(
            atPath: sourceRoot.path)
        while let f = e?.nextObject() as? String {
            guard f.hasSuffix(".swift") else { continue }
            let text = (try? String(
                contentsOf: sourceRoot.appendingPathComponent(f),
                encoding: .utf8)) ?? ""
            for line in text.split(separator: "\n",
                                   omittingEmptySubsequences: false) {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("//") || t.hasPrefix("///") { continue }
                out += line + "\n"
            }
        }
        return out
    }

    /// Each `Modifier.Kind` must be written somewhere outside its own
    /// declaration — as `.case` in a constructor or a comparison.
    @Test("every Modifier.Kind is produced or refused by name")
    func modifierKindsAreProduced() throws {
        let code = try Self.allCode()
        // The declaration itself lists them all, so it is excluded by
        // looking for the DOT form a user of the enum writes.
        // ENUMERATED FROM THE ENUM, not typed out.
        //
        // My first version listed the cases by hand and got two of
        // `Filter.Kind`'s names wrong — `property` for `withProperty`,
        // `moved` for `thatMoved` — and missed `without` entirely. It
        // reported two false positives and would have missed a real one.
        //
        // A guard with its own copy of the thing it guards drifts the moment
        // the thing changes, which is the reason `PublicVocabulary` exists
        // and the reason this now reads `allCases`.
        var unproduced: [String] = []
        for k in Modifier.Kind.allCases.map(\.rawValue) {
            if !code.contains("kind: .\(k)") && !code.contains(".\(k) ") {
                unproduced.append(k)
            }
        }
        // `fromDirection` IS expected to be absent: §5 defines no
        // `direction` production, so building it would mean inventing a
        // vocabulary. It is recorded in GRAMMAR.md §14 as an author
        // decision, and named here so the exception is deliberate rather
        // than a hole this test grew to accommodate.
        let known = ["fromDirection"]
        let why = "unproduced: \(unproduced), expected only \(known)"
        #expect(unproduced.sorted() == known.sorted(), "\(why)")
    }

    /// The §14 exception must stay documented. If someone implements
    /// `fromDirection`, this fails and tells them to drop it from the
    /// exception list above — so the list cannot outlive its reason.
    @Test("the fromDirection exception is recorded in the spec")
    func exceptionIsDocumented() throws {
        let grammar = Self.sourceRoot
            .deletingLastPathComponent()
            .appendingPathComponent("GRAMMAR.md")
        let text = try String(contentsOf: grammar, encoding: .utf8)
        #expect(text.contains("fromDirection"),
                "§14 no longer records why this case has no producer")
    }

    /// Every `Filter.Kind` must be both produced by the parser and handled by
    /// the engine. §5.1 lists nineteen filter forms and `equivalent` was the
    /// one with a case, a keyword, and no clause reading either.
    @Test("every Filter.Kind is produced")
    func filterKindsAreProduced() throws {
        let code = try Self.allCode()
        var unproduced: [String] = []
        for k in Filter.Kind.allCases.map(\.rawValue) {
            if !code.contains("kind: .\(k)") { unproduced.append(k) }
        }
        #expect(unproduced.isEmpty, "unproduced filter kinds: \(unproduced)")
    }
}
