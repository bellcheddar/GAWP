import Testing
import Foundation
import GAWPData
import GAWPGrammar
import GAWPStyle
import Metal
import simd
@testable import GAWPRender

/// **WHERE TWO COLOURS MEET ON ONE SURFACE.** See `ColourBoundary`.
///
/// Marc, 2026-12-11, of a traced cartoon where a blue residue met a
/// yellow-green one: *"smooth jagged color transitions like this"*. Three
/// things are held here, each against the renderer as it was
/// (`boundaryAA = false`) so that each is known to fail on the defect:
///
///  * the two tiers draw the line in the same place;
///  * a dragged frame, which is one ray through each pixel's centre, shows
///    a boundary pixel as what the converged picture will;
///  * and a colour no vertex holds is never more than a pixel wide, which
///    is what attempt 2's grey band was not.
///
/// **THROUGH THE APP'S CAMERA.** The viewport is orthographic and most of
/// this target's tracer tests are not; see `SmoothTracingTests.appCamera`
/// for what that hid. Everything here is measured through both.
///
/// `GAWP_BOUNDARY_DUMP=<dir>` writes every picture measured, for looking.
@Suite("where two colours meet on one surface", .serialized)
struct ColourBoundaryTests {

    /// 800 x 600 and not the 1280 x 960 `SmoothTracingTests` measures at:
    /// this target is the gate's longest stage, a debug build reads a
    /// picture back at a second a megapixel, and nothing here needs more
    /// than a line a few hundred pixels long. `GAWP_BOUNDARY_SIZE` is
    /// another width, for looking.
    static let width = ProcessInfo.processInfo
        .environment["GAWP_BOUNDARY_SIZE"].flatMap { Int($0) } ?? 800
    static var height: Int { width * 3 / 4 }
    static let ground = SIMD3<Float>(0.05, 0.05, 0.06)

    static var dump: String? {
        ProcessInfo.processInfo.environment["GAWP_BOUNDARY_DUMP"]
    }

    /// Orange against blue and nothing else: the two colours whose blend
    /// is the grey Marc refused on 2026-12-07.
    static let twoColours = [
        "hide water", "show the protein as cartoon",
        "colour the protein in blue",
        "colour hydrophobic residues in orange",
    ]
    /// **THE SAME TWO COLOURS ON A MOLECULAR SURFACE.** Every other script
    /// in this suite draws a CARTOON, and the suite is titled for surfaces:
    /// the white hairline of 2026-12-16 was on a surface, down every colour
    /// boundary, and nothing here could see it because nothing here drew one.
    static let twoColoursSurface = [
        "hide water", "show the protein as surface",
        "colour the protein in blue",
        "colour hydrophobic residues in orange",
    ]

    /// The figure the invariant was written for: grey is its legend's own
    /// third category.
    static let hydrophobicity = [
        "hide water", "show the protein as cartoon",
        "colour the protein by hydrophobicity",
    ]
    /// What the app opens a structure as, and what Marc's picture was of.
    static let rainbow = [
        "show the protein as cartoon", "colour the protein by rainbow",
    ]

    struct Figure {
        let state: SceneGPUState
        let tracer: RayTracedTierC
        let renderer: ImpostorRenderer
        let queue: MTLCommandQueue
        let device: MTLDevice
        /// Framed on the chain and then brought in, so that a ring of the
        /// ribbon is tens of pixels and the line across it can be seen.
        func camera(orthographic: Bool, zoom: Float = 0.3) -> Camera {
            // **AND A SURFACE HAS NO RIBBON SAMPLES.** This framed on the
            // CARTOON's spine, so `show the protein as surface` framed on an
            // empty point set and both tiers rendered nothing — 0 pixels, in
            // a suite titled for surfaces. The mesh's own vertices are the
            // points when there is no spine.
            var pts = state.ribbonGeometry?.samples.map {
                SIMD4($0.position.x, $0.position.y, $0.position.z, 1)
            } ?? []
            if pts.isEmpty, let m = state.surfaceMesh {
                let step = InterleavedMesh.floatsPerVertex
                let last = m.vertices.count - step
                var i = 0
                while i <= last {
                    let x = m.vertices[i]
                    let y = m.vertices[i + 1]
                    let z = m.vertices[i + 2]
                    pts.append(SIMD4<Float>(x, y, z, 1))
                    i += step * 16
                }
            }
            var c = Camera(isOrthographic: orthographic)
            c.frame(points: pts, aspect: Float(ColourBoundaryTests.width)
                                       / Float(ColourBoundaryTests.height))
            c.zoom(factor: zoom)
            return c
        }
    }

