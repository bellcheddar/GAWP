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
    /// **PyMOL'S NONBONDED SIZE FOR WATERS, 0.25 Å.**
    ///
    /// Marc: *"the waters are far too large, they should be inline with
    /// pymol sizing."* They were drawn at FULL van der Waals — 1.52 Å for
    /// oxygen — because `radiusScale` is one global number for every atom
    /// in the structure, so an ordered water got whatever the protein's
    /// style asked for. Six times too big, and on a 100-water structure the
    /// solvent shell swamped the molecule.
    ///
    /// PyMOL's `nb_spheres_size` defaults to 0.25 Å and that is the number
    /// a structural biologist's eye is calibrated to, so it is the default
    /// here. Passing nil restores the old behaviour, which is what an
    /// explicit `show water as spheres` must get: a user who asks for van
    /// der Waals waters is asking for them on purpose.
    public static let pymolNonbondedRadius: Float = 0.25

    /// **AND `fullSizeWater` IS WHICH WATERS AN EXPLICIT STYLE NAMED.**
    ///
    /// `waterRadius` was all or nothing: one style anywhere in the script
    /// whose selection touched a water put EVERY water in the structure
    /// back to van der Waals. Clicking a water in the viewport writes
    /// `show residue 305 of chain A as sticks` — a style statement — so a
    /// single click on one water made every water in the structure jump
    /// from 0.25 Å to 1.52 Å. Marc, twice: *"clicking on a water changes
    /// the size of the water"*, and after the first repair, *"waters are
    /// still changing size on click"*. The first repair was of the
    /// selection outline, which was a real defect and not this one.
    ///
    /// The rule it was reaching for is per-water, not per-structure: a
    /// water somebody styled on purpose is drawn at the size that style
    /// asks for, and the rest of the solvent stays at PyMOL's size.
    func renderAttributes(visible: Selection? = nil,
                          radiusScale: Float = 1.0,
                          waterRadius: Float? = nil,
                          fullSizeWater: Selection? = nil) -> RenderAttributes {
        var pr = [PositionRadius](); pr.reserveCapacity(atomCount)
        // Which residues are water, resolved once rather than per atom.
        // `HOH`, `DOD` (a neutron structure's heavy water) and `WAT` are the
        // three spellings in the archive, and `ContextBar` already counts
        // them this way — one definition, not two that can disagree.
        var waterResidue = [Bool](repeating: false, count: residues.count)
        if waterRadius != nil {
            for (r, res) in residues.enumerated() {
                waterResidue[r] = ["HOH", "DOD", "WAT"].contains(res.compID)
            }
        }
        for i in 0..<atomCount {
            var radius = Element.radius(z: atoms.elementZ[i]) * radiusScale
            if let w = waterRadius, fullSizeWater?.contains(i) != true {
                let r = Int(atoms.residueIndex[i])
                if r >= 0, r < waterResidue.count, waterResidue[r] { radius = w }
            }
            pr.append(PositionRadius(
                x: atoms.x[i], y: atoms.y[i], z: atoms.z[i],
                radius: radius))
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
