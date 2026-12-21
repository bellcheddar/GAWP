// LabelRenderer.swift — `label the ligand`, which drew nothing.
//
// The verb has parsed since Phase 1. `ExportContent.label` declares labels a
// VECTOR layer. §8's minimum-legible-type check exists *for labels* and runs
// on every export. And nothing ever drew one: a script could say
// `label the ligand`, pass the 5 pt check, and produce a figure with no text
// on it at all.
//
// Found by rendering a script with and without the line and comparing pixels.
//
// PLACED AT THE SELECTION'S CENTROID, PROJECTED. A label floating at a fixed
// corner would not say which thing it names, and a figure with three labels
// would be a guessing game. Projecting the centroid puts it on the thing.
import Foundation
import CoreGraphics
import CoreText
import AppKit
import simd
import GAWPStyle

public enum LabelRenderer {

    public struct Placed: Sendable {
        public let text: String
        /// Screen position, in pixels, origin at the bottom left.
        public let at: CGPoint
        // **`depth` WAS REMOVED HERE — 2026-12-20, on Marc's ruling.**
        //
        // Its comment said a caller wanting to hide occluded labels would
        // need it. No caller ever wanted to: it was set on every label this
        // placer produced and **read by no code in `Sources/`**. A field is
        // not a feature.
        //
        // It was also the wrong number. It held `clip.w`, and under the
        // orthographic projection every GAWP figure uses `clip.w` is
        // identically 1 — so a caller that did start reading it would have
        // learnt nothing about distance from any label. If labels should one
        // day sort or fade by depth, the quantity to hold is `ndc.z`, which
        // is already computed three lines below and is what
        // `ViewportLabels.placeAnnotations` uses.
    }

    /// Projects a label's anchor to screen space.
    public static func place(_ text: String, at centroid: SIMD3<Float>,
                             viewProjection: simd_float4x4,
                             width: Int, height: Int) -> Placed? {
        let clip = viewProjection * SIMD4<Float>(centroid, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
        // Off-screen labels are dropped rather than clamped to the edge: a
        // label pinned to the border points at nothing, and a reader cannot
        // tell it from one that belongs there.
        guard ndc.x >= -1, ndc.x <= 1, ndc.y >= -1, ndc.y <= 1 else {
            return nil
        }
        return Placed(
            text: text,
            at: CGPoint(x: CGFloat((ndc.x * 0.5 + 0.5)) * CGFloat(width),
                        y: CGFloat((ndc.y * 0.5 + 0.5)) * CGFloat(height)))
    }

    /// Draws placed labels into an RGBA pixel buffer.
    ///
    /// Sized in POINTS like the legend, converted through dpi — §8's floor is
    /// 5 pt at final size, and a label measured in pixels would pass the
    /// check at one dpi and fail at another.
    public static func draw(_ labels: [Placed], into pixels: inout [UInt8],
                            width: Int, height: Int,
                            points: Double = 7, dpi: Int = 300,
                            dark: Bool = false) {
        guard !labels.isEmpty, pixels.count >= width * height * 4 else {
            return
        }
        let pxPerPoint = CGFloat(dpi) / 72
        let size = CGFloat(points) * pxPerPoint
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let ink = dark ? CGFloat(0.95) : CGFloat(0.08)
        let halo = dark ? CGFloat(0.05) : CGFloat(1.0)

        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: base, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return }

            for label in labels {
                // A HALO, NOT A BOX. A filled background would hide the atoms
                // the label is pointing at, and over a cartoon that is the
                // part a reader is looking at. Drawn as an outline behind the
                // glyphs, which is what every molecular viewer does and what
                // survives being printed.
                let attributed = NSAttributedString(
                    string: label.text,
                    attributes: [
                        kCTFontAttributeName as NSAttributedString.Key: font,
                        // NEGATIVE, and this is the whole bug.
                        //
                        // CoreText reads a POSITIVE stroke width as "stroke
                        // only, no fill". The first version used +6 and drew
                        // the white halo with nothing inside it — a label
                        // that was white-on-white and effectively invisible,
                        // from code whose `ink` was correctly near-black.
                        //
                        // Negative means fill AND stroke, which is what a
                        // haloed label is.
                        kCTStrokeWidthAttributeName as NSAttributedString.Key:
                            NSNumber(value: -6.0),
                        kCTStrokeColorAttributeName as NSAttributedString.Key:
                            CGColor(gray: halo, alpha: 1),
                        kCTForegroundColorAttributeName
                            as NSAttributedString.Key:
                            CGColor(gray: ink, alpha: 1),
                    ])
                let line = CTLineCreateWithAttributedString(attributed)
                // Centred on the anchor horizontally, lifted clear of it
                // vertically, so the text sits above what it names rather
                // than on top of it.
                let bounds = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.textPosition = CGPoint(x: label.at.x - CGFloat(bounds) / 2,
                                           y: label.at.y + size * 0.6)
                CTLineDraw(line, ctx)
            }
        }
    }
}
