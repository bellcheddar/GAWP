import Testing
import Metal
@testable import GAWPRender

/// **THE DEFECT THIS INSTRUMENT SHIPPED WITH, pinned so it cannot come
/// back.**
///
/// `PassTimer`'s first version kept one set of labels and one set of slots.
/// A frame's completed handler read them when it fired — by which time the
/// NEXT frame had called `beginFrame` and claimed both. Its first run on
/// 6VXX reported two passes of a frame that encodes nine, and 90% of a
/// 66.7 ms frame unattributed.
///
/// It was caught in one run, and only because the report states the
/// unattributed remainder rather than printing the passes it found. The
/// numbers it printed were individually correct, which is what makes that
/// kind of instrument dangerous: a 5.94 ms trace and a 0.49 ms accumulate
/// read as an answer.
@Suite("per-pass GPU timing")
struct PassTimerTests {

    /// Nil on hardware without the timestamp counter set, which is the
    /// documented behaviour — the instrument is absent rather than
    /// reporting every pass as free.
    private func timer() throws -> PassTimer {
        let device = try #require(MTLCreateSystemDefaultDevice())
        guard device.supportsCounterSampling(.atStageBoundary) else {
            // Not a failure: this machine cannot carry the instrument, and
            // saying so is the behaviour under test.
            throw TestSkip.unsupported
        }
        return try #require(PassTimer(device: device))
    }

    private enum TestSkip: Error { case unsupported }

    @Test("two frames in flight do not share slots")
    func twoFramesInFlightDoNotShareSlots() throws {
        let t = try timer()
        t.beginFrame()
        let pass = MTLRenderPassDescriptor()
        t.attach("trace", to: pass)
        t.attach("resolve", to: pass)
        let first = try #require(t.closeFrame())

        t.beginFrame()
        t.attach("trace", to: pass)
        let second = try #require(t.closeFrame())

        #expect(first.labels == ["trace", "resolve"])
        #expect(second.labels == ["trace"])
        // THE POINT: the second frame's timestamps are somewhere else, so
        // the first frame's handler still finds its own.
        #expect(first.base != second.base,
                "a frame that claims the slots a frame in flight is using is the defect this check exists for")
        #expect(second.base >= first.base + first.labels.count,
                "the second frame starts past the first frame's share")
    }

    @Test("a closed frame keeps its labels when the next frame begins")
    func aClosedFrameKeepsItsLabels() throws {
        let t = try timer()
        t.beginFrame()
        let pass = MTLRenderPassDescriptor()
        t.attach("trace", to: pass)
        t.attach("denoise 1", to: pass)
        let inFlight = try #require(t.closeFrame())

        // Encode a whole frame's worth of other work, as the renderer does
        // while the first frame is still on the GPU.
        t.beginFrame()
        for i in 0..<9 { t.attach("later \(i)", to: pass) }
        _ = t.closeFrame()

        #expect(inFlight.labels == ["trace", "denoise 1"],
                "the frame in flight must still describe itself after the next one has been encoded")
    }

    @Test("the slots cycle rather than growing without end")
    func theSlotsCycle() throws {
        let t = try timer()
        let pass = MTLRenderPassDescriptor()
        var bases: [Int] = []
        for _ in 0..<12 {
            t.beginFrame()
            t.attach("trace", to: pass)
            bases.append(try #require(t.closeFrame()).base)
        }
        #expect(Set(bases).count > 1, "consecutive frames take different slots")
        #expect(bases.allSatisfy { $0 >= 0 },
                "a cycling base must never go negative or run off the buffer")
        // It repeats, which is what makes it a ring and not a leak.
        #expect(bases.first == bases[Set(bases).count],
                "the cycle comes round rather than allocating for ever")
    }

    @Test("a frame cannot claim more slots than its share")
    func aFrameCannotClaimMoreThanItsShare() throws {
        let t = try timer()
        let pass = MTLRenderPassDescriptor()
        t.beginFrame()
        for i in 0..<64 { t.attach("pass \(i)", to: pass) }
        let f = try #require(t.closeFrame())
        #expect(f.labels.count < 64,
                "a frame with more passes than its share must drop the last of them, not overwrite its own first")
        // And the dropped ones are visible as the unattributed remainder,
        // which is the whole reason that line is printed.
        #expect(f.labels.first == "pass 0")
    }

    @Test("attaching outside a frame does nothing")
    func attachingOutsideAFrameDoesNothing() throws {
        let t = try timer()
        let pass = MTLRenderPassDescriptor()
        // No `beginFrame`: a renderer that did not arm the timer must not
        // write timestamps into another frame's slots.
        t.attach("stray", to: pass)
        #expect(t.closeFrame() == nil)
        #expect(pass.sampleBufferAttachments[0]?.sampleBuffer == nil,
                "a pass encoded with no frame open must carry no sample buffer")
    }
}
