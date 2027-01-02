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
    /// Sized in POINTS, not pixels.
    ///
    /// The first version took a pixel size scaled by `dpi / 150`, which at
    /// 300 dpi happened to land at **5.28 pt** against §8's 5 pt minimum —
    /// legible by accident, and illegible at any preset that scaled
    /// differently. §8's whole argument is that a 4 pt label is wasted work
    /// discovered too late, so the legend states its size in the unit the
    /// policy is written in and converts once.
    ///
    /// 7 pt is the default: comfortably above the floor, and the size a
    /// journal's own figure captions sit at.
    public static func draw(_ legend: Legend, into pixels: inout [UInt8],
                            width: Int, height: Int,
                            placement: Placement = .bottomLeft,
                            points: Double = 7,
                            dpi: Int = 300,
                            dark: Bool = false) {
        guard !legend.entries.isEmpty,
              pixels.count >= width * height * 4 else { return }

        // ONE MEASUREMENT, shared with `layout` — see `measurement`.
        guard let m = measurement(legend, width: width, height: height,
                                  points: points, dpi: dpi) else { return }
        let size = CGFloat(points) * CGFloat(dpi) / 72
        let swatch = m.swatch, gap = m.gap
        let font = m.font, titleFont = m.titleFont
        let rowHeight = m.rowHeight
        let chipWidth = m.chipWidth, chipHeight = m.chipHeight
        let perColumn = m.perColumn, columnWidth = m.columnWidth
        let ink = dark ? CGFloat(0.92) : CGFloat(0.12)
        let margin = size * 1.1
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
            paint(legend, in: ctx, x: x, y: y, chipWidth: chipWidth,
                  chipHeight: chipHeight, gap: gap, rowHeight: rowHeight,
                  swatch: swatch, font: font, titleFont: titleFont,
                  ink: ink, dark: dark,
                  perColumn: perColumn, columnWidth: columnWidth)
        }
    }

    /// Draws the legend into ANY CGContext, at an already-computed layout.
    ///
    /// Split out so the vector exporter draws the same legend rather than a
    /// second one of its own. The first PDF legend invented its own spacing
    /// and **put the labels on top of their own swatches** — the raster
    /// legend had measured its text since the day it was written, and I had
    /// not looked.
    static func paint(_ legend: Legend, in ctx: CGContext,
                      x: CGFloat, y: CGFloat,
                      chipWidth: CGFloat, chipHeight: CGFloat,
                      gap: CGFloat, rowHeight: CGFloat, swatch: CGFloat,
                      font: CTFont, titleFont: CTFont,
                      ink: CGFloat, dark: Bool,
                      perColumn: Int = .max, columnWidth: CGFloat = 0) {
        paint(legend, on: CoreGraphicsCanvas(ctx), x: x, y: y,
              chipWidth: chipWidth, chipHeight: chipHeight, gap: gap,
              rowHeight: rowHeight, swatch: swatch, font: font,
              titleFont: titleFont, ink: ink, dark: dark,
              perColumn: perColumn, columnWidth: columnWidth)
    }

    /// The same legend onto any `FigureCanvas`, which is what lets the SVG
    /// container draw THIS legend rather than one of its own.
    /// Whether a swatch of this colour can be told from the panel it
    /// sits on: every channel within a tenth of it.
    static func vanishes(_ c: Colour, onPanel panel: Double) -> Bool {
        abs(Double(c.r) - panel) < 0.1 && abs(Double(c.g) - panel) < 0.1
            && abs(Double(c.b) - panel) < 0.1
    }

    static func paint(_ legend: Legend, on canvas: FigureCanvas,
                      x: CGFloat, y: CGFloat,
                      chipWidth: CGFloat, chipHeight: CGFloat,
                      gap: CGFloat, rowHeight: CGFloat, swatch: CGFloat,
                      font: CTFont, titleFont: CTFont,
                      ink: CGFloat, dark: Bool,
                      /// How many rows before the key starts a new column,
                      /// and how wide one column is. Defaulted so the
                      /// vector exporter's existing call still reads as one
                      /// column until it passes its own.
                      perColumn: Int = .max, columnWidth: CGFloat = 0) {
        do {
            // A backing panel, so the legend is readable over the molecule as
            // well as over the ground. Semi-opaque rather than solid: §7 gives
            // the figure its background and a solid block would punch a hole
            // in it.
            let panel = dark ? 0.08 : 1.0
            canvas.fill(CGRect(x: x, y: y, width: chipWidth,
                               height: chipHeight),
                        red: panel, green: panel, blue: panel, alpha: 0.82)

            var row = y + chipHeight - gap - rowHeight
            drawText(legend.title, on: canvas,
                     at: CGPoint(x: x + gap, y: row),
                     font: titleFont, grey: ink)
            row -= rowHeight

            let top = row
            let step = columnWidth > 0 ? columnWidth + gap : 0
            for (i, entry) in legend.entries.enumerated() {
                // Down a column, then across — the order a reader expects
                // a list to run in, and the same order the viewport uses.
                let column = perColumn > 0 ? i / perColumn : 0
                let within = perColumn > 0 ? i % perColumn : i
                let cx = x + gap + CGFloat(column) * step
                row = top - rowHeight * CGFloat(within)
                canvas.fill(CGRect(x: cx, y: row + (rowHeight - swatch) / 2,
                                   width: swatch, height: swatch),
                            red: Double(entry.colour.r),
                            green: Double(entry.colour.g),
                            blue: Double(entry.colour.b), alpha: 1)
                // **A SWATCH THE COLOUR OF THE PANEL IS NOT THERE.** A
                // key of red, white and blue on a white page drew two
                // swatches and a gap (2027-01-02, the first stated key
                // looked at). Framed in the ink, as thin as a swatch can
                // be framed, and only when it would otherwise vanish:
                // every other swatch is what it was.
                if Self.vanishes(entry.colour, onPanel: panel) {
                    let sy = row + (rowHeight - swatch) / 2
                    let w = max(swatch * 0.06, 1)
                    for edge in [
                        CGRect(x: cx, y: sy, width: swatch, height: w),
                        CGRect(x: cx, y: sy + swatch - w, width: swatch,
                               height: w),
                        CGRect(x: cx, y: sy, width: w, height: swatch),
                        CGRect(x: cx + swatch - w, y: sy, width: w,
                               height: swatch),
                    ] {
                        canvas.fill(edge, red: Double(ink),
                                    green: Double(ink), blue: Double(ink),
                                    alpha: 1)
                    }
                }
                drawText(entry.label, on: canvas,
                         at: CGPoint(x: cx + swatch + gap, y: row),
                         font: font, grey: ink)
            }
            // The note sits under the key, where the viewport puts it.
            // `measurement` has already reserved both the row and the
            // width; `fit` is for the one case it cannot -- a note longer
            // than the half-viewport ceiling -- and it ends in an ellipsis
            // so the reader can SEE that it was cut. A note that stops
            // mid-word without saying so is worse than no note, which is
            // the whole argument the measurement above is built on.
            if let note = legend.note, !note.isEmpty {
                // Wrapped by the SAME call `measurement` used to decide
                // how many rows to reserve. Two copies of a wrap is one
                // copy that disagrees, which this file has already paid
                // for once between the raster legend and the PDF one.
                let wrapped = lines(note, to: chipWidth - gap * 2,
                                    font: font)
                for (i, line) in wrapped.enumerated() {
                    let up = CGFloat(wrapped.count - 1 - i) * rowHeight
                    drawText(line, on: canvas,
                             at: CGPoint(x: x + gap, y: y + gap + up),
                             font: font, grey: ink)
                }
            }
        }
    }

    /// `s` broken into lines that each fit `width`, at most `limit` of
    /// them.
    ///
    /// Greedy, on spaces, which is what a one-sentence note wants. A
    /// single word wider than the box is cut by `fit` rather than left to
    /// run out of it, and a note needing more lines than `limit` ends in
    /// an ellipsis on the last one -- the box is not allowed to eat the
    /// figure either.
    static func lines(_ s: String, to width: CGFloat, font: CTFont,
                      limit: Int = 3) -> [String] {
        guard width > 0, !s.isEmpty else { return [] }
        var all: [String] = []
        var current = ""
        for word in s.split(separator: " ") {
            let w = String(word)
            let candidate = current.isEmpty ? w : current + " " + w
            if measure(candidate, font: font) <= width {
                current = candidate
            } else if current.isEmpty {
                all.append(fit(w, to: width, font: font))
            } else {
                all.append(current)
                current = w
            }
        }
        if !current.isEmpty { all.append(current) }
        guard all.count > limit else { return all }
        var kept = Array(all.prefix(limit))
        kept[limit - 1] = fit(kept[limit - 1] + "\u{2026}",
                              to: width, font: font)
        return kept
    }

    /// `s`, or as much of it as fits in `width` with an ellipsis.
    static func fit(_ s: String, to width: CGFloat, font: CTFont) -> String {
        guard width > 0 else { return "" }
        guard measure(s, font: font) > width else { return s }
        var kept = s
        while !kept.isEmpty,
              measure(kept + "\u{2026}", font: font) > width {
            kept.removeLast()
        }
        return kept.isEmpty ? "" : kept + "\u{2026}"
    }

    /// Computes the legend's layout and hands it to a caller's context.
    ///
    /// The PDF path needs the SAME measured layout in points rather than
    /// pixels, so the geometry is computed once here and used by both.
    public static func layout(_ legend: Legend, width: Int, height: Int,
                              placement: Placement = .bottomLeft,
                              points: Double = 7, dpi: Int = 300)
        -> (x: CGFloat, y: CGFloat, chipWidth: CGFloat, chipHeight: CGFloat,
            gap: CGFloat, rowHeight: CGFloat, swatch: CGFloat,
            font: CTFont, titleFont: CTFont,
            perColumn: Int, columnWidth: CGFloat)? {
        // **ONE MEASUREMENT, for the raster path and the vector one.**
        //
        // This was a second copy of the arithmetic in `draw`, and the
        // moment `draw` learned to flow a long key into columns the two
        // disagreed: the PNG carried all eighteen chains and the PDF
        // carried none, from the same figure and the same button. The
        // comment on `paint` already records what happened last time
        // these two were written separately — the PDF put the labels on
        // top of their own swatches.
        guard let m = measurement(legend, width: width, height: height,
                                  points: points, dpi: dpi) else {
            return nil
        }
        let (swatch, gap, font, titleFont, rowHeight, chipWidth, chipHeight) =
            (m.swatch, m.gap, m.font, m.titleFont, m.rowHeight,
             m.chipWidth, m.chipHeight)
        let margin = CGFloat(points) * CGFloat(dpi) / 72 * 1.1
        let x: CGFloat, y: CGFloat
        switch placement {
        case .bottomLeft:  x = margin; y = margin
        case .bottomRight: x = CGFloat(width) - chipWidth - margin; y = margin
        case .topLeft:     x = margin; y = CGFloat(height) - chipHeight - margin
        case .topRight:
            x = CGFloat(width) - chipWidth - margin
            y = CGFloat(height) - chipHeight - margin
        }
        return (x, y, chipWidth, chipHeight, gap, rowHeight, swatch,
                font, titleFont, m.perColumn, m.columnWidth)
    }

    /// The geometry both paths draw from: fonts, row height, how many
    /// rows before a new column, and the chip the whole key occupies.
    ///
    /// Nil when it cannot be made to fit, which is the one case where
    /// drawing nothing is right — a key wider than half the figure covers
    /// what it explains.
    static func measurement(_ legend: Legend, width: Int, height: Int,
                            points: Double, dpi: Int)
        -> (swatch: CGFloat, gap: CGFloat, font: CTFont, titleFont: CTFont,
            rowHeight: CGFloat, chipWidth: CGFloat, chipHeight: CGFloat,
            perColumn: Int, columnWidth: CGFloat)? {
        guard !legend.entries.isEmpty else { return nil }
        let pxPerPoint = CGFloat(dpi) / 72
        let size = CGFloat(points) * pxPerPoint
        let swatch = size * 1.25
        let gap = size * 0.55
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let titleFont = CTFontCreateWithName("Helvetica-Bold" as CFString,
                                             size, nil)
        var textWidth: CGFloat = 0
        for entry in legend.entries {
            textWidth = max(textWidth, measure(entry.label, font: font))
        }
        textWidth = max(textWidth, measure(legend.title, font: titleFont))
        let rowHeight = max(swatch, size * 1.2) + gap * 0.5
        let rowsThatFit = max(1, Int((CGFloat(height) * 0.8 - gap * 2)
                                     / rowHeight) - 1)
        let columnCount = max(1, Int((Double(legend.entries.count)
                                      / Double(rowsThatFit)).rounded(.up)))
        let perColumn = Int((Double(legend.entries.count)
                             / Double(columnCount)).rounded(.up))
        let columnWidth = swatch + gap + textWidth
        var chipWidth = gap * 2 + CGFloat(columnCount) * columnWidth
            + CGFloat(max(0, columnCount - 1)) * gap
        // **THE NOTE WAS NEVER MEASURED, SO IT WAS SILENTLY CUT.**
        //
        // The width came from the entry labels and the title alone. The
        // chain legend's own note — "18 chains, 12 colours, the palette
        // wraps at 12" — fits by luck, and the moment a note was a word
        // longer it ran off the box and stopped mid-word. A note that
        // says half a sentence is worse than no note: the reader cannot
        // tell they are missing the rest.
        //
        // **AND THE NOTE MUST NEVER COST THE LEGEND ITS LIFE.** The guard
        // below returns nil — no legend at all — for a chip wider than
        // half the viewport, so letting the note widen the box without a
        // ceiling would trade a clipped note for a missing key, and §4
        // rule \u2461 is that a property-coloured figure without one is
        // uninterpretable. The note widens the box up to that ceiling and
        // no further: in the narrow case it is cut, exactly as before,
        // and the legend still draws.
        let noteWidth = gap * 2 + measure(legend.note ?? "", font: font)
        chipWidth = max(chipWidth,
                        min(noteWidth, CGFloat(width) * 0.5 - 1))
        // **AND THE NOTE NEEDS A ROW TO BE DRAWN IN.** It had none, because
        // for most of this file's life nothing drew it: the viewport has
        // its own legend in SwiftUI and shows the note, and `paint` --
        // which is what BOTH exports go through -- drew the title and the
        // entries and stopped. An exported figure carried `coloured by
        // name` with no `the rest of the figure keeps its colours` under
        // it, and once the families landed, a magenta motif with nothing
        // saying it was the same colour as chain C. RENDERER.md's
        // provenance promise is about the EXPORT.
        // The note WRAPS rather than being cut. The box may not grow
        // wider -- half the figure is the ceiling, above which
        // `measurement` returns nil and the figure loses its key -- so
        // the only direction left is down. Before this it was cut at an
        // ellipsis, which was honest and still lost the sentence.
        let noteRows = legend.note.map {
            CGFloat(lines($0, to: chipWidth - gap * 2, font: font).count)
        } ?? 0
        let chipHeight = gap * 2
            + rowHeight * (CGFloat(perColumn + 1) + noteRows)
        guard chipWidth < CGFloat(width) * 0.5,
              chipHeight < CGFloat(height) * 0.8 else { return nil }
        return (swatch, gap, font, titleFont, rowHeight,
                chipWidth, chipHeight, perColumn, columnWidth)
    }

    static func measure(_ s: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// **THE `+ 3` IS THE LEGEND'S OWN BASELINE NUDGE**, and it stays
    /// here rather than in either canvas: it is a layout decision, measured
    /// against the row height this file computes, and a backend that
    /// applied its own would put the SVG's labels three units off the
    /// PDF's.
    private static func drawText(_ s: String, on canvas: FigureCanvas,
                                 at point: CGPoint, font: CTFont,
                                 grey: CGFloat) {
        canvas.text(s, at: CGPoint(x: point.x, y: point.y + 3),
                    font: font, grey: Double(grey))
    }
}
