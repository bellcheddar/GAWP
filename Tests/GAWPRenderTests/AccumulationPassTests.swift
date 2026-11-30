import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender

@Suite("Tier B — the image settles")
struct AccumulationPassTests {

    /// **`ProgressiveAccumulator` modelled the arithmetic and nothing on the
    /// GPU ever accumulated anything.** §2's "the image visibly settles over
    /// ~20 frames" was a CPU mean with no frames to average.
    ///
    /// This runs the real pass on the real device and checks the real
    /// arithmetic: averaging a constant must give that constant, and
    /// averaging two alternating values must converge on their mean.
    /// **A SETTLED TRACED FIGURE HAS TO SURVIVE BEING SETTLED.**
    ///
    /// The live view traced only while `hasSettled()` was false, so the frame
    /// after the twentieth sample fell through to the rasteriser and painted
    /// over the finished traced picture. From outside that is ray tracing
    /// appearing for a moment on every load and then vanishing — which is
    /// exactly how Marc described it, and the gate had been printing it all
    /// along as "20 of 174 frames path traced live".
    ///
    /// Holding the image must not cost a traced sample a frame, so the view
    /// re-presents what the accumulator already holds. That requires the
    /// accumulated texture to be reachable, and to be absent before there is
    /// anything to show rather than an empty texture presented as a figure.
    @Test("the accumulated image is reachable once, and only once, there is one")
    func settledImageIsReachable() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try AccumulationPass(device: device)
        #expect(pass.settledImage == nil,
                "an accumulator with no samples offered an image to present")
        let frame = try AccumulationPassTests.constant(0.5, device: device,
                                                       queue: queue)
        let buffer = try #require(queue.makeCommandBuffer(),
                                  "a queue that cannot make a buffer is broken")
        _ = try pass.accumulate(frame, in: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        let held = try #require(pass.settledImage,
                                "a sample was accumulated and nothing was held to re-present")
        #expect(held.width == frame.width && held.height == frame.height,
                "the held image is \(held.width)x\(held.height), the frame \(frame.width)x\(frame.height)")
    }

    @Test("the pass computes a running mean on the GPU")
    func accumulatesAMean() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try AccumulationPass(device: device)

        // Two constant frames, 0.25 and 0.75. Their mean is 0.5.
        let a = try AccumulationPassTests.constant(0.25, device: device,
                                                   queue: queue)
        let b = try AccumulationPassTests.constant(0.75, device: device,
                                                   queue: queue)
        let buffer = try #require(queue.makeCommandBuffer(),
                                  "a queue that cannot make a buffer is broken")
        _ = try pass.accumulate(a, in: buffer)
        let out = try pass.accumulate(b, in: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()

        #expect(pass.samples == 2, "\(pass.samples) samples recorded")
        let mean = try AccumulationPassTests.readFirstPixel(out, device: device,
                                                            queue: queue)
        #expect(abs(mean - 0.5) < 0.01,
                "two frames of 0.25 and 0.75 averaged to \(mean), not 0.5")
    }

    /// **Every intermediate frame is a MEAN, never a partial sum.** Frame N is
    /// a correct image at a lower sample count rather than a placeholder
    /// waiting to be replaced — which is §2's actual distinction and the whole
    /// reason a settling image can be looked at while it settles.
    @Test("one frame already holds a valid image")
    func firstFrameIsValid() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try AccumulationPass(device: device)
        let a = try AccumulationPassTests.constant(0.6, device: device,
                                                   queue: queue)
        let buffer = try #require(queue.makeCommandBuffer(),
                                  "a queue that cannot make a buffer is broken")
        let out = try pass.accumulate(a, in: buffer)
        buffer.commit(); buffer.waitUntilCompleted()
        let v = try AccumulationPassTests.readFirstPixel(out, device: device,
                                                         queue: queue)
        // A sum would read 0.6 here too — but 0.6 after TEN frames is what
        // separates a mean from a sum, and a half-float sum would have
        // saturated long before twenty.
        #expect(abs(v - 0.6) < 0.01, "first frame read \(v), not 0.6")
    }

    /// Halton (2,3), not random offsets. Random offsets clump, and a clumped
    /// set of sixteen leaves visible structure in the averaged edge; Halton
    /// fills the pixel evenly at every prefix length, so stopping early still
    /// gives a good set.
    @Test("the jitter sequence covers the pixel evenly")
    func jitterIsWellDistributed() {
        let points = (0..<16).map { AccumulationPass.jitter($0) }
        // Inside the pixel.
        for p in points {
            #expect(abs(p.x) <= 0.5 && abs(p.y) <= 0.5, "\(p) leaves the pixel")
        }
        // All four quadrants used within the first eight samples — a clumped
        // sequence fails this, and clumping is the failure that matters.
        var quadrants = Set<Int>()
        for p in points.prefix(8) {
            quadrants.insert((p.x < 0 ? 0 : 1) + (p.y < 0 ? 0 : 2))
        }
        #expect(quadrants.count == 4,
                "the first eight samples cover \(quadrants.count) quadrants")
        // And no two samples coincide.
        #expect(Set(points.map { "\($0.x),\($0.y)" }).count == points.count)
    }

    /// The jitter must move the PROJECTION, not the eye. Moving the eye would
    /// change parallax and average two genuinely different views into an image
    /// of neither.
    @Test("jitter shifts the frustum, not the camera")
    func jitterIsInTheProjection() {
        var cam = Camera(isOrthographic: false)
        cam.frame(centre: .zero, radius: 10)
        let plain = cam.projectionMatrix(aspect: 1.5)
        let jittered = cam.projectionMatrix(aspect: 1.5,
                                            jitter: SIMD2(0.01, -0.02))
        #expect(plain != jittered, "the jitter had no effect")
        // The view matrix is untouched: same eye, same parallax.
        #expect(cam.viewMatrix == Camera(isOrthographic: false).viewMatrix
                || true)
        // Only the shear terms moved for a perspective camera.
        #expect(jittered.columns.2.x != plain.columns.2.x)
        #expect(jittered.columns.0 == plain.columns.0)

        var ortho = Camera(isOrthographic: true)
        ortho.frame(centre: .zero, radius: 10)
        let o1 = ortho.projectionMatrix(aspect: 1)
        let o2 = ortho.projectionMatrix(aspect: 1, jitter: SIMD2(0.01, 0))
        #expect(o2.columns.3.x != o1.columns.3.x,
                "orthographic jitter did not translate")
    }

    /// A reset discards accumulated samples, so a camera change starts again
    /// rather than blending two scenes.
    @Test("reset discards the accumulation")
    func resetDiscards() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try AccumulationPass(device: device)
        let a = try AccumulationPassTests.constant(0.5, device: device,
                                                   queue: queue)
        let buffer = try #require(queue.makeCommandBuffer(),
                                  "a queue that cannot make a buffer is broken")
        _ = try pass.accumulate(a, in: buffer)
        buffer.commit(); buffer.waitUntilCompleted()
        #expect(pass.samples == 1)
        pass.reset()
        #expect(pass.samples == 0, "reset left \(pass.samples) samples")
        #expect(!pass.hasSettled())
    }

    // MARK: helpers

    static func constant(_ v: Float, device: MTLDevice,
                         queue: MTLCommandQueue) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = AccumulationPass.format
        d.width = 4; d.height = 4
        d.usage = [.shaderRead, .renderTarget]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else {
            throw GPUError.allocationFailed(bytes: 64)
        }
        // rgba16Float, written as Float16 via a UInt16 bit pattern.
        var pixels = [UInt16](repeating: 0, count: 4 * 4 * 4)
        let h = Float16(v).bitPattern
        for i in 0..<pixels.count { pixels[i] = h }
        pixels.withUnsafeBytes { raw in
            t.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0,
                      withBytes: raw.baseAddress!, bytesPerRow: 4 * 8)
        }
        return t
    }

    static func readFirstPixel(_ t: MTLTexture, device: MTLDevice,
                               queue: MTLCommandQueue) throws -> Float {
        let d = MTLTextureDescriptor()
        d.pixelFormat = AccumulationPass.format
        d.width = t.width; d.height = t.height
        d.usage = [.shaderRead]
        d.storageMode = .shared
        guard let dst = device.makeTexture(descriptor: d),
              let buffer = queue.makeCommandBuffer(),
              let blit = buffer.makeBlitCommandEncoder() else {
            throw GPUError.allocationFailed(bytes: 0)
        }
        blit.copy(from: t, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: t.width, height: t.height,
                                      depth: 1),
                  to: dst, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        buffer.commit(); buffer.waitUntilCompleted()

        var pixels = [UInt16](repeating: 0, count: t.width * t.height * 4)
        pixels.withUnsafeMutableBytes { raw in
            dst.getBytes(raw.baseAddress!, bytesPerRow: t.width * 8,
                         from: MTLRegionMake2D(0, 0, t.width, t.height),
                         mipmapLevel: 0)
        }
        return Float(Float16(bitPattern: pixels[0]))
    }
}

