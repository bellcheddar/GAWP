// FigureCanvas.swift — the figure's furniture, drawn once for two formats.
//
// TASK 4b.6. The scale bar, the measurement lines and the legend were
// `CGContext` drawing, and `CGContext` can write a bitmap or a PDF and
// nothing else. SVG is the format §14 names that nothing wrote.
//
// **THE OBVIOUS WAY TO WRITE AN SVG IS THE DEFECT THIS PROJECT KEEPS
// HAVING.** A second serialiser emitting its own rects and its own text
// would be a second copy of the layout — and the comments on
// `LegendRenderer.paint` and `LegendRenderer.layout` record what happened
// the last two times a figure's furniture was written twice: the PDF put
// labels on top of their own swatches, and then drew a one-column key
// beside the PNG's two columns, from the same figure and the same button.
//
// So the painters now draw into a SINK, of which `CGContext` is one. Every
// placement decision stays where it was, in one copy; the only thing that
// differs per format is how a rect, a dashed line and a run of text are
// spelled.
//
// **WHAT A SINK DELIBERATELY CANNOT DO.** There is no path-with-curves
// primitive and no image primitive here, because the furniture needs
// neither: it is rules, swatches and type. The cartoon's facets and the
// raster layer are written by `VectorExport` itself, per format, since a
// PDF embeds an image and an SVG references one.
import Foundation
import CoreGraphics
import CoreText
import GAWPStyle

/// Where a figure's furniture is drawn.
///
/// Y IS UP, in both implementations, because that is `CGContext`'s
/// convention and the painters were written against it. `SVGCanvas` does
/// the flip at the edge rather than asking every caller to remember which
/// format it is talking to — a flip done per call site is the mirrored
/// measurement line `MeasurementRenderer` already has a comment about.
// **INTERNAL, AND THE TEST THAT SAID SO IS WORTH MORE THAN THE
// KEYWORD.** These three were written `public` out of habit and
// `ReachabilityTests` — "a type is not a feature" — named all three on the
// next full run: a public type no other module mentions is either dead or
// a feature nothing can reach. This one is neither; it is a SEAM inside
// the renderer, which is exactly a type that should not be public. The
// alternative reading, that the seam ought to be API, is false: a caller
// outside `GAWPRender` with its own canvas could draw furniture GAWP never
// laid out, and the whole point of 4b.6 was that the furniture is laid out
// once.
protocol FigureCanvas: AnyObject {

    /// A filled rectangle: the legend's panel and swatches, the scale bar.
    func fill(_ rect: CGRect, red: Double, green: Double, blue: Double,
              alpha: Double)

    /// Dashed segments in one go, which is how the measurement lines are
    /// drawn: `CGContext` sets the dash once and strokes a single path.
    /// **A TINT, because Marc asked for PyMOL's yellow.**
    ///
    /// 2026-12-12: *"interactions will be shown with dashed yellow bonds
    /// (like PyMOL does) with distances displayed next to the bond."*
    /// `FigureInk`'s own note says furniture is grey so colour cannot
    /// compete with the molecule, and that holds for a scale bar or a
    /// rule — but an interaction dash is a claim ABOUT the molecule, and
    /// yellow is the convention every crystallographer reads it by.
    /// `nil` keeps the grey, so the scale bar and the rules are untouched.
    func dashed(_ segments: [(CGPoint, CGPoint)], width: Double,
                dash: Double, grey: Double, tint: Colour?)

    /// A run of text at its BASELINE, in the given font.
    ///
    /// The font is a `CTFont` rather than a name and a size because the
    /// layout was measured with one: `LegendRenderer.measurement` sizes the
    /// chip from `CTLineGetTypographicBounds`, so a backend that renders
    /// the string in a different face would be laid out for a face it is
    /// not using.
    func text(_ s: String, at baseline: CGPoint, font: CTFont, grey: Double)
}

/// The `CGContext` sink: a bitmap or a PDF page, unchanged.
final class CoreGraphicsCanvas: FigureCanvas {
    let ctx: CGContext

    public init(_ ctx: CGContext) { self.ctx = ctx }

    func fill(_ rect: CGRect, red: Double, green: Double,
                     blue: Double, alpha: Double) {
        ctx.setFillColor(red: CGFloat(red), green: CGFloat(green),
                         blue: CGFloat(blue), alpha: CGFloat(alpha))
        ctx.fill(rect)
    }

    func dashed(_ segments: [(CGPoint, CGPoint)], width: Double,
                       dash: Double, grey: Double, tint: Colour?) {
        guard !segments.isEmpty else { return }
        ctx.saveGState()
        ctx.setStrokeColor(
            red: CGFloat(tint?.r ?? Float(grey)),
            green: CGFloat(tint?.g ?? Float(grey)),
            blue: CGFloat(tint?.b ?? Float(grey)), alpha: 1)
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineDash(phase: 0, lengths: [CGFloat(dash), CGFloat(dash)])
        for (a, b) in segments {
            ctx.move(to: a)
            ctx.addLine(to: b)
        }
        ctx.strokePath()
        // RESTORED RATHER THAN RESET. The old code set the dash back to
        // `[]` by hand, which is right until a caller had set one of its
        // own — and the legend is painted after the measurements into the
        // same context.
        ctx.restoreGState()
    }

