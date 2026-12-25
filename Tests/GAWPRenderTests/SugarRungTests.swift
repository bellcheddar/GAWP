import Testing
import Foundation
import simd
@testable import GAWPData
@testable import GAWPRender

/// **NO ROD MAY PASS THROUGH THE SUGAR.**
///
/// Marc, 2026-12-25, on 1BNA: *"the sugar is not connected to the backbone
/// and the rod still goes through the sugar with multiple connectivity"*,
/// and then in as many words: *"there should not be a rod going through the
/// sugar"*.
///
/// With a filled ring the rung ran from the backbone to the base's N1/N9,
/// so it entered the ribose on one side and came out the other: a pentagon
/// impaled on a rod rather than bonded to anything. `RepCartoon.cpp` ends
/// that rod at the SUGAR — `base_at = save_at` puts C3' back into the
/// variable the cylinder reads — and draws the base's own bond separately,
/// C1' to N1/N9. Two short bonds, neither crossing the ring.
///
/// **MEASURED AS A CROSSING, NOT AS A LENGTH.** A shorter rod is not the
/// same claim as a rod that stops: this intersects each rung with the
/// ribose's own plane and asks whether the hit lies inside the ring
/// polygon, strictly between the rod's two ends.
struct SugarRungTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    /// Does the segment `a`→`b` cross the interior of `ring`?
    static func crosses(_ a: SIMD3<Float>, _ b: SIMD3<Float>,
                        ring: [SIMD3<Float>], centre: SIMD3<Float>,
                        normal: SIMD3<Float>) -> Bool {
        let d = b - a
        let denom = simd_dot(normal, d)
        guard abs(denom) > 1e-6 else { return false }
        let t = simd_dot(normal, centre - a) / denom
        // Strictly between the ends: touching a vertex is a bond, not a
        // crossing, and that is exactly what the fix leaves behind.
        guard t > 0.02, t < 0.98 else { return false }
        let hit = a + d * t
        // Inside the polygon, by the winding of its edges about the hit.
        var angle: Float = 0
        for k in 0..<ring.count {
            let u = simd_normalize(ring[k] - hit)
            let v = simd_normalize(ring[(k + 1) % ring.count] - hit)
            let c = max(-1, min(1, simd_dot(u, v)))
            angle += acos(c)
        }
        // A point inside a planar polygon sees its edges sweep a full turn.
        return abs(angle - 2 * Float.pi) < 0.3
    }

    static func crossings(_ name: String) throws -> (Int, Int) {
        let s = try Self.fixture(name)
        let ribbon = RibbonBuilder.build(s)
        var pierced = 0, withSugar = 0
        for rung in ribbon.rungs {
            guard let sugar = rung.sugar else { continue }
            withSugar += 1
            let a = ribbon.attachment(rung, bases: .filled)
            let b = ribbon.rungEnd(rung, bases: .filled, [:])
            if Self.crosses(a, b, ring: sugar.ring, centre: sugar.centre,
                            normal: sugar.planeNormal) {
                pierced += 1
            }
        }
        return (pierced, withSugar)
    }

    @Test("no rung pierces its own ribose")
    func rungDoesNotPierceTheSugar() throws {
        let (pierced, withSugar) = try Self.crossings("1bna")
        let ran = "no rung in 1BNA has a fitted ribose, so this test would"
            + " pass on a figure with no sugars at all"
        #expect(withSugar > 0, "\(ran)")
        let said = "\(pierced) of \(withSugar) rungs pass through the"
            + " ribose they belong to"
        #expect(pierced == 0, "\(said)")
    }

    /// The other half of the same complaint: the sugar has to be JOINED to
    /// the backbone, not merely not-pierced. The rung's far end is the
    /// ribose's own C3', so it lands on the ring's perimeter.
    @Test("the rung ends on the sugar ring")
    func rungEndsOnTheRing() throws {
        let s = try Self.fixture("1bna")
        let ribbon = RibbonBuilder.build(s)
        var worst: Float = 0
        var checked = 0
        for rung in ribbon.rungs {
            guard let sugar = rung.sugar else { continue }
            checked += 1
            let end = ribbon.rungEnd(rung, bases: .filled, [:])
            // Distance to the nearest ring ATOM: C3' is one of them, so a
            // rod that ends at the sugar ends on a vertex.
            var best = Float.greatestFiniteMagnitude
            for q in sugar.ring { best = min(best, simd_length(q - end)) }
            worst = max(worst, best)
        }
        #expect(checked > 0, "no ribose rings were checked")
        let said = "the worst rung ends \(worst) Å from any atom of its own"
            + " ribose; it should land ON one, since C3' is a ring atom"
        #expect(worst < 0.01, "\(said)")
    }
}
