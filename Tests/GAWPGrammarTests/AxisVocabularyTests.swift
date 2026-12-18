import Testing
@testable import GAWPGrammar

/// **THE AXIS IS PART OF THE CLOSED VOCABULARY, and until 2026-12-17 it was
/// not checked at all.**
///
/// `turn the view 22.9 degrees about banana` parsed and canonicalised to
/// itself, so GAWP reported that it understood the sentence; then
/// `Camera.axis` returned nil and the renderer's `.turn` arm skipped it. The
/// line stayed in the script looking accepted and the figure never moved.
/// Found while building the two-finger twist, by asking what the parser does
/// with a word it has never heard rather than with the words it expects.
@Suite struct AxisVocabularyTests {

    /// **SIX, NOT THREE.** Marc's ruling of 2026-12-18, `negative-named`:
    /// `-x`, `-y` and `-z` mean the negated axis and resolve to one, so a
    /// drag can say `22.9 degrees about -y` rather than going the long way
    /// round +y at `337.1`.
    @Test(arguments: ["x", "y", "z", "-x", "-y", "-z"])
    func theNamedAxesParse(_ axis: String) throws {
        let line = "turn the view 22.9 degrees about \(axis)"
        let st = try Canon.parse(line)
        #expect(st.render() == line, "a named axis must round-trip: \(line)")
    }

    /// A capital, or a negated capital, is the same axis and must canonicalise
    /// to the one spelling — otherwise one rotation has two names in the record.
    @Test(arguments: [("Z", "z"), ("-Y", "-y"), ("X", "x")])
    func caseIsCanonicalised(_ pair: (String, String)) throws {
        let st = try Canon.parse("turn the view 10 degrees about \(pair.0)")
        #expect(st.render() == "turn the view 10 degrees about \(pair.1)",
                "\(pair.0) must canonicalise to \(pair.1), not to itself")
    }

    /// **THE CASE THAT WAS BROKEN.** Each of these resolves to nil in
    /// `Camera.axis`, so each would be dropped in silence if it parsed.
    /// `-q` and `-7` are here because the ruling added a `-` prefix to the
    /// vocabulary and a prefix is exactly the thing that gets over-applied.
    @Test(arguments: ["banana", "7", "q", "axis", "the", "-q", "-7", "-", "--y"])
    func anUnknownAxisIsRefused(_ axis: String) {
        let line = "turn the view 22.9 degrees about \(axis)"
        #expect((try? Canon.parse(line)) == nil,
                "\(line) must be refused, not accepted and then ignored")
    }

    /// The general form still takes anything, negatives included — it is
    /// three numbers and `Camera.axis` reads all three.
    @Test(arguments: ["0 -1 0", "0.102 -0.267 0.958", "1 0 0"])
    func theGeneralFormStillTakesNegatives(_ comps: String) throws {
        let line = "turn the view 22.9 degrees about the axis \(comps)"
        let st = try Canon.parse(line)
        #expect(st.render() == line, "the general form must round-trip: \(line)")
    }

    @Test func spinKeepsItsAxis() throws {
        let st = try Canon.parse("spin the view about y")
        #expect(st.render() == "spin the view about y")
        #expect((try? Canon.parse("spin the view about banana")) == nil,
                "spin shares the clause, so it must share the check")
    }

    /// A canonical form that is not canonical is two spellings of one
    /// rotation in the record.
    @Test func theNameIsLowerCased() throws {
        let st = try Canon.parse("turn the view 22.9 degrees about Z")
        #expect(st.render() == "turn the view 22.9 degrees about z",
                "an upper-case axis must canonicalise down, not come back as written: \(st.render())")
    }
}
