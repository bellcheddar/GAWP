import Testing
@testable import GAWPRender

/// The ribbon's colour is the colour of the atom the ribbon follows.
///
/// Every case here is built from the real defect: a residue whose backbone
/// nitrogen carries one colour and whose Cα carries another. Before the fix
/// the table returned the nitrogen's, because N comes first in the file.
@Suite struct RibbonResidueColourTests {

    /// Atom names in the order a PDB/mmCIF amino acid actually lists them.
    /// N IS FIRST — that is the whole bug, so the fixture must not tidy it.
    private static let names = ["N", "CA", "C", "O", "CB"]

    /// One residue, five atoms, in file order.
    private static func oneResidue(colours: [UInt8]) -> [UInt8] {
        RibbonResidueColour.table(
            residueCount: 1,
            residueIndex: [0, 0, 0, 0, 0],
            nameID: [0, 1, 2, 3, 4],
            atomNames: names,
            colours: colours)
    }

    @Test("the ribbon takes Ca's colour, not the backbone nitrogen's")
    func alphaCarbonWins() {
        // N blue (slot 9), Ca yellow (slot 27) — the 1HVR figure exactly.
        let t = Self.oneResidue(colours: [9, 27, 27, 5, 27])
        #expect(t[0] == 27,
                "the ribbon follows Ca, so it must carry Ca's colour; got slot \(t[0]), and slot 9 would be the nitrogen the old rule picked")
    }

    @Test("element colouring the heteroatoms leaves the ribbon alone")
    func elementPassDoesNotReachTheRibbon() {
        // What `show … as sticks` does: non-carbons go CPK, carbons keep
        // the colour the script asked for. N and O move, Ca and CB do not.
        let asked: UInt8 = 27
        let t = Self.oneResidue(colours: [9, asked, asked, 5, asked])
        #expect(t[0] == asked,
                "`colour the protein in yellow` then `show … as sticks` must leave a yellow ribbon; got slot \(t[0])")
    }

    @Test("a nucleotide follows its phosphorus")
    func phosphorusForNucleicAcid() {
        let names = ["OP1", "P", "C4'", "N1"]
        let t = RibbonResidueColour.table(
            residueCount: 1, residueIndex: [0, 0, 0, 0],
            nameID: [0, 1, 2, 3], atomNames: names,
            colours: [5, 31, 14, 9])
        #expect(t[0] == 31,
                "P outranks C4' and both outrank a first atom; got slot \(t[0])")
    }

    @Test("C4' stands in when a terminal residue has no phosphate")
    func cFourPrimeFallback() {
        let names = ["O5'", "C4'", "N1"]
        let t = RibbonResidueColour.table(
            residueCount: 1, residueIndex: [0, 0, 0],
            nameID: [0, 1, 2], atomNames: names, colours: [5, 14, 9])
        #expect(t[0] == 14,
                "with no P, C4' is the guide atom; got slot \(t[0])")
    }

    @Test("with no guide atom at all, file order still decides")
    func fallbackIsFileOrder() {
        // A ligand or an ion. Nothing here is Ca, P or C4'.
        let names = ["C1", "O2", "N3"]
        let t = RibbonResidueColour.table(
            residueCount: 1, residueIndex: [0, 0, 0],
            nameID: [0, 1, 2], atomNames: names, colours: [7, 5, 9])
        #expect(t[0] == 7, "the first atom's colour; got slot \(t[0])")
    }

    @Test("slot 0 is not a colour, so the search carries on past it")
    func zeroIsNotAnAnswer() {
        // Slot 0 means "the style's default". The old code kept looking
        // while the colour was 0 and this must keep doing so.
        let names = ["C1", "O2", "N3"]
        let t = RibbonResidueColour.table(
            residueCount: 1, residueIndex: [0, 0, 0],
            nameID: [0, 1, 2], atomNames: names, colours: [0, 0, 9])
        #expect(t[0] == 9,
                "a residue whose first atoms carry no colour must not be stuck at slot 0; got \(t[0])")
    }

    @Test("a guide atom wins even when it comes last")
    func rankBeatsOrderBothWays() {
        let names = ["N", "C", "O", "CA"]
        let t = RibbonResidueColour.table(
            residueCount: 1, residueIndex: [0, 0, 0, 0],
            nameID: [0, 1, 2, 3], atomNames: names, colours: [9, 1, 5, 27])
        #expect(t[0] == 27,
                "Ca last in the file is still Ca; got slot \(t[0])")
    }

    @Test("residues do not bleed into one another")
    func residuesAreIndependent() {
        let t = RibbonResidueColour.table(
            residueCount: 2,
            residueIndex: [0, 0, 1, 1],
            nameID: [0, 1, 0, 1],
            atomNames: ["N", "CA"],
            colours: [9, 27, 9, 14])
        #expect(t[0] == 27 && t[1] == 14,
                "each residue takes its own Ca; got \(t[0]) and \(t[1])")
    }

    @Test("the rank order is Ribbon's own preference")
    func rankOrder() {
        #expect(RibbonResidueColour.rank(ofAtomNamed: "CA") > RibbonResidueColour.rank(ofAtomNamed: "P"))
        #expect(RibbonResidueColour.rank(ofAtomNamed: "P") > RibbonResidueColour.rank(ofAtomNamed: "C4'"))
        #expect(RibbonResidueColour.rank(ofAtomNamed: "C4'") > RibbonResidueColour.rank(ofAtomNamed: "N"))
        #expect(RibbonResidueColour.rank(ofAtomNamed: "C4*") == RibbonResidueColour.rank(ofAtomNamed: "C4'"),
                "C4* is the same atom under the older naming convention")
    }
}
