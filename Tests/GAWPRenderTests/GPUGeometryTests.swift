import Testing
import Foundation
import Metal
import GAWPData
import GAWPStyle
@testable import GAWPRender

private func fx(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("GPU geometry")
struct GPUGeometryTests {

    /// Task 2.4's acceptance criterion: ≤20 bytes/atom measured, and 2M atoms
    /// in ≤40 MB of geometry.
    @Test("the per-atom budget is met, and 2M atoms fit in 40 MB")
    func budget() throws {
        let s = try fx("2rh1.cif")
        let g = try GPUGeometry(atomCount: s.atomCount)
        g.write(structure: s)

        #expect(g.bytesPerAtom <= 20.0, "measured \(g.bytesPerAtom) B/atom")
        // WRITTEN AS THE SUM, so a new channel cannot land without saying
        // what it cost. This was the literal 17.375 and the selection bit made
        // it wrong — which is the right behaviour for this test, and the
        // reason the figure is now composed rather than quoted.
        //
        // 16 position+radius · 1 colour index · 1/8 visibility · 1/8 selection
        // · 1/4 honesty texture.
        //
        // THE QUARTER BYTE IS `ANNOTATION.md` §7's model-honesty channel, and
        // this test firing is why it is a quarter byte rather than a whole
        // one. Two bits give the four textures `HonestyTexture` defines; a
        // byte per atom would have cost 2 MB on a 2M-atom capsid to carry
        // four states, and the flags are sparse besides.
        //
        // §7 requires honesty "encoded as texture, never colour" because the
        // colour channel is already carrying data — so the cost is real and
        // had to be paid somewhere. 34.75 MB at 2M atoms, inside §9's 40.
        let expected = 16.0 + 1.0 + 1.0 / 8 + 1.0 / 8 + 1.0 / 4
        #expect(abs(g.bytesPerAtom - expected) < 0.01,
                "measured \(g.bytesPerAtom) B/atom")

        // The §9 line, projected rather than allocated.
        let twoMillion = GPUGeometry.projectedBytes(atoms: 2_000_000)
        #expect(twoMillion <= 40 * 1_048_576,
                "2M atoms would need \(twoMillion / 1_048_576) MB")
        #expect(Double(twoMillion) / 2_000_000 <= 20)
    }

    /// The mechanism behind "zero upload step": the GPU buffer and the CPU
    /// pointer address the same pages, so a write through one is visible
    /// through the other with no blit and no staging allocation.
    @Test("buffers alias the CPU's own pages — there is no copy")
    func zeroCopy() throws {
        let g = try GPUGeometry(atomCount: 1000)
        // Write through the typed CPU view…
        g.write(colourIndices: [UInt8](repeating: 7, count: 1000))
        // …and read it back through the MTLBuffer's own contents pointer.
        let viaMetal = g.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 1000)
        #expect(viaMetal[0] == 7)
        #expect(viaMetal[999] == 7)

        // And the other direction: a write through Metal's pointer is seen by
        // the accessor, which is only true if they are the same memory.
        viaMetal[500] = 42
        #expect(g.colour(500) == 42)

        #expect(g.positionRadius.storageMode == .shared)
        #expect(g.colourIndex.storageMode == .shared)
        #expect(g.visibility.storageMode == .shared)
    }

    @Test("positions and radii land interleaved, radius in the fourth lane")
    func interleaving() throws {
        let s = try fx("1ubq.cif")
        let g = try GPUGeometry(atomCount: s.atomCount)
        g.write(structure: s)

        // _atom_site row 1: N of MET 1 at 27.340 24.430 2.614.
        let p = g.position(0)
        #expect(abs(p.x - 27.340) < 1e-3)
        #expect(abs(p.y - 24.430) < 1e-3)
        #expect(abs(p.z - 2.614) < 1e-3)
        // Nitrogen's van der Waals radius.
        #expect(abs(p.w - Element.radius(z: 7)) < 1e-5)
    }

    /// One scalar covers the three sphere styles, which is why this exists:
    /// switching spheres to ball-and-stick must not rebuild the buffer from
    /// the structure, only rescale the fourth lane.
    @Test("a radius scale changes radii and leaves positions alone")
    func radiusScale() throws {
        let s = try fx("1ubq.cif")
        let g = try GPUGeometry(atomCount: s.atomCount)
        g.write(structure: s, radiusScale: 1.0)
        let full = g.position(10)
        g.write(structure: s, radiusScale: 0.28)       // ball and stick
        let small = g.position(10)
        #expect(small.x == full.x && small.y == full.y && small.z == full.z)
        #expect(abs(small.w - full.w * 0.28) < 1e-4)
    }

    @Test("an alignment transform can be baked in without touching the structure")
    func transformed() throws {
        let s = try fx("1ubq.cif")
        let t = Transform(quaternion: (w: 0.5, x: 0.5, y: 0.5, z: 0.5),
                          translation: SIMD3(10, -5, 2.5))
        let g = try GPUGeometry(atomCount: s.atomCount)
        g.write(structure: s, transform: t)
        let want = t.apply(x: s.atoms.x[0], y: s.atoms.y[0], z: s.atoms.z[0])
        let got = g.position(0)
        #expect(abs(got.x - want.x) < 1e-3)
        #expect(abs(got.y - want.y) < 1e-3)
        #expect(abs(got.z - want.z) < 1e-3)
        // The structure itself is untouched, per GRAMMAR.md §9.
        #expect(s.atoms.x[0] != got.x || t.isIdentity)
    }

    /// `hide` is the most frequently toggled attribute in a session, so it
    /// costs the least: one bit.
    @Test("visibility is a bitmask, one bit per atom")
    func visibilityBitmask() throws {
        let n = 1000
        let g = try GPUGeometry(atomCount: n)
        var visible = [Bool](repeating: false, count: n)
        for i in stride(from: 0, to: n, by: 3) { visible[i] = true }
        g.write(visible: visible)
        for i in 0..<n {
            #expect(g.isVisible(i) == (i % 3 == 0), "atom \(i)")
        }
        // 1000 atoms need 125 bytes of visibility, not 1000 — and 250 of
        // honesty texture at two bits each, not 1000 at a byte each. Both
        // packings are stated here so a future widening of either has to come
        // through this test rather than through the budget line alone.
        #expect(g.visibility.length >= 125)
        #expect(GPUGeometry.projectedBytes(atoms: n)
                == n * 16 + n + 125 + 250,
                "\(GPUGeometry.projectedBytes(atoms: n))")
    }

    @Test("the palette is a texture, so colour by is a bind not a rewrite")
    func paletteTexture() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let t = try PaletteTexture.make(device: device)
        // 60 palette entries plus index 0 reserved for the style default.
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
        #expect(t.textureType == .type1D)
        #expect(t.pixelFormat == .rgba8Unorm)
        // Index 0 must be a sensible default, so a zeroed colour buffer draws
        // light grey rather than the first hue.
        #expect(PaletteTexture.indices()[0].C == 0)
        #expect(PaletteTexture.indices().count == expected,
                "\(PaletteTexture.indices().count)")
    }

    @Test("page-aligned storage is a whole number of pages")
    func pageAlignment() throws {
        for bytes in [1, 100, 16384, 16385, 1_000_000] {
            let store = try PageAlignedStorage(byteCount: bytes)
            #expect(store.allocatedBytes % PageAlignedStorage.pageSize == 0)
            #expect(store.allocatedBytes >= bytes)
            // Metal requires the pointer itself to be page-aligned.
            #expect(UInt(bitPattern: store.pointer)
                    % UInt(PageAlignedStorage.pageSize) == 0)
        }
    }

    @Test("a zero-atom structure does not crash")
    func empty() throws {
        let g = try GPUGeometry(atomCount: 0)
        #expect(g.atomCount == 0)
        #expect(g.bytesPerAtom == 0)
        g.write(colourIndices: [])
        g.write(visible: [])
    }
}
