import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// **THE GAP BETWEEN AN ARROW AND THE LOOP LEAVING IT.**
///
/// Marc, 2026-12-23: *"There are gaps between arrows and loops that
/// shouldn't exist"*, with a photograph of a tube ending in a flat disc and
/// black between it and the strand.
///
/// Breaking the strip at the tip is right and is what PyMOL does —
/// `CheckExtrudeContigFlags` raises `extrudeFlag` wherever the cartoon type
/// changes, so a strand's surface and a loop's are two surfaces. What GAWP
/// did not copy is that PyMOL's two SHARE ONE POINT. The arrow ends at
/// sample `i-1`, the loop's first ring sits at sample `i`, and the disc that
/// closed the loop's open end closed it AT the loop — leaving the space
/// between the two surfaces open.
@Suite("where a strand hands over to a loop")
struct RibbonJunctionTests {

    static func kinase() throws -> RibbonGeometry {
        let url = URL(fileURLWithPath: "fixtures/cif/1atp.cif")
        return RibbonBuilder.build(
            try MMCIFReader().read(try Data(contentsOf: url), id: "1atp"))
    }

    /// **THE HOLE IS A WHOLE TUBE WIDE, WHICH IS WHY IT READS AS A GAP.**
    ///
    /// Measured on 1ATP rather than asserted: eleven of the sixteen
    /// sheet-to-loop transitions break the strip, and the two sides are
    /// 0.41 Å apart on average. A loop's half-width is 0.20 Å, so the void
    /// is almost exactly one tube DIAMETER — not a seam, a missing piece
    /// the size of the pipe either side of it.
    ///
    /// **AND IT ASSERTS THE BREAK STILL HAPPENS.** If `arrowTail` or the
    /// kind test ever stops firing, the junction fix below becomes dead
    /// code that no pixel would miss, and this is the line that notices.
    @Test("the strip really does break, and the two sides are a tube apart")
    func theVoidIsMeasured() throws {
        let ribbon = try Self.kinase()
        var breaks = 0
        var gaps: [Float] = []
        for seg in ribbon.segments {
            for (o, i) in seg.enumerated() where o > 0 {
                let prev = ribbon.samples[i - 1], cur = ribbon.samples[i]
                guard prev.kind.isSheet, !cur.kind.isSheet,
                      prev.arrowTail < 1 else { continue }
                breaks += 1
                gaps.append(simd_length(cur.position - prev.position))
            }
        }
        let never = "no sheet-to-loop break fires on 1ATP, so the junction"
            + " fix is dead code and nothing would report it"
        #expect(breaks > 0, "\(never)")
        guard let worst = gaps.max() else { return }
        // Generous: the point is the ORDER of the gap, not its exact value.
        // A sample spacing that collapsed to nothing would make the fix
        // pointless, and one that grew would make it urgent.
        let size = "the break leaves \(worst) Å between the two surfaces;"
            + " a loop is 0.40 Å across, so this is the size of the hole"
        #expect(worst > 0.1 && worst < 2.0, "\(size)")
    }

