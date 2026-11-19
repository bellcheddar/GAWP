import Testing
import Foundation
import simd
import GAWPData
@testable import GAWPRender

@Suite("Task 4.3 — an isosurface from a map")
struct MapIsosurfaceTests {

    static func map() throws -> VolumeMap {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MapReader().read(contentsOf: root.appendingPathComponent(
            "fixtures/maps/1crn_calc.ccp4"))
    }

    /// **`show the map as mesh` loaded a map, reported its grid and σ, and
    /// drew nothing** — because `MarchingCubes.mesh` takes a `SparseSDF` and
    /// nothing turned a `VolumeMap` into one.
    ///
    /// They are both sampled scalar fields. The only real difference is the
    /// sign convention, so the field stored is `threshold − density`.
    @Test("a calculated map of crambin meshes at 1.5 sigma")
    func crambinMeshes() throws {
        let m = try Self.map()
        let r = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.5))
        #expect(r.mesh.triangleCount > 500,
                "only \(r.mesh.triangleCount) triangles")
        #expect(r.mesh.positions.count > 300,
                "\(r.mesh.positions.count) vertices")
        // Normals must come with them, or a lit surface is black.
        // Hoisted: `#expect` takes a `Comment?`, so a `+` concatenation does
        // not compile — interpolate the whole thing once.
        let normalsWhy = "\(r.mesh.normals.count) normals for "
            + "\(r.mesh.positions.count) vertices"
        #expect(r.mesh.normals.count == r.mesh.positions.count,
                "\(normalsWhy)")
        // The contour must state what it resolved to AND what σ is over,
        // which is §2.2 decision 3's whole point.
        #expect(r.contour.sigmaBasis == "whole map", "\(r.contour.sigmaBasis)")
        #expect(r.contour.absolute > m.meanValue,
                "a positive σ level is below the mean: \(r.contour.absolute)")
    }

    /// **A higher contour must enclose LESS.** This is the check that catches
    /// a sign error, which would otherwise look like a surface — just the
    /// wrong one, growing where it should shrink.
    @Test("a higher sigma level gives a smaller surface")
    func higherSigmaIsSmaller() throws {
        let m = try Self.map()
        let low = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.0))
        let high = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 3.0))
        let why = "3σ gave \(high.mesh.triangleCount) triangles, "
            + "1σ gave \(low.mesh.triangleCount)"
        #expect(high.mesh.triangleCount < low.mesh.triangleCount, "\(why)")
    }

    /// σ and absolute are both reported, because crystallographers think in
    /// one and cryo-EM in the other.
    @Test("the contour converts both ways consistently")
    func contourRoundTrips() throws {
        let m = try Self.map()
        let r = try #require(MapIsosurface.field(from: m, sigmaLevel: 2.0))
        #expect(abs(m.sigmaValue(fromAbsolute: r.contour.absolute) - 2.0)
                < 0.001, "\(r.contour.absolute)")
        #expect(r.contour.describe.contains("whole map"), "\(r.contour.describe)")
    }

    /// A map with no σ has no contour, and must say nil rather than meshing
    /// a flat field — which would produce either nothing or everything.
    @Test("a flat map has no isosurface")
    func flatMapHasNone() throws {
        let flat = VolumeMap(
            samples: [Float](repeating: 1.0, count: 8 * 8 * 8),
            columns: 8, rows: 8, sections: 8,
            gridSampling: (8, 8, 8), cellLengths: (8, 8, 8),
            cellAngles: (90, 90, 90), origin: (0, 0, 0),
            axisOrder: (1, 2, 3), minValue: 1, maxValue: 1, meanValue: 1,
            sigma: 0, spaceGroup: 1)
        #expect(MapIsosurface.field(from: flat, sigmaLevel: 1.5) == nil)
    }
}
