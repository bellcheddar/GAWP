import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

@Suite("§4 rule ② — a chain legend describes the chains that exist")
struct ChainLegendTests {

    /// **The legend claimed twelve chains in a two-chain structure.**
    ///
    /// `Ramps.categorical` holds twelve fixed stops, and the categorical
    /// legend enumerated all twelve, labelled "1"…"12". On 1ATP — chains E
    /// and I — the figure carried a legend inventing ten chains and renaming
    /// the other two.
    ///
    /// The colouring itself was right. It reported *"by chain → 2 distinct
    /// over 2934 atoms"* on the line directly above the legend that said 12.
    ///
    /// A legend is the one part of a figure a reader trusts without checking,
    /// which is why §4 rule ② required one at all. One that is wrong is worse
    /// than none.
    @Test("the legend lists the real chains, by their real names")
    func legendMatchesTheData() throws {
        let s = try ChainLegendTests.structure("1atp")
        let legend = ColourScheme.chainLegend(s)
        #expect(legend.entries.count == 2, "\(legend.entries.count) entries")
        let labels = legend.entries.map(\.label).sorted()
        #expect(labels == ["E", "I"], "\(labels)")
    }

    /// The legend's colours are the figure's colours **by construction**: the
    /// same walk, the same `chainHue`, the same palette indexing. Off by one
    /// in the palette lookup would give a legend whose swatches are each one
    /// hue from the figure's — which looks right and is wrong.
    @Test("legend swatches match what byChain assigns")
    func swatchesMatchTheFigure() throws {
        let s = try ChainLegendTests.structure("1atp")
        let perAtom = try #require(
            ColourScheme.indices(for: "chain", in: s, range: nil))
        let legend = ColourScheme.chainLegend(s)
        for entry in legend.entries {
            // Find an atom of this chain and check its palette slot maps to
            // the swatch the legend shows.
            var found = false
            for i in 0..<s.atomCount {
                let r = Int(s.atoms.residueIndex[i])
                guard r >= 0, r < s.residues.count else { continue }
                let c = s.residues[r].chainIndex
                guard c >= 0, c < s.chains.count,
                      s.chains[c].authAsymID == entry.label else { continue }
                let slot = Int(perAtom[i])
                let expected = slot >= 1 && slot <= Palette.all.count
                    ? Palette.all[slot - 1].colour
                    : Palette.grey(percent: 80)
                #expect(expected == entry.colour,
                        "chain \(entry.label): swatch differs from the figure")
                found = true
                break
            }
            #expect(found, "chain \(entry.label) is in the legend, not the data")
        }
    }

    /// **The wheel wraps at twelve, and the legend says so.**
    ///
    /// The SARS-CoV-2 spike has 18 author chains, so six pairs share a hue. A
    /// legend listing eighteen entries where six pairs look identical is not
    /// interpretable, and a reader would reasonably conclude the figure was
    /// mislabelled rather than that the palette ran out.
    @Test("a wrapped palette is declared, not hidden")
    func wrapIsDeclared() throws {
        let s = try ChainLegendTests.structure("6vxx")
        let legend = ColourScheme.chainLegend(s)
        #expect(legend.entries.count == 18, "\(legend.entries.count)")
        let note = legend.note ?? ""
        #expect(note.contains("wraps at 12"), "\(note)")
        #expect(note.contains("18 chains"), "\(note)")
    }

    /// One chain gets no legend worth drawing: a single swatch explains
    /// nothing, and §4's point is interpretation, not decoration.
    @Test("a single chain says so")
    func singleChainIsNoted() throws {
        let s = try ChainLegendTests.structure("1ubq")
        let legend = ColourScheme.chainLegend(s)
        #expect(legend.entries.count == 1, "\(legend.entries.count)")
        #expect(legend.note == "one chain", "\(legend.note ?? "nil")")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}
