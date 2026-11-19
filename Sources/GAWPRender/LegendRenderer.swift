// Drawing the legend §4 rule ② requires.
//
// > **② Always emit a legend.** PyMOL colours by B-factor and says nothing
// > about the scale. A property-coloured figure without a scale is
// > uninterpretable. GAWP auto-generates a placeable legend chip.
//
// `Legend` has existed since Phase 2 and `gawp-cli ramps` prints one as text.
// **Nothing ever drew one into a figure.** So every property-coloured figure
// this project has produced — B-factor, chain, element, charge — went out with
// no scale, which is the exact PyMOL behaviour §4 cites as the thing to fix.
//
// Composited on the CPU after the render, because the alternative is a text
// pipeline on the GPU for something drawn once per figure.

import CoreGraphics
import CoreText
import Foundation
import GAWPStyle

public enum LegendRenderer {

    /// Where the chip sits. §4 calls it "placeable", and the default is the
    /// corner that is empty in most molecular figures — a molecule is framed
    /// centrally and its corners are background.
    public enum Placement: Sendable {
        case bottomLeft, bottomRight, topLeft, topRight
    }

    /// Draws `legend` into an RGBA buffer, in place.
    ///
    /// Takes the pixels rather than returning a new image so the caller's
    /// byte order and DPI metadata survive untouched — the PNG writer already
    /// knows both, and a second opinion about either is how a red ligand once
    /// came out blue.
    public static func draw(_ legend: Legend, into pixels: inout [UInt8],
                            width: Int, height: Int,
                            placement: Placement = .bottomLeft,
                            scale: CGFloat = 1,
                            dark: Bool = false) {
        guard !legend.entries.isEmpty,
              pixels.count >= width * height * 4 else { return }

        let swatch = 14 * scale
        let gap = 6 * scale
        let font = CTFontCreateWithName("Helvetica" as CFString,
                                        11 * scale, nil)
        let titleFont = CTFontCreateWithName("Helvetica-Bold" as CFString,
                                             11 * scale, nil)
        let ink = dark ? CGFloat(0.92) : CGFloat(0.12)

        // Measure first: a chip that overruns the figure is worse than none,
        // because it covers the molecule it is explaining.
        var textWidth: CGFloat = 0
        for entry in legend.entries {
            textWidth = max(textWidth, measure(entry.label, font: font))
        }
        textWidth = max(textWidth, measure(legend.title, font: titleFont))
        let rowHeight = max(swatch, 13 * scale) + gap * 0.5
        let chipWidth = gap * 2 + swatch + gap + textWidth
        let chipHeight = gap * 2 + rowHeight * CGFloat(legend.entries.count + 1)
        guard chipWidth < CGFloat(width) * 0.5,
              chipHeight < CGFloat(height) * 0.8 else { return }

        let margin = 12 * scale
        let x: CGFloat
        let y: CGFloat
        switch placement {
        case .bottomLeft:  x = margin; y = margin
        case .bottomRight: x = CGFloat(width) - chipWidth - margin; y = margin
        case .topLeft:     x = margin; y = CGFloat(height) - chipHeight - margin
        case .topRight:
            x = CGFloat(width) - chipWidth - margin
            y = CGFloat(height) - chipHeight - margin
        }

        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: base, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space,
                    // The frame is BGRA, which is what the renderer produces
                    // and what the PNG writer expects. Declaring it here
                    // rather than converting keeps one opinion about byte
                    // order in the whole pipeline.
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return }

            // A backing panel, so the legend is readable over the molecule as
            // well as over the ground. Semi-opaque rather than solid: §7 gives
            // the figure its background and a solid block would punch a hole
            // in it.
            ctx.setFillColor(red: dark ? 0.08 : 1, green: dark ? 0.08 : 1,
                             blue: dark ? 0.08 : 1, alpha: 0.82)
            ctx.fill(CGRect(x: x, y: y, width: chipWidth, height: chipHeight))

            var row = y + chipHeight - gap - rowHeight
            drawText(legend.title, in: ctx, at: CGPoint(x: x + gap, y: row),
                     font: titleFont, grey: ink)
            row -= rowHeight

            for entry in legend.entries {
                ctx.setFillColor(red: CGFloat(entry.colour.r),
                                 green: CGFloat(entry.colour.g),
                                 blue: CGFloat(entry.colour.b), alpha: 1)
                ctx.fill(CGRect(x: x + gap, y: row + (rowHeight - swatch) / 2,
                                width: swatch, height: swatch))
                drawText(entry.label, in: ctx,
                         at: CGPoint(x: x + gap + swatch + gap, y: row),
                         font: font, grey: ink)
                row -= rowHeight
            }
        }
    }

    private static func measure(_ s: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func drawText(_ s: String, in ctx: CGContext,
                                 at point: CGPoint, font: CTFont,
                                 grey: CGFloat) {
        let colour = CGColor(red: grey, green: grey, blue: grey, alpha: 1)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: s,
            attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: colour,
            ]))
        ctx.textPosition = CGPoint(x: point.x, y: point.y + 3)
        CTLineDraw(line, ctx)
    }
}
