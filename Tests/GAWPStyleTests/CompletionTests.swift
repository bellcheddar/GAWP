import Testing
@testable import GAWPStyle

/// **THE SPLASH'S COMMAND BOXES FINISH WHAT YOU START TYPING.**
///
/// Marc, 2026-12-10. The view draws the ghost and binds Tab; this is the
/// part that decides what Tab would put there, which is the part that can
/// pick the wrong structure.
@Suite("a prefix picks out one candidate")
struct CompletionTests {

    static let bundled = ["1atp", "1ubq", "1evs", "2hhb"]

    @Test("an empty field offers the example it is already showing")
    func emptyOffersTheFirst() {
        #expect(Completion.suggest(typed: "", among: Self.bundled) == "1atp")
    }

    @Test("whitespace alone is still an empty field")
    func blankIsEmpty() {
        #expect(Completion.suggest(typed: "   ", among: Self.bundled)
                == "1atp")
    }

    @Test("a prefix picks the candidate that extends it")
    func prefixPicks() {
        #expect(Completion.suggest(typed: "1u", among: Self.bundled)
                == "1ubq")
        #expect(Completion.suggest(typed: "2", among: Self.bundled)
                == "2hhb")
    }

    /// Typed lowercase, offered as the list spells it: the answer becomes a
    /// `load` line, and the script is what anyone reads afterwards.
    @Test("matching ignores case and the answer keeps the list's spelling")
    func caseInsensitiveButCanonical() {
        #expect(Completion.suggest(typed: "1U", among: ["1UBQ"]) == "1UBQ")
        #expect(Completion.suggest(typed: "1u", among: ["1UBQ"]) == "1UBQ")
    }

    /// **THE ONE THAT KEEPS TAB FROM TRAPPING FOCUS.** A field already
    /// holding a whole candidate must offer nothing, so the view returns
    /// `.ignored` and Tab moves on the way it does everywhere else.
    @Test("a complete entry is not suggested back to itself")
    func noSuggestionWhenComplete() {
        #expect(Completion.suggest(typed: "1ubq", among: Self.bundled)
                == nil)
    }

    @Test("a prefix nothing starts with offers nothing")
    func noMatch() {
        #expect(Completion.suggest(typed: "9xyz", among: Self.bundled)
                == nil)
    }

    /// The order the caller passes is the order offered: the PDB door puts
    /// its placeholder first and the bundled list behind it, so the box's
    /// own example wins a tie rather than whatever the alphabet decides.
    @Test("the first match in the caller's order wins")
    func callerOrderDecides() {
        #expect(Completion.suggest(typed: "1", among: ["1ubq", "1atp"])
                == "1ubq")
        #expect(Completion.suggest(typed: "1", among: ["1atp", "1ubq"])
                == "1atp")
    }
}
