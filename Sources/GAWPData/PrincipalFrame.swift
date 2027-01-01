import Foundation
import simd

/// **THE BROADEST FACE OF A SET OF POINTS** — the direction they are
/// spread widest along, the second widest square to it, and the thinnest
/// toward the viewer — as a basis.
///
/// Written 2027-01-01 for `tile`, which lays objects out across that
/// face, and found then that `Camera.orient` — described as this — did
/// not compute it (the numbers are in BENCHMARKS.md under that date).
/// Marc chose to correct the camera, so this is now the one routine:
/// the opening view and the grid cannot disagree about which way is
/// across. It is checked against the definition (`PrincipalFrameTests`):
/// nothing left between the axes, and no direction wider than the first.
public enum PrincipalFrame {

    /// Right, up and forward, as the columns; nil for fewer than three
    /// points, which have no face.
    ///
    /// Each axis is an eigenvector, and an eigenvector has no sign. So
    /// that the same atoms always give the same picture, each of the
    /// first two points the way its largest component is positive, and
    /// the third is their cross product.
    public static func broadest(_ points: [SIMD3<Float>]) -> simd_float3x3? {
        guard points.count >= 3 else { return nil }
        var centre = SIMD3<Double>.zero
        for p in points { centre += SIMD3<Double>(p) }
        centre /= Double(points.count)
        var a = [[Double]](repeating: [0, 0, 0], count: 3)
        for p in points {
            let d = SIMD3<Double>(p) - centre
            let v = [d.x, d.y, d.z]
            for i in 0..<3 { for j in 0..<3 { a[i][j] += v[i] * v[j] } }
        }
        let n = Double(points.count)
        for i in 0..<3 { for j in 0..<3 { a[i][j] /= n } }

        // Cyclic Jacobi on a symmetric 3×3. Each rotation zeroes one
        // off-diagonal pair exactly; the sum of the squares of the rest
        // falls every time, so it ends.
        var v: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        for _ in 0..<64 {
            let off = abs(a[0][1]) + abs(a[0][2]) + abs(a[1][2])
            let scale = abs(a[0][0]) + abs(a[1][1]) + abs(a[2][2])
            if off <= 1e-12 * max(scale, 1e-300) { break }
            for (p, q) in [(0, 1), (0, 2), (1, 2)] where a[p][q] != 0 {
                let theta = (a[q][q] - a[p][p]) / (2 * a[p][q])
                let t = (theta >= 0 ? 1.0 : -1.0)
                    / (abs(theta) + (theta * theta + 1).squareRoot())
                let c = 1 / (t * t + 1).squareRoot(), s = t * c
                for k in 0..<3 {            // columns p and q of a
                    let akp = a[k][p], akq = a[k][q]
                    a[k][p] = c * akp - s * akq
                    a[k][q] = s * akp + c * akq
                }
                for k in 0..<3 {            // rows p and q of a
                    let apk = a[p][k], aqk = a[q][k]
                    a[p][k] = c * apk - s * aqk
                    a[q][k] = s * apk + c * aqk
                }
                for k in 0..<3 {            // the vectors, as columns of v
                    let vkp = v[k][p], vkq = v[k][q]
                    v[k][p] = c * vkp - s * vkq
                    v[k][q] = s * vkp + c * vkq
                }
            }
        }
        var axes = (0..<3).map { j in
            (value: a[j][j], axis: SIMD3<Double>(v[0][j], v[1][j], v[2][j]))
        }
        axes.sort { $0.value > $1.value }
        let right = facing(simd_normalize(axes[0].axis))
        var up = facing(simd_normalize(axes[1].axis))
        let forward = simd_normalize(simd_cross(right, up))
        up = simd_normalize(simd_cross(forward, right))
        return simd_float3x3(columns: (SIMD3<Float>(right), SIMD3<Float>(up),
                                       SIMD3<Float>(forward)))
    }

    /// The same with `up` given — a duplex's axis, a kinase's N-lobe —
    /// and the widest direction square to it across.
    public static func broadest(_ points: [SIMD3<Float>],
                                up hint: SIMD3<Float>?) -> simd_float3x3? {
        guard let hint, simd_length(hint) > 1e-6, points.count >= 3 else {
            return broadest(points)
        }
        let up = simd_normalize(SIMD3<Double>(hint))
        var centre = SIMD3<Double>.zero
        for p in points { centre += SIMD3<Double>(p) }
        centre /= Double(points.count)
        var e0 = simd_cross(up, SIMD3<Double>(0, 0, 1))
        if simd_length(e0) < 1e-3 { e0 = simd_cross(up, SIMD3<Double>(1, 0, 0)) }
        e0 = simd_normalize(e0)
        let e1 = simd_normalize(simd_cross(up, e0))
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for p in points {
            let d = SIMD3<Double>(p) - centre
            let x = simd_dot(d, e0), y = simd_dot(d, e1)
            sxx += x * x; syy += y * y; sxy += x * y
        }
        // The principal angle of a symmetric 2×2.
        let angle = 0.5 * atan2(2 * sxy, sxx - syy)
        // NOT turned to face a fixed way, as the unhinted axes are: this
        // is the arithmetic the camera has always used when `up` is
        // known, sign and all, and turning it would show the back of
        // every kinase that has opened from the front.
        var right = simd_normalize(cos(angle) * e0 + sin(angle) * e1)
        let forward = simd_normalize(simd_cross(right, up))
        right = simd_normalize(simd_cross(up, forward))
        return simd_float3x3(columns: (SIMD3<Float>(right), SIMD3<Float>(up),
                                       SIMD3<Float>(forward)))
    }

    /// The vector or its opposite, whichever has its largest component
    /// positive.
    private static func facing(_ d: SIMD3<Double>) -> SIMD3<Double> {
        let m = [d.x, d.y, d.z]
        let big = m.max { abs($0) < abs($1) } ?? 0
        return big < 0 ? -d : d
    }
}
