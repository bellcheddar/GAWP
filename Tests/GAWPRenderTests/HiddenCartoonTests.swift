import Testing
import Metal
import GAWPGrammar
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **`hide` DID NOTHING TO A CARTOON, AND THAT INCLUDED `hide everything`.**
///
/// The ribbon was narrowed to a residue set only under the transparency
/// split's own `restrictTo`/`excluding`; a plain `hide` set atom visibility
/// and the ribbon never read it. Measured on the Drew–Dickerson duplex:
/// `hide residues from 5 to 24` reported *"→ 407 atoms"* and the figure still
/// drew 178 samples and all 24 bases, and `hide everything` reported
/// *"→ 566 atoms"* and drew the whole duplex.
///
/// A `hide` that silently does nothing is the statement this renderer already
/// says is worst to drop — *"a failed `hide` leaves the figure showing exactly
/// what the user asked to remove, and there is nothing in the image to
/// notice"* — and this one was not even failing. It reported the right count
/// and then had no effect on the only thing in the picture.
@Suite("A hidden residue is hidden in the cartoon too")
struct HiddenCartoonTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Returns the built ribbon's sample and base counts, through the path a
    /// script takes — not `RibbonBuilder.build`, which is the function this
    /// defect proved can be perfectly correct while nothing restricts it.
    static func ribbon(_ script: [String], _ name: String) throws
        -> (samples: Int, bases: Int)? {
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
        guard let geo = built.ribbonGeometry else { return (0, 0) }
        return (geo.samples.count, geo.baseCount)
    }

    @Test("hiding residues removes them from the ribbon and its bases")
    func hidingResiduesNarrowsTheRibbon() throws {
        guard let whole = try Self.ribbon([
            "show the nucleic acid as cartoon",
        ], "1bna.cif") else { return }
        guard let part = try Self.ribbon([
            "show the nucleic acid as cartoon",
            "hide residues from 5 to 24",
        ], "1bna.cif") else { return }
        let why = "whole \(whole.samples) samples / \(whole.bases) bases, "
            + "after hiding 20 residues \(part.samples) / \(part.bases)"
        #expect(whole.bases == 24, "\(why)")
        #expect(part.bases < whole.bases, "\(why)")
        #expect(part.samples < whole.samples, "\(why)")
    }

    @Test("hide everything leaves no cartoon at all")
    func hideEverythingEmptiesTheFigure() throws {
        guard let after = try Self.ribbon([
            "show the nucleic acid as cartoon",
            "hide everything",
        ], "1bna.cif") else { return }
        let why = "\(after.samples) samples and \(after.bases) bases survived"
        #expect(after.samples == 0, "\(why)")
        #expect(after.bases == 0, "\(why)")
    }

    /// **AND THE COMMONEST TWO-LAYER FIGURE KEEPS ITS CARTOON.**
    ///
    /// Stated separately because the easy way to pass the two tests above is
    /// to read `visible`, which by that point in the build means "draw an
    /// atom impostor" — and the surface pass has already cleared it for every
    /// atom underneath a surface. That would delete the ribbon from a
    /// transparent-surface-over-cartoon figure, which is the idiom task 2.13
    /// exists to support. The snapshot taken after the hides and before any
    /// style pass is the only array that means "in the picture".
    @Test("a surface over a cartoon does not hide the cartoon")
    func surfaceKeepsItsCartoon() throws {
        guard let both = try Self.ribbon([
            "hide water",
            "show the protein as cartoon",
            "show the protein as surface",
        ], "1ubq.cif") else { return }
        #expect(both.samples > 500,
                "the surface deleted the cartoon: \(both.samples) samples")
    }
}
