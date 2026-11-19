import Testing
import Foundation
@testable import GAWPRender

@Suite("STYLE.md §3 — with outlines")
struct OutlineTests {

    /// **`with outlines` did nothing.** §3 calls it *"cel-shaded edges;
    /// enormously popular for figures, currently needs `ray_trace_mode` plus
    /// guesswork"*, and §10 lists it in **v1**. It parsed, round-tripped, and
    /// the figure was pixel-identical.
    ///
    /// Done as a POST-PASS over the depth buffer, not a shader change: the
    /// frame already carries depth, so an edge is a depth discontinuity. A
    /// ribbon writes no atom IDs, so an ID-based detector would outline
    /// spheres and miss cartoons entirely.
    @Test("an edge is drawn where depth steps")
    func edgeAtDepthStep() {
        let w = 8, h = 3
        var colour = [UInt8](repeating: 200, count: w * h * 4)
        // A step down the middle: near on the left, far on the right.
        var depth = [Float](repeating: 0.5, count: w * h)
        for y in 0..<h { for x in 4..<w { depth[y * w + x] = 0.9 } }
        let drawn = OutlinePass.apply(to: &colour, depth: depth,
                                      width: w, height: h)
        #expect(drawn > 0, "no edge found at a 0.4 depth step")
        // The pixel just left of the step is inked.
        let i = (1 * w + 3) * 4
        #expect(colour[i] == 40, "\(colour[i])")
    }

    /// **The background is not outlined.** The far plane has no silhouette of
    /// its own, and outlining it would frame the image.
    @Test("empty space gets no edges")
    func emptySpaceIsClean() {
        let w = 6, h = 3
        var colour = [UInt8](repeating: 255, count: w * h * 4)
        let depth = [Float](repeating: 1, count: w * h)
        let drawn = OutlinePass.apply(to: &colour, depth: depth,
                                      width: w, height: h)
        #expect(drawn == 0, "\(drawn) edges in an empty frame")
        #expect(colour.allSatisfy { $0 == 255 }, "the background was inked")
    }

    /// **Read from a copy of the depth**, so an edge drawn at one pixel
    /// cannot seed an edge at the next — otherwise outlines thicken along
    /// whichever direction the loop happens to run, which is a bug that only
    /// shows as an asymmetry nobody can explain.
    @Test("outlines do not thicken along the scan")
    func noScanDirectionBias() {
        let w = 9, h = 9
        var colour = [UInt8](repeating: 200, count: w * h * 4)
        var depth = [Float](repeating: 0.5, count: w * h)
        // A single far column and a single far row: the edge each produces
        // must be the same thickness.
        for y in 0..<h { depth[y * w + 5] = 0.9 }
        for x in 0..<w { depth[5 * w + x] = 0.9 }
        _ = OutlinePass.apply(to: &colour, depth: depth, width: w, height: h)
        func inked(_ x: Int, _ y: Int) -> Bool { colour[(y * w + x) * 4] == 40 }
        // Symmetric: the pixel before the far column and before the far row.
        #expect(inked(4, 2) == inked(2, 4),
                "the edge differs by scan direction")
    }

    /// A gentle gradient is not an edge: a curved surface steps in depth
    /// everywhere, and outlining all of it would ink the whole molecule.
    @Test("a smooth gradient is not an edge")
    func gradientIsNotAnEdge() {
        let w = 20, h = 3
        var colour = [UInt8](repeating: 200, count: w * h * 4)
        var depth = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w { depth[y * w + x] = 0.4 + Float(x) * 0.0002 }
        }
        let drawn = OutlinePass.apply(to: &colour, depth: depth,
                                      width: w, height: h)
        #expect(drawn == 0, "\(drawn) edges on a smooth gradient")
    }
}
