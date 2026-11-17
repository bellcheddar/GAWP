// Rigid transforms and optimal superposition.
//
// Alignment in GAWP never moves coordinates (`GRAMMAR.md` §9), so a transform
// is a first-class value that is recorded, frozen into the script, and applied
// at draw time. That makes `Transform` part of the data model rather than a
// transient in an align routine.
//
// Superposition uses Horn's quaternion method rather than an SVD. Two reasons:
// it needs no linear-algebra dependency on the file-open path, and it cannot
// produce a reflection. The SVD route has to check det(R) and flip the third
// singular vector when it is negative; forget that check and a structure
// silently aligns to its own mirror image, which is a wrong answer that looks
// plausible. The quaternion route makes the error unrepresentable.

import Foundation

/// A rigid transform: rotation then translation. Stored row-major 3x4.
public struct Transform: Sendable, Equatable {
    /// Row-major 3x3: r00 r01 r02 | r10 r11 r12 | r20 r21 r22.
    /// An array rather than a 9-tuple because Swift synthesises Equatable for
    /// tuples only up to six elements, and a transform must compare exactly to
    /// be frozen into a script.
    public var rotation: [Float]
    /// SIMD3 rather than a 3-tuple: tuples cannot conform to protocols in
    /// Swift at all, so a tuple here would block Equatable synthesis — and a
    /// transform has to compare exactly to be frozen into a script.
    public var translation: SIMD3<Float>

    public static let identity = Transform(
        rotation: [1, 0, 0, 0, 1, 0, 0, 0, 1], translation: .zero)

    public var isIdentity: Bool { self == .identity }

    public func apply(x: Float, y: Float, z: Float) -> SIMD3<Float> {
        let r = rotation
        return SIMD3(r[0] * x + r[1] * y + r[2] * z + translation.x,
                     r[3] * x + r[4] * y + r[5] * z + translation.y,
                     r[6] * x + r[7] * y + r[8] * z + translation.z)
    }

    /// The exact inverse of a rigid transform: R^T and -R^T t. Because the
    /// rotation is orthogonal this is exact rather than a solve, which is what
    /// lets `unalign` restore coordinates bit for bit.
    public func inverted() -> Transform {
        let r = rotation
        let rt = [r[0], r[3], r[6], r[1], r[4], r[7], r[2], r[5], r[8]]
        let t = translation
        return Transform(
            rotation: rt,
            translation: SIMD3(-(rt[0] * t.x + rt[1] * t.y + rt[2] * t.z),
                               -(rt[3] * t.x + rt[4] * t.y + rt[5] * t.z),
                               -(rt[6] * t.x + rt[7] * t.y + rt[8] * t.z)))
    }

    /// Applies `self` after `other`.
    public func concatenated(with other: Transform) -> Transform {
        let a = rotation, b = other.rotation
        var r = [Float](repeating: 0, count: 9)
        for i in 0..<3 {
            for j in 0..<3 {
                r[i*3 + j] = a[i*3] * b[j] + a[i*3 + 1] * b[3 + j] + a[i*3 + 2] * b[6 + j]
            }
        }
        let ot = other.translation
        return Transform(rotation: r, translation: apply(x: ot.x, y: ot.y, z: ot.z))
    }

    /// From a unit quaternion (w, x, y, z).
    public init(quaternion q: (w: Double, x: Double, y: Double, z: Double),
                translation t: SIMD3<Float> = .zero) {
        let (w, x, y, z) = q
        rotation = [
            Float(1 - 2 * (y*y + z*z)), Float(2 * (x*y - w*z)),     Float(2 * (x*z + w*y)),
            Float(2 * (x*y + w*z)),     Float(1 - 2 * (x*x + z*z)), Float(2 * (y*z - w*x)),
            Float(2 * (x*z - w*y)),     Float(2 * (y*z + w*x)),     Float(1 - 2 * (x*x + y*y))]
        translation = t
    }

    public init(rotation: [Float], translation: SIMD3<Float>) {
        precondition(rotation.count == 9, "a rotation is 9 row-major values")
        self.rotation = rotation
        self.translation = translation
    }

    /// The 12 values in the order `SYMMETRY_MAPS.md` and mmCIF use, so a
    /// recorded transform and a crystallographic operator are interchangeable.
    public var matrix12: [Float] {
        let r = rotation
        return [r[0], r[1], r[2], translation.x,
                r[3], r[4], r[5], translation.y,
                r[6], r[7], r[8], translation.z]
    }
}

/// Result of superposing one point set on another.
public struct Superposition: Sendable {
    public let transform: Transform
    public let rmsd: Float
    public let pairCount: Int
}

public enum Superpose {

