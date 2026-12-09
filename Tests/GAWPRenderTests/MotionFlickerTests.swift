// MotionFlickerTests.swift — a traced figure in MOTION, judged between frames.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPStyle

/// **WHAT CHANGES BETWEEN TWO CONSECUTIVE FRAMES OF A TURN THAT SHOULD NOT.**
///
/// Marc, 2026-12-01, of 1.55: *"ray traced image noisy and 'sparkled' on
/// rotation, i want it to look smooth and ray traced at all time"*.
///
/// `TemporalReuseTests` measures the LAST frame of a turn against a
/// converged image from the same camera. That is an error per frame, and a
/// figure can score well on it and still sparkle: a pixel that is a little
/// too bright in one frame and a little too dark in the next is near the
/// truth both times and flickers at sixty hertz. Nothing measured the
/// difference between frames, and the report that shipped with the reuse
/// said so: "Nothing was watched in motion."
///
/// So this drives the same per-frame path through a turn and compares what
/// the picture DID between consecutive frames with what a converged picture
/// does between the same two cameras. The converged change is the motion;
/// whatever is left over is flicker.
@Suite("a traced figure does not sparkle while it turns", .serialized,
        .disabled(if: Pregate.isFast, Pregate.reason))
struct MotionFlickerTests {

    static let width = 320, height = 240
    static let ground = SIMD3<Float>(0.05, 0.05, 0.06)

    static func luma(_ f: ImpostorRenderer.Frame) -> [Float] {
        var out = [Float](repeating: 0, count: f.width * f.height)
        for i in 0..<out.count {
            out[i] = 0.0722 * Float(f.colour[i * 4])
                   + 0.7152 * Float(f.colour[i * 4 + 1])
                   + 0.2126 * Float(f.colour[i * 4 + 2])
        }
        return out
    }

    struct Flicker {
        /// Mean over pixels and frame pairs of |live change − converged
        /// change|, in luma of 255.
        var mean: Double
        /// Pixels per thousand whose change differs from the converged
        /// change by more than `Self.visible`: the ones an eye catches.
        var sparkle: Double
        /// Mean absolute error of the frames themselves, for the record.
        var error: Double
        static let visible: Float = 16
    }

