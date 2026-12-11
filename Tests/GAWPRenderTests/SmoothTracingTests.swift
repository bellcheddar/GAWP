import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPStyle

/// **WHAT A DRAGGED FRAME AND A SETTLING FRAME ARE MADE OF, measured the way
/// the app draws them.**
///
/// Every other measurement of a "moving" frame in this target calls
/// `tracedLiveFrame` without `moving: true`, so it traces the bounce at
/// every pixel; the app traces it at one pixel in four. And they run at
/// 320 x 240, where a carbon is eight pixels across and the filter has
/// nothing to average over. This one passes `moving`, runs at a size where
/// an atom is as many pixels as the filter reaches, and follows the app's
/// own schedule through the settle.
@Suite("a traced figure is smooth while it turns and when it stops",
       .serialized, .disabled(if: Pregate.isFast, Pregate.reason))
struct SmoothTracingTests {

    static let width = 1280, height = 960
    static let ground = SIMD3<Float>(0.05, 0.05, 0.06)

    static func floats(_ t: MTLTexture, device: MTLDevice,
                       queue: MTLCommandQueue) throws -> [Float] {
        let d = MTLTextureDescriptor()
        d.pixelFormat = t.pixelFormat
        d.width = t.width; d.height = t.height
        d.usage = [.shaderRead]
        d.storageMode = .shared
        let copy = try #require(device.makeTexture(descriptor: d))
        let cmd = try #require(queue.makeCommandBuffer())
        let blit = try #require(cmd.makeBlitCommandEncoder())
        blit.copy(from: t, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: t.width, height: t.height,
                                      depth: 1),
                  to: copy, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if t.pixelFormat == .rgba32Float {
            var full = [Float](repeating: 0, count: t.width * t.height * 4)
            full.withUnsafeMutableBytes {
                copy.getBytes($0.baseAddress!, bytesPerRow: t.width * 16,
                              from: MTLRegionMake2D(0, 0, t.width, t.height),
                              mipmapLevel: 0)
            }
            return full
        }
        var raw = [UInt16](repeating: 0, count: t.width * t.height * 4)
        raw.withUnsafeMutableBytes {
            copy.getBytes($0.baseAddress!, bytesPerRow: t.width * 8,
                          from: MTLRegionMake2D(0, 0, t.width, t.height),
                          mipmapLevel: 0)
        }
        return raw.map { Float(Float16(bitPattern: $0)) }
    }

