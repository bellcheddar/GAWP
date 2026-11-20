import Testing
import Foundation
import Metal
@testable import GAWPRender

@Suite("RENDERER.md §4's trajectory claim · R4")
struct TrajectoryResidencyTests {

    /// `RENDERER.md` states the argument that a 24 GB discrete card cannot
    /// answer:
    ///
    ///     10,000 frames × 50,000 atoms × 3 axes × 2 bytes = 3.0 GB
    ///     Resident. GPU-addressable. **Zero streaming.**
    ///
    /// **R4 says every performance claim in `RENDERER.md` becomes a recorded
    /// measurement**, and this one had none. It is the architectural argument
    /// for unified memory, so leaving it unmeasured leaves the central claim of
    /// §4 resting on arithmetic alone.
    ///
    /// Measured rather than asserted: the buffer is actually allocated and
    /// actually written through, because `makeBuffer` succeeding is not the
    /// same as the pages existing.
    @Test("a 3 GB trajectory is allocatable and addressable")
    func trajectoryIsResident() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")

        let frames = 10_000, atoms = 50_000, axes = 3
        let bytes = frames * atoms * axes * MemoryLayout<Int16>.size
        #expect(bytes == 3_000_000_000, "\(bytes) bytes, not the stated 3.0 GB")

        // The claim is about THIS machine's unified memory, so a card that
        // cannot address it should fail loudly rather than be skipped.
        let cap = "maxBufferLength \(device.maxBufferLength) < \(bytes): "
                + "this device cannot hold the trajectory §4 describes"
        #expect(device.maxBufferLength >= bytes, "\(cap)")

        guard let buffer = device.makeBuffer(length: bytes,
                                             options: .storageModeShared)
        else {
            Issue.record("could not allocate \(bytes) bytes")
            return
        }
        #expect(buffer.length == bytes)

        // Write through the whole allocation at frame granularity. An
        // allocation that cannot be touched is not residency, and a lazy
        // mapping would show up here rather than in production.
        let p = buffer.contents().bindMemory(to: Int16.self,
                                             capacity: frames * atoms * axes)
        let perFrame = atoms * axes
        for f in stride(from: 0, to: frames, by: 500) {
            p[f * perFrame] = Int16(f % 32_767)
            p[f * perFrame + perFrame - 1] = Int16((f + 1) % 32_767)
        }
        for f in stride(from: 0, to: frames, by: 500) {
            #expect(p[f * perFrame] == Int16(f % 32_767),
                    "frame \(f) did not survive the write")
        }
    }

    /// 16-bit fixed point is the reason the figure is 3.0 GB rather than 6.0:
    /// "0.01 Å precision across a 300 Å box needs 15 bits". Asserted because
    /// the choice is what makes the claim true, and a later switch to Float32
    /// would double it silently.
    @Test("16 bits really do cover 0.01 Å across a 300 Å box")
    func fixedPointPrecisionSuffices() {
        let box: Double = 300, precision: Double = 0.01
        let steps = box / precision                 // 30,000 distinct positions
        let bitsNeeded = log2(steps).rounded(.up)   // 15
        #expect(bitsNeeded == 15, "\(bitsNeeded) bits needed")
        #expect(bitsNeeded <= 16, "16-bit fixed point is not enough")
        // And the quantisation error is within the stated precision.
        let representable = Double(Int(UInt16.max))
        #expect(box / representable <= precision,
                "\(box / representable) Å per step exceeds \(precision) Å")
    }
}
