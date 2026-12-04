import Testing
import Foundation
@testable import GAWPStyle
import GAWPData

/// **THE MOTIFS BUTTON, AND THE KEY THAT LISTS EVERY MOTIF.**
///
/// Marc, 2026-12-04: *"add a 'Motifs' button to the left of the
/// 'Chemistry' button which loads this view and color"*, and *"all eleven
/// should be visible at all times"*.
@Suite("the ruler's Motifs button and the complete key")
struct MotifRulerTests {

    /// **TO THE LEFT OF CHEMISTRY**, which is `allCases` order, because
    /// that is what draws the row.
    @Test("Motifs is the first button")
    func motifIsFirst() {
        let order = SequenceColouring.allCases
        #expect(order.first == .motif,
                "the row starts with \(String(describing: order.first))")
        guard let m = order.firstIndex(of: .motif),
              let c = order.firstIndex(of: .chemistry) else {
            Issue.record("a mode is missing from the row")
            return
        }
        #expect(m < c, "Motifs is not to the left of Chemistry")
    }

    /// It says what it is, and it puts the FIGURE in the same scheme —
    /// which is what "loads this view and color" asks for.
    @Test("Motifs colours the structure, not only the row")
    func motifColoursTheStructure() {
        #expect(SequenceColouring.motif.label == "Motifs")
        #expect(SequenceColouring.motif.structureStatement
                == "colour the protein by motif",
                "the button does not colour the figure")
    }

    /// **ONE TABLE.** The ruler, the legend and the figure must agree
    /// about what colour a motif is. They each used to work it out, and
    /// a rule written three times is a rule that gets repaired once —
    /// the secondary-structure palettes drifted exactly this way the day
    /// before.
    @Test("the ruler's colours are the figure's colours")
    func oneTable() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        var s = try StructureFile.read(contentsOf: url)
        // A handful of real KLIFS positions, through the same mapping the
        // app uses.
        s.motifs = MotifGrouping.map(
            klifs: [KlifsPosition(label: "I.1", residue: 47),
                    KlifsPosition(label: "g.l.4", residue: 50),
                    KlifsPosition(label: "αC.28", residue: 84),
                    KlifsPosition(label: "DFG.81", residue: 184)],
            in: s, chain: "E")
        s.motifSource = "KLIFS"

        let order = ColourScheme.motifOrder(s)
        let colours = ColourScheme.motifColours(s)
        #expect(!order.isEmpty, "no motifs were ordered")
        #expect(colours.count == order.count,
                "\(colours.count) colours for \(order.count) motifs")

        let legend = try #require(ColourScheme.motifLegend(s))
        #expect(legend.entries.count == order.count,
                "the key lists \(legend.entries.count) of \(order.count)")
        for entry in legend.entries {
            let fromTable = try #require(colours[entry.label],
                                         "\(entry.label) has no colour")
            #expect(entry.colour == fromTable,
                    "the key and the table disagree about \(entry.label)")
        }
    }

    /// **EVERY ENTRY, ALWAYS.** The viewport key showed eight and wrote
    /// "+11 more — export to see them all", which is eleven colours on
    /// the figure that nothing on screen could name.
    @Test("the viewport key does not truncate")
    func keyIsComplete() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift"),
            encoding: .utf8)
        // **THE CODE, NOT THE PROSE.** The first version of this looked
        // for the sentence "more — export to see them all" and failed on
        // the comment that explains why it is gone. A source check that
        // cannot tell a comment from a statement will be satisfied by
        // deleting the explanation, which is the wrong incentive.
        #expect(!src.contains("let hidden = legend.entries.count"),
                "the viewport key still counts entries it will not draw")
        #expect(!src.contains("maximumEntries"),
                "the viewport key still caps how many entries it lists")
        #expect(src.contains("rowsPerColumn"),
                "the key is not flowed into columns, so a long one will run off the viewport")
    }
}
