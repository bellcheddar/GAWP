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

    /// **`around` IS STILL NOT A PROXIMITY WORD**, and these are the two
    /// sentences that make it so. A future table line adding it would turn
    /// the first into nonsense that parses, which is why this suite asserts
    /// the refusal rather than leaving the word untested.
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
        #expect((try? Canon.parse("select residues around the ligand")) == nil,
                "around became a proximity filter again")
    }

    /// Held back deliberately, and asserted refused so the decision is
    /// visible rather than implicit: `bound to the metal` is the
    /// coordination shell for a metal (2.8 Å, spelled `coordinating`) and
    /// contact for a ligand. One word, two chemistries — Marc's to rule.
    @Test("bound to is still refused, pending a ruling")
    func boundToIsRefused() {
        #expect((try? Canon.parse("select residues bound to the metal")) == nil,
                "bound to was wired without the ruling it needs")
    }
}
