// The solvent-EXCLUDED surface, which is the one people mean.
//
// `SparseSDF` computes the union of probe-expanded spheres. At isolevel zero
// that is the solvent-ACCESSIBLE surface: the locus of probe CENTRES. It is a
// real surface with real uses — burial, accessibility, SASA — but it is not
// what a structural biologist means by "show the surface", and it does not
// look like one. Every atom bulges through it and crevices a water could never
// enter stay open.
//
// The solvent-EXCLUDED surface is the locus of the probe's NEAR side: what a
// rolling water molecule actually touches. It is smooth, it bridges clefts
// narrower than the probe, and it is what PyMOL, ChimeraX and Mol* all draw by
// default.
//
// Shipping SAS under the name "surface" would be precisely the plausible wrong
// answer R2 forbids — the more so because the two are similar enough to pass
// inspection and different enough to change what a figure claims about a
// binding site.
//
// THE CONSTRUCTION. A probe centre may sit anywhere the SAS field is
// non-negative. A point is solvent if some valid centre is within one probe
// radius of it. So the excluded solid is the set of points FURTHER than a
// probe radius from every valid centre, and
//
//     SES(p) = probeRadius - distance(p, { q : SAS(q) >= 0 })
//
// is negative inside the molecule, matching the sign convention of the field
// it is derived from. The distance term is a Euclidean distance transform
// seeded on the solvent region.

import Foundation
import simd

public enum SolventExcluded {

    /// Rewrites a SAS field in place as a solvent-excluded field.
    ///
    /// The transform runs over a dense scratch grid spanning the allocated
    /// bricks. That is deliberate and bounded: the bricks already hug the
    /// molecule's shell, and a chamfer sweep needs ordered neighbour access
    /// that a hash of bricks cannot give cheaply. For a 76-residue protein the
    /// scratch is a few megabytes. **For a capsid it would not be**, which is
    /// why `maximumCells` refuses rather than quietly thrashing — a surface
    /// that takes a minute and 30 GB is not a feature.
    @discardableResult
    public static func apply(to sdf: inout SparseSDF,
                             probeRadius: Float,
                             maximumCells: Int = 64_000_000) -> Bool {
        let d = SDFBrick.dimension
        guard !sdf.bricks.isEmpty else { return false }

        var lo = SIMD3<Int32>(repeating: .max)
        var hi = SIMD3<Int32>(repeating: .min)
        for k in sdf.bricks.keys {
            lo = simd_min(lo, k)
            hi = simd_max(hi, k)
        }
        let spanK = (hi &- lo) &+ SIMD3<Int32>(repeating: 1)
        let dim = (x: Int(spanK.x) * d, y: Int(spanK.y) * d,
                   z: Int(spanK.z) * d)
        let total = dim.x * dim.y * dim.z
        guard total > 0, total <= maximumCells else { return false }

        // Seeded at the solvent region: distance 0 where a probe centre may
        // sit, "infinite" elsewhere. Cells outside every allocated brick are
        // solvent too — they are outside the probe-expanded molecule by
        // construction — so the grid's own border seeds the sweep correctly
        // and no special boundary case is needed.
        let far = Float(total) * sdf.voxelSize * 4
        var dist = [Float](repeating: far, count: total)
        func index(_ x: Int, _ y: Int, _ z: Int) -> Int {
            (z * dim.y + y) * dim.x + x
        }
        for (k, brick) in sdf.bricks {
            let bk = k &- lo
            let base = (x: Int(bk.x) * d, y: Int(bk.y) * d, z: Int(bk.z) * d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        let o = (z * d + y) * d + x
                        if brick.samples[o] >= 0 {
                            dist[index(base.x + x, base.y + y, base.z + z)] = 0
                        }
                    }
                }
            }
        }
        // Unallocated cells inside the bounding box: solvent, because a brick
        // exists wherever an atom's probe-expanded sphere reaches.
        var allocated = [Bool](repeating: false, count: total)
        for k in sdf.bricks.keys {
            let bk = k &- lo
            let base = (x: Int(bk.x) * d, y: Int(bk.y) * d, z: Int(bk.z) * d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        allocated[index(base.x + x, base.y + y,
                                        base.z + z)] = true
                    }
                }
            }
        }
        for i in 0..<total where !allocated[i] { dist[i] = 0 }

        // Chamfer sweep: forward then backward, with 3x3x3 neighbour weights.
        // Exact Euclidean would need a Felzenszwalb pass per axis; chamfer is
        // within a few per cent at this voxel size, and the error is far below
        // the probe radius it is compared against.
        let v = sdf.voxelSize
        let w1 = v, w2 = v * 1.4142135, w3 = v * 1.7320508
        func weight(_ dx: Int, _ dy: Int, _ dz: Int) -> Float {
            switch abs(dx) + abs(dy) + abs(dz) {
            case 1: w1
            case 2: w2
            default: w3
            }
        }
        var forward: [(Int, Int, Int)] = []
        var backward: [(Int, Int, Int)] = []
        for dz in -1...1 {
            for dy in -1...1 {
                for dx in -1...1 {
                    let order = dz * 100 + dy * 10 + dx
                    if order < 0 { forward.append((dx, dy, dz)) }
                    if order > 0 { backward.append((dx, dy, dz)) }
                }
            }
        }
        func sweep(_ offsets: [(Int, Int, Int)], reversed: Bool) {
            let zs = reversed ? Array((0..<dim.z).reversed()) : Array(0..<dim.z)
            let ys = reversed ? Array((0..<dim.y).reversed()) : Array(0..<dim.y)
            let xs = reversed ? Array((0..<dim.x).reversed()) : Array(0..<dim.x)
            for z in zs {
                for y in ys {
                    for x in xs {
                        let here = index(x, y, z)
                        var best = dist[here]
                        if best == 0 { continue }
                        for (dx, dy, dz) in offsets {
                            let nx = x + dx, ny = y + dy, nz = z + dz
                            guard nx >= 0, nx < dim.x, ny >= 0, ny < dim.y,
                                  nz >= 0, nz < dim.z else { continue }
                            let cand = dist[index(nx, ny, nz)]
                                + weight(dx, dy, dz)
                            if cand < best { best = cand }
                        }
                        dist[here] = best
                    }
                }
            }
        }
        sweep(forward, reversed: false)
        sweep(backward, reversed: true)

        // SES(p) = probe - distance(p, solvent). Negative inside, so the same
        // isolevel and the same triangulator work unchanged.
        for (k, var brick) in sdf.bricks {
            let bk = k &- lo
            let base = (x: Int(bk.x) * d, y: Int(bk.y) * d, z: Int(bk.z) * d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        let o = (z * d + y) * d + x
                        brick.samples[o] = probeRadius
                            - dist[index(base.x + x, base.y + y, base.z + z)]
                    }
                }
            }
            sdf.insert(brick)
        }
        return true
    }
}
