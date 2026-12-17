// **A SURFACE'S NORMALS POINT OUT OF IT.**
//
// Its triangles, it turns out, do not agree about which way they wind:
// measured on 2026-12-14, half of them disagree with their own vertex
// normals on both 1UBQ and 1CRN, and making `MarchingCubes`' two winding
// branches identical does not change that — so the circulation around a
// lattice edge is not the same rotational direction for all three axes.
//
// Nothing in the renderer back-face culls, so nothing depended on the
// winding — until tier C started using the facet to tell a silhouette
// from the back of a sheet, and got it wrong on half the surface. That
// code now orients the facet against the shading normal first, which is
// why THIS is the test: the normals are what everything actually relies
// on, and they are the thing that has to be right.

import Testing
import Foundation
import simd
import GAWPData
@testable import GAWPRender

@Suite("a molecular surface's normals are consistently signed")
struct SurfaceNormalsTests {

    private func mesh(_ name: String) throws -> InterleavedMesh {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
        return SurfaceBuilder.mesh(for: s, atoms: Array(0..<s.atoms.count))
    }

    /// **NEIGHBOURS ON A SMOOTH SURFACE FACE THE SAME WAY.**
    ///
    /// No assumption about molecules in this one: the three vertices of a
    /// triangle are within half an angstrom of each other on a surface
    /// sampled at 0.5 A, so their normals cannot legitimately point into
    /// opposite half-spaces. If they do, the normals carry no consistent
    /// sign and whatever reads them is reading a coin toss.
    @Test("a triangle's three normals agree with each other",
          arguments: ["1crn", "1ubq"])
    func normalsAgreeWithinATriangle(_ name: String) throws {
        let m = try mesh(name)
        let v = m.vertices, idx = m.indices
        func n(_ i: Int) -> SIMD3<Float> {
            SIMD3(v[i * 8 + 3], v[i * 8 + 4], v[i * 8 + 5])
        }
        var split = 0, total = 0
        for t in stride(from: 0, to: idx.count, by: 3) {
            let a = n(Int(idx[t])), b = n(Int(idx[t + 1]))
            let c = n(Int(idx[t + 2]))
            guard simd_length(a) > 1e-6, simd_length(b) > 1e-6,
                  simd_length(c) > 1e-6 else { continue }
            total += 1
            if simd_dot(a, b) < 0 || simd_dot(a, c) < 0 { split += 1 }
        }
        #expect(total > 10_000, "\(name) has \(total) triangles")
        // **NOT ZERO, AND MEASURED BEFORE IT WAS BELIEVED.** 169 of
        // 1CRN's 27,956 and 570 of 1UBQ's 55,384 — about one in a
        // hundred. An orientation pass that flips any vertex disagreeing
        // with its neighbours was written to remove them and flipped
        // exactly ONE vertex in all of 1UBQ, which is how these were
        // shown to be sharp geometry rather than sign errors: where a
        // probe rolls into a crease between two atoms the surface really
        // does turn through more than a right angle inside one triangle.
        //
        // The bound is what matters — a real sign fault would put this in
        // the tens of per cent, which is what was feared when the figure
        // showed dark chevrons under `ambient only`.
        let share = Double(split) / Double(total)
        #expect(share < 0.02,
                "\(name): \(split) of \(total) triangles have vertex normals pointing into opposite half-spaces")
    }
}
