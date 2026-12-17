import Testing
import Foundation
@testable import GAWPData

private func cifS(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Transform")
struct TransformTests {

    @Test("identity, inverse and composition")
    func algebra() {
        let t = Transform(quaternion: (w: 0.5, x: 0.5, y: 0.5, z: 0.5),
                          translation: SIMD3(1, 2, 3))
        let p = t.apply(x: 7, y: -3, z: 2)
        let back = t.inverted().apply(x: p.x, y: p.y, z: p.z)
        #expect(abs(back.x - 7) < 1e-5)
        #expect(abs(back.y - -3) < 1e-5)
        #expect(abs(back.z - 2) < 1e-5)

        // t then t^-1 composes to the identity, to rounding.
        let round = t.inverted().concatenated(with: t)
        for i in 0..<9 {
            #expect(abs(round.rotation[i] - Transform.identity.rotation[i]) < 1e-5)
        }
        #expect(abs(round.translation.x) < 1e-5)

        // A rotation matrix is orthogonal with det +1 — never a reflection.
        let r = t.rotation
        let det = r[0] * (r[4]*r[8] - r[5]*r[7])
                - r[1] * (r[3]*r[8] - r[5]*r[6])
                + r[2] * (r[3]*r[7] - r[4]*r[6])
        #expect(abs(det - 1) < 1e-5)
    }
}

@Suite("Superposition")
struct SuperpositionTests {

    /// The decisive test for Horn's method: take real coordinates, apply a
    /// known rotation and translation, then recover it. A sign error in the key
    /// matrix produces a mirror image that still has a plausible RMSD, so this
    /// checks the recovered transform, not just the residual.
    @Test("a known transform is recovered exactly")
    func recoversKnownTransform() throws {
        let s = try cifS("1ubq.cif")
        let ca = (0..<s.atomCount).filter { s.atomName($0) == "CA" }
        #expect(ca.count == 76)

        let reference = ca.map {
            (x: s.atoms.x[$0], y: s.atoms.y[$0], z: s.atoms.z[$0])
        }
        // 120 degrees about (1,1,1): w = cos(60) = 0.5, axis * sin(60).
        let known = Transform(quaternion: (w: 0.5, x: 0.5, y: 0.5, z: 0.5),
                             translation: SIMD3(10, -5, 2.5))
        let moved = reference.map { p -> (x: Float, y: Float, z: Float) in
            let q = known.apply(x: p.x, y: p.y, z: p.z)
            return (q.x, q.y, q.z)
        }

        // Superposing the moved set back onto the reference must give the
        // inverse of the known transform, and essentially zero RMSD.
        let sup = try #require(Superpose.horn(mobile: moved, reference: reference))
        #expect(sup.pairCount == 76)
        #expect(sup.rmsd < 1e-3, "rmsd \(sup.rmsd)")

        let want = known.inverted()
        for i in 0..<9 {
            #expect(abs(sup.transform.rotation[i] - want.rotation[i]) < 1e-3,
                    "rotation[\(i)]: got \(sup.transform.rotation[i]) want \(want.rotation[i])")
        }
        #expect(abs(sup.transform.translation.x - want.translation.x) < 1e-2)
        #expect(abs(sup.transform.translation.y - want.translation.y) < 1e-2)
        #expect(abs(sup.transform.translation.z - want.translation.z) < 1e-2)
    }

    @Test("superposing a set on itself is the identity with zero RMSD")
    func selfSuperposition() throws {
        let s = try cifS("1ubq.cif")
        let ca = (0..<s.atomCount).filter { s.atomName($0) == "CA" }
            .map { (x: s.atoms.x[$0], y: s.atoms.y[$0], z: s.atoms.z[$0]) }
        let sup = try #require(Superpose.horn(mobile: ca, reference: ca))
        #expect(sup.rmsd < 1e-4)
        for i in 0..<9 {
            #expect(abs(sup.transform.rotation[i] - Transform.identity.rotation[i]) < 1e-4)
        }
    }

    @Test("RMSD from the eigenvalue matches RMSD measured after transforming")
    func rmsdAgrees() throws {
        let s = try cifS("1ubq.cif")
        let ca = (0..<s.atomCount).filter { s.atomName($0) == "CA" }
        let reference = ca.map { (x: s.atoms.x[$0], y: s.atoms.y[$0], z: s.atoms.z[$0]) }
        // A deliberately imperfect target: jitter each point so RMSD is nonzero.
        let rng = SystemRandomNumberGenerator()
        _ = rng
        let mobile = reference.enumerated().map { (i, p) -> (x: Float, y: Float, z: Float) in
            let d = Float(i % 7) * 0.1 - 0.3
            return (p.x + d, p.y - d, p.z + d * 0.5)
        }
        let sup = try #require(Superpose.horn(mobile: mobile, reference: reference))
        #expect(sup.rmsd > 0)

        var sum: Double = 0
        for (i, p) in mobile.enumerated() {
            let q = sup.transform.apply(x: p.x, y: p.y, z: p.z)
            let dx = Double(q.x - reference[i].x)
            let dy = Double(q.y - reference[i].y)
            let dz = Double(q.z - reference[i].z)
            sum += dx*dx + dy*dy + dz*dz
        }
        let measured = Float((sum / Double(mobile.count)).squareRoot())
        #expect(abs(measured - sup.rmsd) < 1e-3,
                "eigenvalue RMSD \(sup.rmsd) vs measured \(measured)")
    }

    @Test("fewer than three points cannot define a rotation")
    func degenerate() {
        let two = [(x: Float(0), y: Float(0), z: Float(0)), (x: 1, y: 0, z: 0)]
        #expect(Superpose.horn(mobile: two, reference: two) == nil)
        #expect(Superpose.horn(mobile: [], reference: []) == nil)
        // Mismatched lengths are a programming error, not a silent truncation.
        let three = two + [(x: Float(0), y: 1, z: 0)]
        #expect(Superpose.horn(mobile: three, reference: two) == nil)
    }
}
