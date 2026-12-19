import Testing
import Foundation
@testable import GAWPGrammar

/// **THE WAYS PEOPLE ASK FOR "NEAR" · 2026-12-18**
///
/// Three spellings from the refused band, each a way of saying something
/// GAWP has expressed since 2026-11-26. The canonical form is unchanged, so
/// a figure's script still records one spelling per meaning.
///
/// **Every one was checked for a prior claim before it was added**, which is
/// the lesson the `near` clause paid for: `around` was tried there and
/// reverted, because `spin the protein around x` names an AXIS and the
/// table line turned it into `spin the protein within 5 Å of x` — a
/// sentence that parses and is nonsense.
@Suite("the spellings of near, and the words that were not free")
struct ProximitySpellingsTests {

    @Test("surrounding is within 5 Å of", arguments: [
        "select the residues surrounding the ligand",
        "select residues surrounding ATP",
    ])
    func surroundingIsNear(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render().contains("within 5 Å of"),
                "surrounding should reach the near distance: \(st.render())")
    }

    /// The distance is the one the ruling chose, not a second number: the
    /// `near` clause cites Mol*'s own "Surrounding Residues" at 5 Å.
    @Test("surrounding and near are the same sentence")
    func surroundingEqualsNear() throws {
        let a = try Canon.parse("select residues surrounding the ligand")
        let b = try Canon.parse("select residues near the ligand")
        #expect(a.render() == b.render(),
                "one meaning, two renders: \(a.render()) / \(b.render())")
    }

    @Test("interacting with is touching")
    func interactingIsTouching() throws {
        let a = try Canon.parse("select residues interacting with ATP")
        let b = try Canon.parse("select residues touching ATP")
        #expect(a.render() == b.render(),
                "\(a.render()) vs \(b.render())")
    }

    @Test("a relative clause reaches the contact filter", arguments: [
        "select residues that contact the ligand",
        "select residues that touch the ligand",
        "select the residue that contacts the ligand",
        "select the residue that touches the ligand",
    ])
    func thatContactIsTouching(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render().contains("touching the ligand"),
                "\(said) → \(st.render())")
    }

    /// **THE CONTROL THAT MATTERS.** `that` meant `that moved` and nothing
    /// else; the new branch must not have taken the word from it.
    @Test("that moved still parses", arguments: [
        "select residues that moved",
        "select residues that moved more than 2 Å",
    ])
    func thatMovedSurvives(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render().contains("that moved"),
                "the contact branch ate the movement clause: \(st.render())")
    }

    /// **`around` IS NOW A PROXIMITY WORD TOO — AND THIS TEST IS HOW THAT
    /// ARRIVED, the same way `boundToIsContact` below did.**
    ///
    /// Written asserting the REFUSAL so that holding the word back was a
    /// visible decision rather than an omission. Its original wording,
    /// kept because it names the condition it was waiting for:
    ///
    /// > **`around` IS STILL NOT A PROXIMITY WORD**, and these are the two
    /// > sentences that make it so. **A future TABLE LINE adding it** would
    /// > turn the first into nonsense that parses, which is why this suite
    /// > asserts the refusal rather than leaving the word untested.
    ///
    /// A table line is precisely what was not added. `rewriteAroundAsWithin`
    /// is a rule with three exclusions — camera verbs, a carve's operand,
    /// and a map — and the three assertions this test was really about all
    /// still hold below, unchanged. What is gone is only the fourth, the
    /// refusal itself; the behaviour now lives in `SelectionWordsTests`.
    ///
    /// **The exclusions are not decoration.** With the camera one removed,
    /// `roll the protein around x` becomes `spin the protein within 5 Å of
    /// x` — the nonsense-that-parses this comment predicted, arriving
    /// exactly as described.
    @Test("around still means the axis and the carve")
    func aroundIsNotProximity() throws {
        let spin = try Canon.parse("spin the protein around x")
        #expect(spin.render() == "spin the protein about x",
                "around stopped naming an axis: \(spin.render())")
        let turn = try Canon.parse("turn the view 90 degrees around y")
        #expect(turn.render() == "turn the view 90 degrees about y",
                "around stopped naming an axis: \(turn.render())")
        let carve = try Canon.parse(
            "show the surface with 2 Å carve around the ligand")
        #expect(carve.render().contains("carve around the ligand"),
                "around stopped being the carve operand: \(carve.render())")
    }

    /// **HELD BACK, ASKED ABOUT, AND ANSWERED — and this test is how the
    /// answer arrived.**
    ///
    /// It was written in the morning asserting the REFUSAL, so that holding
    /// the word back was a visible decision rather than an omission: `bound
    /// to the metal` is the coordination shell for a metal (2.8 Å, spelled
    /// `coordinating`) and contact for a ligand, and the wrong choice gives
    /// a selection that is quietly wrong rather than refused.
    ///
    /// Marc ruled the same day — always contact — and **this assertion
    /// failed in the suite the moment it was wired**, which is exactly what
    /// a test asserting a deliberate refusal is for: the decision could not
    /// be changed quietly. The behaviour now lives in
    /// `LanguageRulingsTests`; what is left here is the pairing with
    /// `coordinating`, which is the distinction the refusal was protecting.
    @Test("bound to is contact, and the tighter shell is still sayable")
    func boundToIsContact() throws {
        let bound = try Canon.parse("select residues bound to the metal")
        #expect(bound.render() == "select residues touching the metal",
                "bound to stopped meaning contact: \(bound.render())")
        let coord = try Canon.parse("select residues coordinating the metal")
        #expect(coord.render() == "select residues within 2.8 Å of the metal",
                "the coordination shell was lost: \(coord.render())")
    }
}
