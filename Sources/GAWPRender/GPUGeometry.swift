// GPU geometry buffers (`RENDERER.md`, task 2.4).
//
// The budget is ~20 bytes per atom, and the mechanism is that there is no
// upload step at all. On Apple silicon the CPU and GPU address the same
// physical pages, so a structure read into page-aligned memory can be wrapped
// as an `MTLBuffer` with `makeBuffer(bytesNoCopy:)` and drawn with no copy, no
// blit encoder and no staging allocation. That is the unified-memory moat
// `RENDERER.md` leans on: a 3 GB trajectory is resident rather than streamed.
//
// Layout decisions and why:
//
//  - Position and radius are interleaved as four floats. A `float3` in a Metal
//    buffer is 16-byte aligned anyway, so the fourth lane exists whether or not
//    it is written; spending it on the radius makes the hot attribute one fetch
//    instead of two from different buffers.
//  - Colour is one byte of palette index, not a float4. `STYLE.md` defines a
//    closed palette, so recolouring a selection costs 1 byte/atom instead of
//    16, which is the difference between a 2M-atom recolour being free and
//    being a 32 MB rewrite.
//  - Visibility is a bitmask, 1 bit/atom, because `hide` is the most frequently
//    toggled attribute in a session and it should cost the least.

import Foundation
import Metal
import GAWPData
import GAWPStyle

public enum GPUError: Error, CustomStringConvertible, Equatable {
    case noDevice
    case allocationFailed(bytes: Int)
    case bufferTooLarge(bytes: Int, limit: Int)

    public var description: String {
        switch self {
        case .noDevice: "no Metal device is available"
        case .allocationFailed(let b):
            "could not allocate \(b) bytes of page-aligned memory"
        case .bufferTooLarge(let b, let limit):
            "geometry needs \(b / 1_048_576) MB but this device's buffer limit "
            + "is \(limit / 1_048_576) MB"
        }
    }
}

/// Page-aligned storage that can be handed to Metal without a copy.
///
/// `makeBuffer(bytesNoCopy:)` requires page alignment and a length that is a
/// whole number of pages, and it does not take ownership — so the allocation
/// has to outlive the buffer. This class owns it and frees it exactly once.
public final class PageAlignedStorage {
    public let pointer: UnsafeMutableRawPointer
    public let byteCount: Int
    /// Rounded up to a page boundary, which is what Metal requires.
    public let allocatedBytes: Int

    public static let pageSize = 16384      // Apple silicon

    public init(byteCount: Int) throws {
        let pages = (byteCount + Self.pageSize - 1) / Self.pageSize
        let total = max(pages, 1) * Self.pageSize
        var raw: UnsafeMutableRawPointer? = nil
        let result = posix_memalign(&raw, Self.pageSize, total)
        guard result == 0, let raw else {
            throw GPUError.allocationFailed(bytes: total)
        }
        memset(raw, 0, total)
        self.pointer = raw
        self.byteCount = byteCount
        self.allocatedBytes = total
    }

    deinit { free(pointer) }

    public func bind<T>(as type: T.Type, count: Int) -> UnsafeMutableBufferPointer<T> {
        UnsafeMutableBufferPointer(
            start: pointer.bindMemory(to: type, capacity: count), count: count)
    }
}

/// The buffers the renderer draws from.
public final class GPUGeometry {
    public let device: MTLDevice
    public let atomCount: Int

    /// (x, y, z, radius) per atom — 16 bytes.
    public let positionRadius: MTLBuffer
    /// Palette index per atom — 1 byte.
    public let colourIndex: MTLBuffer
    /// One bit per atom.
    public let visibility: MTLBuffer
    /// ONE BIT PER ATOM — what is selected.
    ///
    /// The same shape as `visibility` above and for the same reason: selection
    /// is the most frequently toggled attribute in an interactive session, so
    /// it should cost the least. A bit per atom is **0.125 bytes/atom** —
    /// 0.25 MB on a 2M-atom capsid against §9's 40 MB budget, which currently
    /// measures 17.2 of 20 bytes per atom.
    ///
    /// It is deliberately NOT part of the colour index. Colour is already
    /// carrying data — B-factor, pLDDT, chain, charge — and a selection that
    /// spent the colour channel would have to stop showing the property the
    /// figure was made to show. That is the same argument §7 makes for the
    /// honesty texture, and it applies identically here.
    public let selection: MTLBuffer

