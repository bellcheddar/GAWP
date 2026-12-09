// TemporalReuseTests.swift — a moving traced frame, measured.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPStyle

/// **WHAT THE VIEWPORT SHOWS WHILE THE FIGURE TURNS, against what it would
/// show if it had all the time in the world.**
///
/// A frame traced during a drag is one sample. Until 2026-12-01 each was
/// filtered on its own and shown, so a drag was a run of unrelated noisy
/// images — and, because the sampler was seeded with the accumulator's
/// index and a moving frame resets the accumulator, every one of them drew
/// the same random numbers at the same pixels.
///
/// These drive the real per-frame path (`tracedLiveFrame`, which is all of
/// `drawTraced` but the drawable) through a turn, resetting the accumulator
/// each frame exactly as a moving camera does, and compare the LAST frame
/// with a 512-sample trace from the same camera.
@Suite("a traced frame reuses the frame before it while the camera moves", .serialized,
        .disabled(if: Pregate.isFast, Pregate.reason))
struct TemporalReuseTests {

    static let width = 640, height = 480
    static let ground = SIMD3<Float>(0.05, 0.05, 0.06)

    /// The texture `tracedLiveFrame` returns, as 8-bit BGRA — the same
    /// conversion `renderTraced` applies, so the two are comparable.
    static func read(_ t: MTLTexture) -> ImpostorRenderer.Frame {
        var raw = [UInt16](repeating: 0, count: t.width * t.height * 4)
        raw.withUnsafeMutableBytes {
            t.getBytes($0.baseAddress!, bytesPerRow: t.width * 8,
                       from: MTLRegionMake2D(0, 0, t.width, t.height),
                       mipmapLevel: 0)
        }
        var colour = [UInt8](repeating: 255, count: raw.count)
        for k in stride(from: 0, to: raw.count, by: 4) {
            let r = Float(Float16(bitPattern: raw[k]))
            let g = Float(Float16(bitPattern: raw[k + 1]))
            let b = Float(Float16(bitPattern: raw[k + 2]))
            colour[k] = UInt8(max(0, min(255, b * 255)))
            colour[k + 1] = UInt8(max(0, min(255, g * 255)))
            colour[k + 2] = UInt8(max(0, min(255, r * 255)))
        }
        return ImpostorRenderer.Frame(width: t.width, height: t.height,
                                      colour: colour, ids: [], depth: [])
    }

