import Testing
import Foundation
import GAWPGrammar

/// **THE PROMPT IS A STRING, AND NOTHING WAS CHECKING IT.**
///
/// Fable's E.5 #19. `OnDeviceTranslator.instructions` reads its verb, noun,
/// style, decoration and flag lists from the live vocabulary, so those
/// cannot drift. Its EXAMPLES were hand-written, and an example that does
/// not parse — or that renders differently from how it is written — teaches
/// the model to emit something GAWP will refuse. A prompt is the one place
/// in this project where a wrong sentence costs nothing at compile time and
/// everything at run time.
///
/// So the right-hand side of every pair is parsed here and required to
/// render as itself. The pairs live in `GAWPApp`, which a test bundle cannot
/// import, so they are duplicated below — and the duplication is itself
/// checked by a count, which is the same argument the routing tables make.
@Suite("the prompt's pairs are real GAWP")
struct PromptPairsTests {

    /// Copied from `OnDeviceTranslator.pairs`. The count check below is what
    /// stops this copy going stale silently.
    /// **READ FROM THE SOURCE, NOT COPIED FROM IT.**
    ///
    /// This was a hand-typed copy of the right-hand sides, with an
    /// assertion that it had sixteen entries and a message asking whoever
    /// changed the table to update the copy. A pair added to the prompt and
    /// not to the copy was therefore checked by nothing — the count failed,
    /// and the fix for a failing count is to change the number. The test
    /// bundle cannot import the app, so the table is read out of the file
    /// the app is built from: every `("said", "canonical")` between `static
    /// let pairs` and the bracket that closes it.
    static let canonicalSides: [String] = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        guard let text = try? String(
                contentsOf: root.appendingPathComponent(
                    "Sources/GAWPApp/OnDeviceTranslator.swift"),
                encoding: .utf8),
              let start = text.range(of: "static let pairs:"),
              let end = text.range(of: "\n    ]\n", range: start.upperBound..<text.endIndex)
        else { return [] }
        // Comments are prose and may hold quoted sentences of their own.
        let table = text[start.upperBound..<end.lowerBound]
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let pair = try! NSRegularExpression(
            pattern: #"\(\s*"([^"]*)"\s*,\s*"([^"]*)"\s*\)"#)
        let ns = table as NSString
        return pair.matches(in: table, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 2)) }
    }()


    @Test("every sentence the model is shown parses and renders as itself")
    func everyPairRoundTrips() throws {
        for line in Self.canonicalSides {
            guard let st = try? Canon.parse(line) else {
                Issue.record("the prompt shows the model `\(line)`, which does not parse")
                continue
            }
            #expect(st.render() == line,
                    "the prompt shows `\(line)` but GAWP writes it `\(st.render())`")
        }
    }

    /// **AND THE MODEL'S OWN OUTPUT IS VALIDATED THE SAME WAY** — by
    /// parsing, and since this session by RESOLVING against the loaded
    /// structure. This test is about the other direction: what the prompt
    /// teaches. The two together are why a wrong answer from the model
    /// cannot reach the figure.
    @Test("the pairs cover the kinds of difference, not just one")
    func theyCoverTheGap() {
        let joined = Self.canonicalSides.joined(separator: " ")
        // A verb the grammar does not have, said another way.
        #expect(joined.contains("show atoms as surface"))
        // A camera sentence.
        #expect(joined.contains("turn the view"))
        // A distance word made explicit.
        #expect(joined.contains("within 5 Å of"))
        // A chemistry class.
        #expect(joined.contains("acidic residues"))
        // An atom name, both spellings on the left.
        #expect(joined.contains("atoms named CB"))
        #expect(joined.contains("atoms named CA"))
        // A negation.
        #expect(joined.contains("not in"))
        // The reader found the table. Sixteen was the size on the day the
        // copy was replaced by a read; a table that has shrunk below it, or
        // a reader that finds nothing, is a guard checking an empty list.
        #expect(Self.canonicalSides.count >= 16,
                "only \(Self.canonicalSides.count) pairs were read from OnDeviceTranslator.swift")
        // The shapes the 2026-12-01 coverage run found the model could not
        // reach at all.
        #expect(joined.contains("measure the distance between"))
        #expect(joined.contains("more than 10 Å from"))
        #expect(joined.contains("call that"))
    }
}
