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
    ///
    /// **IT DRAWS SINCE 2026-12-31**, so this reason is only read for a
    /// structure with nothing charged in it — and then what is missing is
    /// a charge, which is still not a file.
    @Test("electrostatics says a charge is missing, not a file")
    func electrostaticsSaysComputation() {
        let r = MissingInput.reason(for: "electrostatics")
        #expect(r.contains("CHARGE"), "\(r)")
        #expect(r.contains("not a missing file"), "\(r)")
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
    /// thought about still gets an honest answer rather than silence.
    ///
    /// THE FALLBACK USED TO CLAIM TOO MUCH. It said every unrecognised word
    /// "needs data a coordinate file does not carry", so `colour the protein
    /// by unicorn` was told it had named a real property that v1 cannot
    /// compute yet — and the reader goes looking for the file that would
    /// supply it. The properties this tool genuinely cannot compute are each
    /// named above with what they need; anything else it has simply never
    /// heard of.
    ///
    /// This test asserted the old sentence verbatim. Its INTENT — the
    /// fallback answers rather than going silent — is unchanged, so it
    /// asserts that intent now instead of the wording.
    @Test("the fallback is still honest")
    func fallbackIsHonest() {
        let r = MissingInput.reason(for: "something nobody implemented")
        #expect(!r.isEmpty, "the fallback went silent")
        #expect(r.contains("not a colouring GAWP knows"),
                "an unknown word is not named as unknown: \(r)")
        #expect(!r.contains("needs data a coordinate file does not carry"),
                "the fallback still claims a typo is a feature awaiting data: \(r)")
        // AND IT POINTS SOMEWHERE. A refusal with no next step is a dead end.
        #expect(r.contains("chain"), "the fallback lists nothing usable: \(r)")
    }
}