    /// Turns the camera `steps` times by `degrees` (and pans it by `pan`),
    /// with the reuse and without, and returns the error of the last frame
    /// each shows against the converged image from where the camera ended.
    static func errorAfterTurn(_ lines: [String], steps: Int,
                               degrees: Float, pan: Float = 0,
                               device: MTLDevice)
        throws -> (alone: Double, reused: Double) {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        var camera = start
        var shown: [ImpostorRenderer.Frame] = []
        for temporal in [false, true] {
            // A renderer each, so the second run does not inherit the
            // first one's history.
            let renderer = try ImpostorRenderer(device: device)
            let accumulation = try AccumulationPass(device: device)
            camera = start
            var last: MTLTexture?
            for _ in 0..<steps {
                camera.orbit(dx: degrees * .pi / 180, dy: 0)
                camera.pan(dx: pan, dy: 0)
                // A moving camera resets the accumulator: every frame is
                // sample zero.
                accumulation.reset()
                let cmd = try #require(queue.makeCommandBuffer())
                last = try renderer.tracedLiveFrame(
                    tracer: tracer, camera: camera,
                    accumulation: accumulation,
                    sampleIndex: accumulation.samples, background: ground,
                    temporal: temporal, width: width, height: height,
                    in: cmd)
                cmd.commit()
                cmd.waitUntilCompleted()
            }
            shown.append(read(try #require(last)))
        }
        let renderer = try ImpostorRenderer(device: device)
        let reference = try renderer.renderTraced(
            tracer, camera: camera, width: width, height: height,
            samples: 256, bounces: 2, background: ground)
        return (DenoiseErrorTests.error(shown[0], reference),
                DenoiseErrorTests.error(shown[1], reference))
    }

    @Test("a slow turn ends nearer the converged image with reuse than without",
          arguments: [
            ["hide water", "show the protein as spheres"],
            ["hide water", "show the protein as cartoon",
             "colour the protein by secondary structure"],
            ["hide water", "show the protein as surface"],
          ])
    func slowTurn(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        // Half a degree a frame: two points of drag per frame at 60 Hz,
        // which is a figure being turned carefully to look at something.
        let (without, with) = try Self.errorAfterTurn(
            lines, steps: 12, degrees: 0.5, device: device)
        print(String(format: "temporal  %@ · 0.5°/frame · error %.2f alone, %.2f with reuse",
                     lines.last ?? "", without, with))
        #expect(with < without * 0.95,
                "\(lines.last ?? ""): after twelve frames of a slow turn the frame shown is \(with) from the converged image with reuse and \(without) without; reuse is doing nothing")
    }

    /// **AND A FAST TURN MUST NOT BE LIT FROM WHERE THE CAMERA WAS.** The
    /// light is fixed to the camera, so direct light reused across a large
    /// turn carries the old lamp and the old shadows. `directHistoryLimit`
    /// cuts that history as the turn grows, and this is what holds it to
    /// that: with all six frames kept regardless, a frame after one-degree
    /// steps measured 2.29 from the truth against 1.70 with no reuse.
    @Test("a fast turn is no worse for the reuse")
    func fastTurn() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let lines = ["hide water", "show the protein as spheres"]
        let (without, with) = try Self.errorAfterTurn(
            lines, steps: 8, degrees: 6, device: device)
        print(String(format: "temporal  spheres · 6°/frame · error %.2f alone, %.2f with reuse",
                     without, with))
        #expect(with < without * 1.02,
                "after six-degree steps the frame shown is \(with) from the converged image with reuse and \(without) without; the history is carrying the old light")
    }

    /// **A PAN OR A HELD FRAME KEEPS EVERYTHING**, because the lamp has not
    /// moved: this is the reuse at full strength, and also what the first
    /// frames after a drag is released look like before the accumulator's
    /// own mean has caught up.
    @Test("a pan ends much nearer the converged image with reuse")
    func pan() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let lines = ["hide water", "show the protein as spheres"]
        let (without, with) = try Self.errorAfterTurn(
            lines, steps: 12, degrees: 0, pan: 0.004, device: device)
        print(String(format: "temporal  spheres · pan · error %.2f alone, %.2f with reuse",
                     without, with))
        #expect(with < without * 0.8,
                "after twelve frames of a pan the frame shown is \(with) from the converged image with reuse and \(without) without")
    }

    /// The direct light of a moving frame is exact, so it keeps no history
    /// across a move; at rest its jittered samples are averaged like the
    /// rest. See `TemporalReuse.directHistoryLimit(moved:)`.
    @Test("direct light keeps no history across a move and all of it at rest")
    func limit() {
        #expect(TemporalReuse.directHistoryLimit(moved: true) == 1)
        #expect(TemporalReuse.directHistoryLimit(moved: false) == TemporalReuse.maxHistory)
    }

    /// What 1.55 did, which `tracedLiveFrame(split: false)` still does so
    /// that `MotionFlickerTests` has something to be better than.
    @Test("the 1.55 frame's direct light keeps less history as the turn grows")
    func legacyLimit() {
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 0) == TemporalReuse.legacyHistory)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 0.25) == TemporalReuse.legacyHistory)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 0.5) == 3)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 1) == 2)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 6) == 1)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: 90) == 1)
        #expect(TemporalReuse.directHistoryLimit(turnDegrees: .nan) == 1)
    }
}
