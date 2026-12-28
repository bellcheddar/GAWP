// MapIsosurface.swift — a density map as a field the mesher can take.
//
// Task 4.3: "Volumes: MRC/CCP4 3D textures, raymarched isosurface, contour as
// uniform". `show the map as mesh` loaded a map, reported its grid and σ, and
// then said v1 draws no isosurface — because `MarchingCubes.mesh` takes a
// `SparseSDF` and nothing turned a `VolumeMap` into one.
//
// They are both sampled scalar fields. The only real difference is the SIGN
// CONVENTION: an SDF is negative inside, while density is HIGH inside. So the
// field stored here is `threshold − density`, which puts the isosurface at
// zero and the dense side on the negative side — the mesher's own convention,
// unchanged.

import Foundation
import simd
import GAWPData

public enum MapIsosurface {

    /// What a contour at a σ level actually resolved to.
    public struct Contour: Sendable {
        public let sigmaLevel: Float
        /// The absolute map value the σ level corresponds to.
        public let absolute: Float
        /// `SYMMETRY_MAPS.md` §2.2 decision 3: **state what σ is computed
        /// over**, because crystallographers think in σ, cryo-EM in
        /// absolute, "and nobody says which they used".
        public let sigmaBasis: String
        public let brickCount: Int
        public let sampledVoxels: Int

        public var describe: String {
            let abs = String(format: "%.3f", absolute)
            return "\(sigmaLevel >= 0 ? "+" : "")\(sigmaLevel)σ = \(abs) "
                 + "absolute (σ over the \(sigmaBasis)), "
                 + "\(brickCount) bricks, \(sampledVoxels) voxels"
        }
    }

    /// Brick a map into a field the mesher can walk.
    ///
    /// `voxelSize` is the SDF's sample spacing, not the map's: a map at 0.3 Å
    /// grid does not need a 0.3 Å mesh, and the mesher's cost is cubic in it.
    ///
    /// Returns nil when the map has no σ (a flat map has no contour) or when
    /// `value(at:)` can sample nothing — a triclinic cell, which the reader
    /// refuses rather than deorthogonalising wrongly.
    /// How many fields have been built, and how long they took in total.
    ///
    /// **WRITTEN TO KILL A THEORY, and it did.** The σ slider on 1ATP was
    /// measured at 33.1 s a nudge, and this loop — one thread over every
    /// voxel of the cell — was the obvious suspect. Building the bricks on
    /// every core moved it to 28.6 s, which is inside the run-to-run
    /// spread: not a fix, a coincidence. These counters then said why. A
    /// slide builds **2 fields in 0.1 s**. The contour was never the cost.
    ///
    /// See [[move-the-cause-not-the-theory]]. The parallel version is in
    /// `git log` for 2026-12-28 along with the test that proved it
    /// identical; it was reverted because concurrency that buys 0.3% of a
    /// statement is risk with nothing on the other side.
    nonisolated(unsafe) public static var fieldCalls = 0
    nonisolated(unsafe) public static var fieldSeconds: Double = 0

