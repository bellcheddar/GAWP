// Cross-hatching (`STYLE.md` §3's decoration list, v1.1 scope item 5).
//
// **The first piece of real stylisation machinery in GAWP, and the reason it
// had to exist before the artist presets.** The v1.1 scope said molart's
// fifteen painter styles were "roughly fifteen new presets on existing
// machinery", measured by counting words in the source — `toon` 34, `outline`
// 15, `posterise` 7, `hatch` 2. Those counts were real and meant something
// else: `posterise` is a boolean on the `toon` material and `hatch` is
// `HonestyTexture.hatched`, the texture for alternate conformations. There
// was no post-process stage at all.
//
// So this is a stage rather than a style: a screen-space pass that replaces
// interior shading with line density, which half the painter presets need and
// none of them had.
//
// WHY HATCHING RATHER THAN A FILTER THAT LOOKS LIKE A PAINTING. It is the
// idiom of scientific illustration — the way a structure was drawn for a
// journal before renderers existed — and, unlike a brush-stroke or swirl
// effect, it **cannot move anything**. It re-expresses the luminance that the
// renderer already computed. A style that is beautiful and quietly dishonest
// is the failure this scope item exists to avoid, and the cheapest way to
// avoid it is an effect with nowhere to hide a lie.

import Foundation

public enum HatchPass {

    /// Line spacing in pixels at 300 dpi, scaled with the figure's dpi so a
    /// printed figure's hatching is the same physical width whatever the
    /// pixel dimensions. A spacing fixed in pixels hatches a 300 dpi figure
    /// four times as finely as a screen-resolution one, which is the same
    /// mistake as a scale bar fixed in pixels.
    public static let spacingAt300dpi: Float = 6

    /// Luminance at or above which nothing is drawn. A highlight is white
    /// paper in this idiom.
    public static let lightest: Float = 0.82
    /// Luminance at or below which both hatch directions are drawn.
    public static let crossBelow: Float = 0.38

    /// Draws hatching into the figure, and returns how many pixels it inked.
    ///
    /// The SILHOUETTE IS NOT TOUCHED: only pixels the depth buffer says are
    /// on the subject are considered, so the shape of the molecule is exactly
    /// the shape the renderer drew. Hatching that spilled past the edge would
    /// be the effect inventing geometry, which is the one thing it must not
    /// do.
    ///
    /// Ink is the local colour darkened rather than black, so a figure
    /// coloured by chain stays coloured by chain — the legend still means
    /// what it says. Pure black would make every chain's hatching identical
    /// and silently discard the one thing the colour was carrying.
    @discardableResult
    public static func apply(to colour: inout [UInt8], depth: [Float],
                             width: Int, height: Int,
                             dpi: Int = 300) -> Int {
        guard width > 1, height > 1,
              colour.count >= width * height * 4,
              depth.count >= width * height else { return 0 }
        let spacing = max(2, Int((spacingAt300dpi
                                 * Float(max(dpi, 1)) / 300).rounded()))
        var inked = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                // The background has no shading to re-express.
                guard depth[i] < 1 else { continue }
                let o = i * 4
                // BGRA, as the renderer writes it.
                let b = Float(colour[o]) / 255
                let g = Float(colour[o + 1]) / 255
                let r = Float(colour[o + 2]) / 255
                // Rec. 709 luma: the eye's weighting, not a mean, or a
                // saturated blue reads as dark as mid grey and hatches like
                // a shadow.
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                guard luma < lightest else { continue }

                // DENSITY CARRIES THE TONE, which is the whole mechanism.
                //
                // The first version drew one line set at a fixed spacing and
                // varied only how dark the stroke was, with a second set
                // below one threshold. `darkerTakesMoreInk` failed on it
                // immediately: luma 200 and luma 140 inked exactly the same
                // number of pixels, because both sat above that threshold.
                // Shading drawn at constant density is a screen over the
                // figure, not hatching — the test was right and the pass was
                // wrong.
                //
                // So the tone chooses how many interleaved line sets are
                // active, at phases that subdivide the spacing: one set at
                // the lightest, four at the darkest. The phases are fixed
                // offsets rather than a per-pixel spacing, because a spacing
                // that varied pixel to pixel would break the lines into
                // noise instead of drawing them closer together.
                let t = max(0, min(1, (lightest - luma) / lightest))
                let sets = 1 + Int(t * 3.999)
                let phase = (x + y) % spacing
                var drew = false
                for k in 0..<sets where phase == (k * spacing) / 4 {
                    drew = true
                }
                // And the second direction below the cross threshold, run the
                // other way so the crossing reads as a crossing rather than
                // as a doubling of the first.
                if !drew, luma <= crossBelow {
                    let other = ((x - y) % spacing + spacing) % spacing
                    for k in 0..<sets where other == (k * spacing) / 4 {
                        drew = true
                    }
                }
                guard drew else { continue }

                // The stroke darkens with the tone as well, so a dark
                // region reads as dark even where the lines have not yet
                // closed up.
                let keep = 1 - (0.35 + 0.45 * t)
                colour[o] = UInt8(max(0, min(255, Float(colour[o]) * keep)))
                colour[o + 1] = UInt8(max(0, min(255,
                                                 Float(colour[o + 1]) * keep)))
                colour[o + 2] = UInt8(max(0, min(255,
                                                 Float(colour[o + 2]) * keep)))
                inked += 1
            }
        }
        return inked
    }
}
