import Testing
import Foundation
import simd
@testable import GAWPRender

@Suite("Marching cubes · export only · RENDERER.md §3")
struct MarchingCubesTests {

    /// One atom, meshed. Small enough to reason about exactly.
    static func sphereField(radius: Float = 1.7, probe: Float = 1.4,
                            voxel: Float = 0.4) -> SparseSDF {
        var sdf = SparseSDF(voxelSize: voxel)
        let pos = [SIMD3<Float>(0, 0, 0)]
        sdf.allocate(forAtoms: pos, radii: [radius], probeRadius: probe)
        for k in sdf.dirtyBricks {
            sdf.compute(k, positions: pos, radii: [radius], probeRadius: probe)
        }
        return sdf
    }

    @Test("a sphere meshes into a closed-ish surface of sane size")
    func meshesASphere() {
        let sdf = Self.sphereField()
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        #expect(!mesh.isEmpty, "no geometry emitted")
        #expect(mesh.triangleCount > 100, "only \(mesh.triangleCount) triangles")
        // Every index addresses a real vertex.
        for i in mesh.indices {
            #expect(Int(i) < mesh.positions.count, "index \(i) out of range")
        }
        #expect(mesh.normals.count == mesh.positions.count)
    }

    /// The vertices must lie ON the surface, or the exported figure is not the
    /// surface the user saw raymarched.
    @Test("vertices sit on the isosurface")
    func verticesAreOnTheSurface() {
        let sdf = Self.sphereField()
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        let expected: Float = 1.7 + 1.4          // probe-expanded radius
        var worst: Float = 0
        for p in mesh.positions {
            worst = max(worst, abs(simd_length(p) - expected))
        }
        // Within about a voxel: Surface Nets places a vertex at the average of
        // its cell's edge crossings, which is accurate to the cell size.
        #expect(worst < 0.6, "worst vertex off the sphere by \(worst) Å")
    }

    /// Normals point outward, or the figure shades inside out.
    @Test("normals point away from the surface interior")
    func normalsPointOutward() {
        let sdf = Self.sphereField()
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        var agreeing = 0
        for (p, n) in zip(mesh.positions, mesh.normals) {
            // For a sphere centred at the origin, outward is the position.
            if simd_dot(simd_normalize(p), n) > 0.5 { agreeing += 1 }
        }
        let share = Double(agreeing) / Double(max(mesh.positions.count, 1))
        #expect(share > 0.9, "only \(share) of normals point outward")
    }

    /// §3's carve is a shader uniform for the raymarcher, but an exported mesh
    /// has no shader — so it must be baked into the geometry here or the
    /// exported figure would silently lose it.
    @Test("carve changes the exported geometry")
    func carveIsBakedIn() {
        let sdf = Self.sphereField()
        let plain = MarchingCubes.mesh(sdf, MeshRequest())
        let carved = MarchingCubes.mesh(
            sdf, MeshRequest(isoLevel: 0, carveDistance: 1.0))
        #expect(!carved.isEmpty)
        // A carved surface is a different, smaller sphere.
        func meanRadius(_ m: SurfaceMesh) -> Float {
            guard !m.positions.isEmpty else { return 0 }
            return m.positions.map { simd_length($0) }
                .reduce(0, +) / Float(m.positions.count)
        }
        let why = "carve did not shrink the surface: "
                + "\(meanRadius(carved)) vs \(meanRadius(plain))"
        #expect(meanRadius(carved) < meanRadius(plain) - 0.3, "\(why)")
    }

    /// A field with no surface in it produces nothing, rather than a
    /// degenerate mesh that an exporter would then have to special-case.
    @Test("an isolevel nothing crosses yields no geometry")
    func emptyFieldIsEmptyMesh() {
        let sdf = Self.sphereField()
        let mesh = MarchingCubes.mesh(sdf, MeshRequest(isoLevel: 500))
        #expect(mesh.isEmpty)
        #expect(mesh.triangleCount == 0)
    }

    @Test("an empty field meshes to nothing without crashing")
    func noBricks() {
        let sdf = SparseSDF(voxelSize: 0.5)
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        #expect(mesh.isEmpty)
    }

    /// §3 item 3 restricts this to export, and the enforcement is a TYPE
    /// rather than a comment: `Reason` has one case, so a caller wanting a mesh
    /// for the interactive path must add one and justify it in review. A
    /// comment saying "export only" would not survive the first person in a
    /// hurry.
    @Test("the only reason to build a mesh is a vector export")
    func meshingIsForExportOnly() {
        #expect(MeshRequest().reason == .vectorExport)
        // One case. If this ever fails to compile because a case was added,
        // that addition is the thing to scrutinise.
        switch MeshRequest().reason {
        case .vectorExport: break
        }
    }

    /// The mesh has to be small enough to put in a PDF. A surface that meshes
    /// to tens of megabytes is one a journal will reject.
    @Test("one atom's mesh is small enough for a vector figure")
    func meshSizeIsReasonable() {
        let sdf = Self.sphereField()
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        #expect(mesh.byteSize < 400_000,
                "one atom meshed to \(mesh.byteSize) bytes")
    }
}

// `MeshRequest.Reason` is already Equatable in GAWPRender — this
// extension restated it and the compiler flagged the duplicate. A
// conformance declared twice is a question about which one applies.
