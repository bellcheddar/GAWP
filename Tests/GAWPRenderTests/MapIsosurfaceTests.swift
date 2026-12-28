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

/// **§2.2 decision 1 — carve by default — measured on a real map.**
///
/// *"a whole map is visual fog; default to a carve radius around the
/// selection or view."* The spec wrote that in 2026-11; the first GAWP
/// build that drew density in the app proved it by contouring the whole
/// asymmetric unit over 1ATP and burying the model in a white thicket.
///
/// **THE POSITIVE CONTROL IS THE POINT.** A carve test that only asserts
/// "fewer triangles" passes for a carve that deletes everything, and an
/// empty mesh is exactly the failure that looks like a working feature
/// from the statistics. So this holds both ends: the carve removes most
/// of the map AND keeps the density around what was named, and the kept
/// vertices are checked against the radius itself.
@Suite("§2.2 decision 1 — the map is carved around the selection")
struct MapCarveTests {

    @Test("carving around one point keeps only density near it")
    func carvesToAPoint() throws {
        let m = try MapIsosurfaceTests.map()
        let whole = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.5))
        let centre = whole.mesh.positions.reduce(SIMD3<Float>.zero, +)
            / Float(max(1, whole.mesh.positions.count))
        let carved = try #require(MapIsosurface.mesh(
            from: m, sigmaLevel: 1.5, near: [centre], carve: 3.0))

        // It kept something: a carve that empties the mesh would satisfy
        // every "smaller than" assertion below.
        #expect(carved.mesh.triangleCount > 0,
                """
                carving 3 Å around the map's own centroid kept NOTHING. \
                An empty contour is the failure that reads as a working \
                carve in every count-based check.
                """)
        #expect(carved.mesh.triangleCount < whole.mesh.triangleCount,
                """
                carve kept \(carved.mesh.triangleCount) of \
                \(whole.mesh.triangleCount) triangles — it removed nothing, \
                so the default is still the fog §2.2 decision 1 forbids
                """)

        // And every vertex it kept is where it claimed to keep it. The
        // radius is 3 Å per VERTEX, but a triangle survives on any one
        // vertex being inside, so its other two may sit outside by up to
        // one edge. Measured against the loosest honest bound.
        let far = carved.mesh.positions.filter { distance($0, centre) > 12 }
        #expect(far.isEmpty,
                """
                \(far.count) kept vertices lie more than 12 Å from the \
                carve centre, so the filter is not carving around the \
                point it was given
                """)
    }

    @Test("no carve radius means the whole map, unchanged")
    func zeroRadiusKeepsEverything() throws {
        let m = try MapIsosurfaceTests.map()
        let whole = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.5))
        let uncarved = try #require(MapIsosurface.mesh(
            from: m, sigmaLevel: 1.5, near: [.zero], carve: 0))
        #expect(uncarved.mesh.triangleCount == whole.mesh.triangleCount,
                """
                carve: 0 changed the mesh — \(uncarved.mesh.triangleCount) \
                triangles against \(whole.mesh.triangleCount). The CLI and \
                every existing caller pass no carve and must get the map \
                they always got.
                """)
    }

    @Test("an empty selection carves nothing away rather than everything")
    func emptySelectionIsNotAnEmptyMap() throws {
        let m = try MapIsosurfaceTests.map()
        let whole = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.5))
        let none = try #require(MapIsosurface.mesh(
            from: m, sigmaLevel: 1.5, near: [], carve: 2.0))
        // "Carve around nothing" must not mean "show nothing": a structure
        // whose atoms failed to resolve would silently lose its density,
        // and a blank viewport would be blamed on the map.
        #expect(none.mesh.triangleCount == whole.mesh.triangleCount,
                "an empty carve target emptied the map")
    }
}

@Suite("the map is drawn as a mesh, not a surface")
struct MapWireframeTests {

    /// Two triangles sharing an edge: five lines, not six.
    @Test("a shared edge is drawn once")
    func sharedEdgeOnce() {
        // 0-1-2 and 1-2-3 share the edge (1,2).
        let tris: [UInt32] = [0, 1, 2, 1, 2, 3]
        let lines = MapIsosurface.wireIndices(tris, pairedQuads: false)
        #expect(lines.count == 10,
                "5 unique edges expected, got \(lines.count / 2)")
        // Every line addresses a vertex that exists, and no line is a point.
        for i in stride(from: 0, to: lines.count, by: 2) {
            #expect(lines[i] != lines[i + 1], "a degenerate edge got through")
            #expect(lines[i] <= 3 && lines[i + 1] <= 3)
        }
    }

    /// **THE POSITIVE CONTROL.** A metric that cannot tell a mesh from a
    /// surface would pass the test above on a function that returned the
    /// triangle list unchanged, so: a closed surface shares nearly every
    /// edge, and the line count must come out well UNDER three per
    /// triangle. An icosahedron has 20 faces and 30 edges — 1.5 per
    /// face, not 3.
    @Test("a closed surface shares nearly every edge")
    func closedSurfaceShares() {
        // The icosahedron's 20 faces.
        let f: [UInt32] = [
            0,11,5, 0,5,1, 0,1,7, 0,7,10, 0,10,11,
            1,5,9, 5,11,4, 11,10,2, 10,7,6, 7,1,8,
            3,9,4, 3,4,2, 3,2,6, 3,6,8, 3,8,9,
            4,9,5, 2,4,11, 6,2,10, 8,6,7, 9,8,1]
        let lines = MapIsosurface.wireIndices(f, pairedQuads: false)
        #expect(lines.count / 2 == 30,
                "an icosahedron has 30 edges, got \(lines.count / 2)")
    }

    /// **THE QUAD, WHICH IS WHAT A MAP ACTUALLY IS.** Surface Nets
    /// writes a quad as `[v0,v1,v2, v0,v2,v3]`; its four sides are mesh
    /// lines and the shared diagonal `v0-v2` is not. Six edges without
    /// this, four with — half the lines in a map, for nothing the four
    /// sides do not already say.
    @Test("a mesher's quad draws four sides and no diagonal")
    func quadHasNoDiagonal() {
        let quad: [UInt32] = [0, 1, 2, 0, 2, 3]
        let lines = MapIsosurface.wireIndices(quad)
        #expect(lines.count == 8,
                "4 sides expected, got \(lines.count / 2)")
        for i in stride(from: 0, to: lines.count, by: 2) {
            let pair = (min(lines[i], lines[i + 1]),
                        max(lines[i], lines[i + 1]))
            #expect(pair != (0, 2), "the diagonal was drawn")
        }
        // The positive control: asked not to, it draws the diagonal and
        // the count goes back up.
        let withDiagonal = MapIsosurface.wireIndices(quad,
                                                     pairedQuads: false)
        #expect(withDiagonal.count == 10,
                "5 edges without quad recovery, got \(withDiagonal.count / 2)")
    }

    @Test("an empty mesh draws no lines")
    func emptyDrawsNothing() {
        #expect(MapIsosurface.wireIndices([]).isEmpty)
    }
}


