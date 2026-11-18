import Testing
import Foundation
import Metal
import QuartzCore
@testable import GAWPRender

@Suite("Frame scheduler")
struct FrameSchedulerTests {

    /// Task 2.1's acceptance criterion, instrumented. The invariant is
    /// structural: the render path calls `beginFrame`, which returns nil rather
    /// than waiting, so a block is not merely rare — it is unreachable.
    @Test("the render path never blocks, it skips")
    func neverBlocks() {
        let s = FrameScheduler()
        var tokens: [FrameToken] = []
        // Fill every buffer.
        for _ in 0..<FrameScheduler.bufferCount {
            let t = s.beginFrame()
            #expect(t != nil)
            if let t { tokens.append(t) }
        }
        #expect(s.currentInFlight == 3)

        // The next frame is refused immediately, not waited for.
        let start = Date()
        #expect(s.beginFrame() == nil)
        #expect(Date().timeIntervalSince(start) < 0.001, "beginFrame waited")
        #expect(s.framesSkipped == 1)
        #expect(s.neverBlocked)

        // Completing one frees exactly one slot.
        tokens.removeFirst().complete()
        #expect(s.currentInFlight == 2)
        #expect(s.beginFrame() != nil)
    }

    /// Dropping a frame on a variable-refresh display is invisible; stalling
    /// the thread that feeds the compositor is not. So under sustained
    /// over-submission the scheduler must skip, never stall.
    @Test("sustained over-submission skips without ever blocking")
    func overSubmission() {
        let s = FrameScheduler()
        var held: [FrameToken] = []
        let start = Date()
        for i in 0..<10_000 {
            if let t = s.beginFrame() {
                // Hold the first three for ever, so every later frame is refused.
                if held.count < 3 { held.append(t) } else { t.complete() }
            }
            _ = i
        }
        let elapsed = Date().timeIntervalSince(start)
        #expect(s.framesSkipped > 9_000, "skipped only \(s.framesSkipped)")
        #expect(s.neverBlocked)
        // Ten thousand refusals must be effectively free.
        #expect(elapsed < 1.0, "took \(elapsed)s")
    }

    /// A dropped token must still release its slot. Forgetting to complete a
    /// frame would otherwise starve the scheduler after `capacity` frames,
    /// which presents as the app freezing rather than as a leak.
    /// A dropped token must still release its slot. Forgetting to complete a
    /// frame would otherwise starve the scheduler after `capacity` frames,
    /// which presents as the app freezing rather than as a leak.
    @Test("a dropped token releases its buffer")
    func droppedTokenReleases() {
        let s = FrameScheduler()
        do {
            let a = s.beginFrame()
            let b = s.beginFrame()
            #expect(a != nil && b != nil)
            #expect(s.currentInFlight == 2)
            // Held only by these bindings, and never completed.
        }
        #expect(s.currentInFlight == 0, "a leaked token held its slot")
        // And the scheduler still works afterwards.
        #expect(s.beginFrame() != nil)

        // `_ =` discards immediately rather than at end of scope, so the slot
        // is freed at once — which is the behaviour, not a bug.
        let s2 = FrameScheduler()
        _ = s2.beginFrame()
        #expect(s2.currentInFlight == 0)
    }

    @Test("completing twice is harmless")
    func idempotentCompletion() {
        let s = FrameScheduler()
        let t = s.beginFrame()
        #expect(s.currentInFlight == 1)
        t?.complete()
        t?.complete()
        t?.complete()
        #expect(s.currentInFlight == 0, "double completion freed extra slots")
    }

    /// Three, per RENDERER.md: one frame on the CPU, one in the GPU's hands,
    /// one being presented. Two couples the CPU to the display's refresh; four
    /// adds latency for nothing.
    @Test("triple buffering, and token indices cycle")
    func tripleBuffered() {
        #expect(FrameScheduler.bufferCount == 3)
        let s = FrameScheduler()
        var indices: [Int] = []
        for _ in 0..<9 {
            guard let t = s.beginFrame() else { continue }
            indices.append(t.index)
            t.complete()
        }
        #expect(indices == [0, 1, 2, 0, 1, 2, 0, 1, 2])
    }

