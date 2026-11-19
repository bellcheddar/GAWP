// Triangulating the sparse signed-distance field.
//
// `SparseSDF` has been complete on the CPU for some time — allocate, compute,
// sample — and nothing turned it into geometry, so `as surface` was a style
// the grammar accepted and the renderer could not draw. This is the missing
// half.
//
// SURFACE NETS, NOT MARCHING CUBES. Marching cubes needs a 256-entry edge
// table and a 256x16 triangle table: a large block of transcribed constants
// where a single wrong entry produces holes that only appear on some
// molecules, at some isolevels. Surface nets needs no tables at all — one
// vertex per cell that straddles the isolevel, placed at the centroid of its
// edge crossings, then quads between adjacent cells. The meshes are slightly
// smoother and markedly less likely to be subtly wrong, which matters more
// for a figure that goes into a paper than a few per cent of triangle count.

import Foundation
import simd

/// Builds a triangle mesh from a `SparseSDF`.
public enum SurfaceNets {

    /// One vertex per straddling cell, in `RibbonMesh`'s own layout:
    /// interleaved float4 (position.xyz, colourIndex) + float4 (normal.xyz, 0).
    /// Sharing the layout means sharing the pipeline — the surface needs no
    /// new shader, no new buffer binding and no renderer change.
    public struct Mesh: Sendable {
        public var vertices: [Float] = []
        public var indices: [UInt32] = []
        public var vertexCount: Int { vertices.count / 8 }
        public var triangleCount: Int { indices.count / 3 }
    }

    /// Triangulates the field at `isoLevel`.
    ///
    /// `colourFor` maps a world position to a palette index, so a surface can
    /// be coloured by whatever the script said — by chain, by element, by a
    /// single colour — without the mesh knowing which.
    public static func build(_ sdf: SparseSDF,
                             isoLevel: Float = 0,
                             colourFor: (SIMD3<Float>) -> UInt8 = { _ in 0 })
        -> Mesh {
        let d = SDFBrick.dimension
        // Global integer sample coordinate -> value. Built once: the sparse
        // bricks are a dictionary and probing them per corner, eight times per
        // cell, is the whole cost of this function otherwise.
        var field: [SIMD3<Int32>: Float] = [:]
        field.reserveCapacity(sdf.brickCount * SDFBrick.sampleCount)
        for (k, brick) in sdf.bricks {
            let base = k &* Int32(d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        let o = (z * d + y) * d + x
                        field[base &+ SIMD3<Int32>(Int32(x), Int32(y),
                                                   Int32(z))] = brick.samples[o]
                    }
                }
            }
        }
        guard !field.isEmpty else { return Mesh() }

        // The eight corners of a cell, and the twelve edges as corner pairs.
        let corner: [SIMD3<Int32>] = [
            SIMD3(0,0,0), SIMD3(1,0,0), SIMD3(0,1,0), SIMD3(1,1,0),
            SIMD3(0,0,1), SIMD3(1,0,1), SIMD3(0,1,1), SIMD3(1,1,1),
        ]
        let edge: [(Int, Int)] = [
            (0,1),(2,3),(4,5),(6,7),
            (0,2),(1,3),(4,6),(5,7),
            (0,4),(1,5),(2,6),(3,7),
        ]

        func world(_ g: SIMD3<Int32>) -> SIMD3<Float> {
            sdf.origin + SIMD3<Float>(g) * sdf.voxelSize
        }

        var mesh = Mesh()
        var vertexAt: [SIMD3<Int32>: UInt32] = [:]

        // Pass 1 — a vertex for every cell the surface crosses.
        for g in field.keys {
            var values = [Float](repeating: 0, count: 8)
            var inside = 0
            var complete = true
            for i in 0..<8 {
                guard let v = field[g &+ corner[i]] else {
                    complete = false; break
                }
                values[i] = v
                if v < isoLevel { inside += 1 }
            }
            // A cell missing corners sits at the edge of the allocated bricks,
            // where the field is undefined rather than empty. Skipping it
            // leaves a boundary hole at the far side of the probe shell, which
            // no isolevel a user can reach ever exposes.
            guard complete, inside > 0, inside < 8 else { continue }

            var sum = SIMD3<Float>.zero
            var crossings: Float = 0
            for (a, b) in edge {
                let va = values[a], vb = values[b]
                guard (va < isoLevel) != (vb < isoLevel) else { continue }
                // Linear interpolation to the crossing. The denominator cannot
                // be zero: the signs differ, so the values do.
                let t = (isoLevel - va) / (vb - va)
                let pa = SIMD3<Float>(corner[a]), pb = SIMD3<Float>(corner[b])
                sum += pa + (pb - pa) * t
                crossings += 1
            }
            guard crossings > 0 else { continue }
            let localCentroid = sum / crossings
            let p = sdf.origin
                + (SIMD3<Float>(g) + localCentroid) * sdf.voxelSize

            // The normal is the field's gradient by central differences, which
            // is what makes a surface-nets mesh shade smoothly despite being
            // one vertex per cell.
            var n = SIMD3<Float>.zero
            for axis in 0..<3 {
                var step = SIMD3<Int32>.zero
                step[axis] = 1
                let hi = field[g &+ step] ?? values[0]
                let lo = field[g &- step] ?? values[0]
                n[axis] = hi - lo
            }
            let len = simd_length(n)
            // Degenerate gradients happen in perfectly flat regions of the
            // field; an arbitrary unit normal there is better than a NaN.
            let normal = len > 1e-6 ? n / len : SIMD3<Float>(0, 1, 0)

            vertexAt[g] = UInt32(mesh.vertices.count / 8)
            mesh.vertices.append(contentsOf: [
                p.x, p.y, p.z, Float(colourFor(p)),
                normal.x, normal.y, normal.z, 0,
            ])
        }

        // Pass 2 — quads. Each of the three axis-aligned edges leaving a cell
        // is shared by four cells; when the field changes sign along it, those
        // four vertices form a quad.
        for (g, _) in vertexAt {
            guard let v0 = field[g] else { continue }
            for axis in 0..<3 {
                var step = SIMD3<Int32>.zero
                step[axis] = 1
                guard let v1 = field[g &+ step] else { continue }
                guard (v0 < isoLevel) != (v1 < isoLevel) else { continue }

                // The two axes perpendicular to this edge.
                let a = (axis + 1) % 3, b = (axis + 2) % 3
                var da = SIMD3<Int32>.zero; da[a] = 1
                var db = SIMD3<Int32>.zero; db[b] = 1
                guard let q0 = vertexAt[g],
                      let q1 = vertexAt[g &- da],
                      let q2 = vertexAt[g &- da &- db],
                      let q3 = vertexAt[g &- db] else { continue }

                // WINDING FOLLOWS THE FIELD. If the inside is on the far side
                // of the edge the quad must be reversed, or half the surface
                // faces away and renders black under any lighting — the
                // classic symptom of a contouring bug, and one that looks like
                // a shading problem rather than a geometry one.
                if v0 < isoLevel {
                    mesh.indices.append(contentsOf: [q0, q1, q2, q0, q2, q3])
                } else {
                    mesh.indices.append(contentsOf: [q0, q2, q1, q0, q3, q2])
                }
            }
        }
        return mesh
    }
}
