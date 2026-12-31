import Testing
@testable import GAWPStyle

/// `help color` answered *I have no sentences with `color` in them* — to
/// the spelling most readers use, in a program whose third example is
/// `colour the protein by chain` — and the coverage harness counted the
/// reply as an answer because it was forty-one characters long.
@Suite("help is asked the way people ask it, and about the verb they mean")
struct HelpTopicTests {

    @Test("the topic is the verb, in GAWP's spelling", arguments: [
        ("help color", "colour"),
        ("help colour", "colour"),
        ("show help for the color command", "colour"),
        ("show the usage of select", "select"),
        ("how do I use the style command", "style"),
        ("how do I use the style command?", "style"),
        ("usage style", "style"),
        ("help fetch", "load"),
        ("help water", "water"),
        ("help", ""),
        ("?", ""),
    ])
    func topic(_ said: String, _ expected: String) {
        #expect(Help.asked(said) == expected)
    }

    @Test("a sentence that is not a question about GAWP is not help",
          arguments: ["show the ligand", "use the press style",
                      "helpful", "show the helices", "colour the protein"])
    func notHelp(_ said: String) {
        #expect(Help.asked(said) == nil)
        #expect(Help.lines(for: said) == nil)
    }

    @Test("help for colour has sentences in it, however it is spelled",
          arguments: ["help color", "show help for the color command",
                      "help colour"])
    func answers(_ said: String) throws {
        let lines = try #require(Help.lines(for: said))
        #expect(lines.first == "Sentences with `colour` in them:")
        #expect(lines.contains { $0.contains("colour the protein") },
                "\(lines)")
    }

    /// The word nobody has: said plainly, which the harness now reads as
    /// no answer rather than as one.
    @Test("a word GAWP has no sentence for is said to be that")
    func nothing() throws {
        let lines = try #require(Help.lines(for: "help zzzz"))
        #expect(lines.first == "I have no sentences with `zzzz` in them.")
    }
}
