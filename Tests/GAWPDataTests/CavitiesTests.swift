import Testing
import Foundation
import simd
@testable import GAWPData

/// 2027-01-01. `find the cavities in the protein` was a selection of a
/// thing called "the cavities", which nothing is.
@Suite("a cavity is a place a probe fits and cannot leave")
struct CavitiesTests {

    /// `n` points spread evenly over a sphere of radius `r`.
    static func shell(_ n: Int, radius r: Float) -> [SIMD3<Float>] {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        return (0..<n).map { i in
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n)
            let ring = (1 - y * y).squareRoot()
            let a = golden * Float(i)
            return SIMD3(cos(a) * ring, y, sin(a) * ring) * r
        }
    }

    /// 200 carbons (1.7 Å) on a sphere of radius 6 Å are 1.5 Å apart, so
    /// nothing passes between them. A probe's centre can be anywhere
    /// nearer the middle than 6 − 1.7 − 1.4 = 2.9 Å — a little more
    /// between atoms, at most 6 − √(3.1² − 0.75²) = 2.99 — and the probe
    /// sweeps 1.4 Å beyond that: a ball of radius 4.30 to 4.39 Å,
    /// 333 to 354 Å³.
    @Test("a closed shell holds one cavity, of the size its geometry gives")
    func closedShell() throws {
        let atoms = Self.shell(200, radius: 6)
        let r = try #require(Cavities.find(
            positions: atoms, radii: [Float](repeating: 1.7, count: 200),
            spacing: 0.25))
        #expect(r.cavities.count == 1, "\(r.cavities.count)")
        let c = try #require(r.cavities.first)
        #expect(c.volume > 325 && c.volume < 360, "\(c.volume)")
        #expect(simd_length(c.centre) < 0.2, "\(c.centre)")
        // Every atom of the shell faces the hollow.
        #expect(c.lining == Array(0..<200), "\(c.lining.count) of 200")
    }

    /// **THE INVERSION.** The same shell with its top taken off: the
    /// probe can leave, and a place it can leave is not a cavity.
    @Test("the same shell with a hole in it holds none")
    func openShell() throws {
        let atoms = Self.shell(200, radius: 6).filter { $0.y < 3.5 }
        #expect(atoms.count < 200 && atoms.count > 120, "\(atoms.count)")
        let r = try #require(Cavities.find(
            positions: atoms,
            radii: [Float](repeating: 1.7, count: atoms.count),
            spacing: 0.25))
        #expect(r.cavities.isEmpty, "\(r.cavities.map(\.volume))")
    }

    /// A shell too small for a probe: 6 − 1.7 − 1.4 leaves room, 4 − 1.7
    /// − 1.4 = 0.9 Å does too, 3 Å does not (−0.1).
    @Test("a hollow a probe does not fit in is not a cavity")
    func tooSmall() throws {
        let atoms = Self.shell(120, radius: 3)
        let r = try #require(Cavities.find(
            positions: atoms, radii: [Float](repeating: 1.7, count: 120),
            spacing: 0.25))
        #expect(r.cavities.isEmpty, "\(r.cavities.map(\.volume))")
    }

    @Test("solid things have none: one atom, and two")
    func solid() throws {
        for atoms in [[SIMD3<Float>(0, 0, 0)],
                      [SIMD3<Float>(0, 0, 0), SIMD3<Float>(2.5, 0, 0)]] {
            let r = try #require(Cavities.find(
                positions: atoms,
                radii: [Float](repeating: 1.7, count: atoms.count)))
            #expect(r.cavities.isEmpty)
        }
    }

    /// Two shells far apart: two cavities, the larger first, and each
    /// lined by its own atoms only.
    @Test("two hollows are two cavities, largest first, each with its own lining")
    func two() throws {
        let small = Self.shell(200, radius: 6)
        let large = Self.shell(330, radius: 7.7).map { $0 + SIMD3(30, 0, 0) }
        let r = try #require(Cavities.find(
            positions: small + large,
            radii: [Float](repeating: 1.7, count: 530), spacing: 0.5))
        #expect(r.cavities.count == 2, "\(r.cavities.count)")
        guard r.cavities.count == 2 else { return }
        #expect(r.cavities[0].volume > r.cavities[1].volume)
        #expect(abs(r.cavities[0].centre.x - 30) < 0.5)
        #expect(r.cavities[0].lining.allSatisfy { $0 >= 200 })
        #expect(r.cavities[1].lining.allSatisfy { $0 < 200 })
    }

    @Test("nothing in, nothing out")
    func empty() {
        #expect(Cavities.find(positions: [], radii: []) == nil)
        #expect(Cavities.find(positions: [.zero], radii: [1.7], probe: 0) == nil)
    }
}
