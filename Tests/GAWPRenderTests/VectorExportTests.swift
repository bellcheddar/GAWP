import Testing
import Foundation
import simd
import GAWPStyle
import CoreGraphics
@testable import GAWPRender

@Suite("§8 hybrid export — cartoons are vectors")
struct VectorExportTests {

    /// **`ExportPlan` has reported `vector: cartoon, label · raster: surface`
    /// on every export since Phase 2 — and there was no PDF writer at all.**
    ///
    /// A layer split announced and never honoured is precisely the
    /// plausible-wrong-answer R2 forbids: a reader had no way to tell the
    /// claim from the fact, because the claim was printed either way.
    @Test("a PDF is written, and it is a PDF")
    func writesARealPDF() throws {
        let path = Self.temporary("pdf")
        defer { try? FileManager.default.removeItem(atPath: path) }
        try VectorExport.writePDF(
            raster: nil, rasterWidth: 0, rasterHeight: 0,
            facets: Self.triangle(), legend: nil,
            widthMillimetres: 89, heightMillimetres: 66.7,
            measurements: [], pointsPerAngstrom: 0, barÅngströms: nil,
            title: nil, ground: Palette.white,
            provenance: nil, to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(data.prefix(5) == Data("%PDF-".utf8), "not a PDF")
        #expect(data.count > 400, "\(data.count) bytes is too small to be real")
    }

    /// Sized in POINTS from millimetres. A PDF has no dpi, and a figure laid
    /// out in pixels is the thing journals reject — 89 mm is Nature's single
    /// column, which is 252.3 pt.
    @Test("the page is the preset's physical size")
    func pageIsPhysicallySized() throws {
        let path = Self.temporary("pdf")
        defer { try? FileManager.default.removeItem(atPath: path) }
        try VectorExport.writePDF(
            raster: nil, rasterWidth: 0, rasterHeight: 0,
            facets: Self.triangle(), legend: nil,
            widthMillimetres: 89, heightMillimetres: 66.75,
            measurements: [], pointsPerAngstrom: 0, barÅngströms: nil,
            title: nil, ground: Palette.white,
            provenance: nil, to: path)
        let doc = try #require(CGPDFDocument(
            URL(fileURLWithPath: path) as CFURL))
        let page = try #require(doc.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        let expected = 89.0 * 72.0 / 25.4
        let got = Double(box.width)
        #expect(abs(got - expected) < 0.5, "\(got) pt, expected \(expected)")
    }

    /// **Back faces are culled, and this is not cosmetic.** The ribbon is a
    /// closed opaque box section, so its inside faces are never visible — but
    /// a painter's sort does not know that, and drew them over the top faces
    /// wherever a centroid happened to be nearer. The result was a dark
    /// stipple running the length of every helix: the inside of the tube,
    /// showing through.
    @Test("culling removes half the facets of a closed tube")
    func cullingHalvesAClosedTube() {
        let ribbon = Self.straightRibbon(samples: 12)
        let vp = matrix_identity_float4x4
        let facets = VectorExport.facets(ribbon, viewProjection: vp,
                                         view: matrix_identity_float4x4,
                                         colourFor: { _ in .one })
        // 11 pairs × `defaultSides` quads × 2 triangles before culling; a
        // closed tube viewed from outside shows about half. The bound was the
        // literal 88 that four sides gave.
        let uncelled = 11 * RibbonMesh.defaultSides * 2
        #expect(facets.count > 0, "nothing survived culling")
        #expect(facets.count < uncelled,
                "\(facets.count) of \(uncelled) — nothing was culled")
        // "About half" is the actual claim, so it is asserted rather than
        // implied by an upper bound that a single surviving facet satisfies.
        #expect(facets.count > uncelled / 4,
                "\(facets.count) of \(uncelled) — far too much was culled")
    }

    /// Back to front. PDF has no depth buffer; this sort is the whole of the
    /// visibility solution, which is why interpenetrating geometry is a
    /// STATED limitation rather than a bug to be found later.
    @Test("facets are sorted back to front")
    func sortedBackToFront() {
        let ribbon = Self.straightRibbon(samples: 8)
        let facets = VectorExport.facets(ribbon,
                                         viewProjection: matrix_identity_float4x4,
                                         view: matrix_identity_float4x4,
                                         colourFor: { _ in .one })
        for (a, b) in zip(facets, facets.dropFirst()) {
            #expect(a.depth >= b.depth, "\(a.depth) before \(b.depth)")
        }
    }

    /// The vector cartoon uses the GPU mesh's OWN cross-section function. A
    /// second copy of that geometry would drift from the raster one the first
    /// time either was touched, and a figure whose vector and raster forms
    /// disagree is worse than one that only rasterises.
    @Test("the vector and raster cartoons share one geometry")
    func geometryIsShared() throws {
        let src = try Self.code("Sources/GAWPRender/VectorExport.swift")
        #expect(src.contains("RibbonMesh.crossSection"),
                "the vector exporter builds its own cross-section")
        // And the lighting is the shader's, stated in the file so the two
        // cannot be changed apart silently.
        #expect(src.contains("float3 light = normalize(float3(0.3, 0.5, 1.0))"),
                "the shader's light is not recorded beside the copy of it")
    }

    // MARK: - fixtures

    static func triangle() -> [VectorExport.Facet] {
        [VectorExport.Facet(a: SIMD2(-0.5, -0.5), b: SIMD2(0.5, -0.5),
                            c: SIMD2(0, 0.5), depth: 1, shade: 1,
                            colour: SIMD3(0.2, 0.4, 0.8))]
    }

    static func straightRibbon(samples n: Int) -> RibbonGeometry {
        var out: [RibbonSample] = []
        for i in 0..<n {
            out.append(RibbonSample(
                position: SIMD3(Float(i) * 0.1 - 0.5, 0, 0),
                tangent: SIMD3(1, 0, 0), normal: SIMD3(0, 0, 1),
                binormal: SIMD3(0, 1, 0), kind: .coil,
                residueIndex: Int32(i), runFraction: Float(i) / Float(n)))
        }
        return RibbonGeometry(samples: out, segments: [0..<n])
    }

    static func temporary(_ ext: String) -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-vec-\(UUID().uuidString).\(ext)").path
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