    static func figure(_ lines: [String]) throws -> Figure {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing,
                     "no ray tracing: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(from: state)
        return Figure(state: state, tracer: tracer,
                      renderer: try ImpostorRenderer(device: device),
                      queue: try #require(device.makeCommandQueue()),
                      device: device)
    }

    static func target(_ device: MTLDevice) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = RayTracedTierC.outputFormat
        d.width = width; d.height = height
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        return try #require(device.makeTexture(descriptor: d))
    }

    /// **THE COLOUR THE TRACER DREW, under its first light alone.** One
    /// bounce, so a pixel is its albedo times a grey: the hue is the
    /// albedo's and only the level is the light's. NOT the albedo guide,
    /// which holds the one colour the pixel is mostly on and never the
    /// mixture; see the kernel. Alpha is the hit's distance from the eye,
    /// which IS the guide's, or -1 for none. `samples` of them averaged on
    /// the CPU when jittered.
    static func albedo(_ f: Figure, camera: Camera, soft: Bool,
                       centred: Bool, samples: Int = 1) throws -> [Float] {
        let out = try target(f.device), normal = try target(f.device)
        let guide = try target(f.device)
        f.tracer.boundaryAA = soft
        var sum = [Float](repeating: 0, count: width * height * 4)
        for i in 0..<samples {
            let cmd = try #require(f.queue.makeCommandBuffer())
            f.tracer.trace(into: out, camera: camera, sampleIndex: i,
                           bounces: 1, centred: centred, background: ground,
                           guides: (normal, guide), in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
            let c = try SmoothTracingTests.floats(out, device: f.device,
                                                  queue: f.queue)
            for k in 0..<sum.count { sum[k] += c[k] }
        }
        // The distance of the LAST sample's hit. A jittered sample misses
        // where a centred one hits only within a pixel of a silhouette,
        // and everything measured here stays two pixels from one.
        let g = try SmoothTracingTests.floats(guide, device: f.device,
                                              queue: f.queue)
        for p in 0..<(width * height) {
            for c in 0..<3 { sum[p * 4 + c] /= Float(samples) }
            sum[p * 4 + 3] = g[p * 4 + 3]
        }
        return sum
    }

    static func raster(_ f: Figure, camera: Camera, soft: Bool)
        throws -> ImpostorRenderer.Frame {
        f.renderer.boundaryAA = soft
        return try f.renderer.render(
            geometry: f.state.geometry, bonds: nil, ribbon: f.state.ribbon,
            instances: nil, camera: camera, width: width, height: height,
            clear: MTLClearColorMake(0, 0, 0, 0))
    }

    /// **THE FRAME A DRAG SHOWS**: `tracedLiveFrame`, moving, a few of
    /// them so that the history behind the last is what a held drag has.
    /// This and not `trace` alone is where a boundary is made soft: the
    /// tracer lists the pixel and `MovingFrame` shows it, from the
    /// finished colours. See the kernel where it lists them.
    static func dragged(_ f: Figure, camera: Camera, soft: Bool)
        throws -> [Float] {
        f.renderer.boundaryAA = soft
        let accumulation = try AccumulationPass(device: f.device)
        var shown: MTLTexture?
        for _ in 0..<8 {
            accumulation.reset()
            let cmd = try #require(f.queue.makeCommandBuffer())
            shown = try f.renderer.tracedLiveFrame(
                tracer: f.tracer, camera: camera, accumulation: accumulation,
                sampleIndex: 0, background: ground, moving: true,
                shown: true, width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        var picture = try SmoothTracingTests.floats(
            try #require(shown), device: f.device, queue: f.queue)
        // The hit's distance in alpha, as `albedo` gives it.
        let guide = try SmoothTracingTests.floats(
            try #require(f.renderer.liveParts).guide, device: f.device,
            queue: f.queue)
        for p in 0..<(width * height) { picture[p * 4 + 3] = guide[p * 4 + 3] }
        return picture
    }

    static func write(_ f: [Float], _ name: String) throws {
        guard let dump else { return }
        try FileManager.default.createDirectory(
            atPath: dump, withIntermediateDirectories: true)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for p in 0..<(width * height) {
            for c in 0..<3 {
                rgba[p * 4 + c] = UInt8(max(0, min(255, f[p * 4 + c] * 255)))
            }
        }
        try RasterExport.writePNG(rgba: rgba, width: width, height: height,
                                  dpi: 72, to: "\(dump)/\(name).png")
    }

    static func write(_ f: ImpostorRenderer.Frame, _ name: String) throws {
        guard let dump else { return }
        try FileManager.default.createDirectory(
            atPath: dump, withIntermediateDirectories: true)
        try RasterExport.writePNG(f, dpi: 72, to: "\(dump)/\(name).png")
    }

    /// **WHERE THE MEASURING IS DONE**: every pixel that is on the figure
    /// with the figure two pixels round it, on one sheet of ribbon. Taken
    /// once from one picture's distances; `a[p * 4 + 3]` is the distance.
    static func interior(_ a: [Float]) -> [Bool] {
        let covered = (0..<(width * height)).map { a[$0 * 4 + 3] >= 0 }
        return (0..<(width * height)).map {
            inside(covered, $0, reach: 2) && oneSheet(a, $0)
        }
    }

    /// Whether every pixel within `reach` of `p` is on the figure.
    static func inside(_ covered: [Bool], _ p: Int, reach: Int) -> Bool {
        let x = p % width, y = p / width
        guard x >= reach, y >= reach, x < width - reach, y < height - reach
        else { return false }
        for dy in -reach...reach {
            for dx in -reach...reach where !covered[p + dy * width + dx] {
                return false
            }
        }
        return true
    }

    // MARK: - the two tiers draw one line

    /// Which of two colours each pixel is nearer, by the sign of red less
    /// blue; nil off the figure. Light scales a colour and does not turn
    /// orange into blue, so this reads a lit raster frame and an unlit
    /// albedo alike.
    static func sides(_ a: [Float]) -> [Bool?] {
        (0..<(width * height)).map { p in
            a[p * 4 + 3] < 0 ? nil : a[p * 4] > a[p * 4 + 2]
        }
    }
    static func sides(_ f: ImpostorRenderer.Frame) -> [Bool?] {
        (0..<(width * height)).map { p in
            // BGRA.
            f.colour[p * 4 + 3] == 0 ? nil
                : f.colour[p * 4 + 2] > f.colour[p * 4]
        }
    }

    /// Whether the surface under `p` is one sheet for two pixels around:
    /// no step in depth of more than an angstrom, which is one stretch of
    /// ribbon passing in front of another.
    static func oneSheet(_ depth: [Float], _ p: Int) -> Bool {
        var lo = Float.infinity, hi = -Float.infinity
        for dy in -2...2 {
            for dx in -2...2 {
                let d = depth[(p + dy * width + dx) * 4 + 3]
                lo = min(lo, d); hi = max(hi, d)
            }
        }
        return hi - lo < 1
    }

    /// Pixels the two tiers colour differently, per thousand of those both
    /// draw. A pixel on either's silhouette is left out, and one where a
    /// nearer stretch of ribbon ends in front of a further one (`depth` is
    /// the tracer's): the tiers are not asked here to agree to the pixel
    /// about where the ribbon ENDS, only about where on it the colour
    /// changes.
    static func disagreement(_ a: [Bool?], _ b: [Bool?], within: [Bool])
        -> (Double, Int) {
        var differ = 0, n = 0
        for p in 0..<(width * height)
        where within[p] && a[p] != nil && b[p] != nil {
            n += 1
            if a[p] != b[p] { differ += 1 }
        }
        return (1000 * Double(differ) / Double(max(n, 1)), n)
    }

    @Test("the tracer and the rasteriser draw a boundary in the same place",
          arguments: [true, false])
    func tiersAgree(_ orthographic: Bool) throws {
        let f = try Self.figure(Self.twoColours)
        let camera = f.camera(orthographic: orthographic)
        let lens = orthographic ? "orthographic" : "perspective"
        let tracedNow = try Self.albedo(f, camera: camera, soft: true,
                                        centred: true)
        let tracedWas = try Self.albedo(f, camera: camera, soft: false,
                                        centred: true)
        let rasterNow = try Self.raster(f, camera: camera, soft: true)
        let rasterWas = try Self.raster(f, camera: camera, soft: false)
        try Self.write(tracedNow, "two-\(lens)-traced-now")
        try Self.write(tracedWas, "two-\(lens)-traced-was")
        try Self.write(rasterNow, "two-\(lens)-raster-now")
        try Self.write(rasterWas, "two-\(lens)-raster-was")
        // The raster's own silhouette is kept out as the tracer's is.
        var within = Self.interior(tracedNow)
        let drawn = Self.sides(rasterNow).map { $0 != nil }
        for p in 0..<(Self.width * Self.height) where within[p] {
            within[p] = Self.inside(drawn, p, reach: 2)
        }
        let (now, n) = Self.disagreement(Self.sides(tracedNow),
                                         Self.sides(rasterNow),
            within: within)
        let (was, _) = Self.disagreement(Self.sides(tracedWas),
                                         Self.sides(rasterWas),
            within: within)
        // Which of the two moved: the old tracer against the NEW raster.
        let (tracerMoved, _) = Self.disagreement(Self.sides(tracedWas),
                                                 Self.sides(rasterNow),
            within: within)
        let (rasterMoved, _) = Self.disagreement(Self.sides(rasterWas),
                                                 Self.sides(rasterNow),
            within: within)
        print(String(format:
            "boundary  %@ · tiers disagree at %.2f per thousand of %d "
            + "pixels; as it was, %.2f. Against the raster now: the old "
            + "tracer %.2f, the old raster %.2f",
            lens, now, n, was, tracerMoved, rasterMoved))
        try #require(n > 20_000,
                     "the figure covers \(n) pixels in both tiers: this measured NOTHING")
        // **0.2 AND 6.6 THROUGH THE APP'S CAMERA; 0.6 AND 4.9 THROUGH A
        // PERSPECTIVE ONE, and the 0.6 is not the colour.** (The 0.2 is
        // the raster's own soft pixel: one that is a little more blue
        // than orange is blue here and, mixed, reads as orange there. It
        // was 0.01 while the tracer mixed in its own shading too.) Through a
        // perspective camera this close the two tiers do not agree about
        // where the RIBBON is: 2,391 pixels of 620,000 are on the figure in
        // one and off it in the other, against 5 through an orthographic
        // one, so every line on it is a fraction of a pixel apart too.
        // That was so before this and is not this test's to hold.
        #expect(now < (orthographic ? 0.5 : 1.5),
                "through an \(lens) camera the tiers colour \(now) pixels in a thousand differently")
        #expect(was > 3,
                "as it was the tiers disagree at \(was) per thousand: this test cannot see the defect it is for")
    }

    // MARK: - a dragged frame shows what the settled one will

    /// Mean distance in HUE, in thousandths and over the pixels where the
    /// converged picture is a mixture, between a dragged frame and the
    /// converged. Hue and not colour, because the two are lit differently:
    /// the reference is the first light alone and a dragged frame has its
    /// bounce.
    static func boundaryError(_ a: [Float], _ ref: [Float], pure: [Bool])
        -> (Double, Int) {
        let within = interior(a)
        var sum = 0.0, n = 0
        for p in 0..<(width * height) where !pure[p] && within[p] {
            sum += Double(simd_distance(hue(a, p), hue(ref, p))) * 1000
            n += 1
        }
        return (sum / Double(max(n, 1)), n)
    }

    /// A colour with its level taken out: red and green as shares of the
    /// sum. Light scales a colour and leaves this alone, and a mixture of
    /// two colours lies on the straight line between theirs.
    static func hue(_ a: [Float], _ p: Int) -> SIMD2<Float> {
        let s = max(a[p * 4] + a[p * 4 + 1] + a[p * 4 + 2], 1e-6)
        return SIMD2(a[p * 4], a[p * 4 + 1]) / s
    }

    /// The hues a figure's vertices hold, read off a hard picture of it:
    /// every hue that a thousandth of the figure or more is drawn in.
    static func palette(of hard: [Float]) -> [SIMD2<Float>] {
        var seen: [SIMD2<Int>: Int] = [:]
        var n = 0
        for p in 0..<(width * height) where hard[p * 4 + 3] >= 0 {
            let h = hue(hard, p)
            seen[SIMD2(Int((h.x * 100).rounded()),
                       Int((h.y * 100).rounded())), default: 0] += 1
            n += 1
        }
        // A hue on the edge of a cell is counted in two; they are one.
        var out: [SIMD2<Float>] = []
        for (k, count) in seen.sorted(by: { $0.value > $1.value })
        where count * 1000 > n {
            let h = SIMD2(Float(k.x), Float(k.y)) / 100
            if !out.contains(where: { simd_distance($0, h) < 0.025 }) {
                out.append(h)
            }
        }
        return out
    }
    static func nearest(_ c: SIMD2<Float>, in palette: [SIMD2<Float>])
        -> (Int, Float) {
        var best = 0, bestD = Float.infinity
        for (i, q) in palette.enumerated() {
            let d = simd_distance(c, q)
            if d < bestD { bestD = d; best = i }
        }
        return (best, bestD)
    }
    static let hueSlack: Float = 0.02
    static func pure(_ a: [Float], palette: [SIMD2<Float>]) -> [Bool] {
        (0..<(width * height)).map { p in
            a[p * 4 + 3] < 0
                || nearest(hue(a, p), in: palette).1 < hueSlack
        }
    }

    @Test("a dragged frame shows a boundary pixel as the settled picture will",
          arguments: [true, false])
    func draggedIsSettled(_ orthographic: Bool) throws {
        let f = try Self.figure(Self.hydrophobicity)
        let camera = f.camera(orthographic: orthographic)
        let lens = orthographic ? "orthographic" : "perspective"
        let now = try Self.dragged(f, camera: camera, soft: true)
        let was = try Self.dragged(f, camera: camera, soft: false)
        // Jittered samples are never marked, so this is the box filter of
        // the hard line: what the app's picture settles to.
        let settled = try Self.albedo(f, camera: camera, soft: true,
                                      centred: false, samples: 32)
        let hard = try Self.albedo(f, camera: camera, soft: true,
                                   centred: true)
        try Self.write(now, "hydro-\(lens)-dragged-now")
        try Self.write(was, "hydro-\(lens)-dragged-was")
        try Self.write(settled, "hydro-\(lens)-traced-settled")
        let colours = Self.palette(of: hard)
        let mixed = Self.pure(settled, palette: colours)
        let (errNow, n) = Self.boundaryError(now, settled, pure: mixed)
        let (errWas, _) = Self.boundaryError(was, settled, pure: mixed)
        print(String(format:
            "boundary  %@ · %d boundary pixels · a dragged frame's hue is "
            + "%.1f thousandths from the settled picture's there; as it "
            + "was, %.1f",
            lens, n, errNow, errWas))
        try #require(n > 300,
                     "\(n) boundary pixels: this measured NOTHING")
        #expect(errNow < 0.5 * errWas,
                "through an \(lens) camera a dragged boundary pixel's hue is \(errNow) thousandths from the settled one's, and as it was \(errWas)")
    }

    /// **FOR LOOKING, and it asserts nothing.** The figure the app opens
    /// a structure as, in both tiers and both ways, when
    /// `GAWP_BOUNDARY_DUMP` says where to put the pictures.
    @Test("pictures of a rainbow cartoon", arguments: [true, false])
    func pictures(_ orthographic: Bool) throws {
        guard Self.dump != nil else { return }
        let f = try Self.figure(Self.rainbow)
        // Nearer than the measurements are taken from: neighbouring
        // residues of a rainbow are neighbouring hues, and the line
        // between them is faint.
        let camera = f.camera(orthographic: orthographic, zoom: 0.15)
        let lens = orthographic ? "orthographic" : "perspective"
        try Self.write(try Self.albedo(f, camera: camera, soft: true,
                                       centred: true),
                       "rainbow-\(lens)-traced-now")
        try Self.write(try Self.albedo(f, camera: camera, soft: false,
                                       centred: true),
                       "rainbow-\(lens)-traced-was")
        try Self.write(try Self.dragged(f, camera: camera, soft: true),
                       "rainbow-\(lens)-dragged-now")
        try Self.write(try Self.dragged(f, camera: camera, soft: false),
                       "rainbow-\(lens)-dragged-was")
        try Self.write(try Self.raster(f, camera: camera, soft: true),
                       "rainbow-\(lens)-raster-now")
        try Self.write(try Self.raster(f, camera: camera, soft: false),
                       "rainbow-\(lens)-raster-was")
    }

    // MARK: - no colour that no vertex holds, wider than a pixel

    /// One centred sample's albedo guide, which is the one colour each
    /// pixel is mostly on with the hit's distance in alpha, and what
    /// `coverage` made of it: for each pixel a colour boundary crosses,
    /// `neighbour * 8 + eighths`, and nought everywhere else. See the
    /// `coverage` kernel.
    static func guides(_ f: Figure, camera: Camera, soft: Bool)
        throws -> (albedo: [Float], mark: [Int]) {
        let out = try target(f.device), normal = try target(f.device)
        let guide = try target(f.device)
        f.tracer.boundaryAA = soft
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: RayTracedTierC.coverageFormat, width: width,
            height: height, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        let codes = try #require(f.device.makeTexture(descriptor: d))
        let cmd = try #require(f.queue.makeCommandBuffer())
        f.tracer.trace(into: out, camera: camera, sampleIndex: 0,
                       bounces: 1, centred: true, background: ground,
                       guides: (normal, guide), in: cmd)
        _ = f.tracer.coverage(normal: normal, albedo: guide, into: codes,
                              camera: camera, in: cmd)
        cmd.commit()
        cmd.waitUntilCompleted()
        let a = try SmoothTracingTests.floats(guide, device: f.device,
                                              queue: f.queue)
        let band = try SmoothTracingTests.floats(normal, device: f.device,
                                                 queue: f.queue)
        var code = [UInt32](repeating: 0, count: width * height)
        code.withUnsafeMutableBytes {
            codes.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                           from: MTLRegionMake2D(0, 0, width, height),
                           mipmapLevel: 0)
        }
        // A silhouette pixel has a code too, from its eight rays. The
        // ones wanted are on a two-coloured triangle, which the normal
        // guide's fourth number says, and on no edge of the sheet.
        var mark = [Int](repeating: 0, count: width * height)
        for p in 0..<width * height
        where code[p] != 0 && band[p * 4 + 3] > 1.5
            && p % width >= 2 && p % width < width - 2
            && p / width >= 2 && p / width < height - 2 && oneSheet(a, p) {
            let nibbles = (0..<8).map { Int((code[p] >> UInt32(4 * $0)) & 15) }
            let other = nibbles.filter { $0 != 5 }
            guard let first = other.first else { continue }
            // A boundary's code is so many of one neighbour and then the
            // pixel itself. Anything else is eight rays' worth.
            guard other.count <= 4, nibbles.prefix(other.count)
                .allSatisfy({ $0 == first }) else { continue }
            mark[p] = (first - 1) * 8 + other.count
        }
        return (a, mark)
    }

    /// **THE PIXELS THAT ARE SHOWN AS A MIXTURE ARE COUNTED, NOT INFERRED.**
    /// The tracer lists each one, and nothing else on a sheet of ribbon is
    /// mixed by anything this change added. Attempt 2's grey band was
    /// every pixel between two rings of the ribbon, forty wide at this
    /// zoom, nearly all of them with their own colour on every side. So:
    /// each marked pixel names a neighbour, that neighbour is the OTHER
    /// colour, and no more than half the pixel is given to it.
    @Test("a blended pixel is on the line, between the two colours beside it",
          arguments: [true, false])
    func noBand(_ orthographic: Bool) throws {
        let f = try Self.figure(Self.hydrophobicity)
        let camera = f.camera(orthographic: orthographic)
        let lens = orthographic ? "orthographic" : "perspective"
        let (albedo, mark) = try Self.guides(f, camera: camera, soft: true)
        let (_, markWas) = try Self.guides(f, camera: camera, soft: false)
        try Self.write(albedo, "hydro-\(lens)-guide-now")
        if Self.dump != nil {
            try Self.write(try Self.raster(f, camera: camera, soft: true),
                           "hydro-\(lens)-raster-now")
            try Self.write(try Self.raster(f, camera: camera, soft: false),
                           "hydro-\(lens)-raster-was")
        }
        // The guide holds the figure's three colours and nothing else,
        // marked pixels included: the invariant as it was written.
        var held = Set<SIMD3<Int>>()
        let within = Self.interior(albedo)
        func colour(_ p: Int) -> SIMD3<Int> {
            SIMD3(Int((albedo[p * 4] * 255).rounded()),
                  Int((albedo[p * 4 + 1] * 255).rounded()),
                  Int((albedo[p * 4 + 2] * 255).rounded()))
        }
        var figure = 0, blended = 0, sameColour = 0, tooMuch = 0
        var eighths = [Int](repeating: 0, count: 8)
        for p in 0..<(Self.width * Self.height) where within[p] {
            figure += 1
            held.insert(colour(p))
            guard mark[p] > 0 else { continue }
            blended += 1
            let to = mark[p] / 8, share = mark[p] % 8
            eighths[share] += 1
            if share < 1 || share > 4 || to == 4 || to > 8 { tooMuch += 1 }
            let q = p + (to / 3 - 1) * Self.width + (to % 3 - 1)
            if colour(q) == colour(p) { sameColour += 1 }
        }
        print(String(format:
            "boundary  %@ · %d of %d pixels marked (%.2f per thousand), by "
            + "eighths given away %d %d %d %d · %d name a neighbour of "
            + "their own colour · %d give away more than half · %d marked "
            + "as it was",
            lens, blended, figure, 1000 * Double(blended) / Double(figure),
            eighths[1], eighths[2], eighths[3], eighths[4], sameColour,
            tooMuch, markWas.filter { $0 > 0 }.count))
        try #require(figure > 20_000,
                     "the figure covers \(figure) pixels: this measured NOTHING")
        try #require(blended > 200,
                     "\(blended) marked pixels: nothing was antialiased and this measured NOTHING")
        #expect(held.count == 3,
                "the guide of a hydrophobicity figure holds \(held.count) colours")
        #expect(markWas.allSatisfy { $0 == 0 },
                "the renderer as it was marks pixels")
        #expect(tooMuch == 0,
                "\(tooMuch) marked pixels give more than half of themselves away, or to nobody")
        #expect(Double(sameColour) < 0.01 * Double(blended),
                "\(sameColour) of \(blended) marked pixels are to be mixed with a neighbour of their own colour")
        // A line, not a band: a line a thousand pixels long in a picture
        // this size is a few in a thousand of it.
        #expect(Double(blended) < 0.01 * Double(figure),
                "\(blended) of \(figure) pixels are marked")
    }

    /// **A SURFACE FIGURE IN THIS SUITE DRAWS PIXELS IN BOTH TIERS.**
    ///
    /// Every other script here says `show the protein as cartoon`, and the
    /// suite is titled *where two colours meet on one surface*. The white
    /// hairline of 2026-12-16 was on a molecular surface and nothing here
    /// could see it, because nothing here drew one.
    ///
    /// **AND NOTHING HERE COULD HAVE.** `Figure.camera` framed on
    /// `ribbonGeometry.samples` — the CARTOON's spine. A surface has none,
    /// so the point set was empty, the camera degenerate, and both tiers
    /// rendered 0 pixels of 480,000. A surface test added to this suite
    /// would have measured nothing and said so only through a non-vacuity
    /// guard, if whoever wrote it thought to add one. That is what this
    /// test holds: the camera frames the mesh's own vertices now, and the
    /// numbers below are the control.
    ///
    /// **THE TIER COMPARISON ITSELF IS NOT HERE, and that is measured
    /// rather than assumed.** It was written, run, and dropped:
    /// traced-against-rastered on this surface scores **0.00 per thousand**
    /// of 468,730 pixels, 0.00 with `boundaryAA` off, and **0.00 with the
    /// seam floor deleted and the hairline back**. `sides` classifies a
    /// pixel by red > blue, which is a test of WHICH side — and the
    /// hairline brightens both channels without crossing it. The machinery
    /// is blind to a brightness defect by construction, so a surface
    /// variant of `tiersAgree` would look like coverage and hold nothing.
    /// `SeamChannelTests` holds the mechanism instead, exactly and cheaply.
    @Test("a surface figure draws in both tiers")
    func aSurfaceIsDrawnAtAll() throws {
        let f = try Self.figure(Self.twoColoursSurface)
        let camera = f.camera(orthographic: true)
        let traced = try Self.albedo(f, camera: camera, soft: true,
                                     centred: true)
        let raster = try Self.raster(f, camera: camera, soft: true)
        let tSides = Self.sides(traced)
        let drew = tSides.filter { $0 != nil }.count
        let rDrew = Self.sides(raster).filter { $0 != nil }.count
        let orange = tSides.filter { $0 == true }.count
        let blue = tSides.filter { $0 == false }.count
        print("boundary  SURFACE · traced \(drew), raster \(rDrew) of "
              + "\(Self.width * Self.height); orange \(orange), blue \(blue)")
        let nothing = "the camera is framed on nothing, which is what it did before it learned to frame a mesh"
        #expect(drew > 100_000,
                "the tracer drew \(drew) pixels of a surface: \(nothing)")
        #expect(rDrew > 100_000,
                "the rasteriser drew \(rDrew) pixels of a surface")
        // Both colours present, or a two-colour script has produced one
        // colour and anything measured across a boundary is measuring none.
        #expect(min(orange, blue) > 10_000,
                "the surface is \(orange) orange and \(blue) blue: a boundary needs both")
    }

}
