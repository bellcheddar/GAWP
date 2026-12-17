import Testing
import Foundation
import Metal
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **THE TRANSPARENCY SPLIT DELETED THE THING IT WAS SPLITTING.**
///
/// `SceneRenderer.build` narrows the ribbon twice: once for the figure,
/// and again under `restrictTo`/`excluding`, which is the transparency
/// split's own narrowing. The first read `inFigure` with a comment saying
/// in so many words that reading `visible` here "would delete the cartoon
/// from the commonest two-layer figure there is — a transparent surface
/// over a ribbon". The second read `visible`.
///
/// Under a surface, `visible` is false for every atom beneath it, so the
/// restricted ribbon kept no residues at all. `show the protein as
/// cartoon` then `show the protein as surface, 50% transparent` on 1CRN
/// produced a blank page carrying a legend and a scale bar — 99.76% of it
/// the ground colour, "0 pixels blended" underneath, and the scene report
/// above it saying 21,136 surface vertices and 361 cartoon samples had
/// been built. Task 2.13 is the thing it broke.
@Suite("a restricted scene keeps the cartoon under a surface")
struct RestrictedCartoonTests {
    private func structure(_ name: String) throws -> Structure {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    private func samples(_ lines: [String], restrict: String?) throws -> Int? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure("1crn")
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var sel: Selection?
        if let restrict {
            guard let object = try Canon.parse("show \(restrict)").object
            else { return nil }
            sel = try SelectionEngine(structure: s).resolve(object)
        }
        let st = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            restrictTo: sel, notify: { _ in })
        return st.ribbonGeometry?.samples.count ?? 0
    }

    private static let figure = ["show the protein as cartoon",
                                 "show the protein as surface, 50% transparent"]

    @Test("the unrestricted scene draws a cartoon")
    func unrestricted() throws {
        guard let n = try samples(Self.figure, restrict: nil) else { return }
        #expect(n > 0, "the control: this figure has a cartoon in it")
    }

    /// **THE TEST THAT WOULD HAVE CAUGHT IT.** `restrictTo` is only ever
    /// passed by the transparency split, so nothing else exercises this
    /// branch — which is why a fix applied four lines above it sat there
    /// for weeks without covering it.
    @Test("and so does the restricted one the split renders")
    func restricted() throws {
        guard let n = try samples(Self.figure, restrict: "the protein")
        else { return }
        #expect(n > 0, "the restricted ribbon kept no residues, so the front layer of the transparency split draws nothing at all")
    }

    /// **THE BRANCH HAS A JOB.** Restricting to part of the chain must
    /// keep part of the ribbon: "always keep everything" would pass the
    /// test above while breaking the narrowing this branch exists for.
    ///
    /// The first version of this asked for `chain Z`, which 1CRN does not
    /// have — and that throws rather than resolving to nothing, so the
    /// control tested the thrower, not the narrowing.
    @Test("restricting to ten residues keeps part of the ribbon")
    func narrows() throws {
        guard let all = try samples(Self.figure, restrict: "the protein"),
              let few = try samples(Self.figure,
                                    restrict: "residues 1 to 10")
        else { return }
        #expect(few > 0, "ten residues are still a ribbon: \(few)")
        #expect(few < all, "\(few) against \(all) for the whole protein")
    }
}
