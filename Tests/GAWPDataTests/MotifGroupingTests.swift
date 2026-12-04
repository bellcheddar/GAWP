import Testing
import Foundation
@testable import GAWPData

/// **WHICH MOTIF A LABELLED POSITION BELONGS TO.**
///
/// Marc, 2026-12-03: *"a kinase should be loaded and coloured using KLIFS
/// motifs by default, each motif in a different colour"*.
///
/// KLIFS answers per POSITION — `I.1`, `g.l.4`, `αC.11`, `DFG.81` — and the
/// motif is the part before the final number. Getting that wrong does not
/// crash: it silently produces eighty-five one-residue motifs and
/// eighty-five colours, which looks like a feature.
@Suite("grouping labelled positions into motifs")
struct MotifGroupingTests {

    /// **THE LAST DOT, NOT THE FIRST.** `g.l.4` has two, and splitting on
    /// the first gives `g` — putting the glycine-rich loop in a group of
    /// its own initial and leaving `l.4` as a motif nobody has heard of.
    @Test("a position's motif is everything before its number")
    func motifs() {
        #expect(MotifGrouping.motif(ofKlifsLabel: "I.1") == "I")
        #expect(MotifGrouping.motif(ofKlifsLabel: "g.l.4") == "g.l")
        #expect(MotifGrouping.motif(ofKlifsLabel: "αC.11") == "αC")
        #expect(MotifGrouping.motif(ofKlifsLabel: "DFG.81") == "DFG")
        #expect(MotifGrouping.motif(ofKlifsLabel: "hinge.46") == "hinge")
        #expect(MotifGrouping.motif(ofKlifsLabel: "b.l.37") == "b.l")
    }

    /// A label with no trailing number is its own motif rather than being
    /// cut at a dot that means something else.
    @Test("a label with no number survives whole")
    func noNumber() {
        #expect(MotifGrouping.motif(ofKlifsLabel: "DFG") == "DFG")
        #expect(MotifGrouping.motif(ofKlifsLabel: "g.l") == "g.l")
        #expect(MotifGrouping.motif(ofKlifsLabel: "") == nil)
        #expect(MotifGrouping.motif(ofKlifsLabel: "   ") == nil)
    }

    /// **A LEGEND EXISTS FOR THE READER WHO DOES NOT ALREADY KNOW.**
    /// `g.l` is the glycine-rich loop to a kinase person and nothing to
    /// anybody else.
    @Test("short motif names are expanded for the legend")
    func readable() {
        #expect(MotifGrouping.readable("g.l") == "glycine-rich loop")
        #expect(MotifGrouping.readable("αC") == "αC helix")
        #expect(MotifGrouping.readable("DFG") == "DFG motif")
        #expect(MotifGrouping.readable("I") == "β1")
        // Anything unrecognised passes through rather than vanishing.
        #expect(MotifGrouping.readable("xyz") == "xyz")
    }

    /// **KLIFS ANSWERS IN AUTHOR NUMBERING ALREADY**, which the table at
    /// the top of `DomainAnnotations` states and which this project has
    /// mapped twice before. The only lookup is author number to index.
    @Test("positions map onto this model's residues by author number")
    func mapping() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try StructureFile.read(contentsOf: url)
        // Three real 1ATP positions: the catalytic lysine, the DFG
        // aspartate, and a glycine-rich loop residue.
        let positions = [
            KlifsPosition(label: "III.17", residue: 72),
            KlifsPosition(label: "DFG.81", residue: 184),
            KlifsPosition(label: "g.l.4", residue: 52),
        ]
        let map = MotifGrouping.map(klifs: positions, in: s, chain: "E")
        #expect(map.count == 3, "mapped \(map.count) of 3 positions")
        // And each landed on the residue with that author number.
        for (index, motif) in map {
            let r = s.residues[index]
            switch r.authSeqID {
            case 72:
                #expect(motif == "β3", "residue 72 is in \(motif)")
            case 184:
                #expect(motif == "DFG motif", "residue 184 is in \(motif)")
            case 52:
                #expect(motif == "glycine-rich loop",
                        "residue 52 is in \(motif)")
            default:
                Issue.record("a position landed on residue \(r.authSeqID ?? -1)")
            }
        }
    }

    /// A position KLIFS records as absent from the model has no residue,
    /// and inventing one would put a motif colour on the wrong amino acid.
    @Test("a position with no residue is skipped")
    func absentPositions() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try StructureFile.read(contentsOf: url)
        let map = MotifGrouping.map(
            klifs: [KlifsPosition(label: "DFG.81", residue: nil)],
            in: s, chain: "E")
        #expect(map.isEmpty, "a position with no residue was placed anyway")
    }
}
