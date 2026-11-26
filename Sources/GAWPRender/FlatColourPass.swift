// Flat colour (`STYLE.md` §3's decoration list, v1.1 scope item 5).
//
// **THE THIRD STAGE, and the last one the scope item's own list permits.**
//
// The item names four post-process passes — halftone, ink wash, brush
// direction, flat-colour segmentation — and **brush direction is the one
// that would move ink across the figure**, which is the criterion `HatchPass`
// was chosen under and which rules it out rather than in. So the machinery
// the painter presets sit on is these three plus a wash, and this is the one
// the largest number of them need: the cut-paper, poster and block-print
// idioms are all a figure reduced to a few flat areas of one colour.
//
// **IT IS NOT `toon`'S `posterise`, and the difference is the whole reason
// it exists.** That boolean quantises SHADING inside one material's shader:
// it applies to the toon material and to nothing else, and a surface, a
// sphere field or a ramp-coloured cartoon cannot reach it. This quantises
// the FIGURE, after everything has been drawn, so every style and every
// colouring reaches it. The scope item's warning about presets that are
// combinations of existing machinery is exactly what a second spelling of
// `posterise` would have been.
//
// **LIGHTNESS IS QUANTISED AND CHROMATICITY IS NOT.** Rounding each channel
// on its own moves the hue: a 190/60/40 red lands on a different hue from a
// 190/70/40 one, and a figure coloured by chain comes back with chains that
// no longer match their legend. The pixel is scaled towards its band
// instead, so what changes is how light it is and nothing else.

import Foundation

public enum FlatColourPass {

    /// How many bands the figure is reduced to, counting the darkest.
    ///
    /// Four, because three reads as a mistake and five stops reading as
    /// flat at all: the shading comes back as a gradient with steps in it,
    /// which is the worst of both and is what the first version did at
    /// eight.
    public static let defaultLevels = 4

    /// Reduces the figure to flat areas of colour, and returns how many
    /// pixels it moved.
    ///
    /// THE SILHOUETTE IS NOT TOUCHED, as in the other two stages: only
    /// pixels the depth buffer says are on the subject are considered.
    ///
    /// `source` is the shading the renderer computed — see
    /// `HalftonePass.apply` for why an interior pass must never read
    /// another interior pass's ink.
    @discardableResult
    public static func apply(to colour: inout [UInt8], depth: [Float],
                             width: Int, height: Int,
                             levels: Int = defaultLevels,
                             source: [UInt8]? = nil) -> Int {
        guard width > 0, height > 0, levels > 1,
              colour.count >= width * height * 4,
              depth.count >= width * height else { return 0 }
        let tone = source ?? colour
        guard tone.count >= width * height * 4 else { return 0 }
        var moved = 0
        for i in 0..<(width * height) {
            guard depth[i] < 1 else { continue }
            let o = i * 4
            // BGRA, as the renderer writes it.
            let b = Float(tone[o]) / 255
            let g = Float(tone[o + 1]) / 255
            let r = Float(tone[o + 2]) / 255
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            guard luma > 0.001 else { continue }
            // **THE BANDS ARE CENTRES, NOT FENCEPOSTS, and the difference
            // is a figure with its hue intact.** Dividing 0…1 into `levels`
            // values at `i / (levels - 1)` makes the darkest band ZERO, so
            // every shadow pixel is scaled to black and the colour it was
            // carrying is gone — the opposite of this pass's own rule, and
            // what `hueSurvives` caught on the first run: a deep blue
            // shadow came back with a red/blue ratio of 0.0.
            let idx = min(levels - 1, Int(luma * Float(levels)))
            let band = (Float(idx) + 0.5) / Float(levels)
            // A UNIFORM SCALE IS WHAT KEEPS THE CHROMATICITY, so it is
            // clamped by the brightest channel rather than each channel
            // being clipped on its own. Clipping one channel at 255 and not
            // the others moves the hue, which is the failure this scaling
            // exists to avoid, arriving at the top of the range instead of
            // the bottom.
            let brightest = Float(max(colour[o], max(colour[o + 1],
                                                     colour[o + 2])))
            let headroom = brightest > 0 ? 255 / brightest : 1
            let scale = min(band / luma, headroom)
            var changed = false
            for c in 0..<3 {
                let before = colour[o + c]
                let after = UInt8(max(0, min(255,
                                             (Float(before) * scale).rounded())))
                if after != before { changed = true }
                colour[o + c] = after
            }
            if changed { moved += 1 }
        }
        return moved
    }
}
