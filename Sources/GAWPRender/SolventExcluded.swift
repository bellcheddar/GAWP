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

        // **EXACT EUCLIDEAN, NOT CHAMFER, AND THE DIFFERENCE IS 7% OF THE
        // MOLECULE.**
        //
        // This was a 3x3x3 chamfer sweep with <1, √2, √3> weights, under a
        // note saying chamfer is "within a few per cent at this voxel size,
        // and the error is far below the probe radius it is compared
        // against". The second half is the part that does not follow: the
        // distance is compared against the probe, so a few per cent OF THE
        // DISTANCE lands as a few per cent of the probe on the surface's
        // position, and it lands there in one direction only — a chamfer
        // path metric can never be shorter than the straight line, so every
        // distance is an over-estimate and the contour sits too far out.
        //
        // Measured 2026-12-07, one carbon on a 0.4 Å grid, whose excluded
        // surface is exactly a sphere of its own 1.70 Å radius: the mesh came
        // back at a mean radius of 1.826 Å. The figure was drawing every
        // atom 0.126 Å too fat, which is 7.4%, everywhere, in every surface
        // GAWP has produced.
        //
        // Felzenszwalb–Huttenlocher instead: three separable passes over
        // squared distances, each a lower envelope of parabolas, exact and
        // still O(cells). It is the pass the note said would be needed.
        let v = sdf.voxelSize
        let big: Float = 1e18
        var d2 = [Float](repeating: big, count: total)
        for i in 0..<total where dist[i] == 0 { d2[i] = 0 }

        // The 1-D transform, in grid units, over a strided run.
        var f = [Float](), parabola = [Int](), boundary = [Float]()
        func transform(count n: Int, _ at: (Int) -> Int) {
            guard n > 0 else { return }
            f.removeAll(keepingCapacity: true)
            for q in 0..<n { f.append(d2[at(q)]) }
            if parabola.count < n { parabola = [Int](repeating: 0, count: n) }
            if boundary.count < n + 1 {
                boundary = [Float](repeating: 0, count: n + 1)
            }
            var k = 0
            parabola[0] = 0
            boundary[0] = -big
            boundary[1] = big
            for q in 1..<n {
                var s: Float = 0
                while true {
                    let vq = Float(parabola[k])
                    let fq = Float(q)
                    s = ((f[q] + fq * fq) - (f[parabola[k]] + vq * vq))
                        / (2 * fq - 2 * vq)
                    if s <= boundary[k], k > 0 { k -= 1 } else { break }
                }
                if s <= boundary[k], k == 0 {
                    parabola[0] = q
                } else {
                    k += 1
                    parabola[k] = q
                    boundary[k] = s
                    boundary[k + 1] = big
                }
            }
            k = 0
            for q in 0..<n {
                while boundary[k + 1] < Float(q) { k += 1 }
                let gap = Float(q - parabola[k])
                d2[at(q)] = gap * gap + f[parabola[k]]
            }
        }

        for z in 0..<dim.z {
            for y in 0..<dim.y {
                transform(count: dim.x) { index($0, y, z) }
            }
        }
        for z in 0..<dim.z {
            for x in 0..<dim.x {
                transform(count: dim.y) { index(x, $0, z) }
            }
        }
        for y in 0..<dim.y {
            for x in 0..<dim.x {
                transform(count: dim.z) { index(x, y, $0) }
            }
        }
        for i in 0..<total {
            dist[i] = d2[i] >= big ? big : d2[i].squareRoot() * v
        }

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
