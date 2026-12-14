import Testing
import Foundation
import GAWPData
import simd
@testable import GAWPRender

@Suite("A surface colour seam is a band, not a knife edge")
struct SeamBandTests {

    /// A two-colour field over a small box: everything with x below the
    /// midpoint is slot 3, everything above is slot 7. The seam is a plane,
    /// so every vertex's distance to it is known exactly.
    static func mesh() -> InterleavedMesh? {
        let s = try? MMCIFReader().read(contentsOf:
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("fixtures/cif/1crn.cif"))
        guard let s else { return nil }
        var p = SurfaceBuilder.Parameters()
        p.voxelSize = 0.8
        var mid: Float = 0
        for i in 0..<s.atomCount { mid += s.atoms.x[i] }
        mid /= Float(max(s.atomCount, 1))
        let m = SurfaceBuilder.mesh(for: s, atoms: Array(0..<s.atomCount),
                                    parameters: p) { $0.x < mid ? 3 : 7 }
        return m.vertexCount > 0 ? m : nil
    }

    /// **THE CUT MADE THE BOUNDARY EXACT AND, IN THE SAME STROKE, HARD.**
    ///
    /// Every sub-triangle is one colour after the cut, so `ribbon_fragment`
    /// finds no second colour among its corners and its soft path never
    /// fires. Measured on 1BL8 by chain: a ONE pixel transition.
    ///
    /// Each vertex now carries `other + fraction` in `normal.w`. This
    /// checks the half that a shader cannot: that some vertices really sit
    /// inside the band naming the colour ACROSS the seam, and that the
    /// integer part is constant over every triangle — which is the whole
    /// reason band triangles are unshared. A triangle whose corners
    /// disagree there makes `floor` land between two slots, which drew a
    /// bright yellow fringe along a teal/salmon boundary: two colours that
    /// mix to pale green, so the fringe was a third slot read by accident.
    @Test("every triangle agrees on the colour across its seam")
    func otherSlotIsConstantPerTriangle() throws {
        let m = try #require(SeamBandTests.mesh())
        let stride = InterleavedMesh.floatsPerVertex
        func packed(_ v: Int) -> Float { m.vertices[v * stride + 7] }

        var inBand = 0
        var i = 0
        while i + 2 < m.indices.count {
            let c = [Int(m.indices[i]), Int(m.indices[i + 1]),
                     Int(m.indices[i + 2])]
            i += 3
            let others = c.map { Float(Int(packed($0))) }
            let why = "a triangle names two colours across its seam: "
                + "\(others) — floor() will read a slot between them"
            #expect(others[0] == others[1] && others[1] == others[2],
                    "\(why)")
            // A corner whose fraction is below 1 and whose `other` is not
            // its own colour is a vertex inside the band.
            for v in c {
                let own = Float(Int(m.vertices[v * stride + 3]))
                let other = Float(Int(packed(v)))
                let f = packed(v) - other
                if other != own, f < 0.95 { inBand += 1 }
            }
        }
        let why = "no vertex sits inside the band naming the colour across "
            + "the seam, so nothing would blend"
        #expect(inBand > 20, "\(why)")
    }

    /// The positive control for the fraction: it has to actually vary.
    /// A constant would blend the whole surface, or none of it, and the
    /// test above would not notice either.
    @Test("the band fraction spans its range")
    func theFractionVaries() throws {
        let m = try #require(SeamBandTests.mesh())
        let stride = InterleavedMesh.floatsPerVertex
        var low = false, high = false
        for v in 0..<m.vertexCount {
            let p = m.vertices[v * stride + 7]
            let f = p - Float(Int(p))
            if f < 0.2 { low = true }
            if f > 0.9 { high = true }
        }
        #expect(low, "no vertex sits on a seam, so there is no band")
        #expect(high, "no vertex is fully inland — everything would blend")
    }
}
