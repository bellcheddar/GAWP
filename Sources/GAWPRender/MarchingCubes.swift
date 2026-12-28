// Task 4.2 — marching cubes, ON EXPORT ONLY. `RENDERER.md` §3.
//
// §3 item 3: "Marching cubes runs **only on export**, when geometry is needed
// for a vector figure."
//
// That restriction is the whole reason this file is separate from the
// raymarcher and why nothing in the interactive path may call it. §3's premise
// is that a display mesh is what makes every other viewer wait; building one
// during a drag would reintroduce exactly the cost the SDF was chosen to avoid.
// But a vector figure genuinely needs triangles — a PDF cannot contain a
// raymarch — so the mesher exists and runs once, at export.
//
// The enforcement is a type, not a comment: `MeshRequest` carries the reason
// it was made, and `reason` has one case. A future caller that wants a mesh for
// a different purpose has to add a case and explain itself in review, which is
// the only kind of architectural rule that survives.

import Foundation
import simd

public struct SurfaceMesh: Sendable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    /// Triangle indices, three per face.
    public var indices: [UInt32] = []

    public var triangleCount: Int { indices.count / 3 }

    /// **NORMALS AVERAGED OVER THE NEIGHBOURS THAT SHARE A TRIANGLE.**
    ///
    /// Marc, 2026-12-12, after the per-vertex gradient fix: *"surfaces …
    /// still look … too blotchy and not smooth"*, against ChimeraX.
    ///
    /// Taking the gradient at the vertex rather than at the cell removed
    /// the facets. It cannot remove this: a solvent-excluded field is a
    /// Euclidean distance transform on a 0.5 Å grid, and a distance
    /// transform is built from discrete steps, so its gradient carries
    /// the grid's own noise wherever it is sampled. The result is a
    /// smooth SHAPE lit by a noisy normal field — mottling inside a
    /// single colour, which is what blotchy means here.
    ///
    /// **GEOMETRY IS NOT TOUCHED.** Laplacian smoothing of the positions
    /// is the usual move and it shrinks the surface: a binding site
    /// closes by a fraction of an Ångström per pass, and a figure that
    /// makes a claim about a pocket would be making it about a smaller
    /// pocket. Only the normals are averaged, so the surface still passes
    /// exactly where the field put it and only its shading is quieted.
    public func smoothingNormals(passes: Int = 2) -> SurfaceMesh {
        guard passes > 0, !indices.isEmpty,
              normals.count == positions.count else { return self }
        // Who shares a triangle with whom, built once.
        var neighbours = [[Int32]](repeating: [], count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let t = [Int(indices[i]), Int(indices[i+1]), Int(indices[i+2])]
            for a in t {
                for b in t where b != a {
                    neighbours[a].append(Int32(b))
                }
            }
            i += 3
        }
        var out = self
        for _ in 0..<passes {
            var next = out.normals
            for v in 0..<out.positions.count {
                var sum = out.normals[v]
                for n in neighbours[v] { sum += out.normals[Int(n)] }
                let len = simd_length(sum)
                if len > 1e-6 { next[v] = sum / len }
            }
            out.normals = next
        }
        return out
    }
    public var isEmpty: Bool { indices.isEmpty }

    /// Bytes a vector exporter will carry.
    public var byteSize: Int {
        positions.count * 12 + normals.count * 12 + indices.count * 4
    }
}

/// Why a mesh is being built. One case, deliberately.
public struct MeshRequest: Sendable {
    public enum Reason: Sendable {
        /// A vector figure needs triangles; a PDF cannot hold a raymarch.
        case vectorExport
    }
    public let reason: Reason
    public let isoLevel: Float
    /// Carve is applied to the FIELD here rather than as a shader uniform,
    /// because an exported mesh has no shader to carry it.
    public let carveDistance: Float

    public init(reason: Reason = .vectorExport, isoLevel: Float = 0,
                carveDistance: Float = 0) {
        self.reason = reason
        self.isoLevel = isoLevel
        self.carveDistance = carveDistance
    }
}

public enum MarchingCubes {

    /// The twelve edges of a cube, as pairs of corner indices.
    static let edgeCorners: [(Int, Int)] = [
        (0, 1), (1, 2), (2, 3), (3, 0),
        (4, 5), (5, 6), (6, 7), (7, 4),
        (0, 4), (1, 5), (2, 6), (3, 7),
    ]