    /// Optimal rigid transform taking `mobile` onto `reference`, in the
    /// least-squares sense. Both arrays must be the same length and in
    /// correspondence — establishing that correspondence is `Alignment`'s job,
    /// not this function's.
    public static func horn(mobile: [(x: Float, y: Float, z: Float)],
                            reference: [(x: Float, y: Float, z: Float)])
        -> Superposition? {
        let n = mobile.count
        guard n > 0, n == reference.count else { return nil }
        // Three points define a plane; fewer cannot define a rotation.
        guard n >= 3 else { return nil }

        // Centroids, accumulated in Double: summing thousands of Float
        // coordinates loses bits exactly where the centroid matters.
        var pc = (x: 0.0, y: 0.0, z: 0.0), qc = (x: 0.0, y: 0.0, z: 0.0)
        for i in 0..<n {
            pc.x += Double(mobile[i].x); pc.y += Double(mobile[i].y); pc.z += Double(mobile[i].z)
            qc.x += Double(reference[i].x); qc.y += Double(reference[i].y); qc.z += Double(reference[i].z)
        }
        let dn = Double(n)
        pc = (pc.x / dn, pc.y / dn, pc.z / dn)
        qc = (qc.x / dn, qc.y / dn, qc.z / dn)

        // Cross-covariance of the centred sets, plus the two inertias for RMSD.
        var s = [Double](repeating: 0, count: 9)   // Sxx Sxy Sxz Syx ... Szz
        var gp = 0.0, gq = 0.0
        for i in 0..<n {
            let px = Double(mobile[i].x) - pc.x, py = Double(mobile[i].y) - pc.y
            let pz = Double(mobile[i].z) - pc.z
            let qx = Double(reference[i].x) - qc.x, qy = Double(reference[i].y) - qc.y
            let qz = Double(reference[i].z) - qc.z
            s[0] += px*qx; s[1] += px*qy; s[2] += px*qz
            s[3] += py*qx; s[4] += py*qy; s[5] += py*qz
            s[6] += pz*qx; s[7] += pz*qy; s[8] += pz*qz
            gp += px*px + py*py + pz*pz
            gq += qx*qx + qy*qy + qz*qz
        }
        let (sxx, sxy, sxz) = (s[0], s[1], s[2])
        let (syx, syy, syz) = (s[3], s[4], s[5])
        let (szx, szy, szz) = (s[6], s[7], s[8])

        // Horn's key matrix. Its largest eigenvector is the rotation quaternion.
        let nMat: [Double] = [
            sxx + syy + szz, syz - szy,        szx - sxz,        sxy - syx,
            syz - szy,       sxx - syy - szz,  sxy + syx,        szx + sxz,
            szx - sxz,       sxy + syx,       -sxx + syy - szz,  syz + szy,
            sxy - syx,       szx + sxz,        syz + szy,       -sxx - syy + szz,
        ]
        guard let (lambda, q) = Jacobi.largestEigenpair4(nMat) else { return nil }

        let rot = Transform(quaternion: (q[0], q[1], q[2], q[3]))
        // Translation: move the mobile centroid onto the reference centroid,
        // after rotating about the origin.
        let rc = rot.apply(x: Float(pc.x), y: Float(pc.y), z: Float(pc.z))
        let t = Transform(rotation: rot.rotation,
                          translation: SIMD3(Float(qc.x) - rc.x,
                                             Float(qc.y) - rc.y,
                                             Float(qc.z) - rc.z))

        // RMSD straight from the eigenvalue — no need to transform and re-measure.
        let msd = max(0, (gp + gq - 2 * lambda) / dn)
        return Superposition(transform: t, rmsd: Float(msd.squareRoot()), pairCount: n)
    }
}

/// Cyclic Jacobi eigendecomposition for small symmetric matrices.
enum Jacobi {

    /// Largest eigenvalue and its unit eigenvector, for a symmetric 4x4 given
    /// row-major. Returns nil only if it fails to converge, which for a 4x4
    /// means the input was not finite.
    static func largestEigenpair4(_ input: [Double]) -> (Double, [Double])? {
        precondition(input.count == 16)
        guard input.allSatisfy({ $0.isFinite }) else { return nil }
        var a = input
        // V accumulates the rotations, so its columns end as the eigenvectors.
        var v = [Double](repeating: 0, count: 16)
        for i in 0..<4 { v[i * 4 + i] = 1 }

        for _ in 0..<100 {
            // Largest off-diagonal magnitude.
            var off = 0.0
            for i in 0..<4 { for j in 0..<4 where i != j { off += a[i * 4 + j] * a[i * 4 + j] } }
            if off < 1e-24 { break }

            for p in 0..<3 {
                for q in (p + 1)..<4 {
                    let apq = a[p * 4 + q]
                    if abs(apq) < 1e-30 { continue }
                    let app = a[p * 4 + p], aqq = a[q * 4 + q]
                    let theta = (aqq - app) / (2 * apq)
                    let t = (theta >= 0 ? 1.0 : -1.0)
                        / (abs(theta) + (theta * theta + 1).squareRoot())
                    let c = 1 / (t * t + 1).squareRoot()
                    let s = t * c

                    for k in 0..<4 {
                        let akp = a[k * 4 + p], akq = a[k * 4 + q]
                        a[k * 4 + p] = c * akp - s * akq
                        a[k * 4 + q] = s * akp + c * akq
                    }
                    for k in 0..<4 {
                        let apk = a[p * 4 + k], aqk = a[q * 4 + k]
                        a[p * 4 + k] = c * apk - s * aqk
                        a[q * 4 + k] = s * apk + c * aqk
                    }
                    for k in 0..<4 {
                        let vkp = v[k * 4 + p], vkq = v[k * 4 + q]
                        v[k * 4 + p] = c * vkp - s * vkq
                        v[k * 4 + q] = s * vkp + c * vkq
                    }
                }
            }
        }

        var best = 0
        for i in 1..<4 where a[i * 4 + i] > a[best * 4 + best] { best = i }
        var vec = (0..<4).map { v[$0 * 4 + best] }
        let norm = vec.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0 else { return nil }
        vec = vec.map { $0 / norm }
        // Fix the sign so the same input always yields the same quaternion —
        // q and -q are the same rotation, but not the same frozen record.
        if vec[0] < 0 { vec = vec.map { -$0 } }
        return (a[best * 4 + best], vec)
    }
}
