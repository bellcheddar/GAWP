import Testing
import Foundation
import simd
@testable import GAWPRender

@Suite("label draws something")
struct LabelRendererTests {

    /// **`label the ligand` drew nothing.**
    ///
    /// The verb has parsed since Phase 1. `ExportContent.label` declares
    /// labels a VECTOR layer. §8's minimum-legible-type check exists *for
    /// labels* and runs on every export. And nothing ever drew one — so a
    /// script could say `label the ligand`, pass the 5 pt check, and produce
    /// a figure with no text on it at all.
    @Test("a label lands on the thing it names")
    func labelLandsOnItsAnchor() {
        // Identity projection: a point at the origin lands dead centre.
        let placed = LabelRenderer.place(
            "ATP355", at: SIMD3(0, 0, 0),
            viewProjection: matrix_identity_float4x4,
            width: 1000, height: 800)
        let p = try! #require(placed)
        #expect(abs(p.at.x - 500) < 1, "\(p.at.x)")
        #expect(abs(p.at.y - 400) < 1, "\(p.at.y)")
    }

    /// **Off-screen labels are dropped, not clamped.** A label pinned to the
    /// border points at nothing, and a reader cannot tell it from one that
    /// belongs there.
    @Test("an off-screen anchor produces no label")
    func offScreenIsDropped() {
        for away in [SIMD3<Float>(5, 0, 0), SIMD3<Float>(0, -9, 0)] {
            let placed = LabelRenderer.place(
                "X", at: away, viewProjection: matrix_identity_float4x4,
                width: 1000, height: 800)
            #expect(placed == nil, "a label at \(away) was placed anyway")
        }
    }

    /// **The stroke width is NEGATIVE, and that is the whole bug.**
    ///
    /// CoreText reads a POSITIVE stroke width as "stroke only, no fill". The
    /// first version used +6 and drew the white halo with nothing inside it —
    /// a white-on-white label, effectively invisible, from code whose ink
    /// colour was correctly near-black. Visible only by looking at the
    /// figure.
    @Test("the glyphs are filled as well as haloed")
    func glyphsAreFilled() throws {
        let src = try LabelRendererTests.code(
            "Sources/GAWPRender/LabelRenderer.swift")
        #expect(src.contains("value: -6.0"),
                "a positive stroke width draws the halo and no glyph")
    }

    /// Drawing must actually change pixels — the check the whole feature
    /// failed for months.
    @Test("drawing a label changes the buffer")
    func drawingChangesPixels() {
        var pixels = [UInt8](repeating: 255, count: 400 * 200 * 4)
        let before = pixels
        let placed = LabelRenderer.Placed(
            text: "ATP355", at: CGPoint(x: 200, y: 100), depth: 1)
        LabelRenderer.draw([placed], into: &pixels,
                           width: 400, height: 200, points: 12, dpi: 150)
        #expect(pixels != before, "the label drew nothing")
        let changed = zip(pixels, before).filter { $0 != $1 }.count
        let why = "only \(changed) bytes changed — too few for six glyphs "
                + "with a halo"
        #expect(changed > 200, "\(why)")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
