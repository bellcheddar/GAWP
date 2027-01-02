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
        /// Drawn as an arrow whose tip is at `at`, not as `text`.
        public let arrow: Bool
        /// A dot centred on `at`, as wide as the type is tall.
        public let marker: Bool

        public init(text: String, at: CGPoint, arrow: Bool = false,
                    marker: Bool = false) {
            self.text = text
            self.at = at
            self.arrow = arrow
            self.marker = marker
        }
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
                             width: Int, height: Int,
                             arrow: Bool = false,
                             marker: Bool = false) -> Placed? {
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
                        y: CGFloat((ndc.y * 0.5 + 0.5)) * CGFloat(height)),
            arrow: arrow, marker: marker)
    }

    /// The outline of an arrow pointing at `tip`, for type of this size.
    ///
    /// **FROM ABOVE, UNLESS THERE IS NO ABOVE.** A label sits over what it
    /// names, so an arrow comes down onto it from the same side; within
    /// its own length of the top edge it comes up from below instead,
    /// because an arrow whose tail is off the page is a triangle.
    ///
    /// It stops short of the anchor by half the type size: the tip points
    /// AT the atoms and does not cover them. 3.2 em long, which at 7 pt is
    /// a 22 pt arrow — the smallest that still reads as one when a
    /// single-column figure is printed.
    public static func arrowPath(tip: CGPoint, size: CGFloat,
                                 height: CGFloat) -> CGPath {
        let length = size * 3.2
        let gap = size * 0.5
        let fromAbove = tip.y + gap + length < height - size
        let sign: CGFloat = fromAbove ? 1 : -1
        let point = CGPoint(x: tip.x, y: tip.y + sign * gap)
        let headLength = size * 1.1
        let headHalf = size * 0.55
        let shaftHalf = size * 0.16
        let neck = point.y + sign * headLength
        let tail = point.y + sign * length
        let path = CGMutablePath()
        path.move(to: point)
        path.addLine(to: CGPoint(x: point.x - headHalf, y: neck))
        path.addLine(to: CGPoint(x: point.x - shaftHalf, y: neck))
        path.addLine(to: CGPoint(x: point.x - shaftHalf, y: tail))
        path.addLine(to: CGPoint(x: point.x + shaftHalf, y: tail))
        path.addLine(to: CGPoint(x: point.x + shaftHalf, y: neck))
        path.addLine(to: CGPoint(x: point.x + headHalf, y: neck))
        path.closeSubpath()
        return path
    }

    /// Draws placed labels into an RGBA pixel buffer.
    ///
    /// Sized in POINTS like the legend, converted through dpi — §8's floor is
    /// 5 pt at final size, and a label measured in pixels would pass the
    /// check at one dpi and fail at another.
    public static func draw(_ labels: [Placed], into pixels: inout [UInt8],
                            width: Int, height: Int,
                            points: Double = 7, dpi: Int = 300,
                            dark: Bool = false,
                            /// The ink a script asked for, sRGB in
                            /// [0, 1]. Nil is the usual near-black, or
                            /// near-white on a dark ground. The halo is
                            /// not the script's: it is what keeps any ink
                            /// readable over the model.
                            colour: (r: Float, g: Float, b: Float)? = nil) {
        guard !labels.isEmpty, pixels.count >= width * height * 4 else {
            return
        }
        let pxPerPoint = CGFloat(dpi) / 72
        let size = CGFloat(points) * pxPerPoint
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let grey = dark ? CGFloat(0.95) : CGFloat(0.08)
        let halo = dark ? CGFloat(0.05) : CGFloat(1.0)
        let ink = colour.map {
            CGColor(srgbRed: CGFloat($0.r), green: CGFloat($0.g),
                    blue: CGFloat($0.b), alpha: 1)
        } ?? CGColor(gray: grey, alpha: 1)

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
                // **A MARKER IS A DISC ON THE PLACE**, the type's height
                // across and ringed in the halo, so it reads on the
                // molecule and off it. 2027-01-02.
                if label.marker {
                    let r = size * 0.5
                    let box = CGRect(x: label.at.x - r, y: label.at.y - r,
                                     width: 2 * r, height: 2 * r)
                    ctx.saveGState()
                    ctx.setFillColor(ink)
                    ctx.fillEllipse(in: box)
                    ctx.setLineWidth(max(size * 0.14, 1))
                    ctx.setStrokeColor(CGColor(gray: halo, alpha: 1))
                    ctx.strokeEllipse(in: box)
                    ctx.restoreGState()
                    continue
                }
                // **AN ARROW IS A PATH, with the label's own halo.** Filled
                // in the ink and stroked in the halo first, so it reads
                // over a dark helix and over a white ground alike — the
                // reason the type has one.
                if label.arrow {
                    let path = arrowPath(tip: label.at, size: size,
                                         height: CGFloat(height))
                    ctx.saveGState()
                    ctx.setLineJoin(.round)
                    ctx.setLineWidth(size * 0.36)
                    ctx.setStrokeColor(CGColor(gray: halo, alpha: 1))
                    ctx.addPath(path)
                    ctx.strokePath()
                    ctx.setFillColor(ink)
                    ctx.addPath(path)
                    ctx.fillPath()
                    ctx.restoreGState()
                    continue
                }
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
                            ink,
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
