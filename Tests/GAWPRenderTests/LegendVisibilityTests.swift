import Testing
import Metal
import GAWPGrammar
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// A LEGEND DESCRIBES VISIBLE COLOUR, OR IT IS FALSE.
///
/// The default `colour the protein by chain` sets a chain legend. A later
/// `colour the ligand by element` has no legend of its own, so the chain one
/// survived — and on a figure that then hid the protein, the key read
/// "chain E, chain I" over a picture containing neither.
///
/// Measured on 1ATP: 31 element-coloured ligand atoms under a two-entry chain
/// key. **A figure whose legend names colours that appear nowhere in it is
/// worse than one with no legend**, because the reader has no way to tell and
/// the key looks authoritative. §4's rule ② exists to make a property-coloured
/// figure interpretable; a key to invisible colours does the opposite.
@Suite("A legend describes what can be seen")
struct LegendVisibilityTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func legendTitle(_ script: [String],
                            _ name: String) throws -> String? {
        let s = try structure(name)
        var scene = SceneState()
        for line in script {
            guard let parsed = try? Canon.parse(line) else {
                Issue.record("could not parse \(line)")
                return nil
            }
            _ = scene.apply(parsed)
        }
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let built = try SceneRenderer.build(
            scene: scene, structure: s, device: device,
            surfaces: .mesh, selfName: nil, peers: nil, notify: { _ in })
        return built.legend?.title
    }

    /// Hiding everything a legend speaks for removes the legend.
    @Test("a legend whose atoms are all hidden is not drawn")
    func hiddenMeansNoLegend() throws {
        let title = try Self.legendTitle([
            "colour the protein by chain",
            "hide the protein",
            "show the ligand as sticks",
        ], "1atp.cif")
        let why = "the figure shows no chains, key: " + (title ?? "none")
        #expect(title == nil, "\(why)")
    }

    /// AND A LEGEND FOR VISIBLE COLOUR IS KEPT.
    ///
    /// Stated separately because the easy way to pass the test above is to
    /// stop emitting legends, which would break §4's rule ② outright — a
    /// property-coloured figure without a key is uninterpretable.
    @Test("a legend for visible colour is still drawn")
    func visibleKeepsLegend() throws {
        let title = try Self.legendTitle([
            "colour the protein by chain",
            "show the protein as cartoon",
        ], "1hho.cif")
        #expect(title != nil, "a chain-coloured figure lost its key")
    }

    /// **SEVERAL FLAT COLOURS CAN REPAINT A LEGEND'S ATOMS BETWEEN THEM**,
    /// 2026-12-31. The rule asked for one statement covering them all, so
    /// a chain legend stood over a figure coloured red and blue by hand.
    @Test("two flat colours that cover a legend's atoms take it away")
    func twoFlatsBetweenThem() throws {
        let title = try Self.legendTitle([
            "colour the protein by chain",
            "colour chain E in deep red",
            "colour chain I in blue",
        ], "1atp.cif")
        #expect(title == nil, "the key is still: \(title ?? "none")")
    }

    @Test("one of the two leaves the other chain its colour, and the key")
    func oneFlatLeavesTheRest() throws {
        let title = try Self.legendTitle([
            "colour the protein by chain",
            "colour chain E in deep red",
        ], "1atp.cif")
        #expect(title != nil, "chain I is still coloured by chain")
    }

    @Test("a scale applied after them puts the key back")
    func rampAfterFlats() throws {
        let title = try Self.legendTitle([
            "colour chain E in deep red",
            "colour chain I in blue",
            "colour the protein by chain",
        ], "1atp.cif")
        #expect(title != nil)
    }

    @Test("and one flat colour over all of them still does, as it did")
    func oneFlatOverAll() throws {
        let title = try Self.legendTitle([
            "colour the protein by chain",
            "colour the protein in grey",
        ], "1atp.cif")
        #expect(title == nil, "the key is still: \(title ?? "none")")
    }
}
