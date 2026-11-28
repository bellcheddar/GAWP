import Testing
@testable import GAWPGrammar
@testable import GAWPStyle

@Suite("every verb help lists has a sentence to show")
struct HelpVerbCoverageTests {

    /// **NINETEEN OF THE TWENTY-SIX VERBS HAD NO EXAMPLE.** `help mutate`
    /// answered "no example sentence here uses it yet", which `V1_3.md` §3
    /// recorded for `mutate` alone; measuring it found the menus name only
    /// seven verbs. Help lists all 26 in its general text, so for the other
    /// nineteen it named a word and could show nothing.
    @Test("help has an example for every verb it lists")
    func everyVerbHasAnExample() {
        let sentences = Help.everySentence()
        var missing: [String] = []
        for verb in Verb.allCases {
            // `use` opens a style sheet and `call` needs `call that`; both
            // are verbs whose canonical form is not how a sentence starts.
            // **ASKED THE WAY A USER ASKS IT**, through the same matcher
            // `help <word>` uses — so a verb this test calls covered is one
            // `help` can really show. My first version split the sentence
            // itself and reported `re-resolve` missing when the example was
            // right there: both the test and `Help.mentions` dropped the
            // hyphen, and only one of them was a test.
            let word = verb.canonical
            let found = sentences.contains { Help.mentions($0, word) }
            if !found { missing.append(word) }
        }
        #expect(missing.isEmpty, "verbs help can name and not show: \(missing)")
    }

    /// **AND EVERY EXAMPLE PARSES**, which is what keeps help from teaching
    /// a sentence the grammar refuses.
    @Test("every example sentence is real GAWP")
    func everyExampleParses() {
        for line in MenuCatalogue.examples {
            let parsed = try? Canon.parse(line)
            #expect(parsed != nil, "help offers `\(line)`, which does not parse")
        }
    }

    /// `help mutate` shows the sentence rather than apologising.
    @Test("help mutate demonstrates it")
    func helpMutateDemonstrates() {
        let lines = Help.lines(for: "help mutate") ?? []
        let text = lines.joined(separator: "\n")
        #expect(text.contains("mutate residue 45 of chain A to alanine"),
                "help mutate says: \(text)")
        #expect(!text.contains("no example sentence here uses it yet"),
                "help mutate still apologises: \(text)")
    }
}
