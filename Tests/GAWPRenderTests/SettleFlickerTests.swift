// SettleFlickerTests.swift — the frames AFTER the hand comes off.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPStyle

/// **WHAT CHANGES BETWEEN TWO CONSECUTIVE FRAMES OF A STILL CAMERA.**
///
/// Marc, 2026-12-07: *"Structure raytracing is still flickering and
/// speckling after rotation"*.
///
/// `MotionFlickerTests` measures a figure WHILE it turns, and it has to
/// subtract the motion to do it: the converged picture changes between two
/// frames of a turn, and only what is left over is flicker. **Nothing
/// measured the frames after the turn**, and that is the easier
/// measurement and the one the complaint is about — the camera is still, so
/// a converged renderer changes NOTHING between frames, and every change
/// the live path makes is flicker by definition. No reference render, no
/// subtraction, no tolerance for motion.
///
/// It is also where the live path changes shape twice in quick succession,
/// which is what makes the measurement worth having:
///
///   * `sampleIndex + 1 < TemporalReuse.maxHistory` (16) shows the carried,
///     composed picture — exact direct light plus a filtered indirect term
///     with up to sixteen frames behind it.
///   * `sampleIndex < ImpostorRenderer.denoiseBelow` (8) filters the mean.
///   * Above both, the raw accumulated mean goes to the glass untouched.
///
/// So at sample 15 the picture hands over from a sixteen-frame smoothed
/// composite to a sixteen-sample raw Monte Carlo mean, in one frame, with
/// no filter on either side of the join. This says what that costs.
@Suite("a traced figure stops flickering once the camera does")
struct SettleFlickerTests {

    static let width = 640, height = 480
    static let ground = SIMD3<Float>(0.05, 0.05, 0.06)
    /// A change an eye catches, in luma of 255 — the same number
    /// `MotionFlickerTests` uses, so the two report in one currency.
    static let visible: Float = 16

