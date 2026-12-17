import Testing
import Foundation
import Metal
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **Tier C traces the ribbon, not just spheres.**
///
/// `with shadows` routes to tier C, and tier C built its acceleration
/// structure from bounding boxes alone. `TracedFigure` therefore REFUSED
/// every cartoon — the default style and the commonest figure in the tool —
/// so the modifier could not be applied to what people actually draw.
///
/// Three separate failures were found making this work, and each one
/// produced a finished figure with a successful-looking run beside it:
///
/// 1. `makeBuffer(bytes:length:0)` returns nil. A cartoon has no spheres, so
///    the colour buffer was nil, `trace` returned at its guard, and the
///    figure came out PURE BLACK.
/// 2. The triangle geometry defaulted to non-opaque, so Metal handed every
///    triangle hit to the bounding-box intersection function at table offset
///    0, which rejected it. The figure came out PURE WHITE.
/// 3. The run reported "0 atoms traced" throughout, which was true, and is
///    also exactly what it says when nothing is traced at all.
///
/// So these tests assert on PIXELS, not on a call succeeding.
@Suite("tier C traces cartoons")
struct TracedCartoonTests {

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
    }

    /// Builds a cartoon scene and traces it.
    static func trace(_ statements: [String], device: MTLDevice)
        throws -> (nonBackground: Int, total: Int, atoms: Int, triangles: Int) {
        let s = try MMCIFReader().read(contentsOf: fixture("1ubq.cif"))
        var scene = SceneState()
        for line in statements {
            scene.apply(try Canon.parse(line))
        }
        let built = try SceneRenderer.build(scene: scene, structure: s,
                                            device: device, notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        var points: [SIMD4<Float>] = built.visiblePoints
        if points.isEmpty, let geo = built.ribbonGeometry {
            points = geo.samples.map { s -> SIMD4<Float> in
                SIMD4(s.position.x, s.position.y, s.position.z, 1)
            }
        }
        var cam = Camera()
        cam.frame(points: points, aspect: 1)
        let out = try TracedFigure.render(scene: scene, state: built,
                                          renderer: renderer, camera: cam,
                                          width: 160, height: 120,
                                          samples: 4, bounces: 2,
                                          denoise: false)
        // Count pixels that are not the white background.
        var nonBackground = 0
        let px: [UInt8] = out.frame.colour
        var i = 0
        while i + 2 < px.count {
            let l = (Int(px[i]) + Int(px[i + 1]) + Int(px[i + 2])) / 3
            if l < 250 { nonBackground += 1 }
            i += 4
        }
        return (nonBackground, px.count / 4, out.atoms, out.triangles)
    }

    /// THE TEST THAT WOULD HAVE CAUGHT BOTH FAILURES. A cartoon that traces
    /// to a uniform field — white or black — passes every count and is not a
    /// figure.
    @Test("a traced cartoon has a molecule in it")
    func cartoonHasPixels() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        let r = try Self.trace(["hide water",
                                "show the protein as cartoon with shadows",
                                "colour the protein by secondary structure"],
                               device: device)
        #expect(r.triangles > 0, "no ribbon triangles reached the tracer")
        #expect(r.atoms == 0, "a cartoon should trace no sphere impostors")
        // Between 2% and 80%: a molecule occupies part of the frame. A
        // uniform field is 0% or 100%, and both have been produced here.
        let fraction = Double(r.nonBackground) / Double(r.total)
        #expect(fraction > 0.02,
                "the traced cartoon is a blank field — \(r.nonBackground) of \(r.total) pixels differ from the background")
        #expect(fraction < 0.80,
                "the traced cartoon fills the frame — \(fraction) covered")
    }

    /// POSITIVE CONTROL. If spheres also came out blank the test above would
    /// be measuring a broken tracer rather than a broken cartoon.
    @Test("spheres still trace, which is what makes the cartoon test mean something")
    func spheresStillTrace() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        let r = try Self.trace(["hide water",
                                "show the protein as spheres with shadows"],
                               device: device)
        #expect(r.atoms > 0, "no atoms reached the tracer")
        #expect(Double(r.nonBackground) / Double(r.total) > 0.02,
                "the traced spheres are a blank field")
    }

    /// A RAYMARCHED SURFACE IS STILL REFUSED, and by name. `build` here
    /// takes its default surface mode, which is the raymarch: no triangles
    /// reach the ribbon buffer, so tracing would show the atoms underneath
    /// and hand back a space-filling model under the name of a surface. A
    /// MESHED one is traced; `TracedFigureTests` holds that half.
    @Test("a surface is refused rather than substituted")
    func surfaceRefused() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        #expect(throws: TracedFigure.Refusal.self) {
            _ = try Self.trace(["hide water",
                                "show the protein as surface with shadows"],
                               device: device)
        }
    }
}

/// **The crash that shipped in 1.2 (6), and the fix for it.**
///
/// Metal will not hold both geometry types in ONE primitive acceleration
/// structure. Both descriptors build, both sizes compute, and then the build
/// sends a bounding-box selector to the triangle descriptor:
///
///   -[MTLAccelerationStructureTriangleGeometryDescriptor boundingBoxBuffer]:
///     unrecognized selector
///
/// An uncaught NSException, which `try?` cannot catch — the app and the CLI
/// both die outright, exit 134. It stayed hidden while cartoons were refused,
/// because every traced figure was then spheres alone or ribbon alone. The
/// first figure with a cartoon AND a sphere selection crashed, and a protein
/// cartoon with its ligand drawn as spheres is one of the commonest figures
/// anyone makes.
///
/// The first fix REFUSED the combination, because a refusal is bad and a
/// crash is worse. These tests asserted that refusal for about twenty
/// minutes. The real fix is one primitive structure per geometry type under
/// an INSTANCE acceleration structure, so they now assert what the figure
/// should have done all along.
@Suite("a cartoon and spheres trace together")
struct MixedGeometryTests {

    /// THE EXACT FIGURE THAT CRASHED.
    @Test("a cartoon with a sphere selection traces both")
    func tracesMixed() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        let r = try TracedCartoonTests.trace(
            ["hide water",
             "show the protein as cartoon with shadows",
             "show residue 48 of chain A as spheres"],
            device: device)
        #expect(r.triangles > 0, "the ribbon did not reach the tracer")
        #expect(r.atoms > 0, "the sphere selection did not reach the tracer")
        let fraction = Double(r.nonBackground) / Double(r.total)
        #expect(fraction > 0.02,
                "the mixed figure is a blank field — \(r.nonBackground) of \(r.total) pixels differ from the background")
        #expect(fraction < 0.80, "the mixed figure fills the frame")
    }

    /// POSITIVE CONTROLS: each on its own still traces, so instancing did
    /// not break the single-geometry paths it now wraps.
    @Test("each geometry on its own still traces")
    func eachAloneStillTraces() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        let cartoon = try TracedCartoonTests.trace(
            ["hide water", "show the protein as cartoon with shadows"],
            device: device)
        #expect(cartoon.triangles > 0, "the cartoon stopped tracing")
        #expect(cartoon.atoms == 0, "a cartoon traced sphere impostors")
        let spheres = try TracedCartoonTests.trace(
            ["hide water", "show the protein as spheres with shadows"],
            device: device)
        #expect(spheres.atoms > 0, "the spheres stopped tracing")
        #expect(spheres.triangles == 0, "a sphere figure traced ribbon triangles")
    }
}