    /// The blocking entry point exists ONLY so the instrumentation can prove it
    /// is not used on the render path. Any call is a recorded violation.
    @Test("the blocking path is instrumented as a violation")
    func blockingIsRecorded() {
        let s = FrameScheduler(capacity: 1)
        let held = s.beginFrame()
        #expect(held != nil)
        // Nothing will free the slot, so this times out — and a timed-out wait
        // is still a wait, so it must be recorded. Recording only on eventual
        // success would hide the worst case: a stall that then gave up.
        let t = s.beginFrameBlocking(timeout: 0.05)
        #expect(t == nil)
        #expect(!s.neverBlocked, "a block was not recorded")
        #expect(s.blockCount == 1)
        #expect(s.longestBlock > 0.04)
        #expect(s.report.contains("longest"))
        held?.complete()
    }

    @Test("reset clears the instrumentation")
    func reset() {
        let s = FrameScheduler()
        _ = s.beginFrame()
        for _ in 0..<5 { _ = s.beginFrame() }
        s.reset()
        #expect(s.framesBegun == 0)
        #expect(s.framesSkipped == 0)
        #expect(s.currentInFlight == 0)
        #expect(s.neverBlocked)
    }
}

@Suite("Render queues")
struct RenderQueuesTests {

    /// Three queues because the three kinds of work have different deadlines:
    /// raster must land this frame, a surface rebuild may span several, and a
    /// trajectory upload must not delay either. One queue serialises them and
    /// makes the slowest item set the frame rate.
    @Test("three distinct queues and a shared event")
    func threeQueues() throws {
        let q = try RenderQueues()
        #expect(q.render !== q.compute)
        #expect(q.compute !== q.transfer)
        #expect(q.render !== q.transfer)
        #expect(q.lastSignalled == 0)
    }

    /// Monotonic signal values, so a late producer can never satisfy an
    /// earlier wait.
    @Test("signal values are monotonic")
    func monotonicSignals() throws {
        let q = try RenderQueues()
        var previous: UInt64 = 0
        for _ in 0..<50 {
            let v = q.nextSignal()
            #expect(v > previous)
            previous = v
        }
    }

    /// The dependency is encoded on the GPU, so neither thread waits. This
    /// asserts the ordering actually holds by having the waiter's completion
    /// observe the producer's signal.
    @Test("a cross-queue dependency orders work without a CPU wait")
    func crossQueueOrdering() throws {
        let q = try RenderQueues()
        let producer = try #require(q.compute.makeCommandBuffer())
        let waiter = try #require(q.render.makeCommandBuffer())
        q.chain(producer: producer, waiter: waiter)

        // The waiter is committed FIRST, which is the point: it cannot run
        // until the producer signals, whatever order the CPU submits them in.
        final class Box: @unchecked Sendable { var ranAfterSignal = false }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        waiter.addCompletedHandler { _ in
            box.ranAfterSignal = q.lastSignalled >= 1
            done.signal()
        }
        waiter.commit()
        producer.commit()

        #expect(done.wait(timeout: .now() + 5) == .success,
                "the waiter never completed — the event did not fire")
        #expect(box.ranAfterSignal, "the waiter ran before the signal")
        #expect(q.lastSignalled >= 1)
    }

    /// The scheduler and the queues together: a full frame's worth of
    /// submission must leave the invariant intact.
    @Test("a hundred real frames leave the never-block invariant intact")
    func realFrames() throws {
        let r = try ImpostorRenderer()
        let s = FrameScheduler()
        let g = try GPUGeometry(device: r.device, atomCount: 2000)
        let cloud = RenderBenchmark.syntheticAssembly(atoms: 2000)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: 2000 * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        g.write(colourIndices: [UInt8](repeating: 20, count: 2000))
        g.write(visible: [Bool](repeating: true, count: 2000))
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 60)

        var rendered = 0
        for _ in 0..<100 {
            guard let token = s.beginFrame() else { continue }
            cam.orbit(dx: 0.01, dy: 0)
            _ = try r.render(geometry: g, camera: cam, width: 128, height: 128)
            token.complete()
            rendered += 1
        }
        #expect(rendered == 100, "frames were skipped with buffers free")
        let report = s.report
        #expect(s.neverBlocked, "\(report)")
        #expect(s.framesSkipped == 0)
    }
}

