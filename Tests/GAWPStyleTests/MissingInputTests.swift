import Testing
@testable import GAWPStyle

@Suite("A refusal names what is missing")
struct MissingInputTests {

    /// **All five refusals read the same sentence**, and it was true of three
    /// of them, misleading about one, and simply wrong about another.
    ///
    /// §4 rule ②: a missing feature must be loud. Loud about the WRONG reason
    /// is its own kind of quiet — the user believes they have been told why,
    /// and goes looking for the wrong thing.
    @Test("each scheme names its own missing input")
    func eachNamesItsOwn() {
        var seen: Set<String> = []
        for p in ["PAE", "conservation", "RMSF", "electrostatics",
                  "local resolution"] {
            let r = MissingInput.reason(for: p)
            #expect(!r.contains("needs data a coordinate file does not carry"),
                    "\(p) still gives the generic reason")
            seen.insert(r)
        }
        #expect(seen.count == 5, "\(seen.count) distinct reasons for five schemes")
    }

    /// **`electrostatics` is not missing data at all.** It is missing a
    /// Poisson–Boltzmann solve, and telling a user the file lacks something
    /// sends them looking for a file that does not exist.
    ///
    /// It also names what DOES work, because a refusal that offers nothing is
    /// how a user concludes the tool cannot do the job at all.
    @Test("electrostatics says computation, not data")
    func electrostaticsSaysComputation() {
        let r = MissingInput.reason(for: "electrostatics")
        #expect(r.contains("COMPUTATION"), "\(r)")
        #expect(r.contains("charge"), "it does not name the thing that works")
    }

    /// **`RMSF` needs a trajectory, and GAWP's grammar already loads one.**
    /// The generic message hid a capability the tool has, which is the
    /// opposite of the failure §4 rule ② is guarding against.
    @Test("RMSF names the trajectory syntax GAWP already has")
    func rmsfNamesTheSyntax() {
        let r = MissingInput.reason(for: "RMSF")
        #expect(r.contains("with run.xtc"), "\(r)")
    }

    /// A scheme that WORKS must not acquire a refusal, and one nobody has
    /// thought about still gets the honest generic answer rather than silence.
    @Test("the fallback is still honest")
    func fallbackIsHonest() {
        let r = MissingInput.reason(for: "something nobody implemented")
        #expect(r == "needs data a coordinate file does not carry", "\(r)")
    }
}
