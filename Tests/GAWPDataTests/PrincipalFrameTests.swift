import Foundation
import simd
import Testing
@testable import GAWPData

/// `PrincipalFrame.broadest`, checked against what a principal axis IS
/// and not against another routine that computes one: nothing left
/// between the axes, and no direction wider than the first.
///
/// Written 2027-01-01, after the routine the opening camera uses was
/// found not to meet either (see `PrincipalFrame`).
@Suite("the broadest face of a set of points")
struct PrincipalFrameTests {

    private func atoms(_ name: String) throws -> [SIMD3<Float>] {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
        return (0..<s.atomCount).map {
            SIMD3(s.atoms.x[$0], s.atoms.y[$0], s.atoms.z[$0])
        }
    }

    private func spread(_ points: [SIMD3<Float>], _ d: SIMD3<Float>,
                        _ e: SIMD3<Float>) -> Double {
        var c = SIMD3<Double>.zero
        for p in points { c += SIMD3<Double>(p) }
        c /= Double(points.count)
        var t = 0.0
        for p in points {
            let q = SIMD3<Double>(p) - c
            t += simd_dot(q, SIMD3<Double>(d)) * simd_dot(q, SIMD3<Double>(e))
        }
        return t / Double(points.count)
    }

    @Test("nothing is left between the axes, and they are in order",
          arguments: ["1atp.cif", "1bl8.cif", "1bna.cif", "1crn.cif",
                      "1hho.cif"])
    func diagonal(_ name: String) throws {
        let points = try atoms(name)
        let m = try #require(PrincipalFrame.broadest(points))
        let r = m.columns.0, u = m.columns.1, f = m.columns.2
        let vr = spread(points, r, r), vu = spread(points, u, u)
        let vf = spread(points, f, f)
        #expect(vr >= vu && vu >= vf, "\(name): \(vr), \(vu), \(vf)")
        for (a, b, what) in [(r, u, "across and up"), (r, f, "across and in"),
                             (u, f, "up and in")] {
            let left = abs(spread(points, a, b))
            #expect(left < 1e-3 * vr,
                    "\(name): \(left) Å² left between \(what), of \(vr)")
        }
        // An orthonormal, right-handed basis.
        #expect(abs(simd_length(r) - 1) < 1e-5 && abs(simd_length(u) - 1) < 1e-5)
        #expect(abs(simd_dot(r, u)) < 1e-5)
        #expect(simd_length(simd_cross(r, u) - f) < 1e-4)
    }

    /// The definition, asked a second way: of many directions, none has
    /// the atoms spread wider along it than the first axis does.
    @Test("no direction is wider than the first",
          arguments: ["1atp.cif", "1bl8.cif", "1bna.cif"])
    func widest(_ name: String) throws {
        let points = try atoms(name)
        let m = try #require(PrincipalFrame.broadest(points))
        let first = spread(points, m.columns.0, m.columns.0)
        var widest = 0.0
        // A lattice of directions over the sphere, 5° apart.
        for i in 0..<36 {
            for j in 0...36 {
                let az = Float(i) * .pi / 36, el = Float(j) * .pi / 36
                let d = SIMD3(sin(el) * cos(az), sin(el) * sin(az), cos(el))
                widest = max(widest, spread(points, d, d))
            }
        }
        #expect(widest <= first * 1.0001,
                "\(name): \(widest) Å² along some direction, \(first) along the first axis")
        // And the lattice gets close to it, so the test is not vacuous.
        #expect(widest > first * 0.98, "\(name): the lattice reached \(widest) of \(first)")
    }

    /// Known by construction: a slab 40 by 10 by 2, turned 30° about z.
    @Test("a slab's long side is across, and its thin side faces the viewer")
    func slab() throws {
        let turn = simd_quatf(angle: .pi / 6, axis: SIMD3<Float>(0, 0, 1))
        var points: [SIMD3<Float>] = []
        for i in 0...40 { for j in 0...10 { for k in 0...2 {
            points.append(turn.act(SIMD3(Float(i), Float(j), Float(k))))
        } } }
        let m = try #require(PrincipalFrame.broadest(points))
        let long = turn.act(SIMD3<Float>(1, 0, 0))
        let short = turn.act(SIMD3<Float>(0, 1, 0))
        #expect(abs(simd_dot(m.columns.0, long)) > 0.9999, "\(m.columns.0)")
        #expect(abs(simd_dot(m.columns.1, short)) > 0.9999, "\(m.columns.1)")
        #expect(abs(m.columns.2.z) > 0.9999, "\(m.columns.2)")
    }

    @Test("the same points give the same basis whatever order they come in")
    func order() throws {
        let points = try atoms("1atp.cif")
        let a = try #require(PrincipalFrame.broadest(points))
        let b = try #require(PrincipalFrame.broadest(points.reversed()))
        #expect(simd_length(a.columns.0 - b.columns.0) < 1e-4)
        #expect(simd_length(a.columns.1 - b.columns.1) < 1e-4)
    }

    @Test("an up that is given is kept, and across is the widest square to it")
    func hinted() throws {
        let points = try atoms("1atp.cif")
        let hint = simd_normalize(SIMD3<Float>(1, 2, 3))
        let m = try #require(PrincipalFrame.broadest(points, up: hint))
        #expect(simd_length(m.columns.1 - hint) < 1e-5)
        #expect(abs(simd_dot(m.columns.0, hint)) < 1e-5)
        let across = spread(points, m.columns.0, m.columns.0)
        // Every other direction square to `up` is narrower.
        for step in 1..<36 {
            let q = simd_quatf(angle: Float(step) * .pi / 36, axis: hint)
            let d = q.act(m.columns.0)
            #expect(spread(points, d, d) <= across * 1.0001)
        }
        // No hint is the unhinted answer.
        let plain = try #require(PrincipalFrame.broadest(points))
        let none = try #require(PrincipalFrame.broadest(points, up: nil))
        #expect(plain.columns.0 == none.columns.0)
    }

    @Test("fewer than three points have no face")
    func few() {
        #expect(PrincipalFrame.broadest([]) == nil)
        #expect(PrincipalFrame.broadest([.zero, SIMD3(1, 0, 0)]) == nil)
    }
}
