// CartoonPickingTests.swift — clicking a cartoon selects the residue.
import Testing
import Foundation
@testable import GAWPRender

@Suite("the cartoon is pickable")
struct CartoonPickingTests {

    static func source(_ rel: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(rel)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **THE DEFAULT VIEW SELECTED NOTHING.**
    ///
    /// The ribbon fragment wrote `atomID = 0u` under the comment "not a
    /// pickable atom... residue picking goes through the atom buffer
    /// underneath". In a cartoon view there IS no atom buffer underneath —
    /// the atoms are not drawn — so nothing was written and clicking the
    /// default view of any structure picked nothing at all. Measured before
    /// and after on 1UBQ at the window centre: `-> nothing`, then
    /// `-> atom 331`.
    @Test("the ribbon writes a pickable id, not zero")
    func ribbonWritesAnID() throws {
        let src = try Self.source("Sources/GAWPRender/RibbonMesh.swift")
        #expect(!src.contains("out.atomID = 0u;"),
                "the cartoon writes no atom id again, so clicking it selects nothing")
        #expect(src.contains("out.atomID = uint(in.pickID);"),
                "the cartoon no longer writes its pick id")
        // Flat, or a click near a residue boundary resolves to an atom
        // belonging to neither neighbour.
        #expect(src.contains("float  pickID [[flat]];"),
                "pickID interpolates, so a click at a boundary picks a third atom")
    }

    /// **THE PACKING IS LOSSLESS AT THE SCALE THE RENDERER CLAIMS.**
    ///
    /// Atom index and selected flag share one float as `(atom + 1) * 2 +
    /// selected`, because the vertex had no spare channel. A Float holds
    /// integers exactly to 2^24; this asserts the arithmetic actually round
    /// trips past the 2M atoms `RENDERER.md` specifies.
    @Test("atom index and selection survive being packed into one float")
    func packingRoundTrips() {
        for atom in [0, 1, 2, 999, 65_535, 1_000_000, 2_000_000, 8_000_000] {
            for sel in [0, 1] {
                let packed = Float((atom + 1) * 2 + sel)
                let back = Int((packed / 2).rounded(.down)) - 1
                let flag = Int(packed.truncatingRemainder(dividingBy: 2))
                #expect(back == atom,
                        "atom \(atom) came back as \(back) after packing")
                #expect(flag == sel,
                        "the selected flag was lost for atom \(atom)")
            }
        }
    }

    /// And picking reads the frame on screen rather than drawing a new one.
    /// The second render is what made the canvas flash magenta on click.
    @Test("the live pass writes an id buffer and picking reads it")
    func liveBufferIsUsed() throws {
        let r = try Self.source("Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(r.contains("pass.colorAttachments[1].texture = liveIDTexture"),
                "the live pass stopped writing ids, so picking has nothing to read")
        #expect(r.contains("public func pickLive("),
                "pickLive is gone")
        let app = try Self.source("Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("engine.renderer.pickLive("),
                "the click handler no longer reads the live buffer")
        #expect(!app.contains("let frame = try? engine.renderer.render("),
                "the click renders the whole scene again, which is what flashed magenta")
    }
}
