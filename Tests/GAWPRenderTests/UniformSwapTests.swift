import Testing
import Metal
import GAWPData
@testable import GAWPRender

@Suite("BUILD.md 2.8 — `colour by` is a uniform swap")
struct UniformSwapTests {

    /// **2.8's acceptance ends "(instrumented)"** and nothing instrumented it.
    ///
    /// The claim is that changing a colour scheme does not re-upload the
    /// geometry: `write(colourIndices:)` writes into `PageAlignedStorage`
    /// that the GPU already has, wrapped with `makeBuffer(bytesNoCopy:)`.
    ///
    /// So the test is buffer IDENTITY. A colour change that allocated a new
    /// buffer would still look correct in every figure — the pixels would be
    /// right and 2M atoms would stutter — which is exactly the kind of claim
    /// that needs measuring rather than reading.
    @Test("changing colours reuses the same GPU buffers")
    func colourChangeReusesBuffers() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let geo = try GPUGeometry(device: device, atomCount: s.atomCount)
        geo.write(structure: s)

        // The buffers the GPU is told about, before any colour write.
        let positionsBefore = geo.positionRadius
        let coloursBefore = geo.colourIndex
        let bytesBefore = geo.residentBytes

        geo.write(colourIndices: [UInt8](repeating: 3, count: s.atomCount))
        #expect(geo.colourIndex === coloursBefore,
                "the colour buffer was reallocated")
        #expect(geo.positionRadius === positionsBefore,
                "a colour change re-uploaded the positions")

        // And again with different values — the second write must not
        // allocate either.
        geo.write(colourIndices: [UInt8](repeating: 7, count: s.atomCount))
        #expect(geo.colourIndex === coloursBefore, "reallocated on second write")
        #expect(geo.residentBytes == bytesBefore, "the footprint grew")

        // The values DID change, or the test would pass on a no-op.
        #expect(geo.colour(0) == 7, "\(geo.colour(0))")
    }
}