    /// TWO BITS PER ATOM — `ANNOTATION.md` §7's model-honesty texture.
    ///
    /// §7's acceptance is exact: the flags are *"encoded as texture, never
    /// colour"*. That is not a stylistic preference. The colour channel is
    /// already carrying data — B-factor, pLDDT, chain, charge — and a figure
    /// that spent it on provenance would have to stop showing the property it
    /// was made to show. Honesty has to be legible **beside** the data, not
    /// instead of it.
    ///
    /// Two bits give the four textures `HonestyTexture` defines — ghosted,
    /// hatched, outlined, dotted — at **0.25 bytes/atom**: 0.5 MB on a 2M-atom
    /// capsid, against §9's 40 MB budget that currently measures 34.4 MB.
    /// A byte per atom would have been 2 MB for four states, and the flags are
    /// sparse besides.
    public let honesty: MTLBuffer

    private let positionStore: PageAlignedStorage
    private let colourStore: PageAlignedStorage
    private let visibilityStore: PageAlignedStorage
    private let selectionStore: PageAlignedStorage
    private let honestyStore: PageAlignedStorage

    /// Bytes actually resident on the GPU for this geometry, which is the
    /// number `RENDERER.md` §9 budgets.
    public var residentBytes: Int {
        positionStore.byteCount + colourStore.byteCount
            + visibilityStore.byteCount + selectionStore.byteCount
            + honestyStore.byteCount
    }
    public var bytesPerAtom: Double {
        atomCount > 0 ? Double(residentBytes) / Double(atomCount) : 0
    }

    public init(device: MTLDevice? = nil, atomCount: Int) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        self.atomCount = atomCount

        let positionBytes = atomCount * 16
        let colourBytes = atomCount
        let visibilityBytes = (atomCount + 7) / 8
        // One bit each, same as visibility.
        let selectionBytes = (atomCount + 7) / 8
        // Two bits each, so four atoms to the byte.
        let honestyBytes = (atomCount + 3) / 4
        let total = positionBytes + colourBytes + visibilityBytes
            + selectionBytes + honestyBytes
        guard positionBytes <= device.maxBufferLength else {
            throw GPUError.bufferTooLarge(bytes: positionBytes,
                                          limit: device.maxBufferLength)
        }
        _ = total

        positionStore = try PageAlignedStorage(byteCount: max(positionBytes, 1))
        colourStore = try PageAlignedStorage(byteCount: max(colourBytes, 1))
        visibilityStore = try PageAlignedStorage(byteCount: max(visibilityBytes, 1))
        selectionStore = try PageAlignedStorage(
            byteCount: max(selectionBytes, 1))
        honestyStore = try PageAlignedStorage(byteCount: max(honestyBytes, 1))

