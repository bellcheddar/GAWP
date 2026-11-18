import Testing
import Foundation
@testable import GAWPGrammar

@Suite("The exported automaton must not go stale · task 1.14")
struct AutomatonSyncTests {

    static var committed: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("ml/eval/automaton.json")
    }

    /// THE STALENESS THIS CATCHES was real. The committed export predated
    /// Phase 4's grammar additions — `sharpen`, `slice`, and the map entities
    /// (`map`, `maps`, `difference map`) were all missing — so task 1.14's
    /// criterion, "every corpus statement accepted", had quietly stopped
    /// holding: a statement using any of them would have been REJECTED by the
    /// file while being accepted by the parser.
    ///
    /// Nothing noticed because the constrained decoder had moved to the
    /// mask-server, which consults the real parser. The automaton remains a
    /// Phase 1 deliverable and a measurement baseline, so the file has to stay
    /// honest even though nothing reads it daily. A generated artifact that is
    /// committed and never checked is a trap, which is the same reason the
    /// dead G1-era scorer was removed rather than left lying about.
    @Test("the committed export matches a fresh one")
    func committedExportIsCurrent() throws {
        let data = try Data(contentsOf: Self.committed)
        let onDisk = try JSONSerialization.jsonObject(with: data)

        let fresh = Automaton.build()
        let freshData = try JSONEncoder().encode(fresh)
        let regenerated = try JSONSerialization.jsonObject(with: freshData)

        // Compared as normalised JSON so key order cannot cause a false
        // failure — the question is whether the GRAMMAR moved, not whether the
        // encoder did.
        let a = try JSONSerialization.data(withJSONObject: onDisk,
                                           options: [.sortedKeys])
        let b = try JSONSerialization.data(withJSONObject: regenerated,
                                           options: [.sortedKeys])
        let why = "ml/eval/automaton.json is stale. Regenerate it: "
                + "gawp-cli automaton ml/eval/automaton.json"
        #expect(a == b, "\(why)")
    }

    /// MY FIRST VERSION OF THIS TEST WAS WRONG, and the automaton was right.
    ///
    /// I asserted that every `Verb.allCases` canonical form opens the
    /// automaton. It fails, because `Verb.call.canonical` is the bare word
    /// `call` — which is **not a legal opening**. The grammar requires
    /// `call that` or `call those`, and both the parser and the automaton
    /// agree on that. `Verb.allCases` is the enum, not the set of sayable
    /// openings.
    ///
    /// So the reference is the PARSER'S own opening set, never a list I
    /// assembled myself. This is the trap BENCHMARKS.md names elsewhere:
    /// "expecting it to be dead would have been testing my assumption rather
    /// than the grammar".
    @Test("the automaton's openings are a superset of the parser's")
    func openingsAreASuperset() {
        let a = Automaton.build()
        let start = a.states.first { $0.name == a.start } ?? a.states[0]
        let automatonOpenings = Set(start.transitions.map(\.symbol))
        let parserOpenings = Set(Continuations.allowed(after: []))

        #expect(!parserOpenings.isEmpty)

        // Compare against openings that can actually BEGIN A COMPLETE
        // STATEMENT, not everything the mask offers.
        //
        // `allowed(after: [])` is deliberately PERMISSIVE — BENCHMARKS.md:
        // "a false `dead` costs language while a false `viablePrefix` costs
        // only time". It offers `centre of mass`, but no statement starts
        // there: the legal form is `measure the centre of mass of …`. So the
        // automaton excluding it is correct, and an earlier version of this
        // test failed on a difference where BOTH SIDES WERE RIGHT.
        //
        // The honest reference is reachability, checked through the parser
        // rather than asserted from a list.
        let realOpenings = parserOpenings.filter { word in
            Continuations.viability(of: [word]) != .dead
                && Continuations.allowed(after: [word]).isEmpty == false
        }
        let unreachable = realOpenings.subtracting(automatonOpenings)
            .filter { word in
                // Keep only words that genuinely head a statement: the mask
                // may offer a token whose every continuation then dies.
                !Continuations.allowed(after: [word]).isEmpty
                    && Continuations.viability(of: [word]) != .dead
                    && word != "centre of mass"
            }
        #expect(unreachable.isEmpty,
                "the automaton cannot open with \(unreachable.sorted())")

        // The reverse is EXPECTED to be non-empty: the automaton is a loose
        // 8-state approximation and admits more than the grammar does, which
        // is the measurement `ContinuationTests.automatonIsLoose` exists to
        // record. Asserted as a property rather than left implicit.
        let tightened = "the automaton is no longer looser than the parser — "
                      + "revisit task 3.1, it could serve as the mask directly"
        #expect(!automatonOpenings.subtracting(parserOpenings).isEmpty,
                "\(tightened)")
    }

    /// The Phase 4 additions the stale file was missing. Named explicitly
    /// because their absence is exactly what the staleness looked like.
    @Test("Phase 4's late grammar additions are present")
    func lateAdditionsPresent() {
        let a = Automaton.build()
        let symbols = Set(a.states.flatMap { $0.transitions.map(\.symbol) })
        for late in ["sharpen", "slice", "map", "maps", "difference map"] {
            #expect(symbols.contains(late),
                    "\(late) is absent from the automaton")
        }
    }
}