@Suite("Task 4.2 — marching cubes on export only")
struct SurfaceVectorTests {

    /// **Task 4.2: "geometry emitted for vector figures."**
    ///
    /// The architecture already split 4.1 from 4.2 correctly — the
    /// interactive path raymarches and the export path meshes, both through
    /// `SurfaceBuilder.field` so they cannot disagree about what the surface
    /// IS. What was missing is that the mesh was uploaded to the GPU and
    /// **the triangles were thrown away**, so a vector figure had nothing to
    /// emit and fell back to raster.
    @Test("an interleaved mesh becomes facets")
    func meshBecomesFacets() {
        // Two triangles of a quad facing the camera, in the ribbon's own
        // eight-float layout: position, colour, normal, pad.
        var mesh = InterleavedMesh()
        let normal: [Float] = [0, 0, 1]
        for (x, y) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
            mesh.vertices += [Float(x), Float(y), 0, 0,
                              normal[0], normal[1], normal[2], 0]
        }
        mesh.indices = [0, 1, 2, 0, 2, 3]
        let facets = VectorExport.facets(
            interleaved: mesh, viewProjection: matrix_identity_float4x4,
            view: matrix_identity_float4x4, colour: SIMD3(0.5, 0.6, 0.7))
        #expect(facets.count == 2, "\(facets.count)")
    }

    /// **The stored normal, not the screen-space winding.**
    ///
    /// Winding works for the ribbon, whose cross-sections are emitted in a
    /// known order. Marching cubes winding is *not reliably consistent*, so
    /// culling by it kept back faces and dropped front ones — dark cracks
    /// through every concave region of the surface, which is exactly where a
    /// reader looks at a binding site. The mesh's normals come from the SDF
    /// gradient and point outward by construction.
    @Test("a face turned away is culled by its normal")
    func backFacesCulledByNormal() {
        var mesh = InterleavedMesh()
        // Same quad, normal pointing AWAY from the camera.
        for (x, y) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0)] {
            mesh.vertices += [Float(x), Float(y), 0, 0, 0, 0, -1, 0]
        }
        mesh.indices = [0, 1, 2]
        let facets = VectorExport.facets(
            interleaved: mesh, viewProjection: matrix_identity_float4x4,
            view: matrix_identity_float4x4, colour: .one)
        #expect(facets.isEmpty, "a back-facing triangle survived: \(facets.count)")
    }

    /// The exporter reads the ribbon's eight-float layout rather than asking
    /// for a second one — `RibbonMesh.upload` already takes both, because
    /// *"a second triangle pipeline that differed only in where its vertices
    /// came from would be two things to keep in step for no gain."*
    @Test("one vertex layout serves both")
    func oneLayout() throws {
        let src = try VectorExportTests.code(
            "Sources/GAWPRender/VectorExport.swift")
        #expect(src.contains("v * 8"), "the interleaved stride is not 8")
        #expect(src.contains("v * 8 + 4"),
                "the normal is not read from offset 4")
    }
}