        // bytesNoCopy: the GPU reads the same pages the CPU wrote. No upload,
        // no blit, no staging buffer. The deallocator is nil because
        // PageAlignedStorage owns the memory and outlives the buffer.
        func wrap(_ store: PageAlignedStorage) throws -> MTLBuffer {
            guard let b = device.makeBuffer(bytesNoCopy: store.pointer,
                                            length: store.allocatedBytes,
                                            options: .storageModeShared,
                                            deallocator: nil) else {
                throw GPUError.allocationFailed(bytes: store.allocatedBytes)
            }
            return b
        }
        positionRadius = try wrap(positionStore)
        colourIndex = try wrap(colourStore)
        visibility = try wrap(visibilityStore)
        selection = try wrap(selectionStore)
        honesty = try wrap(honestyStore)
    }

    /// Writes positions and radii straight into the shared pages.
    public func write(structure: Structure, radiusScale: Float = 1.0,
                      transform: Transform = .identity) {
        let n = min(atomCount, structure.atomCount)
        let out = positionStore.bind(as: Float.self, count: atomCount * 4)
        let a = structure.atoms
        let identity = transform.isIdentity
        for i in 0..<n {
            let p: SIMD3<Float> = identity
                ? SIMD3(a.x[i], a.y[i], a.z[i])
                : transform.apply(x: a.x[i], y: a.y[i], z: a.z[i])
            out[i * 4 + 0] = p.x
            out[i * 4 + 1] = p.y
            out[i * 4 + 2] = p.z
            out[i * 4 + 3] = Element.radius(z: a.elementZ[i]) * radiusScale
        }
    }

    /// Writes the colour indices. Takes indices, not colours: the palette lives
    /// in a small texture the shader samples, so a recolour never touches the
    /// position buffer (`RENDERER.md` task 2.8's "uniform swap, no re-upload").
    public func write(colourIndices: [UInt8]) {
        let n = min(atomCount, colourIndices.count)
        let out = colourStore.bind(as: UInt8.self, count: atomCount)
        for i in 0..<n { out[i] = colourIndices[i] }
    }

    /// Writes visibility as a bitmask from a selection-style bitset.
    public func write(visible: [Bool]) {
        let bytes = (atomCount + 7) / 8
        let out = visibilityStore.bind(as: UInt8.self, count: bytes)
        for i in 0..<bytes { out[i] = 0 }
        for i in 0..<min(atomCount, visible.count) where visible[i] {
            out[i >> 3] |= UInt8(1 << (i & 7))
        }
    }

    /// Reads back a position, for tests and for picking.
    /// Writes the selection bitmask. Nothing selected clears it, which is
    /// what an empty selection must mean: no halo rather than every halo.
    public func write(selected: [Bool]) {
        let bytes = (atomCount + 7) / 8
        let out = selectionStore.bind(as: UInt8.self, count: bytes)
        for i in 0..<bytes { out[i] = 0 }
        for i in 0..<min(atomCount, selected.count) where selected[i] {
            out[i >> 3] |= UInt8(1 << (i & 7))
        }
    }

    /// Writes the selection from atom indices, which is what picking produces.
    public func write(selectedIndices: some Sequence<Int>) {
        let bytes = (atomCount + 7) / 8
        let out = selectionStore.bind(as: UInt8.self, count: bytes)
        for i in 0..<bytes { out[i] = 0 }
        for i in selectedIndices where i >= 0 && i < atomCount {
            out[i >> 3] |= UInt8(1 << (i & 7))
        }
    }

    public func position(_ i: Int) -> SIMD4<Float> {
        let p = positionStore.bind(as: Float.self, count: atomCount * 4)
        return SIMD4(p[i * 4], p[i * 4 + 1], p[i * 4 + 2], p[i * 4 + 3])
    }
    /// How many atoms are actually drawn.
    ///
    /// Counted through `isVisible` rather than from the raw buffer, because
    /// VISIBILITY IS BIT-PACKED — reading it as bytes once had me tracing 76
    /// atoms of 602 and believing it, since 76 happened to be ubiquitin's
    /// residue count.
    /// Writes the per-atom honesty texture, two bits each.
    ///
    /// Takes `HonestyTexture` rather than a raw code so the shader's four
    /// values and the data layer's enum cannot drift apart — the mapping
    /// lives in `textureCode` and nowhere else.
    public func write(honesty textures: [HonestyTexture]) {
        let p = honestyStore.pointer.assumingMemoryBound(to: UInt8.self)
        let bytes = (atomCount + 3) / 4
        for i in 0..<bytes { p[i] = 0 }
        for i in 0..<min(atomCount, textures.count) {
            let code = GPUGeometry.textureCode(textures[i])
            guard code != 0 else { continue }
            // Four atoms to the byte, two bits each, low pair first.
            p[i / 4] |= UInt8(code << ((i % 4) * 2))
        }
    }

    /// The shader's encoding of a texture. 0 means none, so a zeroed buffer
    /// draws an unflagged structure — the same reasoning as palette index 0.
    public static func textureCode(_ t: HonestyTexture) -> Int {
        switch t {
        case .none: 0
        case .ghosted: 1
        case .hatched: 2
        case .dotted: 3
        // `outlined` shares the hatched code: four textures need two bits and
        // §7 names five states including none. Outlining a sphere impostor is
        // also the one that reads worst at figure scale, so it folds into the
        // texture that carries the same meaning — "this is modelled, not
        // observed as drawn".
        case .outlined: 2
        }
    }

    /// Reads it back, for the same reason `isVisible` exists: bit-packed
    /// state read as bytes is how I once traced 76 atoms of 602 and believed
    /// it.
    public func honestyTexture(_ i: Int) -> Int {
        guard i >= 0, i < atomCount else { return 0 }
        let p = honestyStore.pointer.assumingMemoryBound(to: UInt8.self)
        return Int((p[i / 4] >> ((i % 4) * 2)) & 0b11)
    }

    public var visibleCount: Int {
        (0..<atomCount).reduce(into: 0) { n, i in
            if isVisible(i) { n += 1 }
        }
    }

    public func isVisible(_ i: Int) -> Bool {
        let v = visibilityStore.bind(as: UInt8.self, count: (atomCount + 7) / 8)
        return v[i >> 3] & UInt8(1 << (i & 7)) != 0
    }
    public func colour(_ i: Int) -> UInt8 {
        colourStore.bind(as: UInt8.self, count: atomCount)[i]
    }

    /// The §9 budget line for a given atom count, without allocating it.
    public static func projectedBytes(atoms: Int) -> Int {
        // 16 position+radius · 1 colour index · 1/8 visibility bit ·
        // 1/4 honesty texture (ANNOTATION.md §7) = 17.375 B/atom.
        atoms * 16 + atoms + (atoms + 7) / 8 + (atoms + 3) / 4
    }
}

