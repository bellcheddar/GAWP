import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §5.3–5.4 — pronouns and `call that`.
@Suite("References · pronouns and naming")
struct ReferenceTests {

    @Test("pronouns resolve against the last-result register")
    func pronouns() throws {
        var s = Session()
        _ = try s.canonicalise("select residues within 5 Å of ATP")
        #expect(try s.canonicalise("colour them red") == "colour them in red")
        #expect(s.lastResult != nil)
    }

    @Test("every pronoun form parses", arguments: ["it", "that", "them", "those residues"])
    func pronounForms(_ pronoun: String) throws {
        var s = Session()
        _ = try s.canonicalise("select residues within 5 Å of ATP")
        _ = try s.canonicalise("colour \(pronoun) red")
    }

    @Test("a dangling pronoun is an error, not a guess")
    func danglingPronoun() {
        var s = Session()
        #expect(throws: GrammarError.self) { _ = try s.canonicalise("colour them red") }
    }

    @Test("`call that` names the last result")
    func callThat() throws {
        var s = Session()
        _ = try s.canonicalise("select residues within 5 Å of ATP")
        _ = try s.canonicalise("call that the site")
        #expect(s.names.keys.contains("the site"))
    }

    @Test("`call those` names a plural result — §8.2")
    func callThose() throws {
        var s = Session()
        _ = try s.canonicalise("select frames when the pocket is open")
        _ = try s.canonicalise("call those the open frames")
        #expect(s.names.keys.contains("the open frames"))
    }

    @Test("a named selection is usable as a scope")
    func namedScope() throws {
        var s = Session()
        _ = try s.canonicalise("select residues within 5 Å of ATP")
        _ = try s.canonicalise("call that the site")
        _ = try s.canonicalise("select charged residues in the site")
    }

    @Test("the §5.2 named-steps example works end to end")
    func namedStepsExample() throws {
        var s = Session()
        for line in ["select residues within 5 Å of ATP",
                     "call that the site",
                     "select charged residues in the site",
                     "colour them red"] {
            _ = try s.canonicalise(line)
        }
        #expect(s.names.count == 1)
    }
}
