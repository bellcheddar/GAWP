// **THE LASSO WROTE A SENTENCE THE GRAMMAR REFUSES.**
//
// Draw a loop round two separated stretches of chain and
// `Shell.residues` produced `select residues 23 and 27 to 30 of chain A`.
// §5.1 gives a range as `"from" int "to" int` — a FILTER — and §5.2 keeps
// `and` off filters entirely, so that sentence splices two productions
// and the parser was right to refuse it:
//
//     residues 23 and 27 to 30 of chain A
//       → Expected end of statement, found "of"
//     residues 23 to 30 and 40 of chain A
//       → Filters intersect by juxtaposition
//
// Marc, 2026-12-14: *"lasso not working, 'Not understood…. Nested boolean
// logic is not part of the grammar'"*. The one gesture whose entire
// output is a residue list could not say what it had picked, and nothing
// checked, because the builder lived in GAWPStyle and the parser in
// GAWPGrammar and no test crossed between them.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("every residue list the lasso can draw is a sentence")
struct LassoPhraseTests {

    /// The shapes a lasso actually produces: one residue, a stretch, two
    /// stretches, a stretch and a stray, strays only, and the mixture
    /// that was refused.
    @Test("the phrase parses", arguments: [
        [23],
        [23, 24],
        [27, 28, 29, 30],
        [23, 27, 28, 29, 30],
        [10, 11, 12, 13, 14, 27, 28, 29, 30],
        [23, 25, 27, 28, 29, 30],
        [23, 25, 41],
        [1, 2, 3, 7, 9, 11, 12, 13, 40, 41, 42, 99],
    ])
    func phraseParses(_ numbers: [Int]) throws {
        let phrase = try #require(
            SelectionPhrase.residues(numbers, chain: "A"),
            "no phrase at all for \(numbers)")
        let sentence = "select \(phrase)"
        #expect((try? Canon.parse(sentence)) != nil,
                "the lasso would submit `\(sentence)`, which does not parse")
    }

    /// **PARSING IS NOT ENOUGH.** `and` joins noun phrases and the result
    /// is their UNION — §5.2 forces that reading — so a phrase that
    /// parses but drops a run would be worse than one that refuses,
    /// because nothing would say so. Every number asked for has to be
    /// somewhere in the sentence.
    @Test("and every residue asked for is in it")
    func nothingIsDropped() throws {
        let numbers = [23, 25, 27, 28, 29, 30, 99]
        let phrase = try #require(SelectionPhrase.residues(numbers, chain: "A"))
        for n in numbers {
            let inRange = phrase.contains("from 27 to 30") && (27...30).contains(n)
            #expect(phrase.contains("\(n)") || inRange,
                    "\(n) is not in `\(phrase)`")
        }
    }

    /// Every phrase carries its own `of chain`, because a noun phrase
    /// carries its own filters and a trailing one would bind to the last
    /// phrase alone.
    @Test("each phrase names its chain")
    func everyPhraseHasItsChain() throws {
        let phrase = try #require(SelectionPhrase.residues([23, 27, 28, 29, 30],
                                                 chain: "B"))
        let parts = phrase.components(separatedBy: " and residue")
        #expect(parts.count >= 2, "expected two phrases in `\(phrase)`")
        let chains = phrase.components(separatedBy: "of chain B").count - 1
        #expect(chains == parts.count,
                "`\(phrase)` names chain B \(chains) times for \(parts.count) phrases")
    }
}