    public static func field(from map: VolumeMap, sigmaLevel: Float,
                             voxelSize: Float = 0.6)
        -> (sdf: SparseSDF, contour: Contour)? {
        let fieldClock = Date()
        defer {
            fieldCalls += 1
            fieldSeconds += Date().timeIntervalSince(fieldClock)
        }
        guard map.sigma > 0, voxelSize > 0 else { return nil }
        let threshold = map.absolute(fromSigma: sigmaLevel)

        var sdf = SparseSDF(voxelSize: voxelSize, origin: .zero)
        let d = Float(SDFBrick.dimension)
        let brickSpan = voxelSize * d

        // The cell box. `value(at:)` returns nil outside the sampled region,
        // so bricks that touch nothing are dropped rather than guessed at —
        // the same reason the reader returns nil rather than zero: "no data"
        // must not read as "no density".
        let nx = max(1, Int((map.cellLengths.a / brickSpan).rounded(.up)))
        let ny = max(1, Int((map.cellLengths.b / brickSpan).rounded(.up)))
        let nz = max(1, Int((map.cellLengths.c / brickSpan).rounded(.up)))

        var sampled = 0
        for bz in 0..<nz {
            for by in 0..<ny {
                for bx in 0..<nx {
                    let index = SIMD3<Int32>(Int32(bx), Int32(by), Int32(bz))
                    var brick = SDFBrick(index: index)
                    var any = false
                    let base = SIMD3<Float>(index) * brickSpan
                    for z in 0..<SDFBrick.dimension {
                        for y in 0..<SDFBrick.dimension {
                            for x in 0..<SDFBrick.dimension {
                                let p = base + SIMD3<Float>(
                                    Float(x), Float(y), Float(z)) * voxelSize
                                let i = x + SDFBrick.dimension
                                    * (y + SDFBrick.dimension * z)
                                if let v = map.value(at: p) {
                                    // threshold − density: zero AT the
                                    // contour, negative where density is
                                    // above it.
                                    //
                                    // **AND THE OTHER WAY ROUND BELOW
                                    // ZERO — §2.2 decision 2.** A residual
                                    // map is contoured at +3σ AND −3σ, and
                                    // the negative lobe is where the model
                                    // has atoms the data does not support:
                                    // the half a crystallographer looks at
                                    // first. `threshold − v` finds density
                                    // ABOVE a level, so at −3σ it would
                                    // enclose everything above −3σ — the
                                    // whole map but its deepest holes,
                                    // inside out. The sign of the level is
                                    // the sign of the comparison.
                                    brick.samples[i] = sigmaLevel < 0
                                        ? v - threshold
                                        : threshold - v
                                    any = true
                                    sampled += 1
                                } else {
                                    // Far OUTSIDE, not at the surface. A zero
                                    // here would put a contour on the edge of
                                    // every map.
                                    brick.samples[i] = brickSpan
                                }
                            }
                        }
                    }
                    if any { sdf.insert(brick) }
                }
            }
        }
        guard !sdf.bricks.isEmpty else { return nil }
        return (sdf, Contour(sigmaLevel: sigmaLevel, absolute: threshold,
                             sigmaBasis: map.sigmaBasis,
                             brickCount: sdf.brickCount,
                             sampledVoxels: sampled))
    }

    /// The mesh of a map at a σ level, carved around `near` if given.
    ///
    /// **CARVE BY DEFAULT — `SYMMETRY_MAPS.md` §2.2 decision 1.**
    ///
    /// *"a whole map is visual fog; default to a carve radius around the
    /// selection or view"*, and §2.2's worked example ends *"carved 2 Å
    /// around the ligand"*. The spec wrote that in advance and the picture
    /// proved it: the first app build to draw density at all contoured the
    /// whole asymmetric unit and buried the model in a white thicket.
    ///
    /// Marc asked for the same thing in his own words, 2026-12-12:
    /// *"it needs a selection and should default to the whole structure
    /// that is displayed, unless instructed otherwise."*
    ///
    /// **CARVED AFTER MARCHING, NOT BEFORE.** Culling bricks first would be
    /// faster and would also move the contour: a brick clipped before the
    /// isosurface is traced ends in a cut face at the brick boundary rather
    /// than at the carve radius, so the mesh would show the box it was
    /// culled with. Dropping whole triangles afterwards leaves the contour
    /// exactly where the density put it.
    public static func mesh(from map: VolumeMap, sigmaLevel: Float,
                            voxelSize: Float = 0.6,
                            near: [SIMD3<Float>] = [],
                            carve: Float = 0)
        -> (mesh: SurfaceMesh, contour: Contour)? {
        guard let (sdf, contour) = field(from: map, sigmaLevel: sigmaLevel,
                                          voxelSize: voxelSize)
        else { return nil }
        // isoLevel 0: the field is already `threshold − density`.
        let m = MarchingCubes.mesh(sdf, MeshRequest(isoLevel: 0))
        guard carve > 0, !near.isEmpty else { return (m, contour) }
        return (carved(m, near: near, radius: carve), contour)
    }