/// The palette as a 1-D texture the shader samples, so `colour by` is a
/// texture bind rather than a per-atom rewrite.
public enum PaletteTexture {

    /// Index 0 is reserved for "the style's default colour", so a zeroed
    /// colour buffer draws something sensible rather than the first hue.
    public static func indices(scale: Ramp? = nil) -> [Colour] {
        // THE GREYS HAVE THEIR OWN SLOTS, at the end.
        //
        // The table was index 0 (grey 80%) plus the twelve hues × five steps,
        // and nothing else. So `in light grey` — §12.2's own line, and the
        // default for every single-chain structure — had no slot, and the
        // nearest-colour fallback mapped it to the closest HUE.
        //
        // A desaturated colour has no near hue, so it landed on green. The
        // figure came out green while the script said light grey, which is
        // worse than the silent no-op it replaced: a wrong answer that looks
        // deliberate.
        //
        // AND THE RAINBOW BLOCK, sampled across the ramp's own domain so its
        // ends land on its first and last stop rather than on an assumed 0–1.
        var out = [Palette.grey(percent: 80)] + Palette.all.map(\.colour)
            + Self.greys.map { Palette.grey(percent: $0) }
        let r = Ramps.rainbow
        let d = r.domain ?? (min: 0, max: 1)
        for i in 0..<PaletteSlots.rampSteps {
            let t = Float(i) / Float(PaletteSlots.rampSteps - 1)
            out.append(r.colour(for: d.min + (d.max - d.min) * t))
        }
        // **AND THE FIGURE'S OWN SCALE**, the one block of this table
        // that is not the same in every figure.
        //
        // With no scale it holds viridis, which is what every
        // continuous property was drawn in before this block existed
        // — so a path that has not been told the ramp draws what it
        // always drew rather than something arbitrary. It is still
        // wrong for pLDDT or charge, which is why `useScale` exists
        // and why a test reads the texture rather than this default.
        out.append(contentsOf: scaleSamples(scale ?? Ramps.bFactor))
        return out
    }

