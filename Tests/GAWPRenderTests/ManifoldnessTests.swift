import Testing
import Foundation
import simd
import GAWPData
@testable import GAWPRender

/// **A METRIC THAT CANNOT SEE ITS OWN CASE MEASURES NOTHING.**
///
/// The first version of this measurement welded with a union-find that
/// already had triangle adjacency merged into it, so every triangle's three
/// corners welded to one id, every edge was discarded as degenerate, and it
/// reported `edges=0 boundary=0 seam=0` — a perfect score, for a mesh with
/// 3,226 non-manifold edges in it. The controls below are what would have
/// caught that in the second it was written.
@Suite("the manifoldness metric detects what it is for")
struct ManifoldnessTests {
    /// A closed tetrahedron: four triangles, six edges, two triangles each.
    private func tetrahedron() -> SurfaceMesh {
        var m = SurfaceMesh()
        m.positions = [SIMD3(0, 0, 0), SIMD3(1, 0, 0),
                       SIMD3(0, 1, 0), SIMD3(0, 0, 1)]
        m.normals = m.positions.map { simd_normalize($0 + SIMD3(0.1, 0.1, 0.1)) }
        m.indices = [0, 2, 1,  0, 1, 3,  0, 3, 2,  1, 2, 3]
        return m
    }

    @Test("a closed tetrahedron is closed and manifold")
    func closed() {
        let m = tetrahedron().manifoldness()
        #expect(m.edges == 6, "six edges, measured \(m.edges)")
        #expect(m.boundary == 0, "\(m.boundary) edges have one triangle")
        #expect(m.seam == 0, "\(m.seam) edges have more than two")
        #expect(m.components == 1, "\(m.components) components, not 1")
        #expect(m.isClosedManifold)
    }

    /// **THE POSITIVE CONTROL FOR A SEAM.** A fifth triangle on an edge
    /// that already has two — the exact shape of the defect in a surface.
    @Test("a third triangle on one edge is a seam")
    func seamDetected() {
        var m = tetrahedron()
        m.positions.append(SIMD3(1, 1, 1))
        m.indices.append(contentsOf: [1, 2, 4])
        let r = m.manifoldness()
        #expect(r.seam == 1,
                "a sheet meeting the surface along edge 1–2 was not seen; seam = \(r.seam)")
        #expect(r.isClosedManifold == false)
    }

    /// **AND FOR A BOUNDARY.** One triangle alone has three free edges.
    @Test("a lone triangle is all boundary")
    func boundaryDetected() {
        var m = SurfaceMesh()
        m.positions = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)]
        m.normals = m.positions.map { _ in SIMD3<Float>(0, 0, 1) }
        m.indices = [0, 1, 2]
        let r = m.manifoldness()
        #expect(r.boundary == 3, "\(r.boundary) free edges, not 3")
        #expect(r.components == 1)
    }

    /// **AND IT WELDS.** Two triangles sharing an edge, written with
    /// SEPARATE coincident vertices, as marching cubes emits them. Without
    /// the position weld this reads as two islands with six free edges,
    /// which is what the broken first version effectively believed.
    @Test("coincident vertices are one vertex")
    func welds() {
        var m = SurfaceMesh()
        m.positions = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0),
                       SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0)]
        m.normals = m.positions.map { _ in SIMD3<Float>(0, 0, 1) }
        m.indices = [0, 1, 2,  3, 5, 4]
        let r = m.manifoldness()
        #expect(r.components == 1,
                "the shared edge was not welded: \(r.components) components")
        #expect(r.edges == 5, "\(r.edges) distinct edges, not 5")
        #expect(r.boundary == 4, "\(r.boundary) free edges, not 4")
        #expect(r.seam == 0)
    }
}

/// **THE SURFACE OF A REAL PROTEIN IS A CLOSED SURFACE.**
///
/// Surface Nets emits one quad per lattice edge that crosses the
/// isosurface. GAWP's emitted one per group of four neighbouring cells
/// that each had a vertex, which is not the same thing: four crossed cells
/// sit around a NON-crossing edge wherever the surface folds back near
/// itself, and each of those got a quad bridging two sheets that should
/// never have touched.
///
/// 1CRN carried 3,226 such edges — 7.4% of the mesh — and every one was
/// invisible while the surface was opaque, because the bridges are inside
/// it. The first transparent surface GAWP drew showed them as small dark
/// patches, which is "blotchy" in the word Marc used on 2026-12-12.
@Suite("a built molecular surface is closed")
struct SurfaceManifoldnessTests {
    private func surface(_ name: String) throws -> InterleavedMesh {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/cif/\(name).cif"))
        return SurfaceBuilder.mesh(for: s, atoms: Array(0..<s.atoms.count))
    }

    @Test("1CRN's surface has no free edges and almost no seams")
    func crambin() throws {
        let m = try surface("1crn").manifoldness()
        #expect(m.edges > 20_000, "the mesh is too small to mean anything: \(m.edges) edges")
        #expect(m.boundary == 0,
                "\(m.boundary) edges carry one triangle, so the surface is open")
        // Not zero. 58 remain on 1CRN, where three or more sheets pass
        // through ONE cell and a single vertex cannot separate them —
        // the case manifold dual contouring splits a cell's vertex for,
        // and which this fix does not address. 0.5% is a ceiling well
        // under the 7.4% it replaced and well over the 0.1% measured, so
        // it fails on a regression and does not pass on a near miss.
        let fraction = Double(m.seam) / Double(m.edges)
        #expect(fraction < 0.005,
                "\(m.seam) of \(m.edges) edges carry more than two triangles, which is above the ceiling")
    }

    /// **THE CONTROL THAT THE SURFACE IS STILL THERE.** A fix that emitted
    /// no quads at all would score a perfect manifoldness.
    @Test("and it still has a surface")
    func notEmpty() throws {
        let m = try surface("1crn")
        #expect(m.vertexCount > 10_000, "\(m.vertexCount) vertices")
        #expect(m.triangleCount > 20_000, "\(m.triangleCount) triangles")
    }
}
