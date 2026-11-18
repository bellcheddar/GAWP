import Testing
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("Volumes · SYMMETRY_MAPS.md §2.2 · RENDERER.md §3")
struct VolumeTextureTests {

    /// A map whose every sample encodes its own (col,row,sec) position, so a
    /// permutation shows up as a wrong value rather than as a plausible one.
    /// That is the only way to catch a transpose: a transposed map of real
    /// density looks like density.
    static func positionalMap(nc: Int, nr: Int, ns: Int,
                              mapc: Int, mapr: Int, maps: Int) -> VolumeMap {
        var samples = [Float](repeating: 0, count: nc * nr * ns)
        for s in 0..<ns {
            for r in 0..<nr {
                for c in 0..<nc {
                    // Encode as c + 10*r + 100*s.
                    samples[(s * nr + r) * nc + c] =
                        Float(c) + 10 * Float(r) + 100 * Float(s)
                }
            }
        }
        return VolumeMap(
            samples: samples, columns: nc, rows: nr, sections: ns,
            gridSampling: (nc, nr, ns), cellLengths: (10, 10, 10),
            cellAngles: (90, 90, 90), origin: (0, 0, 0),
            axisOrder: (mapc, mapr, maps),
            minValue: samples.min() ?? 0, maxValue: samples.max() ?? 0,
            meanValue: samples.reduce(0, +) / Float(samples.count),
            sigma: 1, spaceGroup: 1)
    }

    @Test("a standard-order map passes through unpermuted")
    func standardOrder() {
        let map = Self.positionalMap(nc: 3, nr: 4, ns: 5,
                                     mapc: 1, mapr: 2, maps: 3)
        let tex = VolumeTexture(map)
        #expect(tex.width == 3)
        #expect(tex.height == 4)
        #expect(tex.depth == 5)
        #expect(tex.sampleCount == 60)
        // Sample (c=1, r=2, s=3) encodes 1 + 20 + 300.
        #expect(tex.value(x: 1, y: 2, z: 3) == 321)
    }

    /// THE TRANSPOSE BUG, caught by construction. `MapReader` records
    /// MAPC/MAPR/MAPS rather than acting on them — a reader should report the
    /// file faithfully — so it is HERE, laying out a texture in fixed xyz
    /// order, that the axis order must be honoured. Get it wrong and the map
    /// is recognisably density, plausibly shaped, and wrong, with nothing to
    /// warn anyone.
    @Test("a permuted map is laid out in cell-axis order")
    func permutedOrder() {
        // MAPC=3, MAPR=1, MAPS=2: columns run along c, rows along a,
        // sections along b.
        let map = Self.positionalMap(nc: 3, nr: 4, ns: 5,
                                     mapc: 3, mapr: 1, maps: 2)
        let tex = VolumeTexture(map)
        // Cell axis a is the ROW axis, which has extent 4.
        #expect(tex.width == 4, "a-extent \(tex.width)")
        // Cell axis b is the SECTION axis, extent 5.
        #expect(tex.height == 5, "b-extent \(tex.height)")
        // Cell axis c is the COLUMN axis, extent 3.
        #expect(tex.depth == 3, "c-extent \(tex.depth)")
        #expect(tex.sampleCount == 60, "samples must be conserved")

        // Texture (x=1, y=2, z=0) means a=1, b=2, c=0, which is stored at
        // column c=0, row r=1, section s=2 → 0 + 10 + 200 = 210.
        #expect(tex.value(x: 1, y: 2, z: 0) == 210,
                "got \(tex.value(x: 1, y: 2, z: 0))")
    }

    /// Every sample must survive any permutation — a gather that drops or
    /// duplicates would still produce a plausible-looking map.
    @Test("no sample is lost or duplicated by a permutation")
    func permutationIsABijection() {
        let orders: [(Int, Int, Int)] = [
            (1, 2, 3), (1, 3, 2), (2, 1, 3), (2, 3, 1), (3, 1, 2), (3, 2, 1),
        ]
        for (c, r, s) in orders {
            let map = Self.positionalMap(nc: 3, nr: 4, ns: 5,
                                         mapc: c, mapr: r, maps: s)
            let tex = VolumeTexture(map)
            #expect(tex.sampleCount == 60, "order \(c),\(r),\(s)")
            #expect(Set(tex.samples) == Set(map.samples),
                    "order \(c),\(r),\(s) changed the set of values")
        }
    }

    /// §2.2 decision 4: "Contour level is a uniform — dragging it is instant."
    /// Stated as a function so the code is held to it.
    @Test("no uniform rebuilds the texture")
    func uniformsNeverRebuild() {
        let a = VolumeUniforms()
        var b = a; b.sigmaLevel = 4.0
        var c = a; c.carveRadius = 8.0
        var d = a; d.opacity = 0.3
        var e = a; e.stepSize = 0.25
        for other in [b, c, d, e] {
            #expect(!a.requiresTextureRebuild(movingTo: other))
        }
        // Unlike the SDF surface, where the probe genuinely changes the field.
        let s = SurfaceUniforms()
        var s2 = s; s2.probeRadius = 1.8
        #expect(s.requiresRecompute(movingTo: s2),
                "the comparison this test rests on is wrong")
    }

    /// §2.2 decision 3: sigma AND absolute, explicitly, with the basis stated.
    @Test("a sigma level converts to absolute, with the basis carried")
    func sigmaAndAbsolute() {
        var map = Self.positionalMap(nc: 2, nr: 2, ns: 2,
                                     mapc: 1, mapr: 2, maps: 3)
        map = VolumeMap(
            samples: map.samples, columns: 2, rows: 2, sections: 2,
            gridSampling: (2, 2, 2), cellLengths: (10, 10, 10),
            cellAngles: (90, 90, 90), origin: (0, 0, 0), axisOrder: (1, 2, 3),
            minValue: 0, maxValue: 110, meanValue: 50, sigma: 10,
            spaceGroup: 1)
        let tex = VolumeTexture(map)
        var u = VolumeUniforms()
        u.sigmaLevel = 3
        #expect(u.absoluteLevel(in: tex) == 50 + 30)
        #expect(tex.sigmaBasis == "whole map")
    }

    /// §2.2 decision 1: "Carve by default — a whole map is visual fog."
    @Test("carve is on by default")
    func carveByDefault() {
        #expect(VolumeUniforms().carveRadius > 0,
                "a whole uncarved map is visual fog (§2.2 decision 1)")
    }

    @Test("an empty map produces an empty texture without crashing")
    func emptyMap() {
        let map = VolumeMap(
            samples: [], columns: 0, rows: 0, sections: 0,
            gridSampling: (0, 0, 0), cellLengths: (0, 0, 0),
            cellAngles: (90, 90, 90), origin: (0, 0, 0), axisOrder: (1, 2, 3),
            minValue: 0, maxValue: 0, meanValue: 0, sigma: 0, spaceGroup: 0)
        let tex = VolumeTexture(map)
        #expect(tex.sampleCount == 0)
        #expect(tex.byteSize == 0)
    }
}