    /// FORWARDS to `PaletteSlots`, which owns the palette layout — the
    /// same arrangement as `greys` and `rainbowSlot` below, and for the
    /// same reason: two copies of a layout is the drift this build has
    /// spent its time removing.
    public static func scaleSamples(_ ramp: Ramp) -> [Colour] {
        PaletteSlots.scaleSamples(ramp)
    }

    /// The grey steps, and the rainbow block, both FORWARD to
    /// `GAWPStyle.PaletteSlots`, which owns the palette layout.
    ///
    /// They are still named here because callers and tests use these names,
    /// and `ColourScheme` in GAWPStyle needs the same arithmetic to emit
    /// indices. Two copies of a layout is precisely the drift this build has
    /// spent its time removing, so there is one copy and it lives beside
    /// `Palette`.
    public static var greys: [Float] { PaletteSlots.greys }
    public static var rampSteps: Int { PaletteSlots.rampSteps }
    public static func rainbowSlot(_ t: Float) -> UInt8? {
        PaletteSlots.rainbowSlot(t)
    }
    public static func scaleSlot(_ t: Float) -> UInt8? {
        PaletteSlots.scaleSlot(t)
    }

    /// The slot for a grey percentage, or nil if it is not one of ours.
    public static func greySlot(percent: Float) -> UInt8? {
        guard let i = greys.firstIndex(where: { abs($0 - percent) < 0.5 })
        else { return nil }
        return UInt8(1 + Palette.all.count + i)
    }

    public static func make(device: MTLDevice) throws -> MTLTexture {
        let colours = indices()
        let d = MTLTextureDescriptor()
        d.textureType = .type1D
        d.pixelFormat = .rgba8Unorm
        d.width = colours.count
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else {
            throw GPUError.allocationFailed(bytes: colours.count * 4)
        }
        var bytes = [UInt8]()
        bytes.reserveCapacity(colours.count * 4)
        for c in colours {
            bytes.append(UInt8((max(0, min(1, c.r)) * 255).rounded()))
            bytes.append(UInt8((max(0, min(1, c.g)) * 255).rounded()))
            bytes.append(UInt8((max(0, min(1, c.b)) * 255).rounded()))
            bytes.append(255)
        }
        t.replace(region: MTLRegionMake1D(0, colours.count),
                  mipmapLevel: 0, withBytes: bytes, bytesPerRow: colours.count * 4)
        return t
    }

    /// **REWRITE JUST THE FIGURE'S SCALE BLOCK.**
    ///
    /// 64 texels of a 196-texel 1-D texture, so a ramp change costs
    /// one `replace` and no allocation — which is why the table can
    /// be per-figure at all. Everything below `scaleBase` is the
    /// same in every figure GAWP draws and is never touched here.
    public static func write(scale ramp: Ramp, into t: MTLTexture) {
        let colours = scaleSamples(ramp)
        guard PaletteSlots.scaleBase + colours.count <= t.width
        else { return }
        var bytes = [UInt8]()
        bytes.reserveCapacity(colours.count * 4)
        for c in colours {
            bytes.append(UInt8((max(0, min(1, c.r)) * 255).rounded()))
            bytes.append(UInt8((max(0, min(1, c.g)) * 255).rounded()))
            bytes.append(UInt8((max(0, min(1, c.b)) * 255).rounded()))
            bytes.append(255)
        }
        t.replace(
            region: MTLRegionMake1D(PaletteSlots.scaleBase,
                                    colours.count),
            mipmapLevel: 0, withBytes: bytes,
            bytesPerRow: colours.count * 4)
    }
}

public extension GPUGeometry {
    /// The atoms currently marked selected, read back from the bitmask.
    ///
    /// For carrying a selection across a scene rebuild: the geometry is
    /// replaced when the figure changes, and the bits would otherwise go
    /// with the object that is being thrown away.
    func selectedAtomIndices() -> [Int] {
        let bytes = (atomCount + 7) / 8
        let raw = selection.contents().bindMemory(to: UInt8.self,
                                                  capacity: bytes)
        var out: [Int] = []
        for i in 0..<atomCount where raw[i >> 3] & UInt8(1 << (i & 7)) != 0 {
            out.append(i)
        }
        return out
    }
}
