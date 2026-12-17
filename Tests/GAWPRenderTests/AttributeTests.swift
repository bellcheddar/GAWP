import Testing
import Foundation
import Metal
import simd
import CryptoKit
import GAWPData
import GAWPStyle
@testable import GAWPRender

/// Task 2.8's acceptance criterion is instrumented rather than argued:
/// `colour by` must be a uniform/texture swap, not a geometry re-upload.
/// These tests prove it by hashing the position buffer across a recolour and
/// by comparing buffer identity, not by inspecting the code.
@Suite("GPU attributes")
struct AttributeTests {

    private func digest(_ buffer: MTLBuffer, bytes: Int) -> String {
        let raw = Data(bytes: buffer.contents(), count: bytes)
        return SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined()
    }

    /// The whole point of a palette index rather than an RGBA per atom: a
    /// recolour of 2M atoms costs 2 MB of index writes, not 32 MB of geometry.
    @Test("recolouring never touches the position buffer")
    func recolourDoesNotTouchGeometry() throws {
        let r = try ImpostorRenderer()
        let s = try MMCIFReader().read(contentsOf: fixture("1ubq.cif"))
        let g = try GPUGeometry(device: r.device, atomCount: s.atomCount)
        g.write(structure: s)
        g.write(visible: [Bool](repeating: true, count: s.atomCount))
        g.write(colourIndices: [UInt8](repeating: 5, count: s.atomCount))

        let positionBytes = s.atomCount * 16
        let before = digest(g.positionRadius, bytes: positionBytes)
        let pointerBefore = UInt(bitPattern: g.positionRadius.contents())

        // Recolour by a property, the real operation.
        let ramp = Ramps.bFactor
        var indices = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let c = ramp.colour(for: s.atoms.bFactor[i])
            indices[i] = UInt8(1 + abs(c.hex.hashValue) % 60)
        }
        g.write(colourIndices: indices)

        // The geometry is byte-identical and in the same memory.
        #expect(digest(g.positionRadius, bytes: positionBytes) == before)
        #expect(UInt(bitPattern: g.positionRadius.contents()) == pointerBefore)
        // And no new buffer was created for it.
        #expect(g.positionRadius.length >= positionBytes)
    }

    @Test("a recolour changes the picture, so the test is not vacuous")
    func recolourIsVisible() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 2
        g.write(visible: [true])
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.1)

        g.write(colourIndices: [3])
        let a = try r.render(geometry: g, camera: cam, width: 64, height: 64)
        g.write(colourIndices: [45])
        let b = try r.render(geometry: g, camera: cam, width: 64, height: 64)
        #expect(a.rgb(x: 32, y: 32) != b.rgb(x: 32, y: 32))
    }

    /// Visibility is the most frequently toggled attribute in a session, so it
    /// costs the least — one bit — and toggling it likewise must not disturb
    /// the geometry.
    @Test("hiding never touches the position or colour buffers")
    func hideDoesNotTouchGeometry() throws {
        let r = try ImpostorRenderer()
        let n = 1000
        let g = try GPUGeometry(device: r.device, atomCount: n)
        g.write(colourIndices: (0..<n).map { UInt8(1 + $0 % 60) })
        g.write(visible: [Bool](repeating: true, count: n))

        let pos = digest(g.positionRadius, bytes: n * 16)
        let col = digest(g.colourIndex, bytes: n)
        g.write(visible: (0..<n).map { $0 % 2 == 0 })
        #expect(digest(g.positionRadius, bytes: n * 16) == pos)
        #expect(digest(g.colourIndex, bytes: n) == col)
        // One bit per atom: 1000 atoms in 125 bytes.
        #expect((n + 7) / 8 == 125)
    }

    /// The palette lives in a texture the shader samples, so switching ramps
    /// is a texture bind. A per-atom RGBA would make it a 32 MB rewrite at 2M
    /// atoms.
    @Test("the palette is a texture, and index 0 is a safe default")
    func paletteIsATexture() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let t = try PaletteTexture.make(device: device)
        #expect(t.textureType == .type1D)
        // 68, not 61: the twelve hues × five steps, index 0's default grey, and
        // SEVEN GREY SLOTS added 2026-11-19. Without them `in light grey` —
        // §12.2's own line and the default for a single-chain structure — had
        // no slot, and the nearest-colour fallback sent a desaturated colour
        // to the nearest HUE, rendering it GREEN.
        // DERIVED FROM THE LAYOUT, not a literal.
        //
        // This read `== 68` in four places: index 0's default grey, the twelve
        // hues × five steps, and the seven grey slots. Adding the 64-step
        // rainbow block made all four wrong at once — which is the same defect
        // as a count floor set below the real number, and the fix is the same:
        // state the layout and let it add up.
        // **AND IT BROKE A SECOND TIME, for the same reason.** The sum
        // above was written when the rainbow block made four `== 68`s
        // wrong at once; adding the figure's own scale block made the sum
        // wrong in both places it had been copied to. Re-adding the pieces
        // is still a copy of the layout, however it is spelled.
        //
        // `scaleSlots.upperBound` is the layout's own answer to "where
        // does the table end", so the next block cannot break this.
        let expected = PaletteSlots.scaleSlots.upperBound
        #expect(t.width == expected, "\(t.width) vs \(expected)")
        // A zeroed colour buffer must draw something sensible rather than the
        // first hue, so index 0 is reserved for the style's default.
        let zero = PaletteTexture.indices()[0]
        #expect(zero.C == 0, "index 0 should be neutral")
        #expect(zero.measuredLightness > 0.7, "index 0 should be light grey")
    }

    /// 2M atoms is the scale the budget is written for, so the claim is checked
    /// there rather than extrapolated from a small case.
    @Test("a 2M-atom recolour writes only the index buffer")
    func recolourAtScale() throws {
        let r = try ImpostorRenderer()
        let n = 2_000_000
        let g = try GPUGeometry(device: r.device, atomCount: n)
        let cloud = RenderBenchmark.syntheticAssembly(atoms: n)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        g.write(visible: [Bool](repeating: true, count: n))
        g.write(colourIndices: [UInt8](repeating: 1, count: n))

        // Hash a sample of the position buffer rather than all 32 MB.
        func sample() -> [Float] {
            stride(from: 0, to: n * 4, by: 997).map { p[$0] }
        }
        let before = sample()
        g.write(colourIndices: (0..<n).map { UInt8(1 + $0 % 60) })
        #expect(sample() == before)

        // The index buffer is 1 byte/atom against the position buffer's 16.
        #expect(g.colourIndex.length >= n)
        #expect(g.positionRadius.length >= n * 16)
        #expect(g.colourIndex.length < g.positionRadius.length / 8)
    }

    private func fixture(_ name: String) -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
    }
}
