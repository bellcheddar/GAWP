import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §6 — vague terms freeze on first use.
@Suite("Freeze · vague-term resolution records")
struct FreezeTests {

    @Test("vague terms are recognised", arguments: [
        "the binding site", "the pocket", "the interface",
        "the catalytic triad", "the hinge", "the oxyanion hole",
    ])
    func vagueTerms(_ term: String) {
        #expect(VagueTerm.isVague(term), "\(term) should be vague")
    }

    @Test("superlatives are vague and therefore freeze")
    func superlatives() {
        #expect(VagueTerm.isVague("the best prediction"))
        #expect(VagueTerm.isVague("the top 5 predictions"))
    }

    @Test("a binding record renders in the §6 format")
    func bindingFormat() {
        let b = FreezeBinding(
            subject: "binding site",
            resolution: "A/45-49, A/72, A/118-121",
            stamp: "frozen 2026-11-17, pocket-CNN v1.2")
        #expect(b.render() ==
          "   -> binding site = A/45-49, A/72, A/118-121 [frozen 2026-11-17, pocket-CNN v1.2]")
    }

    /// **THE FIXTURE'S NOUN CHANGED ON 2026-11-28, NOT WHAT IT TESTS.**
    /// `the binding site` canonicalises to `the pocket` now that the noun
    /// has a resolver, so a script written with the older spelling renders
    /// with the newer one and a byte-identical round trip needs the
    /// canonical form. The binding itself round-trips exactly as before.
    @Test("a frozen binding is reused on replay, never re-resolved")
    func replayUsesFrozen() throws {
        let text = """
        # gawp 0.1 · locale en-GB
        colour the pocket in red
           -> the pocket = A/45-49, A/72 [frozen 2026-11-17, protein within 5 Å of ATP]
        """
        let script = try Script.parse(text)
        #expect(script.statements[0].bindings.count == 1)
        #expect(script.statements[0].isFrozen)
        #expect(script.text == text)
    }

    @Test("re-resolve is the only route to updating a binding")
    func reResolve() throws {
        let s = try Canon.parse("re-resolve the binding site")
        #expect(s.verb == .reResolve)
    }

    @Test("version stamps are part of the format, not comments")
    func stampsAreStructural() throws {
        let text = """
        # gawp 0.1 · locale en-GB
        colour the pocket in red
           -> the pocket = A/45-49 [frozen 2026-11-17, protein within 5 Å of ATP]
        """
        let script = try Script.parse(text)
        #expect(script.statements[0].bindings[0].stamp
                == "frozen 2026-11-17, protein within 5 Å of ATP")
    }
}
