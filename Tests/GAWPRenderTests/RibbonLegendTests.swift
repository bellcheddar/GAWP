import Testing
import Foundation
import Metal
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **THE LEGEND MUST ACCOUNT FOR THE RIBBON, NOT ONLY THE ATOMS.**
///
/// On 2026-12-17 a cartoon of 1ATP drew blue β-strand arrows under a legend
/// that listed chains E and I, and every guard in the project passed. It
/// took six rendered figures and three wrong diagnoses to find, because
/// nothing measured the thing that was wrong.
///
/// The reason is structural rather than bad luck. `ChainLegendTests`
/// compares the legend's swatches against `ColourScheme.indices(for:)` —
/// the per-ATOM array. The ribbon does not read that array directly: it
/// carries its own per-RESIDUE table, one guide atom per residue, and so a
/// ribbon can be painted a colour that appears in no legend entry while
/// every atom-level guard agrees the figure is correct.
///
/// This asserts the relationship that was missing: **every slot the ribbon
/// is drawn in is a slot the legend explains.** It is the atom-level
/// honesty rule of §4 rule ②, applied to the geometry that rule forgot.
@Suite("§4 rule ② — the legend accounts for the ribbon's own colours")
struct RibbonLegendTests {

    private static func state(_ id: String, _ lines: [String]) throws
        -> SceneGPUState {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(id).cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        return try SceneRenderer.build(scene: scene, structure: s,
                                       device: device, surfaces: .mesh,
                                       notify: { _ in })
    }

    /// The colour a palette slot actually paints, by the same rule the
    /// figure and `ChainLegendTests` both use.
    private static func colour(ofSlot slot: Int) -> Colour {
        slot >= 1 && slot <= Palette.all.count
            ? Palette.all[slot - 1].colour
            : Palette.grey(percent: 80)
    }

    /// **THE FIGURE THAT BROKE, EXACTLY AS IT BROKE.**
    ///
    /// `show … as sticks` element-colours its own selection, and before the
    /// fix the ribbon took each residue's colour from its FIRST atom — the
    /// backbone nitrogen, which element colouring paints CPK blue. The
    /// legend said chains E and I; the ribbon was blue.
    @Test("a stick selection cannot repaint the ribbon out of the legend")
    func theRibbonStaysInsideItsLegend() throws {
        let st = try Self.state("1atp", [
            "load 1atp",
            "show the protein as cartoon",
            "colour the protein by chain",
            "show residues within 5 Å of the ligand as sticks",
        ])
        let legend = try #require(st.legend,
                                  "a figure coloured by chain carries a legend")
        let geometry = try #require(st.ribbonGeometry,
                                    "no ribbon was built: this asserted NOTHING")

        // **ONLY THE RESIDUES THAT ARE ACTUALLY DRAWN AS RIBBON.**
        //
        // `ribbonResidueColours` is sized by the structure's whole residue
        // count, so it holds an entry for every ion, water and ligand too —
        // residues no ribbon geometry ever reads. The first version of this
        // guard measured the raw array and reported 1ATP's two manganese
        // ions as a legend fault, which is a check measuring something the
        // figure does not draw. `RibbonSample.residueIndex` is the drawn
        // set, so that is what is asked about.
        let drawn = Set(geometry.samples.map { Int($0.residueIndex) })
        try #require(!drawn.isEmpty,
                     "no residue is drawn as ribbon: this asserted NOTHING")
        let explained = Set(legend.entries.map(\.colour))
        var unexplained: [Int: Int] = [:]
        for r in drawn {
            guard r >= 0, r < st.ribbonResidueColours.count else { continue }
            let slot = Int(st.ribbonResidueColours[r])
            guard slot != 0 else { continue }
            if !explained.contains(Self.colour(ofSlot: slot)) {
                unexplained[slot, default: 0] += 1
            }
        }
        let names = legend.entries.map(\.label)
        #expect(unexplained.isEmpty,
                "the ribbon is drawn in \(unexplained.count) slot(s) the legend never names — residue counts by slot \(unexplained), legend entries \(names)")
    }

    /// THE EXTRACTOR MUST FIND SOMETHING. Without this, a build that drew no
    /// ribbon at all, or a legend that vanished, would turn the check above
    /// green by having nothing to compare — the vacuous pass this project
    /// has removed twice.
    @Test("the check has a ribbon and a legend to compare")
    func thereIsSomethingToMeasure() throws {
        let st = try Self.state("1atp", [
            "load 1atp",
            "show the protein as cartoon",
            "colour the protein by chain",
        ])
        #expect(st.ribbonResidueColours.contains { $0 != 0 },
                "every ribbon residue is slot 0, so no colour is under test")
        let legend = try #require(st.legend)
        #expect(legend.entries.count == 2,
                "1ATP has chains E and I: \(legend.entries.map(\.label))")
        // And the two chains really are drawn in two different slots, so the
        // check above would notice one of them being overwritten.
        let slots = Set(st.ribbonResidueColours.filter { $0 != 0 })
        #expect(slots.count == 2, "the ribbon uses \(slots.count) slot(s)")
    }
}

