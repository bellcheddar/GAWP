import Testing
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("STYLE.md §10 — transparency reaches the figure")
struct TransparencyBlendTests {

    /// **`60% transparent` parsed, round-tripped, and the figure was
    /// byte-identical with and without it.** It is in §10's **v1** column and
    /// opens §12.1's worked example.
    ///
    /// Applied as a LAYER rather than alpha in the shaders: the scene is
    /// already rendered per member and composited, so a transparent selection
    /// is one more layer. No shader change, and the opaque path that 34
    /// acceptance checks depend on is untouched.
    @Test("blending moves a pixel toward what is behind it")
    func blendMovesTowardTheBase() {
        let w = 4, h = 1, n = w * h
        let base = ImpostorRenderer.Frame(
            width: w, height: h,
            colour: [UInt8](repeating: 200, count: n * 4),
            ids: [UInt32](repeating: 0, count: n),
            depth: [Float](repeating: 1, count: n))
        let over = ImpostorRenderer.Frame(
            width: w, height: h,
            colour: [UInt8](repeating: 100, count: n * 4),
            ids: [UInt32](repeating: 7, count: n),
            depth: [Float](repeating: 0.5, count: n))

        // 60% transparent is alpha 0.4: 0.4·100 + 0.6·200 = 160.
        let out = ImpostorRenderer.Frame.blended(base, with: over, alpha: 0.4)
        #expect(out.frame.colour[0] == 160, "\(out.frame.colour[0])")
        #expect(out.pixels == n, "\(out.pixels)")
    }

    /// **A layer behind the base does not show.** A transparent cartoon
    /// behind a solid ligand is still behind it, so the depth test stays.
    @Test("a layer behind the base is not blended")
    func behindIsNotBlended() {
        let n = 4
        let base = ImpostorRenderer.Frame(
            width: n, height: 1,
            colour: [UInt8](repeating: 200, count: n * 4),
            ids: [UInt32](repeating: 3, count: n),
            depth: [Float](repeating: 0.2, count: n))
        let over = ImpostorRenderer.Frame(
            width: n, height: 1,
            colour: [UInt8](repeating: 100, count: n * 4),
            ids: [UInt32](repeating: 7, count: n),
            depth: [Float](repeating: 0.9, count: n))
        let out = ImpostorRenderer.Frame.blended(base, with: over, alpha: 0.4)
        #expect(out.frame.colour[0] == 200, "\(out.frame.colour[0])")
        #expect(out.pixels == 0, "\(out.pixels)")
    }

    /// A mostly-transparent layer does not claim the pixel for picking: a
    /// 40%-opaque cartoon should not win the atom ID over what shows through
    /// it.
    @Test("a faint layer does not take the atom id")
    func faintLayerKeepsTheId() {
        let n = 2
        let base = ImpostorRenderer.Frame(
            width: n, height: 1,
            colour: [UInt8](repeating: 200, count: n * 4),
            ids: [UInt32](repeating: 3, count: n),
            depth: [Float](repeating: 1, count: n))
        let over = ImpostorRenderer.Frame(
            width: n, height: 1,
            colour: [UInt8](repeating: 100, count: n * 4),
            ids: [UInt32](repeating: 7, count: n),
            depth: [Float](repeating: 0.5, count: n))
        #expect(ImpostorRenderer.Frame
            .blended(base, with: over, alpha: 0.4).frame.ids[0] == 3)
        #expect(ImpostorRenderer.Frame
            .blended(base, with: over, alpha: 0.9).frame.ids[0] == 7)
    }

    /// **The ribbon was built from the STRUCTURE and ignored visibility.**
    ///
    /// `visible` only ever controlled atom impostors, so hiding part of a
    /// chain left its cartoon drawn — and the two transparency layers came
    /// out identical, 0 pixels different. Invisible while nothing ever asked
    /// for a partial ribbon.
    @Test("the ribbon builder can trace a subset")
    func ribbonTracesASubset() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let whole = RibbonBuilder.build(s)
        let half = RibbonBuilder.build(
            s, residues: Set(0..<(s.residues.count / 2)))
        let why = "\(half.samples.count) vs \(whole.samples.count)"
        #expect(half.samples.count < whole.samples.count, "\(why)")
        #expect(half.samples.count > 0, "the subset traced nothing")
    }
}