    /// **THE CONVERGED PICTURE, averaged on the GPU.** `renderTraced` reads
    /// every sample back and sums it on the CPU, which at this size is a
    /// minute a reference in a debug build; this is the same samples
    /// through `AccumulationPass` and one read at the end.
    static func converged(_ tracer: RayTracedTierC, camera: Camera,
                          samples: Int, bounces: Int, device: MTLDevice,
                          queue: MTLCommandQueue,
                          centred: Bool = false) throws -> [Float] {
        let d = MTLTextureDescriptor()
        d.pixelFormat = RayTracedTierC.outputFormat
        d.width = width; d.height = height
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: d))
        let accumulation = try AccumulationPass(device: device)
        // **IN BATCHES OF 64, SUMMED IN FLOAT.** The accumulator is half
        // float, and a running mean in half float stops moving once
        // `(sample - mean) / n` is under half a unit in the last place:
        // a 2048-sample mean taken that way came out visibly DARKER than a
        // 256-sample one of the same view.
        var sum = [Float](repeating: 0, count: width * height * 4)
        var i = 0, batches = 0
        while i < samples {
            accumulation.reset()
            var mean: MTLTexture?
            let cmd = try #require(queue.makeCommandBuffer())
            for _ in 0..<64 where i < samples {
                tracer.trace(into: target, camera: camera, sampleIndex: i,
                             bounces: bounces, centred: centred,
                             background: ground, in: cmd)
                mean = try accumulation.accumulate(target, in: cmd)
                i += 1
            }
            cmd.commit()
            cmd.waitUntilCompleted()
            let f = try floats(try #require(mean), device: device,
                               queue: queue)
            for k in 0..<sum.count { sum[k] += f[k] }
            batches += 1
        }
        return sum.map { $0 / Float(batches) }
    }

    /// Display luma, 0...255, of a linear RGBA float image.
    static func luma(_ f: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: f.count / 4)
        for p in 0..<out.count {
            let r = max(0, min(1, f[p * 4])), g = max(0, min(1, f[p * 4 + 1]))
            let b = max(0, min(1, f[p * 4 + 2]))
            out[p] = 255 * (0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return out
    }

    static func luma(_ f: ImpostorRenderer.Frame) -> [Float] {
        var out = [Float](repeating: 0, count: f.width * f.height)
        for i in 0..<out.count {
            out[i] = 0.0722 * Float(f.colour[i * 4])
                   + 0.7152 * Float(f.colour[i * 4 + 1])
                   + 0.2126 * Float(f.colour[i * 4 + 2])
        }
        return out
    }

    static func png(_ l: [Float], gain: Float = 1, to path: String) throws {
        var rgba = [UInt8](repeating: 255, count: l.count * 4)
        for p in 0..<l.count {
            let v = UInt8(max(0, min(255, l[p] * gain)))
            rgba[p * 4] = v; rgba[p * 4 + 1] = v; rgba[p * 4 + 2] = v
        }
        try RasterExport.writePNG(rgba: rgba, width: width, height: height,
                                  dpi: 72, to: path)
    }

    static func colourPNG(_ f: [Float], to path: String) throws {
        var rgba = [UInt8](repeating: 255, count: f.count)
        for p in 0..<(f.count / 4) {
            for c in 0..<3 {
                // BGRA, as `Frame.colour` is.
                rgba[p * 4 + (2 - c)] =
                    UInt8(max(0, min(255, f[p * 4 + c] * 255)))
            }
        }
        try RasterExport.writePNG(rgba: rgba, width: width, height: height,
                                  dpi: 72, to: path)
    }

    /// **SPECKLE, as against error.** The difference from the converged
    /// picture, less its own 3 x 3 mean: what is left is the part of the
    /// error that changes from one pixel to the next, which is what an eye
    /// calls grain. A picture that is smoothly a little too dark scores
    /// nothing here and is not what Marc is describing.
    static func speckle(_ a: [Float], _ ref: [Float], mask: [Bool])
        -> (mean: Double, over: Double) {
        let w = width, h = height
        var e = [Float](repeating: 0, count: a.count)
        for p in 0..<a.count { e[p] = a[p] - ref[p] }
        var sum = 0.0, n = 0, over = 0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let p = y * w + x
                guard mask[p] else { continue }
                var s: Float = 0
                for dy in -1...1 { for dx in -1...1 {
                    s += e[p + dy * w + dx]
                } }
                let d = abs(e[p] - s / 9)
                sum += Double(d); n += 1
                if d > 6 { over += 1 }
            }
        }
        return (sum / Double(max(n, 1)),
                Double(over) / Double(max(n, 1)) * 1000)
    }

    static func error(_ a: [Float], _ ref: [Float], mask: [Bool]) -> Double {
        var sum = 0.0, n = 0
        for p in 0..<a.count where mask[p] {
            sum += Double(abs(a[p] - ref[p])); n += 1
        }
        return sum / Double(max(n, 1))
    }

    struct Moving {
        var error = 0.0, speckle = 0.0, speckled = 0.0
        var directError = 0.0, directSpeckle = 0.0
        var indirectError = 0.0, indirectSpeckle = 0.0
        var rawIndirectSpeckle = 0.0
        var flicker = 0.0, sparkle = 0.0
        var fresh = 0.0, young = 0.0, meanHistory = 0.0
        /// The same speckle, over the pixels that are not on an edge of
        /// anything: one ray through a pixel's centre is aliased at every
        /// silhouette, and that is a different defect from noise.
        var inside = 0.0, insideDirect = 0.0, insideIndirect = 0.0
        var edges = 0.0
        /// And over the pixels that ARE on one: the staircase, which is
        /// what `RayTracedTierC.coverage` is for.
        var onEdges = 0.0, onEdgesError = 0.0
        /// **BLOTCHES**, which speckle cannot see. See `blotch`.
        var blotch = 0.0, blotchDirect = 0.0, blotchIndirect = 0.0
        var blotchDark = 0.0, blotchOver = 0.0, blotchFlat = 0.0
    }

    /// **A BLOTCH IS NOT SPECKLE, AND `speckle` RATES A BLOTCHY FRAME AS
    /// CLEAN.** `speckle` is the error less its own 3 x 3 mean: what
    /// changes from one pixel to the next. A patch of bounced light that
    /// is too dark over eight pixels by eight has a 3 x 3 mean equal to
    /// itself nearly everywhere, and scores nothing — and it is exactly
    /// what a filter makes of sparse samples, so a filter that turns grain
    /// into blotches IMPROVES `speckle` while making the picture worse.
    /// Marc, of 1.76: *"fix the dark blotches, they are more visible
    /// now"*.
    ///
    /// So: the error from the converged picture, averaged over 5 x 5 to
    /// take the grain out of it (and the reference's own), less the same
    /// error averaged over 33 x 33 to take out what is smoothly a little
    /// too dark or too light — both averages over the masked pixels only,
    /// so nothing bleeds in across an edge. What is left is error at the
    /// scale of three to thirty pixels, which is a blotch. `mean` is its
    /// mean size of 255; `dark` the part of that which is too dark;
    /// `over` how many pixels in a thousand are in one deeper than 2.
    ///
    /// **AND ONLY WHERE THE CONVERGED PICTURE IS ITSELF FLAT at that
    /// scale** — the same two averages of the reference within 0.75 of
    /// each other. The first version counted every pixel away from an
    /// edge and was mostly measuring something else: the edge of a shadow
    /// sits a pixel or two from where the converged one does, and a
    /// highlight is a little narrower, and both are error at exactly
    /// this scale, smooth and structured and a fifth of the figure deeper
    /// than 2. Tracing the bounce at every pixel moved that number by a
    /// tenth. Where the reference has nothing at this scale, anything the
    /// live frame has is a blotch, whatever made it. `flat` is the share
    /// of the masked pixels that is.
    static func blotch(_ a: [Float], _ ref: [Float], mask: [Bool],
                       map: String? = nil)
        -> (mean: Double, dark: Double, over: Double, flat: Double) {
        let w = width, h = height
        // Summed-area tables of the masked error, of the reference and
        // of the mask.
        var se = [Double](repeating: 0, count: (w + 1) * (h + 1))
        var sm = se, sr = se
        for y in 0..<h {
            var re = 0.0, rm = 0.0, rr = 0.0
            for x in 0..<w {
                let p = y * w + x
                if mask[p] {
                    re += Double(a[p] - ref[p]); rm += 1
                    rr += Double(ref[p])
                }
                se[(y + 1) * (w + 1) + x + 1] = se[y * (w + 1) + x + 1] + re
                sm[(y + 1) * (w + 1) + x + 1] = sm[y * (w + 1) + x + 1] + rm
                sr[(y + 1) * (w + 1) + x + 1] = sr[y * (w + 1) + x + 1] + rr
            }
        }
        func box(_ t: [Double], _ x: Int, _ y: Int, _ r: Int) -> Double {
            let x0 = max(x - r, 0), x1 = min(x + r + 1, w)
            let y0 = max(y - r, 0), y1 = min(y + r + 1, h)
            return t[y1 * (w + 1) + x1] - t[y0 * (w + 1) + x1]
                 - t[y1 * (w + 1) + x0] + t[y0 * (w + 1) + x0]
        }
        var sum = 0.0, dark = 0.0, n = 0, over = 0, masked = 0
        // Mid grey is no blotch; 16 of the PNG's levels to one of 255.
        // Black is a pixel left out because the reference is not flat.
        var picture = [Float](repeating: map == nil ? 0 : 128,
                              count: map == nil ? 0 : w * h)
        defer { if let map { try? png(picture, to: map) } }
        for y in 0..<h {
            for x in 0..<w where mask[y * w + x] {
                masked += 1
                let m2 = max(box(sm, x, y, 2), 1)
                let m16 = max(box(sm, x, y, 16), 1)
                if abs(box(sr, x, y, 2) / m2 - box(sr, x, y, 16) / m16)
                    > 0.75 {
                    if map != nil { picture[y * w + x] = 0 }
                    continue
                }
                let near = box(se, x, y, 2) / m2
                let far = box(se, x, y, 16) / m16
                let d = near - far
                if map != nil { picture[y * w + x] = 128 + Float(d) * 16 }
                sum += abs(d); n += 1
                if d < 0 { dark -= d }
                if abs(d) > 2 { over += 1 }
            }
        }
        let k = Double(max(n, 1))
        return (sum / k, dark / k, Double(over) / k * 1000,
                Double(n) / Double(max(masked, 1)) * 100)
    }

    /// Which pixels sit on one surface with all eight neighbours, from the
    /// first hit's distance in the guide.
    static func interior(_ guide: [Float], mask: [Bool]) -> [Bool] {
        let w = width, h = height
        var out = [Bool](repeating: false, count: w * h)
        for y in 2..<(h - 2) {
            for x in 2..<(w - 2) {
                let p = y * w + x
                guard mask[p] else { continue }
                let z = guide[p * 4 + 3]
                guard z > 0 else { continue }
                var same = true
                for dy in -2...2 where same { for dx in -2...2 {
                    let q = guide[(p + dy * w + dx) * 4 + 3]
                    if q < 0 || abs(q - z) > 0.6 { same = false; break }
                } }
                out[p] = same
            }
        }
        return out
    }

    /// Drags for `frames` frames at `degrees` a frame and measures the last
    /// `measured` of them against the converged picture from the same
    /// cameras.
    static func drag(_ lines: [String], degrees: Float, frames: Int = 40,
                     measured: Int = 2, unified: Bool,
                     antialiased: Bool = true, device: MTLDevice,
                     dump: String? = nil) throws -> Moving {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        let renderer = try ImpostorRenderer(device: device)
        renderer.unifiedSettle = unified
        renderer.coverageAA = antialiased
        renderer.rayReprojection = alongRay
        let accumulation = try AccumulationPass(device: device)
        var camera = start
        let env = ProcessInfo.processInfo.environment
        // **THE APP'S OWN GESTURE, for looking.** `--dragtest` moves the
        // pointer in a figure of eight, 2.4 s a lap, so the view turns
        // one way and then back and every lap uncovers what the last one
        // covered; a steady orbit for forty frames does neither, and at a
        // quarter rate forty frames is ten samples of bounce where the
        // app's history holds sixteen. `GAWP_SMOOTH_PATH=eight` is that
        // gesture with `degrees` as its mean turn, `GAWP_SMOOTH_FRAMES`
        // how long it is held and `GAWP_SMOOTH_ZOOM` how much nearer the
        // camera is. None of the budgets below is taken with any of them
        // set.
        let eight = env["GAWP_SMOOTH_PATH"] == "eight"
        let frames = env["GAWP_SMOOTH_FRAMES"].flatMap { Int($0) } ?? frames
        if let z = env["GAWP_SMOOTH_ZOOM"].flatMap({ Float($0) }) {
            camera.zoom(factor: z)
        }
        if orthographic { camera.isOrthographic = true }
        var m = Moving()
        var before: (live: [Float], ref: [Float])?
        for i in 0..<frames {
            if eight {
                let phase = Float(i) / 144 * 2 * .pi
                camera.orbit(dx: 1.4 * degrees * cos(phase) * .pi / 180,
                             dy: 1.4 * degrees * cos(2 * phase) * .pi / 180)
            } else {
                camera.orbit(dx: degrees * .pi / 180, dy: degrees * .pi / 360)
            }
            accumulation.reset()
            let cmd = try #require(queue.makeCommandBuffer())
            let t = try renderer.tracedLiveFrame(
                tracer: tracer, camera: camera, accumulation: accumulation,
                sampleIndex: 0, background: ground, moving: true,
                shown: true, width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
            guard i >= frames - measured else { continue }
            let live = try floats(t, device: device, queue: queue)
            let parts = try #require(renderer.liveParts)
            let direct = try floats(parts.direct, device: device, queue: queue)
            let history = try floats(parts.history, device: device,
                                     queue: queue)
            let smooth = try floats(parts.smooth, device: device, queue: queue)
            let guide = try floats(parts.guide, device: device, queue: queue)
            let two = try converged(tracer, camera: camera, samples: 256,
                                    bounces: 2, device: device, queue: queue)
            let one = try converged(tracer, camera: camera, samples: 256,
                                    bounces: 1, device: device, queue: queue)
            let r2 = luma(two), r1 = luma(one)
            let groundLuma = 255 * (0.2126 * ground.x + 0.7152 * ground.y
                                    + 0.0722 * ground.z)
            let mask = r1.map { abs($0 - groundLuma) > 1.5 }
            let l = luma(live), ld = luma(direct)
            // The indirect on its own is dim, so it is compared as what it
            // ADDS to the direct light it was traced with.
            var sumHist = [Float](repeating: 0, count: direct.count)
            var sumSmooth = sumHist
            for k in 0..<direct.count {
                sumHist[k] = direct[k] + history[k]
                sumSmooth[k] = direct[k] + smooth[k]
            }
            let lh = luma(sumHist), ls = luma(sumSmooth)
            var refIndirect = [Float](repeating: 0, count: r2.count)
            var liveIndirect = refIndirect, rawIndirect = refIndirect
            for p in 0..<r2.count {
                refIndirect[p] = r2[p] - r1[p]
                liveIndirect[p] = ls[p] - ld[p]
                rawIndirect[p] = lh[p] - ld[p]
            }
            let k = Double(measured)
            m.error += error(l, r2, mask: mask) / k
            let s = speckle(l, r2, mask: mask)
            m.speckle += s.mean / k; m.speckled += s.over / k
            m.directError += error(ld, r1, mask: mask) / k
            m.directSpeckle += speckle(ld, r1, mask: mask).mean / k
            m.indirectError += error(liveIndirect, refIndirect, mask: mask) / k
            m.indirectSpeckle +=
                speckle(liveIndirect, refIndirect, mask: mask).mean / k
            m.rawIndirectSpeckle +=
                speckle(rawIndirect, refIndirect, mask: mask).mean / k
            let within = interior(guide, mask: mask)
            m.inside += speckle(l, r2, mask: within).mean / k
            m.insideDirect += speckle(ld, r1, mask: within).mean / k
            m.insideIndirect +=
                speckle(liveIndirect, refIndirect, mask: within).mean / k
            let maps = i == frames - 1 ? dump : nil
            if let maps {
                try? FileManager.default.createDirectory(
                    atPath: maps, withIntermediateDirectories: true)
            }
            let bl = blotch(l, r2, mask: within,
                            map: maps.map { "\($0)/blotch-x16.png" })
            m.blotch += bl.mean / k; m.blotchDark += bl.dark / k
            m.blotchOver += bl.over / k; m.blotchFlat += bl.flat / k
            m.blotchDirect += blotch(
                ld, r1, mask: within,
                map: maps.map { "\($0)/blotch-direct-x16.png" }).mean / k
            m.blotchIndirect += blotch(
                liveIndirect, refIndirect, mask: within,
                map: maps.map { "\($0)/blotch-indirect-x16.png" }).mean / k
            var rim = mask
            for p in 0..<rim.count where within[p] { rim[p] = false }
            m.onEdges += speckle(l, r2, mask: rim).mean / k
            m.onEdgesError += error(l, r2, mask: rim) / k
            m.edges += Double(within.filter { !$0 }.count
                              - mask.filter { !$0 }.count)
                / Double(max(mask.filter { $0 }.count, 1)) * 100 / k
            var fresh = 0, young = 0, count = 0, total = 0.0
            for p in 0..<mask.count where mask[p] {
                let n = history[p * 4 + 3]
                count += 1; total += Double(n)
                if n < 1.5 { fresh += 1 }
                if n < 4.5 { young += 1 }
            }
            m.fresh += Double(fresh) / Double(max(count, 1)) * 100 / k
            m.young += Double(young) / Double(max(count, 1)) * 100 / k
            m.meanHistory += total / Double(max(count, 1)) / k
            if let b = before {
                var sum = 0.0, over = 0, n = 0
                for p in 0..<l.count where mask[p] {
                    let d = abs((l[p] - b.live[p]) - (r2[p] - b.ref[p]))
                    sum += Double(d); n += 1
                    if d > 16 { over += 1 }
                }
                m.flicker += sum / Double(max(n, 1)) / Double(measured - 1)
                m.sparkle += Double(over) / Double(max(n, 1)) * 1000
                    / Double(measured - 1)
            }
            before = (l, r2)
            if let dump, i == frames - 1 {
                try? FileManager.default.createDirectory(
                    atPath: dump, withIntermediateDirectories: true)
                try colourPNG(live, to: "\(dump)/moving.png")
                try colourPNG(two, to: "\(dump)/converged.png")
                try colourPNG(direct, to: "\(dump)/moving-direct.png")
                try png(rawIndirect, gain: 3,
                        to: "\(dump)/moving-indirect-history-x3.png")
                try png(liveIndirect, gain: 3,
                        to: "\(dump)/moving-indirect-shown-x3.png")
                try png(refIndirect, gain: 3,
                        to: "\(dump)/converged-indirect-x3.png")
                var e = [Float](repeating: 0, count: l.count)
                for p in 0..<l.count { e[p] = abs(l[p] - r2[p]) }
                try png(e, gain: 8, to: "\(dump)/moving-error-x8.png")
                var hist = [Float](repeating: 0, count: l.count)
                for p in 0..<l.count { hist[p] = history[p * 4 + 3] }
                try png(hist, gain: 255 / 64, to: "\(dump)/history-count.png")
            }
        }
        return m
    }

    struct Step { var frame: Int; var samples: Int; var error: Double
                  var speckle: Double; var speckled: Double
                  var changed: Double }

    /// A short drag, then the app's own settle: one sample a frame for a
    /// quarter of a second, two until two seconds, eight after, and a
    /// picture put up when `RefinementSteps` says so.
    static func settle(_ lines: [String], unified: Bool,
                       antialiased: Bool = true, device: MTLDevice,
                       dump: String? = nil) throws -> [Step] {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        let renderer = try ImpostorRenderer(device: device)
        renderer.unifiedSettle = unified
        renderer.coverageAA = antialiased
        renderer.rayReprojection = alongRay
        let accumulation = try AccumulationPass(device: device)
        var camera = start
        if orthographic { camera.isOrthographic = true }
        var last: MTLTexture?
        for _ in 0..<30 {
            camera.orbit(dx: 1 * .pi / 180, dy: 0.5 * .pi / 180)
            accumulation.reset()
            let cmd = try #require(queue.makeCommandBuffer())
            last = try renderer.tracedLiveFrame(
                tracer: tracer, camera: camera, accumulation: accumulation,
                sampleIndex: 0, background: ground, moving: true,
                shown: true, width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        let refColour = try converged(tracer, camera: camera, samples: 1024,
                                      bounces: 2, device: device,
                                      queue: queue)
        let ref = luma(refColour)
        let groundLuma = 255 * (0.2126 * ground.x + 0.7152 * ground.y
                                + 0.0722 * ground.z)
        let mask = ref.map { abs($0 - groundLuma) > 1.5 }
        var steps: [Step] = []
        var previous = luma(try floats(try #require(last), device: device,
                                       queue: queue))
        func record(_ t: MTLTexture, frame: Int, samples: Int) throws {
            let f = try floats(t, device: device, queue: queue)
            let l = luma(f)
            let s = speckle(l, ref, mask: mask)
            steps.append(Step(frame: frame, samples: samples,
                              error: error(l, ref, mask: mask),
                              speckle: s.mean, speckled: s.over,
                              changed: error(l, previous, mask: mask)))
            previous = l
            if let dump {
                try? FileManager.default.createDirectory(
                    atPath: dump, withIntermediateDirectories: true)
                try colourPNG(f, to: String(format: "%@/settle-%03d.png",
                                            dump, samples))
            }
        }
        try record(try #require(last), frame: 0, samples: 1)
        var frame = 0
        while accumulation.samples < RefinementSteps.settled {
            frame += 1
            let batch = frame < 15 ? 1 : (frame < 120 ? 2 : 8)
            let from = accumulation.samples
            let shows = RefinementSteps.shows(from: from, to: from + batch)
            let cmd = try #require(queue.makeCommandBuffer())
            var t: MTLTexture?
            for extra in 0..<batch {
                t = try renderer.tracedLiveFrame(
                    tracer: tracer, camera: camera,
                    accumulation: accumulation,
                    sampleIndex: from + extra, background: ground,
                    shown: shows && extra == batch - 1,
                    width: width, height: height, in: cmd)
            }
            cmd.commit()
            cmd.waitUntilCompleted()
            if shows, let t {
                try record(t, frame: frame, samples: accumulation.samples)
            }
        }
        if let dump {
            try colourPNG(refColour, to: "\(dump)/reference.png")
        }
        return steps
    }

    static let figures: [[String]] = [
        ["hide water", "show the protein as spheres"],
        // What the app opens a structure as: the waters stay.
        ["show the protein as cartoon", "colour the protein by rainbow"],
        ["hide water", "show the protein as sticks"],
    ]

    /// **WHAT THE GATE RUNS, AND WHAT IT DOES NOT.** The renderer as it
    /// is, on the figure the app opens a structure as, against budgets
    /// that sit between what it measures and what the renderer it
    /// replaced measured — each budget's comment carries both numbers, so
    /// the old one is known to fail it. `GAWP_SMOOTH_MODES=was` or `both`
    /// measures the old path too (`unifiedSettle = false`), and
    /// `GAWP_SMOOTH_ALL=1` the other two figures: twenty minutes of a
    /// debug build between them, which is why they are not the default.
    /// Only the default figure is held to the budgets.
    static var modes: [Bool] {
        switch ProcessInfo.processInfo.environment["GAWP_SMOOTH_MODES"] {
        case "was": return [false]
        case "both": return [false, true]
        default: return [true]
        }
    }

    /// `GAWP_SMOOTH_AA=0` measures the dragged frame without the coverage pass,
    /// which is the frame 1.75 showed: the other half of every comparison
    /// the antialiasing's budgets below are made from.
    static var antialiased: Bool {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_AA"] != "0"
    }

    /// `GAWP_SMOOTH_ORTHO=1` measures through an ORTHOGRAPHIC camera,
    /// which is the one the app has. Every budget in this file was taken
    /// through a perspective one, and until 2026-12-10 that was the whole
    /// of the difference between what this file measured and what Marc
    /// saw: see `TemporalReuse.blend(alongRay:)` and `appCamera` below.
    static var orthographic: Bool {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_ORTHO"] != nil
    }

    /// `GAWP_SMOOTH_RAY=0` looks the history up as every build to 1.76
    /// did. Through a perspective camera it is the same lookup.
    static var alongRay: Bool {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_RAY"] != "0"
    }

    /// How far the view turns each frame, in degrees. `GAWP_SMOOTH_DEGREES`
    /// is a list of others, for looking; only these two are held to a
    /// budget.
    static var speeds: [Float] {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_DEGREES"]
            .map { $0.split(separator: ",").compactMap { Float($0) } }
            ?? [0.5, 2]
    }

    static func label(_ unified: Bool) -> String {
        unified ? (antialiased ? (alongRay ? "now" : "1.76") : "1.75")
                : "was"
    }

    static var gated: [[String]] {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_ALL"] == nil
            ? [figures[1]] : figures
    }

    static var dumpRoot: String? {
        ProcessInfo.processInfo.environment["GAWP_SMOOTH_DUMP"]
    }

    @Test("a dragged frame, taken apart", arguments: gated)
    func moving(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing,
                     "no ray tracing: this asserted NOTHING")
        let name = lines.last?.split(separator: " ").last.map(String.init) ?? ""
        for degrees in Self.speeds {
            var both: [Moving] = []
            for unified in Self.modes {
                let dump = Self.dumpRoot.map {
                    "\($0)/\(name)-\(degrees)-\(Self.label(unified))"
                }
                let m = try Self.drag(lines, degrees: degrees,
                                      unified: unified,
                                      antialiased: Self.antialiased,
                                      device: device,
                                      dump: dump)
                both.append(m)
                print(String(format:
                    "smooth    %@ · %.1f°/frame · %@ · error %.2f · speckle "
                    + "%.2f (%.1f per thousand over 6) · direct error %.2f "
                    + "speckle %.2f · indirect error %.2f speckle %.2f "
                    + "(%.2f before the filter) · flicker %.2f, %.1f per "
                    + "thousand over 16 · history %.1f samples a pixel, "
                    + "%.1f%% with one, %.1f%% with four or fewer · AWAY "
                    + "FROM EDGES (%.0f%% of it is edge): speckle %.2f, "
                    + "direct %.2f, indirect %.2f · ON EDGES: speckle %.2f, "
                    + "error %.2f",
                    name, degrees, Self.label(unified),
                    m.error, m.speckle, m.speckled, m.directError,
                    m.directSpeckle, m.indirectError, m.indirectSpeckle,
                    m.rawIndirectSpeckle, m.flicker, m.sparkle,
                    m.meanHistory, m.fresh, m.young, m.edges, m.inside,
                    m.insideDirect, m.insideIndirect, m.onEdges,
                    m.onEdgesError))
                print(String(format:
                    "blotch    %@ · %.1f°/frame · %@ · AWAY FROM EDGES AND "
                    + "WHERE THE CONVERGED PICTURE IS FLAT (%.0f%% of it), "
                    + "error at 3 to 30 pixels: %.3f of 255 (%.3f of it too "
                    + "dark, %.1f per thousand deeper than 2) · direct %.3f "
                    + "· indirect %.3f",
                    name, degrees, Self.label(unified), m.blotchFlat,
                    m.blotch, m.blotchDark, m.blotchOver, m.blotchDirect,
                    m.blotchIndirect))
            }
            guard lines == Self.figures[1],
                  let now = zip(Self.modes, both).first(where: { $0.0 })?.1
            else { continue }
            // **THE NOISE ON A SURFACE, away from every edge.** Measured
            // on 1UBQ as the app opens it: the direct light's speckle
            // 0.51 and 0.50 of 255 at half a degree and two degrees a
            // frame, where the hard centred shadow ray read 1.47 and
            // 1.34; all of the light 0.9 and 0.95 against 1.33 and 1.36.
            #expect(now.insideDirect < 1.0,
                    "\(name) at \(degrees)° a frame: the direct light's speckle away from edges is \(now.insideDirect) of 255")
            #expect(now.inside < 1.15,
                    "\(name) at \(degrees)° a frame: a dragged frame's speckle away from edges is \(now.inside) of 255")
            // **AND NOT BY SMEARING.** The whole frame against the
            // converged one: 4.5 and 5.5 now, 5.87 and 6.78 before.
            #expect(now.error < (degrees < 1 ? 5.4 : 6.2),
                    "\(name) at \(degrees)° a frame: the dragged frame is \(now.error) of 255 from the converged picture")
            // **AND THE EDGES, which were most of what was left.** One
            // centred ray and the stair-blending against
            // `RayTracedTierC.coverage`, on 1UBQ as the app opens it at
            // half a degree and two degrees a frame (2026-12-10): the
            // speckle on the pixels within two of an edge 6.33 and 6.00
            // of 255 without it, 4.16 and 4.12 with; those pixels' error
            // from the converged picture 8.48 and 8.94, then 6.20 and
            // 7.01; the whole figure's speckle 2.59 and 2.52, then 1.91
            // and 1.93; and what changes from one frame to the next 3.32
            // and 5.21, then 2.41 and 4.25. Each budget is between.
            // `GAWP_SMOOTH_AA=0` is the other half, and asserts none of
            // this.
            guard Self.antialiased else { continue }
            #expect(now.onEdges < 5.1,
                    "\(name) at \(degrees)° a frame: the speckle on edge pixels is \(now.onEdges) of 255")
            #expect(now.onEdgesError < (degrees < 1 ? 7.3 : 8.0),
                    "\(name) at \(degrees)° a frame: the edge pixels are \(now.onEdgesError) of 255 from the converged picture")
            #expect(now.speckle < 2.25,
                    "\(name) at \(degrees)° a frame: a dragged frame's speckle over the whole figure is \(now.speckle) of 255")
            #expect(now.flicker < (degrees < 1 ? 2.85 : 4.7),
                    "\(name) at \(degrees)° a frame: a dragged frame changes by \(now.flicker) of 255 from the one before")
        }
    }

    /// How many samples of bounced light a pixel of the figure has behind
    /// it after `frames` frames of a steady turn, from the alpha of the
    /// history `TemporalReuse` keeps. No reference render, so it is cheap
    /// enough to run through both cameras and both lookups.
    static func historyBehind(orthographic: Bool, alongRay: Bool,
                              frames: Int = 24, device: MTLDevice)
        throws -> Double {
        let w = 640, h = 480
        let (tracer, start) = try DenoiseErrorTests.build(
            figures[1], device: device, width: w, height: h)
        let queue = try #require(device.makeCommandQueue())
        let renderer = try ImpostorRenderer(device: device)
        renderer.rayReprojection = alongRay
        let accumulation = try AccumulationPass(device: device)
        var camera = start
        camera.isOrthographic = orthographic
        for _ in 0..<frames {
            camera.orbit(dx: 1 * .pi / 180, dy: 0.5 * .pi / 180)
            accumulation.reset()
            let cmd = try #require(queue.makeCommandBuffer())
            _ = try renderer.tracedLiveFrame(
                tracer: tracer, camera: camera, accumulation: accumulation,
                sampleIndex: 0, background: ground, moving: true,
                shown: true, width: w, height: h, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        let parts = try #require(renderer.liveParts)
        let history = try floats(parts.history, device: device, queue: queue)
        let guide = try floats(parts.guide, device: device, queue: queue)
        var total = 0.0, n = 0
        for p in 0..<(w * h) where guide[p * 4 + 3] >= 0 {
            total += Double(history[p * 4 + 3]); n += 1
        }
        try #require(n > 1000, "the figure covers \(n) pixels: this measured NOTHING")
        return total / Double(n)
    }

    /// **THE CAMERA THE APP HAS.** Every other test of a dragged frame in
    /// this target builds `Camera(isOrthographic: false)`; the viewport
    /// builds `Camera(isOrthographic: true)`. `TemporalReuse` found a
    /// pixel's world point along the line from the eye, which no
    /// orthographic ray but the middle one follows, so in the app the
    /// history was refused at nearly every pixel of every dragged frame
    /// while this file reported ten samples behind each.
    ///
    /// Measured 2026-12-10, twenty-four frames at a degree a frame, a
    /// quarter of them a sample: 6.10 samples a pixel through a
    /// perspective camera and 6.00 through an orthographic one, where the
    /// lookup as it was (`alongRay: false`) reads 6.10 and **1.30**. The
    /// last is asserted too, so that this is known to fail on the defect.
    @Test("a drag through the app's camera keeps its bounced light")
    func appCamera() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing,
                     "no ray tracing: this asserted NOTHING")
        let perspective = try Self.historyBehind(
            orthographic: false, alongRay: true, device: device)
        let orthographic = try Self.historyBehind(
            orthographic: true, alongRay: true, device: device)
        let was = try Self.historyBehind(
            orthographic: true, alongRay: false, device: device)
        let wasPerspective = try Self.historyBehind(
            orthographic: false, alongRay: false, device: device)
        print(String(format:
            "history   samples of bounced light a pixel after 24 frames: "
            + "%.2f perspective, %.2f orthographic; as it was, %.2f and %.2f",
            perspective, orthographic, wasPerspective, was))
        #expect(orthographic > 4.0,
                "through the app's orthographic camera a dragged pixel has \(orthographic) samples of bounced light behind it")
        #expect(abs(orthographic - perspective) < 0.25 * perspective,
                "\(orthographic) samples a pixel through an orthographic camera and \(perspective) through a perspective one")
        #expect(abs(wasPerspective - perspective) < 0.05 * perspective,
                "through a perspective camera the two lookups are the same point: \(wasPerspective) and \(perspective)")
        #expect(was < 2.0,
                "the lookup as it was keeps \(was) samples a pixel through an orthographic camera: this test cannot see the defect it is for")
    }

    @Test("a settle, step by step", arguments: gated)
    func settling(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing,
                     "no ray tracing: this asserted NOTHING")
        let name = lines.last?.split(separator: " ").last.map(String.init) ?? ""
        var both: [[Step]] = []
        for unified in Self.modes {
            let dump = Self.dumpRoot.map {
                "\($0)/\(name)-settle-\(Self.label(unified))"
            }
            let steps = try Self.settle(lines, unified: unified,
                                        antialiased: Self.antialiased,
                                        device: device, dump: dump)
            both.append(steps)
            for s in steps {
                print(String(format:
                    "settle    %@ · %@ · %.2f s · %3d samples · error %.2f "
                    + "· speckle %.2f (%.1f per thousand over 6) · changed "
                    + "%.2f from the picture before",
                    name, Self.label(unified), Double(s.frame) / 60,
                    s.samples, s.error, s.speckle, s.speckled, s.changed))
            }
        }
        guard lines == Self.figures[1],
              let now = zip(Self.modes, both).first(where: { $0.0 })?.1
        else { return }
        let finished = try #require(now.last)
        // **THE SETTLE ONLY EVER GETS CLOSER.** The old one read 1.72 of
        // 255 from the reference at 129 samples and 3.07 at 257: the
        // last step took the filter away and showed a half-float mean
        // that had been losing samples since about the 128th.
        for (before, after) in zip(now, now.dropFirst()) {
            #expect(after.error <= before.error + 0.05,
                    "\(name): the picture at \(after.samples) samples is \(after.error) of 255 from the reference, and at \(before.samples) it was \(before.error)")
        }
        // 1.03 now, 3.07 before.
        #expect(finished.error < 1.6,
                "\(name): the settled picture is \(finished.error) of 255 from a 1024-sample reference")
        // **NOTHING JUMPS ONCE THE FIRST STEP HAS ARRIVED.** The steps
        // after it change the picture by 1.11, 0.91, 0.69 and 0.43 of
        // 255; the old settle's were 2.40, 1.81, 2.01 and 1.88.
        for s in now.dropFirst(2) {
            #expect(s.changed < 1.5,
                    "\(name): the step at \(s.samples) samples changed the picture by \(s.changed) of 255")
        }
    }
}
