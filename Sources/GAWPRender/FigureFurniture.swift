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
                            asked: Double? = nil,
                            ground: Colour) {
        guard pixels.count >= width * height * 4 else { return }
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = FigureFurniture.bitmap(raw, width, height) else {
                return
            }
            draw(in: ctx, width: CGFloat(width), height: CGFloat(height),
                 scale: CGFloat(dpi) / 72,
                 pointsPerAngstrom: pointsPerAngstrom,
                 points: points, asked: asked, ground: ground)
        }
    }

    /// Where the bar goes, or why it does not.
    public enum Layout: Sendable, Equatable {
        /// `length` and `x` are in device units; `label` is what it says.
        case drawn(ångströms: Double, length: Double, x: Double, label: String)
        /// The bar asked for is longer than the room the page has.
        case tooLong(ångströms: Double, length: Double, room: Double)
        /// Shorter than four points: a tick, not a bar.
        case tooShort(ångströms: Double, length: Double)
        /// No camera to measure from.
        case noScale

        public var isDrawn: Bool {
            if case .drawn = self { return true }
            return false
        }

        /// The line a report prints. One sentence, for the CLI and the app.
        public func sentence(asked: Bool, unit: String) -> String {
            switch self {
            case .drawn(_, _, _, let label):
                return asked ? "\(label), as the script asks"
                             : "\(label) — the round length that fits"
            case .tooLong(let å, let length, let room):
                return "NOT DRAWN — \(Shell.scaleBarLabel(å)) is "
                    + "\(Int(length.rounded())) \(unit) at this zoom and "
                    + "the figure has room for \(Int(room.rounded())). "
                    + "Ask for a shorter one, or `show the scale bar` for "
                    + "the round length that fits"
            case .tooShort(let å, let length):
                return "NOT DRAWN — \(Shell.scaleBarLabel(å)) is "
                    + String(format: "%.1f", length) + " \(unit) at this "
                    + "zoom, which is a tick and not a bar. Ask for a "
                    + "longer one, or `show the scale bar` for the round "
                    + "length that fits"
            case .noScale:
                return "NOT DRAWN — there is no camera to measure from"
            }
        }
    }

    /// Decides the bar without drawing it, so a caller can SAY what
    /// happened. A bar that silently does not appear is the defect this
    /// file was written about; a bar that silently is not the length the
    /// script asked for would be the same defect with a number on it.
    ///
    /// The round length keeps the rule it has always had — under 45% of
    /// the width. A length the script STATED is drawn whenever it fits
    /// between the margins, because the script chose it.
    public static func layout(width: CGFloat, scale: CGFloat,
                              pointsPerAngstrom: Double,
                              points: Double = 7,
                              asked: Double? = nil) -> Layout {
        let bar = Shell.scaleBar(pointsPerAngstrom: pointsPerAngstrom,
                                 target: 96, asked: asked)
        guard bar.points > 0, bar.angstroms > 0 else { return .noScale }
        let barLength = CGFloat(bar.points) * scale
        let size = CGFloat(points) * scale
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let label = Shell.scaleBarLabel(bar.angstroms)
        let margin = size * 1.6
        let gap = size * 0.5
        let textWidth = measure(label, font: font)
        guard barLength > 4 * scale else {
            return .tooShort(ångströms: bar.angstroms,
                             length: Double(barLength))
        }
        let room = asked == nil
            ? width * 0.45
            : width - 2 * margin - gap - textWidth
        guard barLength < room else {
            return .tooLong(ångströms: bar.angstroms,
                            length: Double(barLength), room: Double(room))
        }
        let total = barLength + gap + textWidth
        return .drawn(ångströms: bar.angstroms, length: Double(barLength),
                      x: Double(width - total - margin), label: label)
    }

    /// The same bar, into any context.
    ///
    /// **SPLIT OUT BECAUSE THE PDF HAD NO SCALE BAR AT ALL.** This drawing
    /// was already `CGContext` work; the only thing tying it to a raster was
    /// the bitmap the caller wrapped around a pixel buffer. `VectorFigure`
    /// therefore wrote a figure with no dimension on it while the PNG of the
    /// same script carried one — §8's promise is specifically about the
    /// VECTOR file, so the format the promise names was the one without it.
    ///
    /// `scale` is the device units per typographic point: `dpi / 72` for a
    /// raster, and 1 for a PDF, whose user space IS points. Everything else
    /// is identical, including the y-up convention, which `CGContext` gives
    /// both.
    public static func draw(in ctx: CGContext,
                            width: CGFloat, height: CGFloat,
                            scale: CGFloat,
                            pointsPerAngstrom: Double,
                            points: Double = 7,
                            asked: Double? = nil,
                            ground: Colour) {
        draw(on: CoreGraphicsCanvas(ctx), width: width, height: height,
             scale: scale, pointsPerAngstrom: pointsPerAngstrom,
             points: points, asked: asked, ground: ground)
    }

    /// The same bar again, onto any `FigureCanvas` — which is how the SVG
    /// container draws it.
    ///
    /// **TASK 4b.6 CHANGED NOTHING ABOUT THE PLACEMENT**, and that is the
    /// point of the split: the margin, the gap and the bar's length are
    /// decided here, once, for every format. The two previous times a
    /// figure's furniture was written per format, the PDF put legend
    /// labels on top of their own swatches and then drew a one-column key
    /// beside the PNG's two — both recorded on `LegendRenderer.paint`.
    /// Internal, like `FigureCanvas` itself: the sink is a seam inside the
    /// renderer and not API, so the overload that takes one cannot be
    /// public either. `ReachabilityTests` named the type; the compiler
    /// named these two.
    static func draw(on canvas: FigureCanvas,
                            width: CGFloat, height: CGFloat,
                            scale: CGFloat,
                            pointsPerAngstrom: Double,
                            points: Double = 7,
                            asked: Double? = nil,
                            ground: Colour) {
        // ONE DECISION, in `layout`, so what is drawn and what a report
        // says was drawn cannot be two readings of the same numbers.
        guard case .drawn(_, let length, let left, let label) = layout(
            width: width, scale: scale,
            pointsPerAngstrom: pointsPerAngstrom,
            points: points, asked: asked) else { return }
        let barLength = CGFloat(length)
        let size = CGFloat(points) * scale
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let ink = FigureInk.grey(on: ground)
        let margin = size * 1.6
        let thickness = max(scale, scale * 1.6)
        let gap = size * 0.5
        let x = CGFloat(left)
        let y = margin
        canvas.fill(CGRect(x: x, y: y, width: barLength, height: thickness),
                    red: Double(ink), green: Double(ink), blue: Double(ink),
                    alpha: 1)
        canvas.text(label, at: CGPoint(x: x + barLength + gap,
                                       y: y - size * 0.3),
                    font: font, grey: Double(ink))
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

/// **The figure's title, in the exported file.**
///
/// `label the figure as Kinase with ATP` — Marc, 2026-12-30, on what the
/// documentation corpus should reach next: *"Title, scale bar, arrow"*.
/// One line, top centre, in the figure's own ink: a heading names the
/// picture and must not compete with it, so it is type and not a box.
///
/// **NOT WRAPPED AND NOT SHRUNK.** A title too wide for the figure is not
/// drawn, and the caller is handed the sentence that says so. Shrinking it
/// would put type under §8's legibility floor on the author's behalf, and
/// wrapping it would lay a second line over the molecule.
public enum TitleRenderer {

    /// The size a title is set at: two points over the furniture's 7, the
    /// way a panel heading sits over its key.
    public static let points = 9.0

    public enum Layout: Sendable, Equatable {
        /// The baseline's left end, in device units, y up.
        case drawn(x: Double, y: Double)
        case tooWide(width: Double, room: Double)
        case empty

        public var isDrawn: Bool {
            if case .drawn = self { return true }
            return false
        }

        /// The line a report prints about it.
        public func sentence(_ text: String, unit: String) -> String {
            switch self {
            case .drawn:
                return "“\(text)”, top centre"
            case .tooWide(let width, let room):
                return "NOT DRAWN — “\(text)” is "
                    + "\(Int(width.rounded())) \(unit) wide at "
                    + "\(Int(TitleRenderer.points)) pt and the figure has "
                    + "room for \(Int(room.rounded())). A title is one "
                    + "line: say a shorter one"
            case .empty:
                return "NOT DRAWN — there are no words in it"
            }
        }
    }

    static func font(_ scale: CGFloat) -> CTFont {
        CTFontCreateWithName("Helvetica-Bold" as CFString,
                             CGFloat(points) * scale, nil)
    }

    /// Decides the title without drawing it, so the caller can say what
    /// happened — the same split as `ScaleBarRenderer.layout`.
    public static func layout(_ text: String, width: CGFloat,
                              height: CGFloat, scale: CGFloat) -> Layout {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return .empty }
        let size = CGFloat(points) * scale
        let margin = size * 1.2
        let textWidth = ScaleBarRenderer.measure(words, font: font(scale))
        let room = width - 2 * margin
        guard textWidth <= room else {
            return .tooWide(width: Double(textWidth), room: Double(room))
        }
        return .drawn(x: Double((width - textWidth) / 2),
                      y: Double(height - margin - size))
    }

    /// Into a pixel buffer — the raster exporters.
    public static func draw(_ text: String, into pixels: inout [UInt8],
                            width: Int, height: Int, dpi: Int = 300,
                            ground: Colour) {
        guard pixels.count >= width * height * 4 else { return }
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = FigureFurniture.bitmap(raw, width, height) else {
                return
            }
            draw(text, on: CoreGraphicsCanvas(ctx), width: CGFloat(width),
                 height: CGFloat(height), scale: CGFloat(dpi) / 72,
                 ground: ground)
        }
    }

    /// Onto any canvas — which is how the PDF and the SVG draw it.
    static func draw(_ text: String, on canvas: FigureCanvas,
                     width: CGFloat, height: CGFloat, scale: CGFloat,
                     ground: Colour) {
        guard case .drawn(let x, let y) = layout(
            text, width: width, height: height, scale: scale) else { return }
        canvas.text(text.trimmingCharacters(in: .whitespacesAndNewlines),
                    at: CGPoint(x: x, y: y), font: font(scale),
                    grey: Double(FigureInk.grey(on: ground)))
    }
}

