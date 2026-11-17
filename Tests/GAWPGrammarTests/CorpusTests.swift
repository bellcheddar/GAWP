import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §12 — the four worked examples. These are the primary gate for
/// Phase 1 (BUILD.md task 1.1 / exit gate G1).
@Suite("Corpus · GRAMMAR.md §12")
struct CorpusTests {

    @Test("every corpus script parses", arguments: Corpus.all)
    func parses(_ c: (name: String, text: String)) throws {
        let script = try Script.parse(c.text)
        #expect(!script.statements.isEmpty, "\(c.name) produced no statements")
    }

    @Test("round-trip is byte-identical", arguments: Corpus.all)
    func roundTrip(_ c: (name: String, text: String)) throws {
        let script = try Script.parse(c.text)
        #expect(script.text == c.text, "\(c.name) did not round-trip")
    }

    @Test("parse is idempotent", arguments: Corpus.all)
    func idempotent(_ c: (name: String, text: String)) throws {
        let once = try Script.parse(c.text).text
        let twice = try Script.parse(once).text
        #expect(once == twice, "\(c.name) is not idempotent")
    }

    @Test("frozen bindings are preserved verbatim")
    func bindingsPreserved() throws {
        let script = try Script.parse(Corpus.comparison)
        let bound = script.statements.filter { !$0.bindings.isEmpty }
        #expect(bound.count == 2, "expected 2 statements carrying bindings")
        #expect(script.text.contains("-> RMSD 1.24 Å over 243 atoms, chains A->A B->C [frozen]"))
    }

    @Test("locale stamp is read from the header")
    func localeStamp() throws {
        let script = try Script.parse(Corpus.figure3)
        #expect(script.locale == .enGB)
    }

    @Test("comments survive round-trip")
    func comments() throws {
        let script = try Script.parse(Corpus.figure3)
        #expect(script.text.contains("# GRAMMAR.md §12.1 — ligand-site figure"))
    }
}
