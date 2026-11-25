// FigureFurniture.swift — the scale bar and the measurement lines, in the file.
//
// **"WHAT YOU COMPOSE IS WHAT EXPORTS", EXCEPT IT WAS NOT.**
//
// `STYLE.md` §7 makes that promise and `§8` says in as many words that
// "labels and measurement lines export as true vectors". The labels did. The
// measurement lines and the scale bar were drawn by SwiftUI over the Metal
// view and by nothing at all on the way out, so a figure exported from a
// session that had measured something carried the molecule and not the
// measurement — and a figure that stated a distance on screen stated none in
// the file anyone would publish.
//
// Found by Fable's audit of 2026-11-25 and then by reading for it:
// `MeasurementLines` appears in `GAWPApp.swift` and in its own tests, and
// nowhere in the exporter; `Shell.scaleBar` appears in `GAWPStyle` and in the
// app view, and nowhere in `GAWPRender`. I had closed INTERFACE.md's open
// item 8 that morning with "measurements are drawn on the figure". They were
// drawn in the VIEWPORT. That is the distinction this file exists to erase.
//
// **AND THEY TAKE THE FIGURE'S INK, NOT THE APP'S.** Marc's seventh ruling
// of the same day. The five things that belong to the figure were all
// drawn in `Theme` colours, so an app in dark mode put a dark legend box and
// dark measurement text onto a white figure. §7 is explicit that the ground
// belongs to the figure and not to the app; the ink has to follow it.
import Foundation
import CoreGraphics
import CoreText
import GAWPStyle

/// Where a figure's own furniture takes its ink from.
///
/// One rule, in one place: **the figure's ground decides**. A light ground
/// gets dark ink and a dark ground gets light ink, whatever the app's theme
/// is doing — which is the whole of §7's distinction between the figure and
/// the chrome around it, applied to the only things that straddle it.
public enum FigureInk {

    /// Ink for a figure on this ground, as a grey in 0…1.
    ///
    /// A grey rather than a colour because every one of these marks is
    /// type or a rule: a scale bar, a dashed line, a number. Colour on them
    /// would compete with the molecule, which is the thing being coloured.
    public static func grey(on ground: Colour) -> CGFloat {
        ground.measuredLightness < 0.5 ? 0.92 : 0.12
    }

    /// Whether this ground counts as dark, for the renderers that take a
    /// `dark:` flag rather than a grey.
    ///
    /// Here rather than at each call site because it was
    /// `figure.background != "white"` in three places, which stopped being
    /// right the moment the language could say `colour the background in
    /// light grey` — a light grey is not white and is not dark either.
    public static func isDark(_ ground: Colour) -> Bool {
        ground.measuredLightness < 0.5
    }
}

/// **The scale bar, in the exported file.**
///
/// §2 asks for one and the app has drawn one since the fixed `10 Å` was
/// removed. The exporter never did, so every published figure GAWP has made
/// states no dimension at all — which is the failure the fixed bar was
/// criticised for, in a stronger form: not a wrong scale, no scale.
public enum ScaleBarRenderer {