    func text(_ s: String, at baseline: CGPoint, font: CTFont,
                     grey: Double) {
        let attrs: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key:
                CGColor(gray: CGFloat(grey), alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: s, attributes: attrs))
        ctx.textPosition = baseline
        CTLineDraw(line, ctx)
    }
}

/// The SVG sink: the same drawing, as elements.
///
/// **TEXT IS `<text>`, NOT OUTLINES.** §8's promise is that "labels and
/// measurement lines export as true vectors", and either form satisfies
/// that literally. A `<text>` element is editable in Illustrator and
/// searchable in a PDF made from the SVG, which is what a figure in review
/// is actually asked for — a journal that wants a label changed wants to
/// change the label.
///
/// The cost is stated rather than hidden: the glyph advances come from the
/// reader's Helvetica, and the POSITIONS here were measured with CoreText's.
/// Every string is positioned absolutely, so the error cannot accumulate
/// across the figure; it can only make one label a fraction of a point
/// wider than the box measured for it. A legend whose chip is sized from
/// the same measurement is the reason that matters at all, and
/// `LegendRenderer.measurement` leaves a gap of half the type size.
final class SVGCanvas: FigureCanvas {
    /// The page height in user units, for the y-flip.
    let height: Double
    private(set) var elements: [String] = []

    public init(height: Double) { self.height = height }

    /// Everything drawn so far, innermost first, ready to be wrapped in an
    /// `<svg>` element by the writer that knows the page.
    var body: String { elements.joined(separator: "\n") }

    func fill(_ rect: CGRect, red: Double, green: Double,
                     blue: Double, alpha: Double) {
        // A rect with no area is not a drawing instruction, and an SVG full
        // of zero-width rects is noise in a file people open in an editor.
        guard rect.width > 0, rect.height > 0 else { return }
        let opacity = alpha >= 1 ? "" : " fill-opacity=\"\(f(alpha))\""
        elements.append(
            "<rect x=\"\(f(Double(rect.minX)))\" "
            + "y=\"\(f(height - Double(rect.maxY)))\" "
            + "width=\"\(f(Double(rect.width)))\" "
            + "height=\"\(f(Double(rect.height)))\" "
            + "fill=\"\(SVGCanvas.hex(red, green, blue))\"\(opacity)/>")
    }

    func dashed(_ segments: [(CGPoint, CGPoint)], width: Double,
                       dash: Double, grey: Double, tint: Colour?) {
        guard !segments.isEmpty else { return }
        let stroke = tint.map {
            SVGCanvas.hex(Double($0.r), Double($0.g), Double($0.b))
        } ?? SVGCanvas.hex(grey, grey, grey)
        let path = segments.map { a, b in
            "M \(f(Double(a.x))) \(f(height - Double(a.y))) "
            + "L \(f(Double(b.x))) \(f(height - Double(b.y)))"
        }.joined(separator: " ")
        elements.append(
            "<path d=\"\(path)\" fill=\"none\" "
            + "stroke=\"\(stroke)\" "
            + "stroke-width=\"\(f(width))\" "
            + "stroke-dasharray=\"\(f(dash)) \(f(dash))\"/>")
    }

    func text(_ s: String, at baseline: CGPoint, font: CTFont,
                     grey: Double) {
        guard !s.isEmpty else { return }
        let family = CTFontCopyFamilyName(font) as String
        let postScript = CTFontCopyPostScriptName(font) as String
        // **THE WEIGHT COMES FROM THE FACE THE LAYOUT MEASURED.** The
        // legend's title is measured in Helvetica-Bold and a `<text>` in
        // the regular face at the same size is narrower than the chip that
        // was sized for it — not wrong in a way anyone would see, and
        // wrong in the direction that puts a title beside its own box.
        let weight = postScript.lowercased().contains("bold")
            ? " font-weight=\"bold\"" : ""
        elements.append(
            "<text x=\"\(f(Double(baseline.x)))\" "
            + "y=\"\(f(height - Double(baseline.y)))\" "
            + "font-family=\"\(SVGCanvas.escape(family))\" "
            + "font-size=\"\(f(Double(CTFontGetSize(font))))\""
            + "\(weight) "
            + "fill=\"\(SVGCanvas.hex(grey, grey, grey))\" "
            // `xml:space="preserve"`, because a label can legitimately
            // carry a space that matters -- `10 Å` is one string and an
            // SVG renderer is entitled to collapse whitespace without it.
            + "xml:space=\"preserve\">\(SVGCanvas.escape(s))</text>")
    }

    /// Four decimal places: enough that a 300 dpi raster of the SVG cannot
    /// see the rounding, short enough that the file stays readable.
    private func f(_ v: Double) -> String {
        var s = String(format: "%.4f", v)
        while s.contains("."), s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }

    static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func c(_ v: Double) -> Int {
            Int((max(0, min(1, v)) * 255).rounded())
        }
        return String(format: "#%02x%02x%02x", c(r), c(g), c(b))
    }

    /// XML escaping, on every string that reaches the file.
    ///
    /// Not a nicety: a ligand code is safe and a label is not. `colour the
    /// residues < 4 Å of the ligand` is a legal GAWP phrase, it can be a
    /// label, and an unescaped `<` makes the whole figure an unparseable
    /// file rather than a figure with one odd label.
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }
}