    /// **READ ANY TEXTURE THE LIVE PATH MIGHT RETURN.**
    ///
    /// `TemporalReuseTests.read` calls `getBytes`, which needs shared
    /// storage. `tracedLiveFrame` returns the `MovingFrame` composite while
    /// the history is carried (shared) and the ACCUMULATOR'S OWN target
    /// once it is not — and that one is `.private`, so reading it directly
    /// returns whatever was in the buffer. `MotionFlickerTests` never meets
    /// the second case because it resets the accumulator every frame; this
    /// suite exists to measure exactly the frames that do.
    static func read(_ t: MTLTexture, device: MTLDevice,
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
        var raw = [UInt16](repeating: 0, count: t.width * t.height * 4)
        raw.withUnsafeMutableBytes {
            copy.getBytes($0.baseAddress!, bytesPerRow: t.width * 8,
                          from: MTLRegionMake2D(0, 0, t.width, t.height),
                          mipmapLevel: 0)
        }
        var luma = [Float](repeating: 0, count: t.width * t.height)
        for p in 0..<luma.count {
            let r = Float(Float16(bitPattern: raw[p * 4]))
            let g = Float(Float16(bitPattern: raw[p * 4 + 1]))
            let b = Float(Float16(bitPattern: raw[p * 4 + 2]))
            luma[p] = 255 * (0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return luma
    }

    /// Turns the figure for a few frames and then stops, the way a hand
    /// does, and returns one luma picture per frame of the settle.
    ///
    /// The turn matters: it is what fills the temporal history, and the
    /// hand-over this measures is from that history to the accumulator.
    /// Starting from a cold renderer would measure a different thing.
    static func settle(_ lines: [String], frames: Int,
                       device: MTLDevice) throws -> [[Float]] {
        let (tracer, start) = try DenoiseErrorTests.build(
            lines, device: device, width: width, height: height)
        let queue = try #require(device.makeCommandQueue())
        let renderer = try ImpostorRenderer(device: device)
        let accumulation = try AccumulationPass(device: device)
        var camera = start
        // The drag. A moving camera resets the accumulator every frame, so
        // each of these is sample zero — exactly as in the app.
        for _ in 0..<8 {
            camera.orbit(dx: 0.5 * .pi / 180, dy: 0.25 * .pi / 180)
            accumulation.reset()
            let cmd = try #require(queue.makeCommandBuffer())
            _ = try renderer.tracedLiveFrame(
                tracer: tracer, camera: camera, accumulation: accumulation,
                sampleIndex: accumulation.samples, background: ground,
                width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        // The hand comes off. Nothing resets from here, and the camera
        // does not move, so the only thing changing is the sample count.
        var shown: [[Float]] = []
        for _ in 0..<frames {
            let cmd = try #require(queue.makeCommandBuffer())
            // **`shown`, BECAUSE EVERY ONE OF THESE IS LOOKED AT.** The
            // app passes it for the frames it presents and for no others
            // (`drawTraced`), and a frame that is not presented is allowed
            // to be the bare accumulator: left at its default, this read
            // the pictures nobody is shown from the sixteenth sample on,
            // and reported the step between a shown one and an unshown
            // one as a jump on screen.
            let t = try renderer.tracedLiveFrame(
                tracer: tracer, camera: camera, accumulation: accumulation,
                sampleIndex: accumulation.samples, background: ground,
                shown: true, width: width, height: height, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
            shown.append(try read(t, device: device, queue: queue))
        }
        return shown
    }

    /// Mean |change| and the share of pixels whose change is visible,
    /// between two consecutive frames.
    static func change(_ a: [Float], _ b: [Float]) -> (mean: Double,
                                                       sparkle: Double) {
        var sum = 0.0, over = 0
        for p in 0..<a.count {
            let d = abs(b[p] - a[p])
            sum += Double(d)
            if d > visible { over += 1 }
        }
        return (sum / Double(a.count),
                Double(over) / Double(a.count) * 1000)
    }

    static let figures: [[String]] = [
        ["hide water", "show the protein as spheres"],
        ["hide water", "show the protein as cartoon",
         "colour the protein by secondary structure"],
        ["hide water", "show the protein as sticks"],
    ]

    @Test("a settle decays and never jumps", arguments: figures)
    func settleIsSmooth(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing,
                     "no ray tracing: this asserted NOTHING")
        let name = lines.last?.split(separator: " ").last.map(String.init) ?? ""
        // Far enough past `maxHistory` (16) that the hand-over and several
        // frames of life after it are both in the window.
        let shown = try Self.settle(lines, frames: 24, device: device)
        let steps = (1..<shown.count).map {
            Self.change(shown[$0 - 1], shown[$0])
        }
        let line = steps.enumerated()
            .map { String(format: " %d:%.2f", $0.offset + 1, $0.element.mean) }
            .joined()
        print("settle    \(name) · frame-to-frame mean of 255:\(line)")

        // **NO FRAME MAY JUMP.** The camera is still, so a converged
        // renderer changes nothing between two of these; what the live
        // path shows may only get quieter. 15% and a floor of 0.03 is
        // Monte Carlo wobble about a falling curve, not a step.
        //
        // This is the shape the hand-over used to break: steady to the
        // fifteenth frame, a jump at it, quiet after. Measured before the
        // crossfade, as sticks: 1.1 every frame, 1.42 at the fifteenth —
        // a 29% step with 30 pixels in a thousand moving by more than
        // \(Self.visible) of 255, with nothing on screen moving at all.
        for k in 1..<steps.count {
            let jumped = steps[k].mean > steps[k - 1].mean * 1.15 + 0.03
            // ONE interpolated literal: `#expect`'s comment is a `Comment?`
            // and a `+` of two strings will not convert to one.
            let why = "\(name): frame \(k + 1) of a settle changed by "
                + "\(steps[k].mean) of 255 against frame \(k)'s "
                + "\(steps[k - 1].mean), with the camera still"
            #expect(!jumped, "\(why)")
        }

        // **AND IT ACTUALLY SETTLES.** A monotone curve that never reaches
        // the floor would pass the test above and still speckle.
        let tail = steps.suffix(5)
        let quiet = tail.map(\.mean).max() ?? 0
        let sparkle = tail.map(\.sparkle).max() ?? 0
        print(String(format: "settle    %@ · last five frames: %.2f of 255 "
                     + "worst, %.1f pixels per thousand over %.0f",
                     name, quiet, sparkle, Self.visible))
        let slow = "\(name): five frames before convergence still change "
            + "by \(quiet) of 255 a frame"
        #expect(quiet < 0.35, "\(slow)")
        let grainy = "\(name): \(sparkle) pixels in a thousand still move "
            + "by more than \(Self.visible) of 255 a frame near the end"
        #expect(sparkle < 2, "\(grainy)")
    }
}