    /// The triangles with any vertex within `radius` of a point in `near`.
    ///
    /// A triangle is kept on ANY vertex being inside, not all three, so the
    /// carve boundary is ragged outward rather than inward — the contour
    /// around an atom is whole, and the cut never bites into density the
    /// user asked to see.
    static func carved(_ m: SurfaceMesh, near: [SIMD3<Float>],
                       radius: Float) -> SurfaceMesh {
        // A uniform grid over the kept points, so the test is against a
        // handful of neighbours rather than every atom. A whole protein is
        // thousands of atoms and a 1σ map is hundreds of thousands of
        // vertices; the product is what made the naive loop unusable.
        let r2 = radius * radius
        let cell = max(radius, 1e-3)
        var grid: [SIMD3<Int32>: [SIMD3<Float>]] = [:]
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3(Int32(floor(p.x / cell)), Int32(floor(p.y / cell)),
                  Int32(floor(p.z / cell)))
        }
        for p in near { grid[key(p), default: []].append(p) }
        var inside = [Bool](repeating: false, count: m.positions.count)
        for (i, v) in m.positions.enumerated() {
            let k = key(v)
            var hit = false
            for dx in -1...1 where !hit {
                for dy in -1...1 where !hit {
                    for dz in -1...1 where !hit {
                        let n = SIMD3<Int32>(k.x + Int32(dx), k.y + Int32(dy),
                                             k.z + Int32(dz))
                        guard let bucket = grid[n] else { continue }
                        for p in bucket where distance_squared(p, v) <= r2 {
                            hit = true
                            break
                        }
                    }
                }
            }
            inside[i] = hit
        }
        var out = SurfaceMesh()
        var remap = [Int32](repeating: -1, count: m.positions.count)
        var i = 0
        while i + 2 < m.indices.count {
            let t = (Int(m.indices[i]), Int(m.indices[i + 1]),
                     Int(m.indices[i + 2]))
            guard inside[t.0] || inside[t.1] || inside[t.2] else {
                i += 3
                continue
            }
            for v in [t.0, t.1, t.2] {
                if remap[v] < 0 {
                    remap[v] = Int32(out.positions.count)
                    out.positions.append(m.positions[v])
                    if v < m.normals.count { out.normals.append(m.normals[v]) }
                }
                out.indices.append(UInt32(remap[v]))
            }
            i += 3
        }
        return out
    }
}

public extension MapIsosurface {

    /// A single plane through the volume, coloured by density.
    ///
    /// §2.3's `slice the map through ATP`. My refusal said a slice "is a
    /// different render path from the isosurface", which is true and was
    /// not the same as unreachable: `InterleavedMesh` already carries a
    /// PER-VERTEX colour index, so a fine grid of quads coloured by the
    /// density at each vertex is a slice, drawn by the mesh path that
    /// already works.
    ///
    /// Banded rather than smooth, because the palette is indexed — and for
    /// density that is the more honest picture anyway: a contour level is a
    /// decision, and bands show where the decisions fall.
    ///
    /// `nil` when the plane lies outside the map, rather than a blank quad
    /// that reads as "no density here".
    static func slice(of map: VolumeMap, through point: SIMD3<Float>,
                      normal: SIMD3<Float> = SIMD3<Float>(0, 0, 1),
                      halfWidth: Float = 15,
                      samples n: Int = 64,
                      colourFor: (Float) -> UInt8)
        -> (mesh: InterleavedMesh, note: String)? {
        guard n >= 2, halfWidth > 0, map.sigma > 0 else { return nil }
        // Two axes spanning the plane. Picking the smaller component of the
        // normal to cross against avoids the degenerate case where the
        // chosen axis is parallel to it.
        let nrm = simd_normalize(normal)
        let helper = abs(nrm.x) < 0.9 ? SIMD3<Float>(1, 0, 0)
                                      : SIMD3<Float>(0, 1, 0)
        let u = simd_normalize(simd_cross(nrm, helper))
        let v = simd_cross(nrm, u)

        var mesh = SurfaceMesh()
        var sampled = 0
        let step = 2 * halfWidth / Float(n - 1)
        for j in 0..<n {
            for i in 0..<n {
                let du = -halfWidth + Float(i) * step
                let dv = -halfWidth + Float(j) * step
                let p = point + u * du + v * dv
                mesh.positions.append(p)
                mesh.normals.append(nrm)
                if map.value(at: p) != nil { sampled += 1 }
            }
        }
        guard sampled > 0 else { return nil }
        for j in 0..<(n - 1) {
            for i in 0..<(n - 1) {
                let a = UInt32(j * n + i)
                let b = UInt32(j * n + i + 1)
                let c = UInt32((j + 1) * n + i + 1)
                let d = UInt32((j + 1) * n + i)
                mesh.indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }
        let inter = InterleavedMesh(mesh, colourFor: { p in
            // OUTSIDE THE MAP IS NOT ZERO DENSITY. A point the map does not
            // cover gets the background index, so an unsampled corner does
            // not read as a region of no density — the distinction the
            // reader's own `nil` exists to preserve.
            guard let d = map.value(at: p) else { return 0 }
            return colourFor(map.sigmaValue(fromAbsolute: d))
        })
        let pct = 100 * sampled / (n * n)
        let note = "\(n)×\(n) plane, \(2 * halfWidth) Å across, "
            + "\(pct)% inside the map (σ over the \(map.sigmaBasis))"
        return (inter, note)
    }
}

extension MapIsosurface {

