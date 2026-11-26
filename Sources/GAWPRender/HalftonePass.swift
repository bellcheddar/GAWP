// Halftone (`STYLE.md` §3's decoration list, v1.1 scope item 5).
//
// **THE SECOND STAGE, and the reason there has to be more than one.**
//
// v1.1 item 5 is molart's fifteen painter styles, and the review that scoped
// it concluded that the honest shape of the work is *"a post-process pass
// first — halftone, ink wash, brush direction, flat-colour segmentation —
// and the presets after it"*. `HatchPass` was the first. A single pass makes
// the presets combinations of one effect with the seven materials and five
// lightings, which is the "fifteen combinations wearing painters' names"
// failure the item was written to avoid.
//
// WHY HALFTONE SECOND, of the three left. It belongs to the same family as
// hatching — it re-expresses luminance the renderer already computed, and
// **cannot move anything** — while reading as a completely different idiom:
// dot area rather than line density, the printing press rather than the pen.
// Brush direction is the one of the four that would move pixels, which is
// this item's own criterion applied against it.
//
// TONE IS CARRIED BY DOT AREA, not by dot darkness, because that is what a
// halftone screen is: ink coverage per cell. A grid of same-size dots that
// merely darken is a texture laid over the figure, which is the mistake
// `HatchPass` made in its first version and `darkerTakesMoreInk` caught.
//
// THE SCREEN IS AT 45°, as a press screens a single ink, so the dot lattice
// does not line up with the pixel grid and read as scan lines.

import Foundation

public enum HalftonePass {

    /// Cell pitch in pixels at 300 dpi, scaled with the figure's dpi so a
    /// printed figure's screen is the same physical ruling whatever the
    /// pixel dimensions — `HatchPass.spacingAt300dpi`'s rule, and the scale
    /// bar's before it. 8 px at 300 dpi is a ruling of ~38 lines per inch:
    /// coarse enough to read as a halftone rather than as grain.
    public static let pitchAt300dpi: Float = 8

    /// Luminance at or above which no dot is drawn. A highlight is bare
    /// paper, as it is in hatching.
    public static let lightest: Float = 0.90

    /// Draws a halftone screen into the figure, and returns how many pixels
    /// it inked.
    ///
    /// THE SILHOUETTE IS NOT TOUCHED: only pixels the depth buffer says are
    /// on the subject are considered, so the shape of the molecule is
    /// exactly the shape the renderer drew. A dot that spilled past the edge
    /// would be the effect inventing geometry.
    ///
    /// Ink is the local colour darkened rather than black, so a figure
    /// coloured by chain stays coloured by chain and its legend still means
    /// what it says.
    ///
    /// `source` IS THE SHADING THE RENDERER COMPUTED, and passing it matters
    /// whenever another interior pass has already run. Reading tone out of
    /// `colour` after hatching has drawn into it screens the hatch lines
    /// themselves as if they were shade — the same defect as drawing
    /// outlines before hatching, which disagreed between the two exporters
    /// until 2026-11-26. Both interior passes re-express one shading;
    /// neither re-expresses the other's ink.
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
        let pitch = max(3, Float(Int((pitchAt300dpi
                                      * Float(max(dpi, 1)) / 300).rounded())))
        let half = pitch / 2
        // 45°, by the half-turn rather than by a trigonometric call per
        // pixel: u and v are the rotated axes, scaled so a cell stays the
        // pitch across.
        let k: Float = 0.7071068
        var inked = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                // The background has no shading to screen.
                guard depth[i] < 1 else { continue }
                let o = i * 4
                // BGRA, as the renderer writes it.
                let b = Float(tone[o]) / 255
                let g = Float(tone[o + 1]) / 255
                let r = Float(tone[o + 2]) / 255
                // Rec. 709 luma, for the reason `HatchPass` states: a mean
                // reads a saturated blue as dark as mid grey.
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                guard luma < lightest else { continue }

                let fx = Float(x), fy = Float(y)
                let u = (fx + fy) * k, v = (fx - fy) * k
                // Distance from this pixel to its cell's centre.
                let du = u - (floor(u / pitch) * pitch + half)
                let dv = v - (floor(v / pitch) * pitch + half)
                let d = (du * du + dv * dv).squareRoot()

                // **AREA, NOT RADIUS, IS PROPORTIONAL TO TONE.** A radius
                // taken straight from the tone screens a mid grey as 25%
                // coverage rather than 50%, so every figure comes out pale
                // and the dots only open up in the shadows. The square root
                // is what makes the screen linear in ink.
                let t = max(0, min(1, (lightest - luma) / lightest))
                // The largest dot just closes the cell at full tone: a dot
                // bigger than that would merge into a flat field and stop
                // carrying tone at all.
                let radius = half * t.squareRoot() * 1.414
                guard d <= radius else { continue }

                // The dot darkens with the tone as well, so a deep shadow
                // reads as deep before the dots have closed up. Hatching's
                // `keep` curve, which was tuned against a printed figure.
                let keep = 1 - (0.35 + 0.45 * t)
                for c in 0..<3 {
                    colour[o + c] = UInt8(max(0, min(255,
                                                     Float(colour[o + c]) * keep)))
                }
                inked += 1
            }
        }
        return inked
    }
}