@Suite("Metal layer host")
struct MetalLayerHostTests {

    /// The two settings that are correctness rather than preference.
    @Test("the layer pins sRGB and triple buffering")
    func configuration() throws {
        let h = try MetalLayerHost()

        // STYLE.md's palette is computed in OKLCH and converted to sRGB. If the
        // layer inherits the display's native space those values are
        // re-interpreted on a wide-gamut screen, every hue shifts, and the
        // equal-lightness property the palette exists for is silently lost.
        let name = h.layer.colorspace?.name as String?
        #expect(name == (CGColorSpace.sRGB as String), "colour space \(name ?? "nil")")

        // Leaving this at the default 2 couples the CPU to the display refresh
        // and reintroduces the stall the never-block invariant prevents.
        #expect(h.layer.maximumDrawableCount == 3)
        #expect(h.layer.maximumDrawableCount == FrameScheduler.bufferCount)

        #expect(h.layer.pixelFormat == ImpostorRenderer.colourFormat)
        #expect(h.layer.displaySyncEnabled)
        // Readback is needed by `export`, which renders at figure resolution
        // and must copy the result out.
        #expect(!h.layer.framebufferOnly)
        // STYLE.md §7: the figure owns its background, so the layer must not
        // impose one.
        #expect(h.layer.backgroundColor == nil)
    }

    @Test("resize applies the backing scale")
    func resize() throws {
        let h = try MetalLayerHost()
        h.resize(width: 800, height: 600, scale: 2)
        #expect(h.drawableSize == (1600, 1200))
        #expect(h.layer.contentsScale == 2)
        // A 1x export uses the same path.
        h.resize(width: 1920, height: 1080, scale: 1)
        #expect(h.drawableSize == (1920, 1080))
        // Zero is clamped rather than producing an invalid drawable.
        h.resize(width: 0, height: 0, scale: 1)
        #expect(h.drawableSize.width >= 1 && h.drawableSize.height >= 1)
    }

    /// The two failure modes are distinct on purpose: no free buffer means skip
    /// this frame, which is normal and invisible; no drawable means there is no
    /// surface at all, which must not be mistaken for load.
    @Test("no drawable is reported distinctly from no free buffer")
    func failureModesAreDistinct() throws {
        let h = try MetalLayerHost()
        // Headless: the layer has no surface, so there is no drawable.
        h.resize(width: 256, height: 256, scale: 1)
        switch h.beginFrame() {
        case .ready:
            // A drawable was available; nothing to assert beyond that it worked.
            #expect(Bool(true))
        case .noDrawable:
            // And crucially the slot was released, so the scheduler does not
            // starve after three attempts.
            #expect(h.scheduler.currentInFlight == 0,
                    "a frame that could not start kept its buffer")
            _ = h.beginFrame(); _ = h.beginFrame(); _ = h.beginFrame()
            #expect(h.scheduler.currentInFlight == 0)
        case .noFreeBuffer:
            #expect(Bool(false), "a fresh host reported no free buffer")
        }
        // Either way the invariant holds.
        #expect(h.neverBlocked)
    }

    @Test("the host exposes three queues and the scheduler's instrumentation")
    func wiring() throws {
        let h = try MetalLayerHost()
        #expect(h.queues.render !== h.queues.compute)
        #expect(h.queues.render !== h.queues.transfer)
        #expect(h.neverBlocked)
        #expect(h.report.contains("frames"))
        #expect(h.layer.device === h.device)
    }
}
