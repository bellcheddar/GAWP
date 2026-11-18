// The icon set — `INTERFACE.md` §7.1: "One monoline set, 17px, **stroke-width
// 1.6 throughout** — rail, workspace tabs, transport. Drawn for this app. No
// borrowed toolkit glyphs."
//
// WHY THESE EXIST. The tool rail shipped with single capital letters standing
// in for icons, and rendering the chrome to look at it showed what that
// actually produced: **S L M C S S M** — three S's and two M's, because
// select/sticks/surface and measure/map collide on their first letter. A
// placeholder that is ambiguous is worse than an obviously missing one, and
// §7.1 asks for neither letters nor borrowed glyphs.
//
// SF Symbols would have been the quick answer and is exactly what §7.1 rules
// out: "no borrowed toolkit glyphs" is the whole point, since a toolkit set
// carries another app's drawing conventions and stroke weights. These are
// paths, one stroke weight, sized from `IconMetrics` so the 8pt grid and the
// 1.6 stroke cannot drift apart.

import SwiftUI
import GAWPStyle

/// One monoline glyph per tool, drawn on a 17×17 box.
struct ToolIcon: View {
    let tool: Shell.Tool
    let colour: Color

    private var side: CGFloat { CGFloat(IconMetrics.size) }
    private var stroke: CGFloat { CGFloat(IconMetrics.strokeWidth) }

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            let path = Self.path(for: tool, in: s)
            context.stroke(path, with: .color(colour),
                           style: StrokeStyle(lineWidth: stroke,
                                              lineCap: .round,
                                              lineJoin: .round))
        }
        .frame(width: side, height: side)
        .accessibilityLabel(tool.rawValue)
    }

    /// Each glyph says what the tool DOES rather than naming it: an arrow for
    /// select, a freehand loop for lasso, a dimension line for measure, a
    /// ribbon for cartoon, a bond for sticks, a dome for surface, a grid for
    /// map. A reader should not need the tooltip to tell them apart, which the
    /// letters failed at.
    static func path(for tool: Shell.Tool, in s: CGFloat) -> Path {
        var p = Path()
        let m = s * 0.16          // margin, so strokes do not clip
        let a = m, b = s - m      // the drawable box
        switch tool {
        case .select:
            // A pointer arrow.
            p.move(to: CGPoint(x: a + s * 0.08, y: a))
            p.addLine(to: CGPoint(x: b - s * 0.18, y: s * 0.56))
            p.addLine(to: CGPoint(x: s * 0.46, y: s * 0.58))
            p.addLine(to: CGPoint(x: s * 0.60, y: b))
            p.closeSubpath()
        case .lasso:
            // A freehand loop with a tail.
            p.addEllipse(in: CGRect(x: a, y: a, width: b - a,
                                    height: (b - a) * 0.72))
            p.move(to: CGPoint(x: s * 0.34, y: a + (b - a) * 0.70))
            p.addLine(to: CGPoint(x: s * 0.28, y: b))
        case .measure:
            // A dimension line with end ticks.
            p.move(to: CGPoint(x: a, y: s * 0.5))
            p.addLine(to: CGPoint(x: b, y: s * 0.5))
            p.move(to: CGPoint(x: a, y: s * 0.30))
            p.addLine(to: CGPoint(x: a, y: s * 0.70))
            p.move(to: CGPoint(x: b, y: s * 0.30))
            p.addLine(to: CGPoint(x: b, y: s * 0.70))
        case .cartoon:
            // A ribbon: one helical sweep.
            p.move(to: CGPoint(x: a, y: s * 0.70))
            p.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.32),
                       control1: CGPoint(x: s * 0.22, y: s * 0.70),
                       control2: CGPoint(x: s * 0.26, y: s * 0.32))
            p.addCurve(to: CGPoint(x: b, y: s * 0.68),
                       control1: CGPoint(x: s * 0.74, y: s * 0.32),
                       control2: CGPoint(x: s * 0.78, y: s * 0.68))
        case .sticks:
            // Two atoms and the bond between them.
            p.addEllipse(in: CGRect(x: a, y: s * 0.56,
                                    width: s * 0.26, height: s * 0.26))
            p.addEllipse(in: CGRect(x: b - s * 0.26, y: a,
                                    width: s * 0.26, height: s * 0.26))
            p.move(to: CGPoint(x: a + s * 0.22, y: s * 0.62))
            p.addLine(to: CGPoint(x: b - s * 0.22, y: a + s * 0.22))
        case .surface:
            // A dome over a baseline.
            p.move(to: CGPoint(x: a, y: s * 0.72))
            p.addArc(center: CGPoint(x: s * 0.5, y: s * 0.72),
                     radius: (b - a) * 0.5,
                     startAngle: .degrees(180), endAngle: .degrees(0),
                     clockwise: false)
            p.move(to: CGPoint(x: a - s * 0.04, y: s * 0.72))
            p.addLine(to: CGPoint(x: b + s * 0.04, y: s * 0.72))
        case .map:
            // A sampled grid.
            for i in 0...2 {
                let t = a + (b - a) * CGFloat(i) / 2
                p.move(to: CGPoint(x: t, y: a)); p.addLine(to: CGPoint(x: t, y: b))
                p.move(to: CGPoint(x: a, y: t)); p.addLine(to: CGPoint(x: b, y: t))
            }
        }
        return p
    }
}
