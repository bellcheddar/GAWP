import Testing
@testable import GAWPGrammar

@Suite("Clauses that must not eat each other")
struct ClauseDelimitingTests {

    /// **`spin for 2 seconds about y` put "about y" inside the duration.**
    ///
    /// §4's form is `spin [about AXIS] [for N seconds]`, so the canonical
    /// ORDER happens to work and the other order does not — a user who writes
    /// the clauses the natural way round loses one of them, silently.
    ///
    /// I fixed exactly this shape in the `when` clause an hour earlier and
    /// did not look for it elsewhere. Two greedy consumers, one search apart:
    /// both were `while !done { words.append(try advance().raw) }`.
    @Test("a duration does not swallow the axis")
    func durationStopsAtTheAxis() throws {
        let st = try Canon.parse("spin for 2 seconds about y")
        let dur = try #require(st.modifiers.first { $0.kind == .forDuration })
        #expect(dur.operands.first == "2 seconds", "\(dur.operands)")
        let axis = st.modifiers.first { $0.kind == .aboutAxis }
        #expect(axis != nil, "the axis was eaten: \(st.modifiers)")
        // Both orders must mean the same thing — that is the whole point of a
        // canonical form.
        let other = try Canon.parse("spin about y for 2 seconds")
        let a = Set(st.modifiers.map(\.kind))
        let b = Set(other.modifiers.map(\.kind))
        #expect(a == b, "the two orders parse to different modifier sets")
    }

    /// `for` with nothing after it is incomplete, not a duration of zero
    /// words — which would have matched anything that followed.
    @Test("a bare for is refused")
    func bareForRefused() {
        #expect(throws: (any Error).self) { _ = try Canon.parse("spin for") }
    }

    /// And `compute KIND for NOUN` still works: the `for` clause carries a
    /// SCOPE there, not a duration, and the stop-word list must not break it.
    ///
    /// The two share the `for` keyword, which §14 records as an open item —
    /// the parser labels both `forDuration`, so a scope arrives tagged as a
    /// time. The executor reads either, and this test pins the operand so a
    /// later fix to the labelling cannot quietly drop it.
    @Test("compute keeps its for-clause")
    func computeKeepsItsScope() throws {
        let st = try Canon.parse("compute SASA for the protein")
        let m = try #require(st.modifiers.first {
            $0.kind == .forDuration || $0.kind == .forTarget
        })
        #expect(m.operands.first == "the protein", "\(m.operands)")
    }

    /// `when` was the first of the two, and stays fixed: a condition stops at
    /// a modifier rather than consuming the statement.
    @Test("a when condition still leaves the style alone")
    func whenStillStops() throws {
        let st = try Canon.parse(
            "show residues when the pocket is open as sticks")
        let style = st.modifiers.first { $0.kind == .asStyle }
        #expect(style?.operands.first == "sticks", "\(st.modifiers)")
    }
}
