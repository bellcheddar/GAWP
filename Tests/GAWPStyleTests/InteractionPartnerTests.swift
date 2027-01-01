// What an interaction measurement implies, and what it must not.
//
// Marc, 2026-12-13: *"interactions should show residues that bond by
// default."* The figure that prompted it had thirty-eight dashed lines
// with distances running from a ligand to a cartoon, with nothing
// nameable at the far end of any of them.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("an interaction measurement shows the residues it is to")
struct InteractionPartnerTests {

    private func parse(_ line: String) throws -> Statement {
        try Canon.parse(line)
    }

    @Test("the partner's sidechains are offered as sticks")
    func offersSidechains() throws {
        let st = try parse(
            "measure the interactions between the protein and the ligand")
        let lines = LoadDefaults.impliedLines(for: st)
        #expect(lines == ["show sidechains touching the ligand as sticks"],
                "got \(lines)")
    }

    @Test("the partner is the second operand, not the first")
    func secondOperand() throws {
        let st = try parse(
            "measure the interactions between the ligand and the protein")
        let lines = LoadDefaults.impliedLines(for: st)
        // `between the ligand and the protein` asks for the ligand's
        // neighbourhood round the protein, which is the whole interface —
        // the default follows the sentence rather than guessing which
        // operand the author meant to be the small one.
        #expect(lines == ["show sidechains touching the protein as sticks"],
                "got \(lines)")
    }

    @Test("a named PLIP kind implies it too")
    func namedKind() throws {
        let st = try parse(
            "measure the salt bridges between the protein and the ligand")
        #expect(!LoadDefaults.impliedLines(for: st).isEmpty,
                "a salt bridge is an interaction and has a residue at one end")
    }

    /// 2027-01-01. Everything but the water against everything but the
    /// water has no near side, and the line this wrote — `show sidechains
    /// touching atoms not in water as sticks` — is one the engine refuses.
    @Test("everything-but against everything-but implies nothing")
    func noNearSide() throws {
        let st = try parse("measure hydrogen bonds between atoms not in "
                           + "water and atoms not in water")
        #expect(LoadDefaults.impliedLines(for: st).isEmpty,
                "\(LoadDefaults.impliedLines(for: st))")
        // And the one-sided form still names its near side.
        let one = try parse("measure hydrogen bonds between the ligand "
                            + "and atoms not in the ligand")
        #expect(LoadDefaults.impliedLines(for: one)
                == ["show sidechains touching the ligand as sticks"])
    }

    /// **THE CONTROLS**, because a default that fires on everything is not
    /// a default, and this one reaches a figure the author is composing.
    @Test("a distance is not an interaction")
    func notADistance() throws {
        let st = try parse(
            "measure the distance between residue 10 and residue 30")
        #expect(LoadDefaults.impliedLines(for: st).isEmpty,
                "a distance between two residues implies no sidechains")
    }

    @Test("a verb that is not measure implies nothing")
    func notAMeasure() throws {
        let st = try parse("show the protein as cartoon")
        #expect(LoadDefaults.impliedLines(for: st).isEmpty)
    }

    @Test("unless instructed otherwise")
    func authorWins() throws {
        let st = try parse(
            "measure the interactions between the protein and the ligand")
        let written = [try parse("show the ligand as spheres")]
        #expect(LoadDefaults.impliedLines(for: st,
                                          notOverwriting: written).isEmpty,
                "the author wrote about the ligand; the default must not argue")
    }

    @Test("hydrogen bonds to the ligand imply it too")
    func hydrogenBonds() throws {
        let st = try parse(
            "measure the hydrogen bonds between the protein and the ligand")
        #expect(LoadDefaults.impliedLines(for: st)
                == ["show sidechains touching the ligand as sticks"],
                "the one Marc named by hand reaches a different branch of the dispatch than the PLIP kinds do")
    }

    /// **AND IT DOES NOT FIRE TWICE.** The app applies this during a
    /// replay, so the statement it adds is seen by the next replay. If
    /// the line it emits did not suppress itself, every replay would add
    /// another one.
    @Test("the line it emits suppresses itself")
    func idempotent() throws {
        let st = try parse(
            "measure the interactions between the protein and the ligand")
        let first = LoadDefaults.impliedLines(for: st)
        let written = try first.map { try parse($0) }
        #expect(LoadDefaults.impliedLines(for: st,
                                          notOverwriting: written).isEmpty,
                "a second replay would add the line again")
    }
}
