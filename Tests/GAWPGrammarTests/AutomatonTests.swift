import Foundation
import Testing
@testable import GAWPGrammar

/// Task 1.14 / LLM.md §2 — the decoding automaton must accept every canonical
/// statement the parser produces, or constrained decoding would block valid output.
@Suite("Automaton · constrained decoding")
struct AutomatonTests {

    @Test("the automaton builds with states and transitions")
    func builds() {
        let a = Automaton.build()
        #expect(a.states.count >= 6)
        #expect(a.states.reduce(0) { $0 + $1.transitions.count } > 100)
        #expect(a.version == GAWPGrammar.specVersion)
    }

    @Test("it round-trips through JSON")
    func json() throws {
        let a = Automaton.build()
        let data = try a.json().data(using: .utf8)!
        let b = try JSONDecoder().decode(Automaton.self, from: data)
        #expect(a == b)
    }

    @Test("every corpus statement is accepted", arguments: Corpus.all)
    func acceptsCorpus(_ c: (name: String, text: String)) throws {
        let a = Automaton.build()
        let script = try Script.parse(c.text)
        for st in script.statements {
            let line = st.render()
            #expect(a.accepts(line), "automaton rejected: \(line)")
        }
    }

    @Test("it rejects statements the grammar forbids", arguments: [
        "flurble the water",
        "show",
        "water hide",
    ])
    func rejectsInvalid(_ bad: String) {
        #expect(!Automaton.build().accepts(bad), "automaton wrongly accepted: \(bad)")
    }
}
