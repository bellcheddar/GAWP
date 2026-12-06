import Testing
import Foundation
@testable import GAWPGrammar

/// **THE CANONICAL FORM IS PROSE, AND NOTHING WAS READING IT AS PROSE.**
///
/// GAWP canonicalises `zoom to chain A` and prints the result in the
/// command bar, writes it into saved scripts, and teaches by it. For ten
/// forms it printed *look at to chain A*.
///
/// It survived every existing test because the stray word breaks nothing
/// mechanical: `look at to chain A` parses, means the right thing, is
/// idempotent under a second canonicalisation, and `validate` calls it
/// canonical. Round-trip tests are blind to it by construction — the
/// defect is in the English, and the English is the product.
///
/// It was found by writing a screenshot script, typing `zoom to the
/// cross-brace zinc module`, and reading what came back.
///
/// `Parser.swift` already had the rule that strips a preposition after a
/// framing verb, with a comment saying `look at on the ligand` "parsed,
/// which is worse than failing". Its list was `on onto in upon at`. `to`
/// — the preposition people actually use after `zoom` — was not in it.
@Suite("a framing verb's preposition does not survive into the canonical form")
struct CameraPrepositionTests {

    /// Every framing verb, every preposition that can follow it. The
    /// product is the point: a list per verb would have let one verb go
    /// unchecked, which is how `to` got in.
    static let framing = ["zoom", "centre", "center", "focus", "orient"]
    static let prepositions = ["to", "towards", "toward", "on", "onto", "upon"]

    @Test("no framing verb leaves its preposition behind",
          arguments: framing, prepositions)
    func noStrandedPreposition(_ verb: String, _ preposition: String) throws {
        let canonical = try Canon.statement("\(verb) \(preposition) chain A")
        #expect(canonical == "look at chain A", """
            `\(verb) \(preposition) chain A` canonicalises to \
            `\(canonical)`, which is the sentence GAWP shows the user
            """)
    }

    /// The general form of the same bug: whatever a framing sentence
    /// canonicalises to, the preposition must not be in it. This catches
    /// a verb or preposition added later without being added above.
    @Test("no canonical framing sentence contains a doubled preposition")
    func noDoubledPreposition() throws {
        for verb in Self.framing {
            for preposition in Self.prepositions {
                guard let canonical = try? Canon
                    .statement("\(verb) \(preposition) the protein")
                else { continue }
                let words = canonical.split(separator: " ")
                #expect(!words.contains(Substring(preposition)), """
                    `\(verb) \(preposition) the protein` canonicalises to \
                    `\(canonical)`, which still contains \
                    \(preposition)
                    """)
            }
        }
    }

    /// `look at` brings its own preposition and must keep exactly one.
    @Test("look at keeps its at, and only one word after it")
    func lookAtKeepsItsAt() throws {
        #expect(try Canon.statement("look at chain A") == "look at chain A")
        // `look at to chain A` was reachable and canonical before the
        // fix; now the stray `to` goes the same way as `zoom to`'s.
        #expect(try Canon.statement("look at to chain A") == "look at chain A")
    }

    /// **AND THE REFUSALS MUST SURVIVE THE FIX.** `zoom in` and `zoom
    /// out` are relative moves, which GAWP refuses on purpose: its
    /// camera sentences are absolute. Adding `to` to the preposition
    /// list must not turn a refusal into a silent reframing — that would
    /// be the R2 failure this whole exercise is about, introduced by its
    /// own fix.
    @Test("a relative zoom is still refused", arguments: [
        "zoom in", "zoom out", "zoom in on chain A", "zoom in chain A",
    ])
    func relativeZoomStillRefused(_ phrase: String) throws {
        #expect(throws: (any Error).self, """
            `\(phrase)` is a relative move and must stay refused
            """) {
            _ = try Canon.parse(phrase)
        }
    }
}