    /// **DENSITY IS A MESH, NOT A SURFACE.** Marc, 2026-12-13: *"The
    /// electron density should be a fine mesh, not a surface, use pymol
    /// like defaults."*
    ///
    /// This is what every crystallographer means by a map: PyMOL's
    /// `isomesh`, Coot's and O's before it. The reason is not taste. A
    /// solid isosurface hides the model inside it — the GAWP viewport
    /// drew 1ATP's map as an opaque white thicket, and no amount of
    /// shading fixes that, because the thing you need to see is BEHIND
    /// the thing being drawn. A wireframe is mostly holes, so the chain
    /// shows through it and you can judge whether the density fits.
    /// Surfaces are for the molecule; mesh is for the map.
    ///
    /// Each triangle contributes its three edges, and an edge shared by
    /// two triangles is drawn once: a closed isosurface shares nearly
    /// every edge, so de-duplicating halves the lines and removes the
    /// double-drawn ones that read as uneven weight.
    ///
    /// Keyed on the ORDERED pair in a 64-bit integer, so (a,b) and (b,a)
    /// are one key. A `Set<UInt64>` rather than a set of pairs because
    /// there are a million of them and hashing a tuple costs more than
    /// the shift.
    /// `pairedQuads` recovers the mesher's quads and drops their
    /// diagonals. True for a map, which is what Surface Nets writes.
    /// **It is a pattern match, and it cannot tell a mesher's quad from
    /// two faces that merely happen to share an edge in that order** —
    /// an icosahedron's do. That is harmless where the only caller is a
    /// map and dishonest if left implicit, so it is a parameter with a
    /// name rather than a guess, and the tests exercise both settings.
    public static func wireIndices(_ triangles: [UInt32],
                                   pairedQuads: Bool = true) -> [UInt32] {
        var seen = Set<UInt64>()
        seen.reserveCapacity(triangles.count)
        var out: [UInt32] = []
        out.reserveCapacity(triangles.count * 2)
        var t = 0
        while t + 2 < triangles.count {
            let v = (triangles[t], triangles[t + 1], triangles[t + 2])
            // **THE DIAGONAL IS NOT A MESH LINE.**
            //
            // Surface Nets emits a quad as two triangles sharing a
            // diagonal — `[v0,v1,v2, v0,v2,v3]`, at `MarchingCubes.swift`
            // :283 — so drawing all three edges of every triangle draws
            // that diagonal too, and the map reads as a triangulated web
            // instead of PyMOL's lattice. It is the single most visible
            // difference between this and `isomesh`, and it is half the
            // lines in the picture for none of the information: the
            // diagonal says nothing the quad's four sides do not.
            //
            // The pair is recognised rather than assumed — first and
            // third indices shared, in the order the mesher writes them.
            // A mesh from anywhere else, or a lone triangle at the end,
            // falls through to all three edges, which is correct if
            // busier.
            var edges = [(v.0, v.1), (v.1, v.2), (v.2, v.0)]
            if pairedQuads, t + 5 < triangles.count,
               triangles[t + 3] == v.0, triangles[t + 4] == v.2 {
                let v3 = triangles[t + 5]
                edges = [(v.0, v.1), (v.1, v.2), (v.2, v3), (v3, v.0)]
                t += 6
            } else {
                t += 3
            }
            for (a, b) in edges {
                let lo = min(a, b), hi = max(a, b)
                // A degenerate edge is a point: it draws nothing and
                // would key two different edges the same way.
                if lo == hi { continue }
                let key = UInt64(lo) << 32 | UInt64(hi)
                if seen.insert(key).inserted {
                    out.append(lo)
                    out.append(hi)
                }
            }
        }
        return out
    }
}
