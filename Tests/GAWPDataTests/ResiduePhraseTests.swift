import Testing
import Foundation
@testable import GAWPData

/// **THE SENTENCE GAWP WRITES FOR ITSELF WHEN MANY RESIDUES ARE OPEN.**
///
/// `ResidueOpening.selectStatement` used to join every open residue with
/// `and`, which is a noun phrase per residue. The parser decides whether an
/// `and` begins a noun phrase by parsing the tail and rolling back, so that
/// sentence cost a stack frame and (before the lookahead cache) a doubling
/// of time per residue: twelve took fourteen seconds and sixty overflowed a
/// test thread's stack.
///
/// §5's `list` says the same thing flat — `residues 45 and 46 of chain A` is
/// ONE noun phrase — and three hundred of them parse in milliseconds. So
/// `listed` groups by chain and leaves the conjunction for joining chains,
/// where the count is two or three.
@Suite("many residues are written as a list, not a conjunction")
struct ResiduePhraseListTests {

    @Test("residues of one chain become one phrase")
    func oneChain() {
        #expect(ResiduePhrase.listed(["residue 45 of chain A",
                                      "residue 46 of chain A",
                                      "residue 47 of chain A"])
                == "residues 45 and 46 and 47 of chain A")
    }

    @Test("a single residue keeps the singular")
    func oneResidue() {
        #expect(ResiduePhrase.listed(["residue 45 of chain A"])
                == "residue 45 of chain A")
    }

    /// Chains join with `and`, which is what the conjunction is FOR.
    @Test("two chains are two phrases joined by and")
    func twoChains() {
        #expect(ResiduePhrase.listed(["residue 45 of chain A",
                                      "residue 46 of chain A",
                                      "residue 3 of chain B"])
                == "residues 45 and 46 of chain A and residue 3 of chain B")
    }

    /// **ORDER IS THE ORDER THE USER ASKED IN**, not sorted: the open set is
    /// read back out of the script, and the script's order is the record of
    /// what was clicked.
    @Test("chains appear in the order they were first opened")
    func orderIsPreserved() {
        #expect(ResiduePhrase.listed(["residue 3 of chain B",
                                      "residue 45 of chain A",
                                      "residue 4 of chain B"])
                == "residues 3 and 4 of chain B and residue 45 of chain A")
    }

    /// **A PHRASE IT DID NOT WRITE IS NOT REASSEMBLED.** Guessing at a
    /// rendering it cannot read would put a line in the script that selects
    /// atoms nobody named; the plain conjunction is the honest fallback.
    @Test("an unrecognised phrase falls back to the plain conjunction")
    func unknownPhraseFallsBack() {
        #expect(ResiduePhrase.listed(["residue 45 of chain A", "the ligand"])
                == "residue 45 of chain A and the ligand")
    }

    @Test("an empty set is an empty string")
    func empty() {
        #expect(ResiduePhrase.listed([]) == "")
    }

    /// **THE READER'S FORM, which is not the parser's.**
    ///
    /// `Residue GLU 170 of chain E`. Marc, 2026-12-02, of the one line:
    /// *"residue name in bottom panel should report the residue name"*.
    /// Deliberately not interchangeable with `of(_:in:)` — `GLU` is not in
    /// §5's noun for a residue and a sentence carrying it would not
    /// round-trip, so a test holds the two apart.
    @Test("a residue reads with its name and selects without it")
    func readingCarriesTheName() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let r = try #require((0..<s.residues.count).first {
            s.residues[$0].authSeqID != nil
                && s.residues[$0].compID.count == 3
        })
        let res = s.residues[r]
        let n = try #require(res.authSeqID)
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        #expect(ResiduePhrase.reading(r, in: s)
                == "Residue \(res.compID) \(n) of chain \(chain)",
                "the reading is \(ResiduePhrase.reading(r, in: s) ?? "nil")")
        // And the phrase the SCRIPT uses is unchanged: §5 has no noun that
        // carries a compound name, so a sentence with GLU in it would not
        // round-trip.
        #expect(ResiduePhrase.of(r, in: s)
                == "residue \(n) of chain \(chain)",
                "the phrase is \(ResiduePhrase.of(r, in: s) ?? "nil")")
    }
}
