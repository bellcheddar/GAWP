// GPU-ready attribute arrays (task 1.10, second half).
//
// `RENDERER.md` draws atoms as analytic ray-sphere impostors, so the renderer
// never wants a mesh — it wants, per atom, a centre, a radius and a colour
// index, laid out so the whole array is one `MTLBuffer` and one `memcpy`.
//
// Two layout choices worth stating:
//
//  - Positions are packed as 4 floats, not 3. A float3 in a Metal buffer is
//    16-byte aligned anyway, so the padding exists whether or not it is
//    written; using the fourth lane for the radius makes the hot attribute a
//    single fetch instead of two from different buffers.
//  - Colour is an INDEX into a palette, not an RGBA value. `STYLE.md` defines
//    12 hues x 5 steps in OKLCH, and recolouring a selection then costs one
//    byte per atom rather than a float4, which matters when the budget is
//    ~20 bytes/atom for a 3 GB resident trajectory.

import Foundation

/// One atom's position and radius, interleaved: (x, y, z, radius).
/// 16 bytes, matching `packed_float4` on the GPU side.
public struct PositionRadius: Sendable, Equatable {
    public var x: Float, y: Float, z: Float, radius: Float
}

public struct RenderAttributes: Sendable {
    /// Interleaved centre + van der Waals radius, one per atom in the source
    /// structure's own order, so an index is stable across frames and styles.
    public let positionRadius: [PositionRadius]
    /// Palette index per atom (`STYLE.md`). 0 means "use the style's default".
    public var colourIndex: [UInt8]
    /// Per-atom visibility, as a bitset the renderer can upload directly.
    public var visible: Selection
    /// Per-atom scalar for a property ramp, or nil when no ramp is bound.
    public var ramp: [Float]?

    public var atomCount: Int { positionRadius.count }

    /// Bytes this would occupy on the GPU, for the budget in `RENDERER.md`.
    /// What an upload of these attributes will cost on the GPU.
    ///
    /// **THIS WAS A SECOND COMPUTATION OF THE §9 BUDGET**, in a different
    /// module from `GPUGeometry.projectedBytes`, and when the model-honesty
    /// channel was added (task 4.9) only one of them learned about it. The
    /// same figure was then reported two ways — 17.375 B/atom by the budget
    /// test and 17.125 by `gawp-cli select` — differing by exactly the size
    /// of the new channel, with nothing noticing.
    ///
    /// The honesty term is counted here even though these attributes do not
    /// carry it: this number answers "what will the upload cost", and the
    /// upload allocates it. `RenderAttributesBudgetTests` asserts the two
    /// agree, so they cannot drift apart again.
    public var residentBytes: Int {
        positionRadius.count * 16
            + colourIndex.count
            + visible.words.count * 8
            + (ramp?.count ?? 0) * 4
            // ANNOTATION.md §7's honesty texture: two bits per atom.
            + (positionRadius.count + 3) / 4
    }
}

public extension Structure {

    /// Builds the attribute arrays for a structure.
    ///
    /// `radiusScale` exists because `STYLE.md`'s styles differ only in radius
    /// for the sphere-based ones: spheres are full van der Waals, ball-and-stick
    /// is a fraction of it, and sticks ignore it entirely. One scalar covers all
    /// three without rebuilding the buffer.
    func renderAttributes(visible: Selection? = nil,
                          radiusScale: Float = 1.0) -> RenderAttributes {
        var pr = [PositionRadius](); pr.reserveCapacity(atomCount)
        for i in 0..<atomCount {
            pr.append(PositionRadius(
                x: atoms.x[i], y: atoms.y[i], z: atoms.z[i],
                radius: Element.radius(z: atoms.elementZ[i]) * radiusScale))
        }
        return RenderAttributes(
            positionRadius: pr,
            colourIndex: [UInt8](repeating: 0, count: atomCount),
            visible: visible ?? Selection.all(universe: atomCount),
            ramp: nil)
    }

    /// Per-atom values for a property ramp. Returns nil when the structure does
    /// not carry that property, rather than a plausible-looking array of zeros —
    /// `ANNOTATION.md` requires absence to be visible, never imputed.
    func rampValues(_ property: String) -> [Float]? {
        switch property {
        case "B-factor", "pLDDT": atoms.bFactor
        case "occupancy": atoms.occupancy
        default: nil
        }
    }
}
