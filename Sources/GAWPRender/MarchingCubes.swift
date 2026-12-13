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
        var vertexFor: [SIMD3<Int32>: UInt32] = [:]
        var crossed: [SIMD3<Int32>] = []

        func field(_ g: SIMD3<Int32>) -> Float? {
            let p = sdf.origin + SIMD3<Float>(g) * sdf.voxelSize
            return sdf.sample(at: p)
        }

        // Every cell that any brick covers.
        let d = Int32(SDFBrick.dimension)
        var cells = Set<SIMD3<Int32>>()
        for key in sdf.bricks.keys {
            let base = key &* SIMD3<Int32>(repeating: d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        cells.insert(base &+ SIMD3<Int32>(x, y, z))
                    }
                }
            }
        }

        for cell in cells.sorted(by: { ($0.z, $0.y, $0.x) < ($1.z, $1.y, $1.x) }) {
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

            // Average the edge crossings — the Surface Nets vertex.
            var sum = SIMD3<Float>.zero
            var n = 0
            for (a, b) in edgeCorners {
                let va = values[a], vb = values[b]
                guard (va < iso) != (vb < iso) else { continue }
                let t = (iso - va) / (vb - va)
                let pa = SIMD3<Float>(cornerOffsets[a])
                let pb = SIMD3<Float>(cornerOffsets[b])
                sum += pa + (pb - pa) * t
                n += 1
            }
            guard n > 0 else { continue }
            let local = sum / Float(n)
            let world = sdf.origin
                      + (SIMD3<Float>(cell) + local) * sdf.voxelSize

            // Central-difference normal, which the exporter needs for shading.
            // Central difference where both neighbours exist, ONE-SIDED where
            // only one does. Returning zero at a brick boundary left a
            // degenerate normal and the fallback (0,0,1) pointed the wrong way
            // over much of the surface — and a sphere's surface often sits
            // exactly at a brick edge, so this was not a rare case.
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
            // **AT THE VERTEX, NOT AT THE CELL — 2026-12-12.**
            //
            // Marc: *"Surfaces still look messy, poor quality, and not
            // smooth or consistent enough. I can see triangular facets and
            // jagged transitions between colors."*
            //
            // `grad` above samples the field at `cell ± 1`: integer
            // lattice points. The Surface Nets vertex sits SOMEWHERE
            // INSIDE that cell, at `local`, and every vertex in a cell
            // therefore received the same normal no matter where in the
            // cell it was — a normal quantised to the voxel lattice. That
            // is a flat-shaded cell wearing a smooth mesh, and it is
            // exactly what a triangular facet looks like.
            //
            // `sdf.sample(at:)` takes a continuous point, so the gradient
            // can be taken AT the vertex. Half a voxel each way: smaller
            // tightens the normal to the true surface, and too small
            // starts measuring the sampler's own interpolation error
            // rather than the field.
            //
            // The lattice gradient stays as the fallback. It is the one
            // that works at a brick boundary, where `sample` returns nil
            // on one side and a one-sided difference is all there is —
            // the case the note above this was written for.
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

            vertexFor[cell] = UInt32(mesh.positions.count)
            mesh.positions.append(world)
            mesh.normals.append(nrm)
            crossed.append(cell)
        }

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
            guard let v0 = vertexFor[cell] else { continue }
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
                guard let v1 = vertexFor[a], let v2 = vertexFor[b],
                      let v3 = vertexFor[c] else { continue }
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