    /// Draws it bottom-right, which is where §2 puts it and where the app
    /// draws it, so the file matches the screen.
    ///
    /// `pointsPerAngstrom` comes from the same `Camera` the figure was
    /// rendered with, so the bar measures the figure rather than an
    /// assumption about it.
    public static func draw(into pixels: inout [UInt8],
                            width: Int, height: Int,
                            pointsPerAngstrom: Double,
                            points: Double = 7,
                            dpi: Int = 300,
                            ground: Colour) {
        guard pixels.count >= width * height * 4 else { return }
        // **THE BAR IS MEASURED IN THE FIGURE'S OWN PIXELS.** The app's
        // `pointsPerAngstrom` is in screen points; here a "point" is the
        // export's, so the ångström figure is converted once and the bar's
        // length comes back in pixels.
        let pxPerPoint = CGFloat(dpi) / 72
        let bar = Shell.scaleBar(pointsPerAngstrom: pointsPerAngstrom,
                                 target: 96)
        guard bar.points > 0, bar.angstroms > 0 else { return }
        let barPx = CGFloat(bar.points) * pxPerPoint
        guard barPx > 4, barPx < CGFloat(width) * 0.45 else { return }

        let size = CGFloat(points) * pxPerPoint
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let label = Shell.scaleBarLabel(bar.angstroms)
        let ink = FigureInk.grey(on: ground)
        let margin = size * 1.6
        let thickness = max(1, pxPerPoint * 1.6)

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
            let textWidth = measure(label, font: font)
            let gap = size * 0.5
            let total = barPx + gap + textWidth
            let x = CGFloat(width) - total - margin
            let y = margin
            ctx.setFillColor(red: ink, green: ink, blue: ink, alpha: 1)
            ctx.fill(CGRect(x: x, y: y, width: barPx, height: thickness))
            draw(label, in: ctx, at: CGPoint(x: x + barPx + gap,
                                             y: y - size * 0.3),
                 font: font, ink: ink)
        }
    }

    static func measure(_ s: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    static func draw(_ s: String, in ctx: CGContext, at p: CGPoint,
                     font: CTFont, ink: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key:
                CGColor(gray: ink, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: s, attributes: attrs))
        ctx.textPosition = p
        CTLineDraw(line, ctx)
    }
}

/// **Measurement lines, in the exported file.**
///
/// §6 makes a measurement a claim with its criteria attached. The app draws
/// the claim on the molecule — a dashed line between the two places, with
/// the number on it — and the exporter drew neither, so the figure a reader
/// is handed showed no sign that anything had been measured.
public enum MeasurementRenderer {

    /// Draws every placed line. Placement is `MeasurementLines.place`, the
    /// same projection the app uses, so the file and the screen agree about
    /// where a measurement is.
    public static func draw(_ placed: [MeasurementLines.Placed],
                            into pixels: inout [UInt8],
                            width: Int, height: Int,
                            points: Double = 7,
                            dpi: Int = 300,
                            ground: Colour) {
        guard !placed.isEmpty, pixels.count >= width * height * 4 else { return }
        let pxPerPoint = CGFloat(dpi) / 72
        let size = CGFloat(points) * pxPerPoint
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let ink = FigureInk.grey(on: ground)
        let dash = max(2, pxPerPoint * 2.5)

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
            ctx.setStrokeColor(red: ink, green: ink, blue: ink, alpha: 1)
            ctx.setLineWidth(max(1, pxPerPoint))
            ctx.setLineDash(phase: 0, lengths: [dash, dash])
            for p in placed {
                // **THE PLACER'S Y IS SCREEN-DOWN AND A BITMAP IS UP.** The
                // app draws into SwiftUI, whose y grows downward;
                // `CGContext` over a pixel buffer has y growing upward. A
                // line drawn without the flip is a line mirrored about the
                // middle of the figure, which looks plausible and connects
                // the wrong atoms.
                let a = CGPoint(x: CGFloat(p.ax) * CGFloat(width),
                                y: CGFloat(1 - p.ay) * CGFloat(height))
                let b = CGPoint(x: CGFloat(p.bx) * CGFloat(width),
                                y: CGFloat(1 - p.by) * CGFloat(height))
                ctx.move(to: a)
                ctx.addLine(to: b)
            }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            // The numbers after the lines, so a value is never under a rule.
            for p in placed {
                let mid = CGPoint(
                    x: (CGFloat(p.ax) + CGFloat(p.bx)) / 2 * CGFloat(width),
                    y: (CGFloat(1 - p.ay) + CGFloat(1 - p.by)) / 2
                        * CGFloat(height) + size * 0.3)
                let w = ScaleBarRenderer.measure(p.text, font: font)
                ScaleBarRenderer.draw(
                    p.text, in: ctx,
                    at: CGPoint(x: mid.x - w / 2, y: mid.y),
                    font: font, ink: ink)
            }
        }
    }
}