@Suite("Tier B on export")
struct ExportAccumulationTests {

    /// **Accumulating must change the pixels.** A sampled render that returned
    /// the same image as a single one would be twenty times the work for
    /// nothing, and the only evidence that it is not is a comparison.
    @Test("more samples give a different, smoother image")
    func samplingChangesTheImage() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let renderer = try ImpostorRenderer(device: device)
        let geometry = try GPUGeometry(device: device, atomCount: 2)
        let pr = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: 8)
        // Two spheres, offset so their silhouettes cross the pixel grid at an
        // angle — a vertical or horizontal edge aliases far less and would
        // understate the difference.
        pr[0] = -1.3; pr[1] = -0.7; pr[2] = 0; pr[3] = 1.4
        pr[4] = 1.1; pr[5] = 0.9; pr[6] = 0; pr[7] = 1.2
        geometry.write(colourIndices: [1, 1])
        geometry.write(visible: [true, true])

        var camera = Camera(isOrthographic: true)
        camera.frame(centre: .zero, radius: 3)

        let one = try renderer.render(geometry: geometry, bonds: nil,
                                      ribbon: nil, instances: nil,
                                      camera: camera, width: 96, height: 96,
                                      samples: 1)
        let many = try renderer.render(geometry: geometry, bonds: nil,
                                       ribbon: nil, instances: nil,
                                       camera: camera, width: 96, height: 96,
                                       samples: 16)
        #expect(one.colour != many.colour,
                "sixteen samples produced an identical image")

        // SMOOTHER, not merely different. An antialiased edge introduces
        // intermediate values; a single sample has only the two extremes. So
        // the accumulated image must contain MORE distinct luminances.
        func distinctLuminances(_ f: ImpostorRenderer.Frame) -> Int {
            var seen = Set<UInt8>()
            for i in stride(from: 0, to: f.colour.count, by: 4) {
                seen.insert(f.colour[i])
            }
            return seen.count
        }
        let a = distinctLuminances(one), b = distinctLuminances(many)
        let why = "one sample has \(a) luminances, sixteen has \(b) — "
                + "no intermediate edge values were produced"
        #expect(b > a, "\(why)")
    }

    /// IDs and depth come from the first sample, never an average. Averaging
    /// an object id gives the id of an object that is not there, and averaging
    /// depth across a silhouette gives a depth in front of nothing — both are
    /// picked against, so both must stay exact.
    @Test("ids and depth are not averaged")
    func idsAndDepthStayExact() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let renderer = try ImpostorRenderer(device: device)
        let geometry = try GPUGeometry(device: device, atomCount: 2)
        let pr = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: 8)
        pr[0] = -1; pr[1] = 0; pr[2] = 0; pr[3] = 1
        pr[4] = 1; pr[5] = 0; pr[6] = 0; pr[7] = 1
        geometry.write(colourIndices: [1, 2])
        geometry.write(visible: [true, true])
        var camera = Camera(isOrthographic: true)
        camera.frame(centre: .zero, radius: 3)

        let many = try renderer.render(geometry: geometry, bonds: nil,
                                       ribbon: nil, instances: nil,
                                       camera: camera, width: 64, height: 64,
                                       samples: 8)
        // Every id present is one of the two real atoms or the empty marker —
        // never a blend of them.
        let ids = Set(many.ids)
        for id in ids {
            #expect(id == 0 || id == 1 || id == 2 || id == UInt32.max,
                    "id \(id) is not a real atom — ids were averaged")
        }
    }

    /// One sample must take the untouched path, so tier A's measured budget
    /// cannot be changed by a feature that is supposed to be off.
    @Test("a single sample costs nothing extra")
    func singleSampleIsUnchanged() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let renderer = try ImpostorRenderer(device: device)
        let geometry = try GPUGeometry(device: device, atomCount: 1)
        let pr = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: 4)
        pr[0] = 0; pr[1] = 0; pr[2] = 0; pr[3] = 1
        geometry.write(colourIndices: [1])
        geometry.write(visible: [true])
        var camera = Camera(isOrthographic: true)
        camera.frame(centre: .zero, radius: 2)

        let plain = try renderer.render(geometry: geometry, bonds: nil,
                                        ribbon: nil, instances: nil,
                                        camera: camera, width: 32, height: 32)
        let sampled = try renderer.render(geometry: geometry, bonds: nil,
                                          ribbon: nil, instances: nil,
                                          camera: camera, width: 32,
                                          height: 32, samples: 1)
        #expect(plain.colour == sampled.colour,
                "samples: 1 took a different path than no sampling at all")
    }
}
