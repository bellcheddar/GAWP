import Testing
import Foundation
import simd
@testable import GAWPRender

@Suite("STYLE.md §3 — with N Å carve")
struct CarveTests {

    /// **`with 2 Å carve` did nothing.** §3 calls it *"surface clipped to a
    /// selection's neighbourhood — the most common surface idiom in med-chem
    /// figures"*, and §10 lists it in **v1**. The decoration parsed WITH its
    /// target — `with 2 Å carve around the ligand` round-trips — and the
    /// scene recorded neither the radius nor what to carve around.
    @Test("a triangle outside the radius is dropped")
    func outsideIsDropped() {
        var mesh = InterleavedMesh()
        // Two triangles: one at the origin, one 50 Å away.
        for p in [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0),
                  SIMD3(50, 0, 0), SIMD3(51, 0, 0), SIMD3(50, 1, 0)] {
            mesh.vertices += [p.x, p.y, p.z, 0, 0, 0, 1, 0]
        }
        mesh.indices = [0, 1, 2, 3, 4, 5]
        let carved = SurfaceBuilder.carve(mesh, to: [SIMD3(0, 0, 0)],
                                          within: 5)
        #expect(carved.indices.count == 3, "\(carved.indices.count / 3)")
        #expect(carved.indices.prefix(3) == [0, 1, 2], "the wrong one survived")
    }

    /// **All three vertices must be inside.** Keeping a triangle with one
    /// vertex inside leaves a ragged fringe reaching out of the carved
    /// region, which reads as surface that is there — and the whole point of
    /// carving is to say what is near the ligand.
    @Test("a triangle straddling the edge is dropped")
    func straddlingIsDropped() {
        var mesh = InterleavedMesh()
        for p in [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(20, 0, 0)] {
            mesh.vertices += [p.x, p.y, p.z, 0, 0, 0, 1, 0]
        }
        mesh.indices = [0, 1, 2]
        let carved = SurfaceBuilder.carve(mesh, to: [SIMD3(0, 0, 0)],
                                          within: 5)
        #expect(carved.indices.isEmpty,
                "a triangle with one vertex 20 Å out survived")
    }

    /// Carving drops FACES and leaves the vertex array alone, so a vertex
    /// count reports no change — which is what the first version printed, and
    /// it read as a no-op on a carve that had removed 95% of the surface.
    @Test("vertices are kept, triangles are not")
    func verticesAreKept() {
        var mesh = InterleavedMesh()
        for p in [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0),
                  SIMD3(50, 0, 0), SIMD3(51, 0, 0), SIMD3(50, 1, 0)] {
            mesh.vertices += [p.x, p.y, p.z, 0, 0, 0, 1, 0]
        }
        mesh.indices = [0, 1, 2, 3, 4, 5]
        let carved = SurfaceBuilder.carve(mesh, to: [SIMD3(0, 0, 0)],
                                          within: 5)
        #expect(carved.vertexCount == mesh.vertexCount,
                "\(carved.vertexCount) vs \(mesh.vertexCount)")
        #expect(carved.indices.count < mesh.indices.count)
    }

    /// A zero radius or no points leaves the mesh alone rather than erasing
    /// it: `with 0 Å carve` should not silently produce an empty figure.
    @Test("a degenerate carve is a no-op, not an erasure")
    func degenerateIsNoOp() {
        var mesh = InterleavedMesh()
        for p in [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)] {
            mesh.vertices += [p.x, p.y, p.z, 0, 0, 0, 1, 0]
        }
        mesh.indices = [0, 1, 2]
        #expect(SurfaceBuilder.carve(mesh, to: [], within: 5).indices.count == 3)
        #expect(SurfaceBuilder.carve(mesh, to: [SIMD3(0, 0, 0)],
                                     within: 0).indices.count == 3)
    }
}
