import Testing
import Foundation
@testable import GAWPData

/// **ONE BOX, TWO JOBS, AND THE GRAMMAR DECIDES WHICH.**
///
/// Marc, 2026-12-02: the chat tab answers questions *"and it will also
/// function like the current command panel for driving the main structure
/// on the canvas"*.
///
/// Getting the routing backwards matters in both directions. A statement
/// treated as a question would answer *"nothing loaded answers that"* to a
/// sentence GAWP understands perfectly; a question treated as a statement
/// would be refused by the parser as ungrammatical. `show me the
/// cysteines` and `how many cysteines` both name cysteine, and only one of
/// them is asking.
@Suite("a typed line is a command or a question")
struct ChatRoutingTests {

    /// The grammar's own 26, as the app derives them.
    static let verbs: Set<String> = [
        "load", "show", "hide", "colour", "select", "call", "measure",
        "align", "unalign", "compare", "label", "look", "spin", "compute",
        "export", "re", "sharpen", "slice", "use", "annotate", "turn",
        "pan", "zoom", "save", "count", "mutate",
    ]

    @Test("a line beginning with a verb is a statement")
    func statements() {
        let lines = [
            "show the protein as cartoon",
            "colour the protein by chain",
            "select residue 170 of chain E",
            "count the cysteines",
            "load 1atp",
            "zoom in",
            "measure the distance from residue 1 to residue 2",
        ]
        for line in lines {
            #expect(ChatRouting.route(line, verbs: Self.verbs)
                    == .command(line),
                    "'\(line)' was not routed to the parser")
        }
    }

    /// **MARC'S OWN FOUR, each of which must reach the fact index.**
    @Test("a question goes to the fact index")
    func questions() {
        let lines = [
            "give me a list of all cysteines?",
            "What is the function of this protein?",
            "Who is the author of this protein?",
            "What is the molecular weight of this protein?",
            "how many chains are there",
            "what resolution is this",
            "is it a dimer",
        ]
        for line in lines {
            #expect(ChatRouting.route(line, verbs: Self.verbs)
                    == .question(line),
                    "'\(line)' was routed to the parser as a statement")
        }
    }

    /// **A QUESTION MARK OVERRIDES THE VERB.** "show me the cysteines?" is
    /// asking, and the mark the writer put there deliberately is the only
    /// signal that separates it from "show the cysteines".
    @Test("a question mark beats a leading verb")
    func questionMarkWins() {
        let asked = "show me the cysteines?"
        #expect(ChatRouting.route(asked, verbs: Self.verbs)
                == .question(asked),
                "a sentence ending in '?' was run as a statement")
        // And without the mark it is a statement again.
        #expect(ChatRouting.route("show me the cysteines", verbs: Self.verbs)
                == .command("show me the cysteines"))
        #expect(ChatRouting.route("count the waters?", verbs: Self.verbs)
                == .question("count the waters?"))
    }

    /// Whitespace is not a question, and the trimmed form is what runs.
    @Test("an empty line routes nowhere and a padded one is trimmed")
    func emptyAndPadded() {
        #expect(ChatRouting.route("", verbs: Self.verbs) == .nothing)
        #expect(ChatRouting.route("   \n ", verbs: Self.verbs) == .nothing)
        #expect(ChatRouting.route("  show the protein  ", verbs: Self.verbs)
                == .command("show the protein"),
                "the padding reached the parser")
    }

    /// **CASE AND PUNCTUATION DO NOT CHANGE WHAT A LINE IS.** A reader
    /// typing "Show the protein" means the same thing as one typing it in
    /// lower case, and a router that disagreed would refuse one of them
    /// for a reason nobody could see.
    @Test("the first word is matched whatever its case or punctuation")
    func caseAndPunctuation() {
        #expect(ChatRouting.route("Show the protein", verbs: Self.verbs)
                == .command("Show the protein"))
        #expect(ChatRouting.route("COLOUR the protein by chain",
                                  verbs: Self.verbs)
                == .command("COLOUR the protein by chain"))
        // A word that merely STARTS with a verb is not that verb.
        #expect(ChatRouting.route("showing of the data", verbs: Self.verbs)
                == .question("showing of the data"),
                "'showing' was taken for 'show'")
        #expect(ChatRouting.route("counting rules", verbs: Self.verbs)
                == .question("counting rules"),
                "'counting' was taken for 'count'")
    }

    /// **THE VERB LIST IS THE GRAMMAR'S, NOT A COPY.** Passing an empty
    /// set makes everything a question, which is the honest behaviour for
    /// a caller that has no grammar — and proves nothing here is
    /// hardcoded.
    @Test("with no verbs, every line is a question")
    func noVerbs() {
        #expect(ChatRouting.route("show the protein", verbs: [])
                == .question("show the protein"),
                "a verb list was baked into the router")
    }
}