/// **Measurement lines, in the exported file.**
///
/// §6 makes a measurement a claim with its criteria attached. The app draws
/// the claim on the molecule — a dashed line between the two places, with
/// the number on it — and the exporter drew neither, so the figure a reader
/// is handed showed no sign that anything had been measured.
public enum MeasurementRenderer {

    /// **THE INTERACTION DASH COLOUR.** Marc, 2026-12-12: *"interactions
    /// will be shown with dashed yellow bonds (like PyMOL does)."*
    ///
    /// One constant, read by the exporter here and by the app's own
    /// overlay, so the file and the screen cannot differ about it — the
    /// divergence this renderer has been audited for twice.
    /// **THE PALETTE'S YELLOW, not an RGB triple typed here.** Every
    /// other colour in a GAWP figure comes through `Palette`, which is
    /// what makes colour-vision simulation and the light and dark grounds
    /// work at all; a literal would be the one mark on the page that
    /// those passes could not see.
    public static let dashTint = Palette.colour(hue: "yellow", step: .base)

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
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = FigureFurniture.bitmap(raw, width, height) else {
                return
            }
            draw(placed, in: ctx, width: CGFloat(width),
                 height: CGFloat(height), scale: CGFloat(dpi) / 72,
                 points: points, ground: ground)
        }
    }

    /// The same lines, into any context — see `ScaleBarRenderer.draw(in:)`
    /// for why this split exists and what `scale` means.
    public static func draw(_ placed: [MeasurementLines.Placed],
                            in ctx: CGContext,
                            width: CGFloat, height: CGFloat,
                            scale: CGFloat,
                            points: Double = 7,
                            ground: Colour) {
        draw(placed, on: CoreGraphicsCanvas(ctx), width: width,
             height: height, scale: scale, points: points, ground: ground)
    }

    /// The same lines onto any `FigureCanvas` — see
    /// `ScaleBarRenderer.draw(on:)`.
    static func draw(_ placed: [MeasurementLines.Placed],
                     on canvas: FigureCanvas,
                            width: CGFloat, height: CGFloat,
                            scale: CGFloat,
                            points: Double = 7,
                            ground: Colour) {
        guard !placed.isEmpty else { return }
        let size = CGFloat(points) * scale
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let ink = FigureInk.grey(on: ground)
        let dash = max(2 * scale, scale * 2.5)

        var segments: [(CGPoint, CGPoint)] = []
        for p in placed {
            // **THE PLACER'S Y IS SCREEN-DOWN AND A CONTEXT IS UP.** The app
            // draws into SwiftUI, whose y grows downward; `CGContext` has y
            // growing upward, for a bitmap and for a PDF page alike. A line
            // drawn without the flip is a line mirrored about the middle of
            // the figure, which looks plausible and connects the wrong atoms.
            let a = CGPoint(x: CGFloat(p.ax) * width,
                            y: CGFloat(1 - p.ay) * height)
            let b = CGPoint(x: CGFloat(p.bx) * width,
                            y: CGFloat(1 - p.by) * height)
            segments.append((a, b))
        }
        // **PyMOL'S YELLOW, which Marc named by that example.** The
        // number beside it stays in the figure's ink: a coloured dash is
        // read as part of the molecule and a coloured numeral is read as
        // a label that has gone wrong.
        canvas.dashed(segments, width: Double(scale), dash: Double(dash),
                      grey: Double(ink), tint: MeasurementRenderer.dashTint)
        // The numbers after the lines, so a value is never under a rule.
        for p in placed {
            let mid = CGPoint(
                x: (CGFloat(p.ax) + CGFloat(p.bx)) / 2 * width,
                y: (CGFloat(1 - p.ay) + CGFloat(1 - p.by)) / 2 * height
                    + size * 0.3)
            let w = ScaleBarRenderer.measure(p.text, font: font)
            canvas.text(p.text, at: CGPoint(x: mid.x - w / 2, y: mid.y),
                        font: font, grey: Double(ink))
        }
    }
}

enum FigureFurniture {
    /// A context over a pixel buffer, in one place rather than two.
    static func bitmap(_ raw: UnsafeMutableRawBufferPointer,
                       _ width: Int, _ height: Int) -> CGContext? {
        guard let base = raw.baseAddress,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        return CGContext(
            data: base, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue)
    }
}
