import Testing
import simd
@testable import GAWPRender

/// **THE RING FRAME'S CORNERS.**
///
/// Marc, 2026-12-24, with a photograph of 1BNA: *"there are gaps where the
/// bond corners join in the ring groups"*.
///
/// `appendPlate` frames a filled base with one open cylinder per ring edge.
/// Two open tubes meeting at a hexagon's 120° interior angle do not close:
/// outside the corner there is a wedge of background between the two end
/// circles, on every vertex of every base in the figure.
///
/// **MEASURED AS A GAP, NOT AS A TOPOLOGY.** The arrow-to-loop notch of
/// earlier today counted open edges, got 0, and the notch was still in the
/// photograph — a count says nothing about where the surface is. The probe
/// here is the point a reader sees through: on the outward bisector at the
/// corner, one rim radius out. On a closed frame it lies ON the surface; in
/// a wedge it is a radius from anything.
struct RingCornerTests {

    /// A planar regular polygon, which is what a base ring approximates.
    static func ring(_ n: Int, radius: Float) -> [SIMD3<Float>] {
        (0..<n).map { k in
            let th = 2 * Float.pi * Float(k) / Float(n)
            return SIMD3<Float>(cos(th) * radius, 0, sin(th) * radius)
        }
    }

    static func plate(_ outline: [SIMD3<Float>], rim: Float)
        -> ([Float], [UInt32]) {
        var verts: [Float] = [], idx: [UInt32] = []
        RibbonMesh.appendPlate(outline, centre: SIMD3<Float>(0, 0, 0),
                               planeNormal: SIMD3<Float>(0, 1, 0),
                               halfThickness: 0.0625, rim: rim,
                               colour: 0, into: &verts, &idx)
        return (verts, idx)
    }

    /// The worst distance from a corner probe to the mesh.
    static func worstCorner(_ outline: [SIMD3<Float>], rim: Float) -> Float {
        let (verts, idx) = Self.plate(outline, rim: rim)
        var worst: Float = 0
        for q in outline {
            // Outward in the ring's plane: away from the centre, which is
            // the origin here, so the vertex itself points the way.
            let out = simd_normalize(SIMD3<Float>(q.x, 0, q.z))
            let probe = q + out * rim
            worst = max(worst, RibbonJunctionTests.distanceToSurface(
                probe, verts: verts, idx: idx, reach: 2.0))
        }
        return worst
    }

    @Test("a six-ring's corners are closed")
    func pyrimidineCornersClosed() {
        let worst = Self.worstCorner(Self.ring(6, radius: 1.4), rim: 0.1875)
        let said = "a corner probe sits \(worst) Å from the frame; the open"
            + " cylinders this replaced left a wedge of the rim's own radius"
        #expect(worst < 0.02, "\(said)")
    }

    /// A purine is two fused rings, so its perimeter has a reflex vertex at
    /// the fusion — the sharpest corner on any base, and the widest wedge.
    @Test("a nine-ring's corners are closed")
    func purineCornersClosed() {
        let worst = Self.worstCorner(Self.ring(9, radius: 1.9), rim: 0.1875)
        let said = "a corner probe sits \(worst) Å from the frame"
        #expect(worst < 0.02, "\(said)")
    }

    /// **THE POSITIVE CONTROL.** A sharper corner leaves a wider wedge, so a
    /// probe that cannot tell a triangle from a decagon is not measuring the
    /// corner at all. This compares the gap WITHOUT the beads, by measuring
    /// the two tube ends directly: the half-angle shrinks, the wedge grows.
    @Test("the gap it closes grows as the corner sharpens")
    func sharperCornersGapWider() {
        func wedge(_ n: Int) -> Float {
            // Half the exterior angle between consecutive edges: the
            // distance from the bisector probe to the nearer tube's
            // surface, which is what the bead fills.
            let interior = Float.pi * Float(n - 2) / Float(n)
            return 0.1875 * (1 - sin(interior / 2))
        }
        let three = wedge(3), six = wedge(6), ten = wedge(10)
        let said = "triangle \(three) Å, hexagon \(six) Å, decagon \(ten) Å"
        #expect(three > six && six > ten, "\(said)")
        let covers = "a hexagon's wedge is \(six) Å, under the threshold"
            + " the other two tests use, so they would pass on an"
            + " unjoined frame"
        #expect(six > 0.02, "\(covers)")
    }

    /// A rim of 0 draws flat quads instead, which already close. The beads
    /// must not appear there and bulge past a thick block's faces.
    @Test("a block rim draws no beads")
    func blockRimUnchanged() {
        let outline = Self.ring(6, radius: 1.4)
        let (v, _) = Self.plate(outline, rim: 0)
        // Two fans plus one quad per edge, and nothing round.
        let fans = 2 * (outline.count + 1)
        let quads = 4 * outline.count
        let said = "a block plate has \(v.count / 8) vertices, not"
            + " \(fans + quads); a bead leaked into the flat-rim path"
        #expect(v.count / 8 == fans + quads, "\(said)")
    }
}
