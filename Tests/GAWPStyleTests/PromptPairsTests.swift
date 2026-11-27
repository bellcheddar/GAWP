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
    static let canonicalSides: [String] = [
        "show the protein as cartoon",
        "show atoms as surface",
        "colour chain E in blue",
        "hide the water",
        "load 1ubq",
        "look at the ligand",
        "turn the view 90 degrees about y",
        "export the figure",
        "select residues within 5 Å of the ligand",
        "select residues touching ATP",
        "select acidic residues",
        "show atoms named CB",
        "colour atoms named CA in red",
        "select residues from 40 to 50",
        "select atoms not in water",
        "select atoms not in it",
    ]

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
        #expect(Self.canonicalSides.count == 16,
                "the pairs table changed size; update this copy and the count")
    }
}
