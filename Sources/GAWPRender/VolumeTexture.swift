// Task 4.3 — volumes as 3D textures, raymarched, contour as a uniform.
// `RENDERER.md` §3 and `SYMMETRY_MAPS.md` §2.2.
//
// §2.2 decision 4: "**Contour level is a uniform** (`RENDERER.md` §3) —
// dragging it is instant — the feature a Coot refugee notices in ten seconds."
//
// §3 adds what makes that true: "3D texture, hardware trilinear filtering,
// raymarched isosurface, **sigma level as a uniform**."
//
// So this file does two things and deliberately not a third. It PERMUTES the
// map into XYZ order for the texture, and it defines the uniforms. It does not
// build geometry, because the contour is read at raymarch time — that is the
// whole reason dragging it costs nothing.
//
// The permutation is the part worth care. `MapReader` records MAPC/MAPR/MAPS
// rather than acting on them, because a reader's job is to report the file
// faithfully; it is HERE, where a texture is laid out in a fixed xyz order,
// that the axis order must actually be honoured. Getting it wrong produces a
// transposed map: recognisably density, plausibly shaped, and wrong.

import Foundation
import GAWPData

/// A volume laid out for a 3D texture: x fastest, then y, then z, in
/// crystallographic axis order regardless of how the file stored it.
public struct VolumeTexture: Sendable {
    public let samples: [Float]
    public let width: Int      // along cell axis a
    public let height: Int     // along cell axis b
    public let depth: Int      // along cell axis c
    /// σ and mean carried through, so a sigma-level uniform can be converted
    /// without going back to the file.
    public let sigma: Float
    public let mean: Float
    public let minValue: Float
    public let maxValue: Float
    /// Recorded so a figure can state it (`SYMMETRY_MAPS.md` §2.2 decision 3).
    public let sigmaBasis: String

    public var sampleCount: Int { width * height * depth }
    public var byteSize: Int { sampleCount * 4 }

    public func value(x: Int, y: Int, z: Int) -> Float {
        samples[(z * height + y) * width + x]
    }

    /// Builds the texture, permuting the map into axis order.
    ///
    /// `axisOrder` is (col, row, sec) → which cell axis each ARRAY axis
    /// follows, 1-based. So a map with MAPC/MAPR/MAPS = 3,1,2 stores sections
    /// along b, rows along a and columns along c.
    public init(_ map: VolumeMap) {
        let dims = [map.columns, map.rows, map.sections]
        let order = [map.axisOrder.col, map.axisOrder.row, map.axisOrder.sec]

        // Where each cell axis (0=a, 1=b, 2=c) lives among the array axes.
        var arrayAxisForCellAxis = [Int](repeating: 0, count: 3)
        for (arrayAxis, cellAxis) in order.enumerated() {
            arrayAxisForCellAxis[cellAxis - 1] = arrayAxis
        }

        let w = dims[arrayAxisForCellAxis[0]]
        let h = dims[arrayAxisForCellAxis[1]]
        let d = dims[arrayAxisForCellAxis[2]]

        // Strides of the stored array: columns fastest.
        let stride = [1, dims[0], dims[0] * dims[1]]
        let sa = stride[arrayAxisForCellAxis[0]]
        let sb = stride[arrayAxisForCellAxis[1]]
        let sc = stride[arrayAxisForCellAxis[2]]

        var out = [Float](repeating: 0, count: w * h * d)
        // The common case is already in order; skip the gather entirely rather
        // than pay for a copy that changes nothing.
        if order == [1, 2, 3] {
            out = map.samples
        } else {
            for z in 0..<d {
                for y in 0..<h {
                    for x in 0..<w {
                        let src = x * sa + y * sb + z * sc
                        out[(z * h + y) * w + x] = map.samples[src]
                    }
                }
            }
        }

        self.samples = out
        self.width = w
        self.height = h
        self.depth = d
        self.sigma = map.sigma
        self.mean = map.meanValue
        self.minValue = map.minValue
        self.maxValue = map.maxValue
        self.sigmaBasis = map.sigmaBasis
    }
}

/// The uniforms a user drags on a volume.
///
/// §2.2 decision 3 requires sigma AND absolute to be available explicitly, so
/// the level is stored in σ and converted on demand rather than being kept in
/// whichever unit the caller happened to use. Nobody then has to guess which
/// one a figure's number was in.
public struct VolumeUniforms: Equatable, Sendable {
    /// Contour level in units of σ. Crystallographers think in σ.
    public var sigmaLevel: Float = 1.5
    /// §2.2 decision 1: "Carve by default — a whole map is visual fog."
    public var carveRadius: Float = 2.0
    public var opacity: Float = 1.0
    /// Step along the ray, in grid units. Smaller is sharper and slower.
    public var stepSize: Float = 0.5

    public init() {}

    /// The absolute value this level corresponds to, for a given map.
    public func absoluteLevel(in texture: VolumeTexture) -> Float {
        texture.mean + sigmaLevel * texture.sigma
    }

    /// NOTHING here rebuilds the texture.
    ///
    /// That is the claim §2.2 decision 4 makes — "dragging it is instant" —
    /// and it is stated as a function so a test can hold the code to it rather
    /// than trusting a comment. A volume differs from the SDF surface in this
    /// respect: there, the probe radius genuinely changes the field, so
    /// `SurfaceUniforms` has one setting that does require a rebuild. Here the
    /// samples come from the file and no uniform can alter them.
    public func requiresTextureRebuild(movingTo other: VolumeUniforms) -> Bool {
        false
    }
}