    /// Turns the camera `degrees` a frame for `warm + measured` frames,
    /// once as 1.55 showed it and once as it is shown now, and returns the
    /// flicker of each over the last `measured`.
    static func turn(_ lines: [String], degrees: Float, warm: Int = 10,
                     measured: Int = 5, device: MTLDevice,
                     dump: String? = nil) throws -> (was: Flicker, now: Flicker) {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        var cameras: [Camera] = []
        var shown: [[ImpostorRenderer.Frame]] = []
        for split in [false, true] {
            let renderer = try ImpostorRenderer(device: device)
            let accumulation = try AccumulationPass(device: device)
            var camera = start
            var live: [ImpostorRenderer.Frame] = []
            cameras = []
            for i in 0..<(warm + measured) {
                camera.orbit(dx: degrees * .pi / 180, dy: degrees * .pi / 360)
                // A moving camera resets the accumulator: every frame is
                // sample zero.
                accumulation.reset()
                let cmd = try #require(queue.makeCommandBuffer())
                let t = try renderer.tracedLiveFrame(
                    tracer: tracer, camera: camera,
                    accumulation: accumulation,
                    sampleIndex: accumulation.samples, background: ground,
                    split: split, width: width, height: height, in: cmd)
                cmd.commit()
                cmd.waitUntilCompleted()
                if i >= warm {
                    live.append(TemporalReuseTests.read(t))
                    cameras.append(camera)
                }
            }
            shown.append(live)
        }
        let reference = try ImpostorRenderer(device: device)
        let converged = try cameras.map {
            try reference.renderTraced(
                tracer, camera: $0, width: width, height: height,
                samples: 64, bounces: 2, background: ground)
        }
        let c = converged.map(luma)
        var result: [Flicker] = []
        for (mode, live) in shown.enumerated() {
            let l = live.map(luma)
            var sum = 0.0, over = 0, error = 0.0
            for k in 1..<l.count {
                for p in 0..<l[k].count {
                    let d = abs((l[k][p] - l[k - 1][p])
                                - (c[k][p] - c[k - 1][p]))
                    sum += Double(d)
                    if d > Flicker.visible { over += 1 }
                }
            }
            for k in 0..<l.count {
                for p in 0..<l[k].count {
                    error += Double(abs(l[k][p] - c[k][p]))
                }
            }
            let pairs = Double((l.count - 1) * width * height)
            result.append(Flicker(
                mean: sum / pairs, sparkle: Double(over) / pairs * 1000,
                error: error / Double(l.count * width * height)))
            guard let dump else { continue }
            // For LOOKING at: the frames, and the last pair's flicker as a
            // picture, eight times amplified.
            let dir = "\(dump)/\(mode == 0 ? "was" : "now")"
            try? FileManager.default.createDirectory(
                atPath: dir, withIntermediateDirectories: true)
            for (i, f) in live.enumerated() {
                try RasterExport.writePNG(f, dpi: 72, to: "\(dir)/live-\(i).png")
            }
            try RasterExport.writePNG(converged[0], dpi: 72,
                                      to: "\(dir)/converged-0.png")
            let k = l.count - 1
            var rgba = [UInt8](repeating: 255, count: width * height * 4)
            for p in 0..<(width * height) {
                let d = abs((l[k][p] - l[k - 1][p]) - (c[k][p] - c[k - 1][p]))
                let v = UInt8(max(0, min(255, d * 8)))
                rgba[p * 4] = v; rgba[p * 4 + 1] = v; rgba[p * 4 + 2] = v
            }
            try RasterExport.writePNG(rgba: rgba, width: width, height: height,
                                      dpi: 72, to: "\(dir)/flicker.png")
        }
        return (result[0], result[1])
    }

