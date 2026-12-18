import Testing
import Foundation
@testable import GAWPGrammar

/// **A REFUSAL THAT RECOMMENDS A SENTENCE MUST RECOMMEND ONE THAT WORKS.**
///
/// R2 requires a refusal to say what to do instead, and GAWP's refusals do:
/// they name a statement in backticks, which is the most useful thing a
/// refusal can carry and the easiest thing to get wrong. The advice is
/// written once, beside the refusal, and then nothing ever reads it again.
///
/// On 2026-12-18 the `--ground` refusal was found to have been telling users
/// *"the script cannot say its ground"* for weeks after the statement that
/// sets it had shipped. `StaleClaimsTests` caught that only once somebody
/// thought to add the phrase to its hand-written list — and the first
/// attempt could not fail, because the claim spanned two string literals.
///
/// **This asks a question no list has to be maintained for**: take every
/// statement a user-facing message proposes, and parse it. A refusal that
/// recommends a sentence the grammar refuses cannot survive the suite, and
/// nobody has to notice it first.
///
/// It is the R1 rule — the examples win — turned on the one body of prose R1
/// does not cover: not the specs, but the sentences the running tool says.
///
/// **WHAT IT CANNOT CATCH, measured rather than assumed.** Three controls
/// were run against the `--ground` advice:
///
/// | the advice became | parses? | caught |
/// |---|---|---|
/// | `colour the backdrop in black` | yes | **no** |
/// | `colour the background of in black` | yes | **no** |
/// | `colour the background in` | no | yes |
///
/// The first two are the limit, and it is a real one. GAWP's grammar accepts
/// any unknown noun as the NAME of a selection — that is what makes
/// `call that the rim` work — so advice naming a noun the grammar does not
/// have still parses, and resolves to nothing only when a structure is
/// loaded. The second is worse: `colour the background of in black` renders
/// as `colour the background of the in in black`, which is absurd and legal.
///
/// So this guard catches advice that is **truncated or malformed**, not
/// advice that is **grammatical nonsense**. That is worth having — the
/// defect that prompted it, `pan the view to`, is in the first class, and so
/// is every half-sentence written while editing a message. It is not worth
/// mistaking for a proof that the advice is correct, which is why the limit
/// is written here rather than discovered by the next person who trusts it.
@Suite("every statement a refusal proposes parses")
struct RefusalAdviceTests {

