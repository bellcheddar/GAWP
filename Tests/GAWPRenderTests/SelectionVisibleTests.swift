// SelectionVisibleTests.swift — a selection must be visible on any ground.
import Testing
import Foundation
@testable import GAWPRender

@Suite("the selection highlight is two-tone")
struct SelectionVisibleTests {

    /// **MARC: "selections still not working."**
    ///
    /// They were working. `select` parsed, resolved, set `scene.selected`,
    /// and the cartoon shader lit the residues — every stage reported
    /// success. What it lit was invisible: the shader lifted the colour 28%
    /// toward white and ADDED a white rim, and `show the protein as cartoon
    /// in light grey` on a white page is the commonest figure there is. The
    /// highlight pushed pale grey toward white and vanished into the
    /// background.
    ///
    /// The comment above the code said, correctly, that "a brightness lift
    /// alone is invisible on a pale residue" — and then lifted, only ever
    /// upward. The principle was written down and not implemented.
    @Test("the highlight moves away from the residue's own luminance")
    func twoTone() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/RibbonMesh.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        guard let r = src.range(of: "if (in.selected > 0.5) {") else {
            Issue.record("the cartoon no longer highlights a selection at all")
            return
        }
        let block = String(src[r.lowerBound...].prefix(1400))

        // It must branch on luminance...
        #expect(block.contains("luma"),
                "the highlight does not consider the residue's own luminance, so it is invisible on one ground or the other")
        #expect(block.contains("(luma > 0.5) ? float3(0.0) : float3(1.0)"),
                "the highlight no longer picks black or white by luminance")
        // ...and must NOT go back to lifting toward white unconditionally.
        #expect(!block.contains("mix(lit, float3(1.0), 0.28)"),
                "the one-way lift toward white is back; a pale cartoon's selection is invisible again")
        #expect(!block.contains("lit += float3(rim"),
                "the additive white rim is back, which washes out on a pale ground")

        // And the signal stays luminance and silhouette, not hue — ~8% of
        // men have red-green CVD.
        for hue in ["float3(0.0, 1.0, 0.0)", "float3(1.0, 0.0, 0.0)",
                    "float3(1.0, 1.0, 0.0)"] {
            #expect(!block.contains(hue),
                    "the highlight became a hue, which a colour-blind reader cannot see")
        }
    }
}
