import Testing
import Foundation
import GAWPData
@testable import GAWPRender

/// **NO VERTEX OF A SURFACE MAY PACK A WHOLE NUMBER INTO `normal.w`.**
///
/// The surface borrows the ribbon's vertex format, and that float carries
/// two different things depending on which mesh holds it: a cartoon packs
/// a residue's pick id, `id * 2 + selected`, and a surface packs
/// `otherSlot + distance` for the colour blend. The rasteriser is told
/// which mesh it has by a uniform. **The tracer is not**, and the test it
/// uses instead is that a surface's value has a FRACTION — see the pick-id
/// read in `RayTracedTierC`.
///
/// So a surface vertex whose fraction is exactly zero is read as a pick
/// id, and `fmod(slot, 2) > 0.5` draws every odd palette slot as a
/// SELECTED object. That is what a white hairline down every colour
/// boundary turned out to be, 2026-12-16: 30,104 pixels of a 4CHA surface
/// coloured by chain, 667 of them off by more than 60 levels, the worst
/// going from a blown `145,255,255` to `107,55,0` once the floor was put
/// in. Holding the fraction above zero gives a picture byte-identical to
/// one with the tracer's selection test deleted outright, which is what
/// says the floor removes that and nothing else.
///
/// `seamDistance` is exactly 0 at a crossing vertex, so the band path wrote
/// one for every vertex sitting right on a boundary. The file's own comment
/// had already said *zero is a valid seam value, which is why nothing may
/// write it* — about a different case, while this path wrote one anyway.
@Suite("the seam channel never looks like a pick id")
struct SeamChannelTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// Every packed value on a many-coloured surface, against the one test
    /// the tracer has.
    @Test("a many-coloured surface packs a fraction at every vertex",
          arguments: ["1crn", "1ubq"])
    func fractionEverywhere(_ name: String) throws {
        let s = try Self.structure(name)
        let atoms = Array(0..<s.atoms.count)
        // Colours that change along the structure, so the mesh is cut.
        var n: UInt8 = 0
        let mesh = SurfaceBuilder.mesh(for: s, atoms: atoms,
                                       colourFor: { _ in
                                           n = n &+ 1
                                           return n % 6 &+ 1
                                       })
        let stride = InterleavedMesh.floatsPerVertex
        let count = mesh.vertices.count / stride
        let few = "which is too few for this to be measuring anything"
        try #require(count > 1000,
                     "\(name) meshed to \(count) vertices, \(few)")
        // The packed seam rides in the fourth float of the normal, which is
        // the eighth of the vertex.
        var whole = 0
        var onSeam = 0
        for v in 0..<count {
            let packed = mesh.vertices[v * stride + 7]
            if packed == packed.rounded(.down) { whole += 1 }
            if packed - packed.rounded(.down) < 0.01 { onSeam += 1 }
        }
        // **THE POSITIVE CONTROL IS IN THE SAME MEASUREMENT.** A mesh with
        // no vertex near a seam would pass the first check by having no
        // band at all, which is the shape of a test that cannot fail.
        let none = "has no vertex near a colour boundary at all, so nothing here is being tested"
        #expect(onSeam > 0, "\(name) \(none): \(count) vertices")
        let why = "The tracer reads each as a residue pick id and draws the odd palette slots selected — a white hairline down the boundary."
        #expect(whole == 0,
                "\(name) packs a whole number at \(whole) of \(count) vertices. \(why)")
    }

    /// A single-colour surface has no band, and the no-seam path has its
    /// own reason for what it writes: `colour + 0.999`, never a whole
    /// number either, because the same read applies to it.
    @Test("a single-colour surface packs a fraction too")
    func singleColour() throws {
        let s = try Self.structure("1crn")
        let mesh = SurfaceBuilder.mesh(for: s,
                                       atoms: Array(0..<s.atoms.count),
                                       colourFor: { _ in 3 })
        let stride = InterleavedMesh.floatsPerVertex
        let count = mesh.vertices.count / stride
        try #require(count > 1000, "1crn meshed to \(count) vertices")
        var whole = 0
        for v in 0..<count where
            mesh.vertices[v * stride + 7]
                == mesh.vertices[v * stride + 7].rounded(.down) {
            whole += 1
        }
        #expect(whole == 0,
                "a one-colour surface packs a whole number at \(whole) of \(count) vertices")
    }
}