/// **THE MESH A MAP PRODUCES, PINNED — 2026-12-28.**
///
/// `MarchingCubes.mesh` is about to be rewritten for speed: the σ slider
/// costs ~30 s a nudge on a deposited map and the profile puts almost all
/// of it in this function (`RENDERER.md`, 2026-12-28). The rewrite touches
/// an exact numerical loop, so the mesh it produces has to be pinned
/// BEFORE a line moves, not compared against a memory of it afterwards.
///
/// Counts alone would not do it — a change that moved every vertex by a
/// voxel keeps them — so this also sums the positions. The sum is taken in
/// a fixed order (the mesh's own) and rounded, because a reordering of
/// floating-point additions is a legitimate difference of the last bit and
/// a MOVED SURFACE is not: see [[byte-exact-gpu-render]].
@Suite("the mesh a map produces does not move")
struct MapMeshGoldenTests {

    @Test("1crn at 1.5 sigma meshes to the same surface")
    func mapMeshIsPinned() throws {
        let m = try MapIsosurfaceTests.map()
        let r = try #require(MapIsosurface.mesh(from: m, sigmaLevel: 1.5))
        let mesh = r.mesh

        var sum = SIMD3<Double>(0, 0, 0)
        for p in mesh.positions { sum += SIMD3<Double>(p) }
        let rounded = SIMD3<Int>(sum.rounded(.toNearestOrEven))
        let reading = "\(mesh.positions.count) vertices, "
            + "\(mesh.triangleCount) triangles, position sum \(rounded)"

        #expect(mesh.positions.count == 8239, "\(reading)")
        #expect(mesh.triangleCount == 16278, "\(reading)")
        #expect(rounded == SIMD3<Int>(89718, 82870, 75590), "\(reading)")
    }
}

/// **AND THE SAME FOR AN ATOM SURFACE, WHICH THE MAP GOLDEN DID NOT SEE.**
///
/// `MapMeshGoldenTests` above pinned the mesh of a deposited map through
/// the 2026-12-28 rewrite of `MarchingCubes.mesh`, and it passed on a
/// version of that rewrite which MOVED THE SOLVENT-EXCLUDED SURFACE. The
/// two paths put their lattice points in different places relative to a
/// brick's faces, and the bug was only on faces — so one fixture agreed
/// and the other did not. `a clip into a surface settles without speckle`
/// on 1UBQ went from 0.9 to 6.3 fireflies per 1000 px and is what caught
/// it, in the app, after the unit tests were green.
///
/// A golden over one caller is a golden over one caller. This is the
/// other one. See [[metric-blind-to-its-own-case]].
@Suite("the mesh an atom surface produces does not move")
struct SurfaceMeshGoldenTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    @Test("1ubq's solvent-excluded surface meshes to the same surface")
    func surfaceMeshIsPinned() throws {
        let s = try Self.structure("1ubq")
        let mesh = SurfaceBuilder.mesh(for: s, atoms: Array(0..<s.atomCount))
        // x y z slot nx ny nz pad — `InterleavedMesh.floatsPerVertex`.
        let w = InterleavedMesh.floatsPerVertex
        let count = mesh.vertices.count / w
        var sum = SIMD3<Double>(0, 0, 0)
        for v in 0..<count {
            sum += SIMD3<Double>(Double(mesh.vertices[v * w]),
                                 Double(mesh.vertices[v * w + 1]),
                                 Double(mesh.vertices[v * w + 2]))
        }
        let rounded = SIMD3<Int>(sum.rounded(.toNearestOrEven))
        let reading = "\(count) vertices, "
            + "\(mesh.indices.count / 3) triangles, position sum \(rounded)"
        #expect(count == 27636, "\(reading)")
        #expect(mesh.indices.count / 3 == 55384, "\(reading)")
        #expect(rounded == SIMD3<Int>(850094, 808775, 421542), "\(reading)")
    }
}