    /// **THE SECOND PHOTOGRAPH, AND WHY THE FIRST FIX WAS NOT ENOUGH.**
    ///
    /// Marc, 2026-12-24: *"Still a gap between arrows and loop... I want
    /// the arrow to go straight into the cylindrical loop with no
    /// artifacts"*.
    ///
    /// The 2026-12-23 fix ran a fan from the loop's ring to a single apex
    /// at the arrow's tip, on the stated ground that the head "tapers to a
    /// true POINT". **Measured on 1ATP, it does not.** `widthScale` tapers
    /// only the width — `1.5 * tail`, zero at the tip — and `arrowProfile`
    /// leaves the half-thickness at 0.40, so the last ring's sixteen
    /// corners lie 0.133 to 0.400 Å from the centreline. The tip is a blade
    /// 0.8 Å long, a fan to its midpoint touches it at one point, and the
    /// slit either side is the wedge of black in the photograph.
    ///
    /// **AND THE OBVIOUS METRIC WAS BLIND TO IT.** The first version of
    /// this test counted open edges — edges used by one triangle rather
    /// than two — and reported ZERO with the defect in place, because the
    /// fan is itself a closed surface. The arrow and the loop were two
    /// watertight solids touching at a point, with a notch between them;
    /// topology cannot see a notch. Found by inverting, which is the only
    /// thing that finds this.
    ///
    /// So the question here is the one the eye asks: on the straight line
    /// from each corner of the arrow's last ring to the matching corner of
    /// the loop's first, is there any surface? Inverted against the fan:
    /// **0.1906 Å uncovered, against the loop's own 0.20 Å radius.**
    @Test("no corner of the arrow's tip is left unjoined to the loop")
    func everyCornerIsJoined() throws {
        let ribbon = try Self.kinase()
        let mesh = try RibbonMesh()
        #expect(try mesh.build(ribbon, style: .cartoon))
        let vb = try #require(mesh.vertices), ib = try #require(mesh.indices)
        let verts = Array(UnsafeBufferPointer(
            start: vb.contents().bindMemory(to: Float.self,
                                            capacity: mesh.vertexCount * 8),
            count: mesh.vertexCount * 8))
        let idx = Array(UnsafeBufferPointer(
            start: ib.contents().bindMemory(to: UInt32.self,
                                            capacity: mesh.indexCount),
            count: mesh.indexCount))
        let dims = RibbonMesh.blendedDimensions(ribbon.samples, style: .cartoon)
        var worst: Float = 0
        var joins = 0
        for seg in ribbon.segments {
            for (o, i) in seg.enumerated() where o > 0 {
                let prev = ribbon.samples[i - 1], cur = ribbon.samples[i]
                guard prev.kind.isSheet, !cur.kind.isSheet,
                      prev.arrowTail < 1 else { continue }
                joins += 1
                let tip = RibbonMesh.crossSection(prev, style: .cartoon,
                    arrows: true, dimensions: dims[i - 1])
                let loop = RibbonMesh.crossSection(cur, style: .cartoon,
                    arrows: true, dimensions: dims[i])
                for k in 0..<min(tip.count, loop.count) {
                    let mid = (tip[k] + loop[k]) * 0.5
                    worst = max(worst, Self.distanceToSurface(
                        mid, verts: verts, idx: idx, reach: 2.0))
                }
            }
        }
        let dead = "no sheet-to-loop join fires on 1ATP, so the band is dead"
            + " code and no pixel would report it"
        #expect(joins > 0, "\(dead)")
        let open = "the join is \(worst) Å from any surface at its widest;"
            + " the fan this replaced left 0.1906 Å, a whole tube radius"
        #expect(worst < 0.01, "\(open)")
    }

    /// Distance from a point to the nearest triangle of the mesh, searching
    /// only triangles with a vertex within `reach` of it.
    static func distanceToSurface(_ q: SIMD3<Float>, verts: [Float],
                                  idx: [UInt32], reach: Float) -> Float {
        func pos(_ v: UInt32) -> SIMD3<Float> {
            SIMD3<Float>(verts[Int(v) * 8], verts[Int(v) * 8 + 1],
                         verts[Int(v) * 8 + 2])
        }
        var best = Float.greatestFiniteMagnitude
        var t = 0
        while t + 2 < idx.count {
            let a = pos(idx[t]), b = pos(idx[t + 1]), c = pos(idx[t + 2])
            t += 3
            if simd_length(a - q) > reach && simd_length(b - q) > reach
                && simd_length(c - q) > reach { continue }
            // Point-triangle distance, clamped barycentric.
            let ab = b - a, ac = c - a, ap = q - a
            let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
            var p = a
            if d1 <= 0 && d2 <= 0 { p = a } else {
                let bp = q - b
                let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
                if d3 >= 0 && d4 <= d3 { p = b } else {
                    let cp = q - c
                    let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
                    if d6 >= 0 && d5 <= d6 { p = c } else {
                        let vc = d1 * d4 - d3 * d2
                        let vb = d5 * d2 - d1 * d6
                        let va = d3 * d6 - d5 * d4
                        if vc <= 0 && d1 >= 0 && d3 <= 0 {
                            p = a + ab * (d1 / max(d1 - d3, 1e-9))
                        } else if vb <= 0 && d2 >= 0 && d6 <= 0 {
                            p = a + ac * (d2 / max(d2 - d6, 1e-9))
                        } else if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 {
                            let w = (d4 - d3) / max((d4 - d3) + (d5 - d6), 1e-9)
                            p = b + (c - b) * w
                        } else {
                            let den = max(va + vb + vc, 1e-9)
                            p = a + ab * (vb / den) + ac * (vc / den)
                        }
                    }
                }
            }
            best = min(best, simd_length(q - p))
        }
        return best
    }
}
