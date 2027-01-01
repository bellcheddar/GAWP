import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// `compute the volume of …` counts cells; the surface GAWP DRAWS is a
/// mesh made another way (a sparse distance field, marching cubes). If
/// both describe the same surface, what the mesh encloses is what the
/// cells count — and neither was written from the other.
@Suite("the volume computed is the volume of the surface drawn")
struct SurfaceVolumeAgreesWithMeshTests {
    private func structure(_ name: String) throws -> Structure {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: url.appendingPathComponent(
                "fixtures/\(fixtureSubdirectory(name))/\(name)"))
    }

    /// The divergence theorem: a closed mesh encloses a sixth of the sum
    /// of v0 · (v1 × v2) over its triangles, each taken with its face
    /// pointing outwards.
    ///
    /// **OUTWARDS IS READ FROM THE NORMAL, NOT THE WINDING.** The first
    /// version of this trusted the order of each triangle's corners and
    /// got 1,456 Å³ for a surface the cells put at 4,818: the mesher
    /// does not wind its triangles consistently (nothing draws with
    /// back-face culling, so nothing had asked): 9,552 of crambin's
    /// 27,956 faces were the other way round and cancelled the rest. The vertex normals ARE consistently signed —
    /// `a molecular surface's normals are consistently signed` holds
    /// that — so each face is turned to agree with its first corner's.
    private func enclosed(_ m: InterleavedMesh) -> (volume: Double, flipped: Int) {
        let n = InterleavedMesh.floatsPerVertex
        func at(_ i: UInt32, _ o: Int) -> SIMD3<Double> {
            let k = Int(i) * n + o
            return SIMD3(Double(m.vertices[k]), Double(m.vertices[k + 1]),
                         Double(m.vertices[k + 2]))
        }
        var six = 0.0
        var flipped = 0
        var t = 0
        while t + 2 < m.indices.count {
            let (a, b, c) = (at(m.indices[t], 0), at(m.indices[t + 1], 0),
                             at(m.indices[t + 2], 0))
            let face = simd_cross(b - a, c - a)
            let outwards = simd_dot(face, at(m.indices[t], 4)) >= 0
            let term = simd_dot(a, simd_cross(b, c))
            six += outwards ? term : -term
            if !outwards { flipped += 1 }
            t += 3
        }
        return (abs(six) / 6, flipped)
    }

    @Test("crambin: the cells and the mesh agree to a twentieth")
    func crambin() throws {
        let s = try structure("1crn.cif")
        let atoms = Array(0..<s.atomCount)
        let mesh = SurfaceBuilder.mesh(for: s, atoms: atoms)
        let (drawn, flipped) = enclosed(mesh)
        // Measured on 2027-01-01: 4,916 Å³ drawn, 4,818 counted.
        #expect(flipped > 0 && flipped < mesh.indices.count / 3,
                "\(flipped) of \(mesh.indices.count / 3) faces turned")
        let counted = try #require(
            MolecularVolume.compute(s, atoms: atoms, spacing: 0.5)).excluded
        #expect(mesh.indices.count > 30_000,
                "the mesh is too small to mean anything: \(mesh.indices.count)")
        #expect(abs(drawn - counted) / counted < 0.05,
                "the mesh encloses \(drawn) Å³ and the cells count \(counted)")
    }
}