    /// The six faces, each as four corners in cyclic order, so that
    /// positions 0 and 2 are one diagonal and 1 and 3 the other. The
    /// asymptotic decider needs the cycle, not the set.
    static let faceCorners: [[Int]] = [
        [0, 1, 2, 3],   // z = 0
        [4, 5, 6, 7],   // z = 1
        [0, 1, 5, 4],   // y = 0
        [3, 2, 6, 7],   // y = 1
        [0, 3, 7, 4],   // x = 0
        [1, 2, 6, 5],   // x = 1
    ]

    /// Which of a cell's twelve cube edges runs between two lattice
    /// points, or nil when they are not both corners of that cell.
    static func cubeEdge(of cell: SIMD3<Int32>,
                         from p: SIMD3<Int32>,
                         to q: SIMD3<Int32>) -> Int? {
        guard let i = cornerOffsets.firstIndex(of: p &- cell),
              let j = cornerOffsets.firstIndex(of: q &- cell)
        else { return nil }
        return edgeCorners.firstIndex {
            ($0.0 == i && $0.1 == j) || ($0.0 == j && $0.1 == i)
        }
    }

    /// Corner offsets in the standard marching-cubes winding.
    /// Declared as `Int32` to match the grid's own index type: SIMD has no
    /// implicit `SIMD3<Int32>(SIMD3<Int>)` conversion, and converting at every
    /// use would be noise.
    static let cornerOffsets: [SIMD3<Int32>] = [
        SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0),
        SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(1, 1, 1), SIMD3(0, 1, 1),
    ]

    /// Meshes the field.
    ///
    /// Surface Nets rather than classic marching cubes with a 256-entry table:
    /// one vertex per crossed cell, placed at the average of its edge
    /// crossings, with quads between adjacent crossed cells. It produces fewer,
    /// better-shaped triangles than the table-driven version — which matters
    /// because the output goes into a PDF that a journal will handle — and it
    /// has no ambiguous-case problem to get subtly wrong.
    ///
    /// The cost is slightly rounded sharp features. For a solvent-excluded
    /// surface, which has none, that is no cost at all.
    public static func mesh(_ sdf: SparseSDF, _ request: MeshRequest)
        -> SurfaceMesh {
        var mesh = SurfaceMesh()
        // MINUS the carve, not plus. The field is distance TO the surface, so
        // a positive isolevel is a surface further OUT: `iso = iso + carve`
        // grew the surface instead of cutting it back, which is the opposite of
        // what carving means. Caught by a test asserting that carving shrinks
        // the mesh.
        let iso = request.isoLevel - request.carveDistance

        // One vertex per crossed cell, keyed by the cell's minimum corner.
        // Twelve slots a cell, one per cube edge: the vertex of the
        // SHEET that edge belongs to. `.max` where the edge is uncrossed.
        var vertexAt: [SIMD3<Int32>: [UInt32]] = [:]
        var crossed: [SIMD3<Int32>] = []

        // **A DENSE GRID OVER THE BRICKS, AND NO HASHING IN THE WALK —
        // 2026-12-28.**
        //
        // What was here: a `Set<SIMD3<Int32>>` holding EVERY VOXEL of
        // every brick, built by inserting them one at a time; that set
        // sorted; and then `sdf.sample(at:)` per cell corner, which does
        // its own dictionary lookup and recomputes the brick index with a
        // float floor and an integer conversion each time. Eight lookups
        // a cell, millions of cells.
        //
        // It is fine on an atom surface and it is not fine on a deposited
        // map: profiled on 2026-12-28, the σ slider cost 30 s a nudge on
        // 1ATP and `Hasher._combine`, `_merge` and
        // `__RawDictionaryStorage.find` were the top of the stack.
        // `RENDERER.md` has the profile.
        //
        // Bricks are few — thousands, against millions of voxels — so
        // their indices go into a dense array over their own bounding
        // box, and both the walk and the corner reads become arithmetic.
        //
        // **THE ORDER AND THE VALUES ARE THE OLD ONES.** The walk is
        // z, then y, then x over the same cells, which is exactly what
        // `cells.sorted(by:)` produced; a cell whose brick is absent is
        // skipped here and was never in the set there. `fieldAt` is
        // `SparseSDF.sample(at:)`'s arithmetic with the lookup hoisted —
        // same clamp, same trilinear weights, same order of operations.
        // `MapMeshGoldenTests` pins the mesh of a real map through this
        // change.
        let d = Int32(SDFBrick.dimension)
        var lo = SIMD3<Int32>(repeating: .max)
        var hi = SIMD3<Int32>(repeating: .min)
        for key in sdf.bricks.keys {
            lo = SIMD3(min(lo.x, key.x), min(lo.y, key.y), min(lo.z, key.z))
            hi = SIMD3(max(hi.x, key.x), max(hi.y, key.y), max(hi.z, key.z))
        }
        guard hi.x >= lo.x else { return mesh }
        let span = SIMD3<Int>(Int(hi.x - lo.x) + 1,
                              Int(hi.y - lo.y) + 1,
                              Int(hi.z - lo.z) + 1)
        var grid = [SDFBrick?](repeating: nil,
                               count: span.x * span.y * span.z)
        for (key, brick) in sdf.bricks {
            let i = Int(key.x - lo.x)
                + span.x * (Int(key.y - lo.y) + span.y * Int(key.z - lo.z))
            grid[i] = brick
        }
        func brick(_ bx: Int32, _ by: Int32, _ bz: Int32) -> SDFBrick? {
            let x = Int(bx - lo.x), y = Int(by - lo.y), z = Int(bz - lo.z)
            guard x >= 0, y >= 0, z >= 0,
                  x < span.x, y < span.y, z < span.z else { return nil }
            return grid[x + span.x * (y + span.y * z)]
        }

        /// The field at a lattice point — `SparseSDF.sample(at:)`'s own
        /// arithmetic, with the dictionary lookup replaced by the grid.
        ///
        /// **IT IS A TRANSCRIPTION, AND IT HAS TO BE.** The first version
        /// here was "worked out": a lattice point sits on a voxel centre,
        /// so the trilinear weights are 0 or 1 and it reduces to a corner
        /// read by integer division. That is true of the centre and false
        /// at a BRICK BOUNDARY. `sample(at:)` picks the brick by a float
        /// floor and then CLAMPS the corner reads into that brick, so a
        /// point on the far face of brick *k* reads *k*'s own edge
        /// sample; integer division picks brick *k+1* and reads its real
        /// one. The two agree in the interior and differ on every face.
        ///
        /// They agreed on the map this change was pinned against, and
        /// disagreed on an atom surface — `a clip into a surface settles
        /// without speckle` on 1UBQ went from 0.9 to 6.3 fireflies per
        /// 1000 px. The golden test measured one path and the defect was
        /// in the other: see [[metric-blind-to-its-own-case]].
        func field(_ g: SIMD3<Int32>) -> Float? {
            let p = sdf.origin + SIMD3<Float>(g) * sdf.voxelSize
            let brickSpan = sdf.voxelSize * Float(SDFBrick.dimension)
            let k = SIMD3<Int32>(((p - sdf.origin) / brickSpan)
                                     .rounded(.down))
            guard let hit = brick(k.x, k.y, k.z) else { return nil }
            let world = sdf.origin + SIMD3<Float>(k) * brickSpan
            let local = (p - world) / sdf.voxelSize
            let i = SIMD3<Int>(local.rounded(.down))
            let f = local - local.rounded(.down)
            func at(_ x: Int, _ y: Int, _ z: Int) -> Float {
                let cx = min(max(x, 0), SDFBrick.dimension - 1)
                let cy = min(max(y, 0), SDFBrick.dimension - 1)
                let cz = min(max(z, 0), SDFBrick.dimension - 1)
                let o = (cz * SDFBrick.dimension + cy)
                    * SDFBrick.dimension + cx
                return hit.samples[o]
            }
            // **THE WEIGHTS ARE ZERO ALMOST EVERYWHERE, and zero
            // weights are exactly one corner read.**
            //
            // `g` is a LATTICE point, so `local` lands on a voxel centre
            // and `f` is (0,0,0) everywhere but at a brick face, where
            // float error in the division leaves it at 0.9999995 and the
            // interpolation matters. `lerp(a, b, 0)` is `a + (b - a) * 0`,
            // which is `a` EXACTLY in IEEE arithmetic — not nearly — so
            // taking the corner directly is the same number and not an
            // approximation of it. It skips seven reads and seven
            // multiply-adds on every one of the eight corners of every
            // cell.
            //
            // The face case still goes the long way round, which is the
            // whole reason the long way is still here: that is where this
            // function and `SparseSDF.sample(at:)` have to agree, and
            // where a shortcut moved the surface once already today.
            if f.x == 0, f.y == 0, f.z == 0 {
                return at(i.x, i.y, i.z)
            }
            func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
                a + (b - a) * t
            }
            let c00 = lerp(at(i.x, i.y, i.z), at(i.x + 1, i.y, i.z), f.x)
            let c10 = lerp(at(i.x, i.y + 1, i.z),
                           at(i.x + 1, i.y + 1, i.z), f.x)
            let c01 = lerp(at(i.x, i.y, i.z + 1),
                           at(i.x + 1, i.y, i.z + 1), f.x)
            let c11 = lerp(at(i.x, i.y + 1, i.z + 1),
                           at(i.x + 1, i.y + 1, i.z + 1), f.x)
            return lerp(lerp(c00, c10, f.y), lerp(c01, c11, f.y), f.z)
        }

        // Every cell that any brick covers, in z, y, x order — the order
        // the sorted set produced, without the set or the sort.
        for cz in (lo.z * d)..<((hi.z + 1) * d) {
        for cy in (lo.y * d)..<((hi.y + 1) * d) {
        for cx in (lo.x * d)..<((hi.x + 1) * d) {
            let cell = SIMD3<Int32>(cx, cy, cz)
            guard brick(cx >= 0 ? cx / d : (cx - d + 1) / d,
                        cy >= 0 ? cy / d : (cy - d + 1) / d,
                        cz >= 0 ? cz / d : (cz - d + 1) / d) != nil
            else { continue }
            var values = [Float](repeating: 0, count: 8)
            var complete = true
            for (i, off) in cornerOffsets.enumerated() {
                if let v = field(cell &+ off) {
                    values[i] = v
                } else {
                    // **A CORNER WITH NO BRICK IS OUTSIDE, not a reason to
                    // drop the cell.**
                    //
                    // Bricks are allocated where the surface can be, so a
                    // sample beyond them is beyond the surface. Skipping
                    // the cell instead left a hole wherever the surface
                    // reached a brick's outer face — a cell on that face
                    // needs corners one step further on, which belong to a
                    // brick that was never allocated. Four such cells on
                    // 1UBQ, and the four of them are a visible gap in the
                    // figure once the surface is transparent enough to see
                    // the background through it.
                    //
                    // `iso + 1` Å rather than a huge number: this value is
                    // interpolated to place the crossing, and a large one
                    // would drag the vertex to the cell's edge.
                    values[i] = iso + 1
                    complete = false
                }
            }
            _ = complete

            // Does the isosurface cross this cell?
            var inside = 0
            for v in values where v < iso { inside += 1 }
            guard inside > 0 && inside < 8 else { continue }

            // **ONE VERTEX PER SHEET, NOT PER CELL.**
            //
            // Surface Nets puts a single vertex in every crossed cell. When
            // the surface passes through a cell as TWO disconnected sheets
            // — opposite corners inside, the rest out — both sheets hang
            // off that one vertex and pinch together there. The edge they
            // share then has four triangles on it instead of two, which is
            // a non-manifold seam: 141 of them on 1UBQ at 0.5 Å, 428 on
            // 1BL8, and they scale with resolution because finer cells meet
            // more such configurations.
            //
            // Opaque, they are invisible — the extra sheet is inside, behind
            // a wall. At 50% every one of them accumulates and reads as a
            // small hard-edged patch a few shades darker: "blotchy", Marc,
            // 2026-12-12. `SurfaceBuilder.Manifoldness` proved it by
            // deleting the triangles that touch a seam edge, which left
            // HOLES of the same shape in the same places.
            //
            // So the cell's inside corners are grouped into connected
            // regions and each region gets its own vertex, placed at the
            // average of ITS crossings. Two sheets, two vertices, nothing
            // to pinch.
            var parent = Array(0..<8)
            func find(_ x: Int) -> Int {
                var r = x
                while parent[r] != r { r = parent[r] }
                var c = x
                while parent[c] != c { let n = parent[c]; parent[c] = r; c = n }
                return r
            }
            func union(_ x: Int, _ y: Int) {
                let a = find(x), b = find(y)
                if a != b { parent[a] = b }
            }
            // Along a cube edge, two inside corners are one region.
            for (a, b) in edgeCorners
            where values[a] < iso && values[b] < iso {
                union(a, b)
            }
            // **AND ACROSS A FACE, BY THE ASYMPTOTIC DECIDER.**
            //
            // Two inside corners diagonally opposite on a face may or may
            // not be joined there, and the cell cannot decide it alone: the
            // cell on the other side of that face sees the same four values
            // and must reach the SAME answer, or one of them joins the
            // sheets and the other does not, and the mesh opens a crack
            // where they disagree. A hole is worse than a pinch, and it is
            // the trap this whole approach sets.
            //
            // The decider reads only the face's own four values, so both
            // cells get the same answer by construction. It is the sign of
            // the bilinear saddle between them — where the interpolated
            // field is stationary on that face — which is the exact answer
            // for a trilinear field rather than a convention.
            for face in faceCorners {
                let f = face.map { values[$0] - iso }
                let insideMask = f.map { $0 < 0 }
                guard insideMask.filter({ $0 }).count == 2 else { continue }
                // Diagonal, not adjacent: 0 with 2, or 1 with 3.
                let which: (Int, Int)
                if insideMask[0] && insideMask[2] { which = (0, 2) }
                else if insideMask[1] && insideMask[3] { which = (1, 3) }
                else { continue }
                let other = which == (0, 2) ? (1, 3) : (0, 2)
                let num = f[which.0] * f[which.1] - f[other.0] * f[other.1]
                let den = f[which.0] + f[which.1] - f[other.0] - f[other.1]
                guard abs(den) > 1e-12 else { continue }
                // The saddle sits on the inside corners' side: one sheet.
                if num / den < 0 { union(face[which.0], face[which.1]) }
            }

            // Each crossed edge belongs to the region of its INSIDE end.
            var crossingsFor: [Int: [SIMD3<Float>]] = [:]
            var edgesFor: [Int: [Int]] = [:]
            for (e, pair) in edgeCorners.enumerated() {
                let (a, b) = pair
                let va = values[a], vb = values[b]
                guard (va < iso) != (vb < iso) else { continue }
                let t = (iso - va) / (vb - va)
                let pa = SIMD3<Float>(cornerOffsets[a])
                let pb = SIMD3<Float>(cornerOffsets[b])
                let region = find(va < iso ? a : b)
                crossingsFor[region, default: []].append(pa + (pb - pa) * t)
                edgesFor[region, default: []].append(e)
            }
            guard !crossingsFor.isEmpty else { continue }

            // Whole-cell central difference, the fallback when the
            // half-voxel probe steps outside the allocated bricks.
            func grad(_ axis: Int) -> Float {
                var lo = cell, hi = cell
                if axis == 0 { lo.x -= 1; hi.x += 1 }
                else if axis == 1 { lo.y -= 1; hi.y += 1 }
                else { lo.z -= 1; hi.z += 1 }
                let a = field(lo), b = field(hi)
                if let a, let b { return b - a }
                let here = field(cell)
                if let b, let here { return b - here }
                if let a, let here { return here - a }
                return 0
            }

            var slots = [UInt32](repeating: .max, count: 12)
            for (region, points) in crossingsFor {
                var sum = SIMD3<Float>.zero
                for q in points { sum += q }
                let local = sum / Float(points.count)
                let world = sdf.origin
                          + (SIMD3<Float>(cell) + local) * sdf.voxelSize
                let h = sdf.voxelSize * 0.5
                func slope(_ axis: Int) -> Float? {
                    var lo = world, hi = world
                    if axis == 0 { lo.x -= h; hi.x += h }
                    else if axis == 1 { lo.y -= h; hi.y += h }
                    else { lo.z -= h; hi.z += h }
                    guard let a = sdf.sample(at: lo),
                          let b = sdf.sample(at: hi) else { return nil }
                    return b - a
                }
                var nrm: SIMD3<Float>
                if let gx = slope(0), let gy = slope(1), let gz = slope(2),
                   simd_length(SIMD3(gx, gy, gz)) > 1e-6 {
                    nrm = SIMD3(gx, gy, gz)
                } else {
                    nrm = SIMD3<Float>(grad(0), grad(1), grad(2))
                }
                let len = simd_length(nrm)
                nrm = len > 1e-6 ? nrm / len : SIMD3(0, 0, 1)

                let index = UInt32(mesh.positions.count)
                mesh.positions.append(world)
                mesh.normals.append(nrm)
                for e in edgesFor[region] ?? [] { slots[e] = index }
            }
            vertexAt[cell] = slots
            crossed.append(cell)
        } } }

        // Quads between adjacent crossed cells, two triangles each.
        // **A QUAD BELONGS TO A LATTICE EDGE THAT CROSSES THE SURFACE,
        // NOT TO FOUR CELLS THAT HAPPEN TO BE NEIGHBOURS.**
        //
        // This loop used to emit a quad whenever all four cells around an
        // edge had a vertex, without ever asking whether that edge crosses
        // the isosurface. Four crossed cells sit around a NON-crossing
        // edge wherever the surface folds back near itself — in a pocket,
        // between a side chain and the wall behind it, anywhere two sheets
        // pass within a cell of each other — and every one of those got a
        // spurious quad bridging the two sheets.
        //
        // On 1CRN that was 3,226 of 43,436 edges carrying more than two
        // triangles: 7.4% of the surface was sheets meeting along an edge,
        // which a closed surface cannot have. None of it is visible while
        // the surface is opaque, because the bridges are inside it. Draw
        // the same mesh at 50% and each one accumulates and reads as a
        // small hard-edged patch a few shades darker — "blotchy", which is
        // the word Marc used for GAWP's surfaces on 2026-12-12, and which
        // `smoothingNormals` could not fix because it is geometry and not
        // shading.
        //
        // The sign test is the whole fix, and it is what Surface Nets
        // says to do: for each of the three lattice edges leaving the far
        // corner of this cell, emit the quad only if the field changes
        // sign along it, and wind it by the direction of that change so
        // every face of the surface points the same way.
        for cell in crossed {
            guard vertexAt[cell] != nil else { continue }
            for axis in 0..<3 {
                var a = cell, b = cell, c = cell
                // The lattice edge the four cells share runs into the
                // corner at cell + (1,1,1) along this axis.
                let far = cell &+ SIMD3<Int32>(1, 1, 1)
                var near = far
                switch axis {
                case 0:
                    a.y += 1; b.y += 1; b.z += 1; c.z += 1
                    near.x -= 1
                case 1:
                    a.x += 1; b.x += 1; b.z += 1; c.z += 1
                    near.y -= 1
                default:
                    a.x += 1; b.x += 1; b.y += 1; c.y += 1
                    near.z -= 1
                }
                guard let fNear = field(near), let fFar = field(far),
                      (fNear < iso) != (fFar < iso) else { continue }
                // **THE VERTEX OF THE SHEET THIS LATTICE EDGE IS ON.**
                //
                // Each of the four cells round this edge may now hold two
                // vertices, and the quad must take the one belonging to the
                // sheet that crosses THIS edge — the other is a different
                // sheet passing through the same cell. Taking "the cell's
                // vertex" is what tied them together in the first place.
                //
                // The lattice edge runs from `near` to `far`, and those are
                // two corners of each of the four cells, at a different
                // local index in each. `slot` finds it.
                func slot(_ c: SIMD3<Int32>) -> UInt32? {
                    guard let table = vertexAt[c],
                          let e = cubeEdge(of: c, from: near, to: far)
                    else { return nil }
                    let v = table[e]
                    return v == .max ? nil : v
                }
                guard let v0 = slot(cell), let v1 = slot(a),
                      let v2 = slot(b), let v3 = slot(c) else { continue }
                if fNear < iso {
                    mesh.indices.append(contentsOf: [v0, v1, v2])
                    mesh.indices.append(contentsOf: [v0, v2, v3])
                } else {
                    mesh.indices.append(contentsOf: [v0, v2, v1])
                    mesh.indices.append(contentsOf: [v0, v3, v2])
                }
            }
        }
        // **THERE IS NO SMOOTHING PASS, AND THE REASON IS A NUMBER.**
        //
        // Marc, 2026-12-07: *"Surfaces need to be smoother and less
        // bobbly"*. A Taubin pass over this mesh was the obvious answer and
        // was written, measured and removed the same hour: on a single atom,
        // whose surface is exactly a sphere, the mesh's own radial error is
        // 0.013 Å rms on a 0.4 Å grid, and four passes took it to 0.011 Å
        // while making the WORST vertex slightly worse. There was nothing
        // for it to smooth. `SolventSurfaceTests.singleAtomIsASphere`
        // tolerates a whole voxel of error and so reads as though there
        // might be; there is not.
        //
        // What was actually wrong sat one layer down, in `SolventExcluded`,
        // and was a systematic 7.4% inflation rather than roughness. The
        // lumps that remain are the molecular surface itself — a union of
        // spheres rolled by a probe is bumpy at the atomic scale because
        // the molecule is.
        return mesh
    }

}
