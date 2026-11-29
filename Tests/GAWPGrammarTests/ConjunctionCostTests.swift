import Testing
import Foundation
@testable import GAWPGrammar

/// **A SENTENCE GAWP WRITES ITSELF MUST NOT HANG THE PARSER.**
///
/// `ResidueOpening.selectStatement` joined every open residue with `and`, so
/// a drag across the sequence ruler — or, from 2026-11-29, a click on an
/// annotation chip or an interaction row — produces
/// `select residue 1 of chain A and residue 2 of chain A and …` with one
/// term per residue. GAWP is the author of that line; a user never typed it.
///
/// It doubled in cost per term. Measured in a debug build on 2026-11-29:
/// 0.1 s at six residues, 14 s at twelve, and no answer at all after twenty
/// minutes at twenty-five. `parseFilters` calls `andBeginsNounPhrase`, which
/// parses the whole tail as a LOOKAHEAD, throws it away, and is then entered
/// again one level down — 2ⁿ re-parses of the same tokens, with nothing
/// remembered between them.
///
/// The repair is a cache on the lookahead, which is exact because the
/// lookahead is pure. These tests are the guard: a reader who removes the
/// cache, or adds a second un-memoised lookahead beside it, finds out here
/// rather than in a frozen window.
@Suite("a long conjunction parses in linear time")
struct ConjunctionCostTests {

    static func select(_ n: Int) -> String {
        "select " + (1...n).map { "residue \($0) of chain A" }
            .joined(separator: " and ")
    }

    /// **THE NUMBER IS A CEILING, NOT A BENCHMARK.** Two seconds is far
    /// above what this costs (milliseconds) and far below what the defect
    /// cost (minutes at this length), so it cannot fail on a loaded machine
    /// and cannot pass if the exponent comes back.
    ///
    /// A conjunction right at the limit, which is as long as one can now be.
    /// Before the lookahead cache, eight cost about a second and twelve cost
    /// **14.4 seconds**; the ratio test below is the sharper of the two.
    @Test("a conjunction at the limit parses in under two seconds")
    func theLongestConjunctionIsFast() throws {
        let n = Parser.conjunctionLimit
        let started = Date()
        let st = try Canon.parse(Self.select(n))
        let took = Date().timeIntervalSince(started)
        #expect(took < 2.0, "\(n) conjoined residues took \(took) s; before the lookahead cache twelve took 14.4")
        #expect(st.object?.parts.count == n, "parsed \(st.object?.parts.count ?? 0) parts, not \(n)")
    }

    /// **THE LIST IS THE SENTENCE GAWP WRITES, and it has no limit.**
    ///
    /// `ResiduePhrase.listed` emits one phrase per chain, so the app's own
    /// lines stay two or three conjuncts long however many residues are
    /// open. This is the shape that has to stay cheap.
    @Test("a list of three hundred residues parses, and fast")
    func theListFormIsUnbounded() throws {
        let numbers = (1...300).map(String.init).joined(separator: " and ")
        let started = Date()
        let st = try Canon.parse("select residues \(numbers) of chain A")
        let took = Date().timeIntervalSince(started)
        #expect(took < 2.0, "a 300-residue list took \(took) s")
        #expect(st.object != nil, "a 300-residue list did not parse")
    }

    /// **PAST THE LIMIT IS A REFUSAL, NOT A CRASH.**
    ///
    /// The lookahead costs a stack frame per conjunct, so a long enough
    /// chain overflowed the thread — SIGBUS, which is what a test bundle
    /// died of on 2026-11-29 before this guard existed. R2 wants the loud
    /// error, and wants it to say the true thing: the truncated lookahead
    /// otherwise fell through to §5.2 and told the user they had joined two
    /// FILTERS, which they had not.
    @Test("too many conjuncts is refused, in its own words")
    func pastTheLimitRefuses() {
        let text = Self.select(Parser.conjunctionLimit + 4)
        do {
            _ = try Canon.parse(text)
            Issue.record("a conjunction past the limit parsed")
        } catch let e as GrammarError {
            #expect(e == .tooManyConjuncts(limit: Parser.conjunctionLimit), "refused with \(e), not the conjunction limit")
        } catch {
            Issue.record("refused with \(error), not a GrammarError")
        }
    }

    /// Doubling the length must not square the cost. Ratios rather than
    /// absolute times, so the check means the same thing on any machine.
    @Test("doubling the length does not explode the cost")
    func costGrowsLinearly() throws {
        func cost(_ n: Int) -> TimeInterval {
            let text = Self.select(n)
            let started = Date()
            _ = try? Canon.parse(text)
            return Date().timeIntervalSince(started)
        }
        _ = cost(4)                       // warm the vocabulary tables
        let short = max(cost(4), 0.0005)  // a floor, so the ratio is defined
        let long = cost(8)
        #expect(long / short < 8, "8 residues cost \(long / short)× what 4 did; linear is about 2×, and doubling per term would be 16×")
    }

    /// The cache must not change what the grammar ACCEPTS. §5.2 still
    /// refuses `and` between filters, which is the distinction
    /// `andBeginsNounPhrase` exists to draw.
    @Test("the cache does not make a refused sentence legal")
    func filtersStillRefuseAnd() {
        #expect((try? Canon.parse(
            "show residues within 5 angstroms of ATP and buried")) == nil,
            "§5.2 refuses and between filters, and the lookahead cache changed it")
    }

    /// And it does not change what a legal one MEANS.
    @Test("the parts and their order are unchanged")
    func partsAreUnchanged() throws {
        let st = try Canon.parse(
            "select residue 1 of chain A and residue 2 of chain A "
            + "and residue 3 of chain B")
        let parts = st.object?.parts.map(\.text) ?? []
        #expect(parts == ["residue 1 of chain A", "residue 2 of chain A",
                          "residue 3 of chain B"], "parts came back as \(parts)")
    }
}
