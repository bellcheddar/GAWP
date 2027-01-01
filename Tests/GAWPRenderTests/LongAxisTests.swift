import Testing
import Foundation
import simd
@testable import GAWPRender
import GAWPGrammar

/// **`look along the long axis of the protein`**, 2026-12-31. Down a
/// helix, a barrel, a duplex: the direction a thing is longest in, which
/// no sentence could name — `look along` took x, y and z, the file's
/// axes, and a molecule lies along none of them.
///
/// On 1ATP the report is 67.7 Å long and 49.6 Å across for the protein,
/// and 41.7 by 20.5 for chain I; `numpy.linalg.eigh` over the same atoms'
/// centres gives 64.3 by 45.8 and 38.4 by 17.6, which is those less two
/// atomic radii. BENCHMARKS.md has the command.
@Suite("looking along a thing's own long axis")
struct LongAxisTests {

    /// A rod along (1, 1, 0), 40 Å long, with a little width along z.
    static let rod: [SIMD4<Float>] = {
        var out: [SIMD4<Float>] = []
        let d = simd_normalize(SIMD3<Float>(1, 1, 0))
        for k in 0...40 {
            let along = d * Float(k)
            out.append(SIMD4(along.x, along.y, 2, 1.5))
            out.append(SIMD4(along.x, along.y, -2, 1.5))
        }
        return out
    }()

    @Test("the axis is the direction of greatest spread, and the next is across")
    func axes() throws {
        let a = try #require(PrincipalAxes(Self.rod))
        let want = simd_normalize(SIMD3<Float>(1, 1, 0))
        #expect(abs(simd_dot(a.long, want)) > 0.9999, "\(a.long)")
        #expect(abs(simd_dot(a.across, SIMD3(0, 0, 1))) > 0.9999, "\(a.across)")
        #expect(abs(simd_dot(a.long, a.across)) < 1e-4)
        // 40 Å of centres and a radius at each end; 4 Å and the same.
        #expect(abs(a.length - 43) < 1e-3)
        #expect(abs(a.width - 7) < 1e-3)
    }

    @Test("an axis has no sign, so the same atoms give the same one")
    func sign() throws {
        let a = try #require(PrincipalAxes(Self.rod))
        let b = try #require(PrincipalAxes(Self.rod.reversed()))
        #expect(simd_distance(a.long, b.long) < 1e-4)
        // The largest component is the positive one.
        let parts = [a.long.x, a.long.y, a.long.z]
        #expect(parts.max(by: { abs($0) < abs($1) })! > 0)
    }

    @Test("too few atoms have no axis")
    func tooFew() {
        #expect(PrincipalAxes([SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1)]) == nil)
        #expect(PrincipalAxes([]) == nil)
    }

    @Test("the camera looks down it, with the next direction across the page")
    func camera() throws {
        var camera = Camera()
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { object in
            object.text.contains("ligand") ? Self.rod : nil
        }
        let said = ViewStatements.apply(
            ["look along the long axis of the ligand"], to: &camera,
            aspect: 1.6, padding: 0.06, spheres: spheres)
        let want = simd_normalize(SIMD3<Float>(1, 1, 0))
        #expect(abs(simd_dot(camera.forward, want)) > 0.9999,
                "forward is \(camera.forward)")
        #expect(abs(simd_dot(camera.right, SIMD3(0, 0, 1))) > 0.9999,
                "right is \(camera.right)")
        #expect(abs(simd_dot(camera.up, camera.forward)) < 1e-4)
        // Framed: the camera is looking at the middle of the rod.
        let middle = want * 20
        #expect(simd_distance(camera.target, middle) < 0.5,
                "target is \(camera.target)")
        #expect(said.contains { $0.contains("43.0 Å long, 7.0 Å across") },
                "said: \(said)")
    }

    @Test("what is not there is said, and the camera is left alone")
    func nothing() {
        var camera = Camera()
        let before = camera
        let said = ViewStatements.apply(
            ["look along the long axis of banana"], to: &camera,
            aspect: 1.6, padding: 0.06, spheres: { _ in nil })
        #expect(camera == before)
        #expect(said.contains { $0.contains("NOT DONE") }, "said: \(said)")
    }

    @Test("and the file's axes are looked along as they were")
    func named() {
        var a = Camera(), b = Camera()
        _ = ViewStatements.apply(["look along the x axis"], to: &a,
                                 aspect: 1.6, padding: 0.06,
                                 spheres: { _ in nil })
        b.look(along: "x")
        #expect(a == b)
    }
}