    /// **THE SAME VIEW, DRAWN TWICE WITH A MOVE BETWEEN.** The camera rocks
    /// between two orientations `degrees` apart, so every frame is a moving
    /// frame and every other frame is of the same view. Whatever differs
    /// between two frames of one view is not the molecule and is not the
    /// light: it is the renderer changing its mind, which is what sparkle
    /// is. Needs no reference, so nothing about how the converged image
    /// treats an edge or a shadow can be mistaken for it.
    static func rock(_ lines: [String], degrees: Float, split: Bool,
                     device: MTLDevice, dump: String? = nil)
        throws -> (mean: Double, sparkle: Double) {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        let renderer = try ImpostorRenderer(device: device)
        let accumulation = try AccumulationPass(device: device)
        var there = start
        there.orbit(dx: degrees * .pi / 180, dy: degrees * .pi / 360)
        var frames: [ImpostorRenderer.Frame] = []
        let warm = 10, measured = 6
        for i in 0..<(warm + measured) {
            accumulation.reset()
            let cmd = try #require(queue.makeCommandBuffer())
            let t = try renderer.tracedLiveFrame(
                tracer: tracer, camera: i % 2 == 0 ? start : there,
                accumulation: accumulation,
                sampleIndex: accumulation.samples, background: ground,
                split: split, width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
            if i >= warm { frames.append(TemporalReuseTests.read(t)) }
        }
        let l = frames.map(luma)
        var sum = 0.0, over = 0, n = 0
        for k in 2..<l.count {
            for p in 0..<l[k].count {
                let d = abs(l[k][p] - l[k - 2][p])
                sum += Double(d)
                if d > Flicker.visible { over += 1 }
            }
            n += l[k].count
        }
        if let dump {
            try? FileManager.default.createDirectory(
                atPath: dump, withIntermediateDirectories: true)
            for i in [0, 2] {
                try RasterExport.writePNG(frames[i], dpi: 72,
                                          to: "\(dump)/same-view-\(i).png")
            }
            var rgba = [UInt8](repeating: 255, count: width * height * 4)
            for p in 0..<(width * height) {
                let v = UInt8(max(0, min(255, abs(l[2][p] - l[0][p]) * 8)))
                rgba[p * 4] = v; rgba[p * 4 + 1] = v; rgba[p * 4 + 2] = v
            }
            try RasterExport.writePNG(rgba: rgba, width: width, height: height,
                                      dpi: 72, to: "\(dump)/difference.png")
        }
        return (sum / Double(n), Double(over) / Double(n) * 1000)
    }

    @Test("the same view drawn twice during a movement is the same picture",
          arguments: figures)
    func sameView(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let name = lines.last?.split(separator: " ").last.map(String.init) ?? ""
        for degrees in [Float(0.25), 1.5] {
            let dump = ProcessInfo.processInfo.environment["GAWP_MOTION_DUMP"]
            let was = try Self.rock(lines, degrees: degrees, split: false,
                                    device: device,
                                    dump: dump.map { "\($0)/rock-\(name)-\(degrees)/was" })
            let now = try Self.rock(lines, degrees: degrees, split: true,
                                    device: device,
                                    dump: dump.map { "\($0)/rock-\(name)-\(degrees)/now" })
            print(String(format: "sparkle   %@ · rocking %.2f° · mean %.2f was, %.2f now · %.1f was, %.1f now per thousand over %.0f of 255",
                         name, degrees, was.mean, now.mean,
                         was.sparkle, now.sparkle, Flicker.visible))
            // 1.55 measured 5 to 37 per thousand here and this build 0 to
            // 1.5; what is left is the bounced light at the rim of a stick,
            // where there is no history to carry.
            #expect(now.sparkle < 3,
                    "\(name) rocking \(degrees)°: \(now.sparkle) pixels in a thousand differ by more than \(Flicker.visible) of 255 between two frames of the SAME view; that is sparkle, and 1.55's \(was.sparkle) is what it looked like")
            #expect(now.mean < was.mean * 0.4,
                    "\(name) rocking \(degrees)°: two frames of the same view differ by \(now.mean) of 255 on average against \(was.mean) with the whole frame jittered and filtered; the first sample is not being traced exactly or its direct light is going through the filter")
        }
    }

    static let figures: [[String]] = [
        ["hide water", "show the protein as spheres"],
        ["hide water", "show the protein as cartoon",
         "colour the protein by secondary structure"],
        ["hide water", "show the protein as sticks"],
        ["hide water", "show the protein as surface"],
    ]

    @Test("flicker between consecutive frames of a turn", arguments: figures)
    func flicker(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let name = lines.last?.split(separator: " ").last.map(String.init) ?? ""
        for degrees in [Float(0.25), 1.5] {
            let dump = ProcessInfo.processInfo.environment["GAWP_MOTION_DUMP"]
                .map { "\($0)/\(name)-\(degrees)" }
            let (was, now) = try Self.turn(lines, degrees: degrees,
                                           device: device, dump: dump)
            print(String(format: "flicker   %@ · %.2f°/frame · mean %.2f was, %.2f now · sparkling %.1f was, %.1f now per thousand · error %.2f was, %.2f now",
                         name, degrees, was.mean, now.mean,
                         was.sparkle, now.sparkle, was.error, now.error))
            #expect(now.mean < was.mean * 0.8,
                    "\(name) at \(degrees)° a frame: what changes between frames that the converged picture does not change is \(now.mean) of 255 against 1.55's \(was.mean)")
            // **AND NOT BY BEING FURTHER FROM THE TRUTH.** A blur would
            // pass the line above.
            #expect(now.error < was.error,
                    "\(name) at \(degrees)° a frame: the frames are \(now.error) from the converged picture against 1.55's \(was.error); the flicker went by smearing")
        }
    }
}
