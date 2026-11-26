// Ink wash (`STYLE.md` §3's decoration list, v1.1 scope item 5).
//
// **THE FOURTH STAGE, and the one that completes the item's own list.**
//
// The estimate names halftone, ink wash, brush direction and flat-colour
// segmentation. Brush direction is the one that would move ink ACROSS the
// figure, which is the criterion `HatchPass` was chosen under and which
// rules it out rather than in. So the machinery is hatching, halftone, flat
// colour and this.
//
// **THE FOUR ARE ONE QUANTITY, TREATED FOUR WAYS**, which is what makes them
// a stage rather than a drawer of effects:
//
//   hatching      lightness as line density
//   halftone      lightness as dot area
//   flat colour   lightness in bands
//   a wash        lightness softened
//
// None of them touches chromaticity, so a figure coloured by chain is still
// coloured by chain under any of them and its legend still means what it
// says. That is not a convention observed four times; it is the reason each
// effect was picked over the one it beat.
//
// **AND THIS ONE HAD TO BE NARROWED TO KEEP IT.** A wash is a blur, and a
// blur over COLOUR bleeds a ligand's orange into the protein around it: the
// legend then stops being exact at exactly the boundaries a reader is
// looking at. Blurring the LIGHTNESS alone softens the modelling, leaves
// every pixel's hue where the renderer put it, and cannot smear one
// selection's colour into another's. The silhouette is untouched for the
// same reason as in the other three: only subject pixels contribute, so no
// background is drawn into the figure and no figure into the background.

import Foundation

public enum WashPass {

    /// Blur radius in pixels at 300 dpi, scaled with the figure's dpi so a
    /// printed wash is the same physical softness whatever the pixel
    /// dimensions — `HatchPass.spacingAt300dpi`'s rule.
    public static let radiusAt300dpi: Float = 9

    /// Softens the figure's modelling, and returns how many pixels moved.
    ///
    /// `source` is the shading the renderer computed; see `HalftonePass` for
    /// why an interior pass must never read another interior pass's ink.
    @discardableResult
    public static func apply(to colour: inout [UInt8], depth: [Float],
                             width: Int, height: Int,
                             dpi: Int = 300,
                             source: [UInt8]? = nil) -> Int {
        guard width > 1, height > 1,
              colour.count >= width * height * 4,
              depth.count >= width * height else { return 0 }
        let tone = source ?? colour
        guard tone.count >= width * height * 4 else { return 0 }
        let radius = max(1, Int((radiusAt300dpi
                                 * Float(max(dpi, 1)) / 300).rounded()))

        // The lightness field, and nothing else.
        var luma = [Float](repeating: 0, count: width * height)
        var onSubject = [Bool](repeating: false, count: width * height)
        for i in 0..<(width * height) where depth[i] < 1 {
            let o = i * 4
            // BGRA, as the renderer writes it.
            luma[i] = 0.2126 * Float(tone[o + 2]) / 255
                + 0.7152 * Float(tone[o + 1]) / 255
                + 0.0722 * Float(tone[o]) / 255
            onSubject[i] = true
        }

        // SEPARABLE, AND SUBJECT-ONLY. Weighting by the count of subject
        // pixels in the window rather than by the window's width is what
        // keeps the silhouette: a pixel at the edge is the average of the
        // figure beside it, never of the paper beyond it, so the edge does
        // not fade outwards into a halo.
        var pass = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                guard onSubject[i] else { continue }
                var sum: Float = 0, n: Float = 0
                for dx in -radius...radius {
                    let k = x + dx
                    guard k >= 0, k < width else { continue }
                    let j = y * width + k
                    guard onSubject[j] else { continue }
                    sum += luma[j]; n += 1
                }
                pass[i] = n > 0 ? sum / n : luma[i]
            }
        }
        var soft = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                guard onSubject[i] else { continue }
                var sum: Float = 0, n: Float = 0
                for dy in -radius...radius {
                    let k = y + dy
                    guard k >= 0, k < height else { continue }
                    let j = k * width + x
                    guard onSubject[j] else { continue }
                    sum += pass[j]; n += 1
                }
                soft[i] = n > 0 ? sum / n : pass[i]
            }
        }

        var moved = 0
        for i in 0..<(width * height) {
            guard onSubject[i], luma[i] > 0.001 else { continue }
            let o = i * 4
            // A UNIFORM SCALE, clamped by the brightest channel rather than
            // each channel being clipped at 255: clipping one and not the
            // others moves the hue, which is what this pass exists to not
            // do. `FlatColourPass` makes the same argument for the same
            // reason.
            let brightest = Float(max(colour[o], max(colour[o + 1],
                                                     colour[o + 2])))
            let headroom = brightest > 0 ? 255 / brightest : 1
            let scale = min(soft[i] / luma[i], headroom)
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
