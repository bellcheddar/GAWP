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

    /// **THE CAP SPANS THE JOIN RATHER THAN SITTING AT ONE END OF IT.**
    ///
    /// The fix is one argument: the fan's apex is the arrow's tip, not the
    /// loop ring's own centre, which turns a flat disc into a short cone
    /// across the gap. It cannot flare into the second arrowhead the strip
    /// was broken to avoid, because it runs from a POINT out to the loop's
    /// tube rather than from the arrow's full width.
    @Test("the junction cap is apexed on the arrow, not on the loop")
    func theCapSpansTheJoin() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath:
                "Sources/GAWPRender/RibbonMesh.swift"), encoding: .utf8)
        let tip = src.components(separatedBy: "if brokeAtTheTip {").last ?? ""
        let body = tip.components(separatedBy: "}").first ?? ""
        let atTheLoop = "the junction cap is apexed on the loop's own ring"
            + " again, which leaves the arrow-to-loop gap open"
        #expect(body.contains("samples[i - 1].position"), "\(atTheLoop)")
    }
}