    /// The sources whose strings a user's eyes actually reach.
    static func sources() throws -> [(String, String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var out: [(String, String)] = []
        for rel in ["Sources/gawp-cli/main.swift",
                    "Sources/gawp-cli/ExecuteScript.swift",
                    "Sources/GAWPStyle/UnappliedStatements.swift",
                    "Sources/GAWPGrammar/Parser.swift",
                    "Sources/GAWPGrammar/ParserClauses.swift",
                    "Sources/GAWPApp/GAWPApp.swift"] {
            if let t = try? String(contentsOf: root.appendingPathComponent(rel),
                                   encoding: .utf8) {
                out.append((rel, t))
            }
        }
        return out
    }

    /// Statements proposed inside a Swift string literal, not in a comment.
    ///
    /// **A COMMENT IS NOT ADVICE.** The comments in this project quote
    /// unparseable sentences constantly — that is what a note recording a
    /// defect looks like — so reading them would make this report the very
    /// documentation that proves the fix. Only a line that is part of a
    /// string a user is shown counts.
    static func proposals() throws -> [(String, String)] {
        let verbs = Verb.allCases.map(\.canonical)
        var out: [(String, String)] = []
        for (name, text) in try sources() {
            // **A MESSAGE IS NOT A LINE — THE SAME FLAW, IN A GUARD WRITTEN
            // TO CATCH IT.**
            //
            // The first version read line by line and required the backtick
            // and the quote on one of them. It found six proposals, and the
            // reason is precisely what it was built to catch: a message long
            // enough to recommend a statement is `"…" + "…"` across several
            // lines, so advice split at the seam was invisible to it. The
            // `--ground` refusal that started all this is itself four
            // fragments.
            //
            // Comments are dropped first, then the seam between adjacent
            // literals is closed, which is the join the compiler performs.
            // Dropping comments first is what keeps this file's own notes —
            // which quote unparseable sentences on purpose — from reporting
            // themselves.
            let joined = text.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.hasPrefix("//") && !$0.hasPrefix("///")
                          && !$0.hasPrefix("*") }
                .joined(separator: "\n")
                .replacingOccurrences(of: "\"\n+ \"", with: "")
                .replacingOccurrences(of: "\" + \"", with: "")
            for chunk in joined.components(separatedBy: "\n") {
                let line = chunk
                guard line.contains("\"") else { continue }
                var rest = Substring(line)
                while let open = rest.firstIndex(of: "`") {
                    let after = rest.index(after: open)
                    guard let close = rest[after...].firstIndex(of: "`")
                    else { break }
                    let phrase = String(rest[after..<close])
                        .trimmingCharacters(in: .whitespaces)
                    rest = rest[rest.index(after: close)...]
                    guard phrase.split(separator: " ").count >= 3,
                          !phrase.contains("\\("), !phrase.contains("<"),
                          !phrase.contains("…"), !phrase.contains("...")
                    else { continue }
                    // A shape is not an example, by R1's own rule.
                    guard phrase.range(of: "[A-Z]{2,}",
                                       options: .regularExpression) == nil
                    else { continue }
                    // **AND `X Y Z` IS A SHAPE TOO, WHICH R1'S RULE MISSES.**
                    //
                    // The pan advice reads `pan the view to X Y Z`: single
                    // capitals, so two-or-more-consecutive does not catch
                    // them, and this reported legitimate advice as a defect
                    // on its first run.
                    //
                    // Excluding every standalone capital would be wrong the
                    // other way — `select chain A` is a real statement about
                    // a real chain, and `colour chain B in red` is the
                    // commonest sentence in the project. A single capital is
                    // an IDENTIFIER; several in a row are a placeholder, as
                    // no structure has chains named X, Y and Z in sequence
                    // in a sentence that also needs all three. So the rule
                    // is two or more, which keeps every one-chain example.
                    let placeholders = phrase.split(separator: " ")
                        .filter { $0.count == 1 && $0.first!.isUppercase }
                    guard placeholders.count < 2 else { continue }
                    let low = phrase.lowercased()
                    guard verbs.contains(where: { low.hasPrefix($0 + " ") })
                    else { continue }
                    out.append((name, phrase))
                }
            }
        }
        return out
    }

    /// THE EXTRACTOR MUST FIND THINGS. A change to how refusals are written
    /// that stopped the extraction would turn this green by finding nothing
    /// to check — the vacuous pass this project has removed three times.
    @Test("the extractor finds the advice the tool gives")
    func extractorWorks() throws {
        let found = try Self.proposals()
        // **EIGHT, MEASURED.** The first version of this floor said 8 as a
        // guess while the extractor found 6, so the suite went red on the
        // guess rather than on the code — and lowering it to 6 would have
        // pinned the blindness instead of the advice. Fixing the extractor
        // brought it to 8, and the two it had been missing are the two that
        // matter: the `--material` advice and the `--ground` advice written
        // the same day, each split across literals.
        #expect(found.count >= 8,
                "found only \(found.count) proposed statements: \(found.map(\.1))")
    }

    @Test("no refusal recommends a sentence the grammar refuses")
    func adviceParses() throws {
        var broken: [String] = []
        for (file, phrase) in try Self.proposals() {
            if (try? Canon.parse(phrase)) == nil {
                broken.append("\(file): `\(phrase)`")
            }
        }
        #expect(broken.isEmpty,
                "these messages tell a user to type something GAWP refuses: \(broken)")
    }
}
