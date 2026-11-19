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

    /// **THE RMSF MESSAGE WENT STALE THE MOMENT RMSF WORKED.**
    ///
    /// It said "v1 computes no per-residue fluctuation from it" — true when
    /// written and false an hour later, once RMSF over a file's own models
    /// was implemented. **A refusal is as much a claim about the tool as a
    /// result is, and it ages the same way**; this test exists so the next
    /// such claim cannot rot unnoticed.
    @Test("RMSF names what it actually needs: two models")
    func rmsfNamesTwoModels() {
        let r = MissingInput.reason(for: "RMSF")
        #expect(r.contains("two models"), "\(r)")
        #expect(r.contains("1d3z"), "it does not name a file that works: \(r)")
        #expect(!r.contains("computes no per-residue fluctuation"),
                "the stale claim is back: \(r)")
    }

    /// A scheme that WORKS must not acquire a refusal, and one nobody has
    /// thought about still gets the honest generic answer rather than silence.
    @Test("the fallback is still honest")
    func fallbackIsHonest() {
        let r = MissingInput.reason(for: "something nobody implemented")
        #expect(r == "needs data a coordinate file does not carry", "\(r)")
    }
}
