// MarginView.swift — the script as marginalia, beside the figure and always there.
//
// **GAWP HAD A SCRIPT WORKSPACE AND NO SCRIPT IN FRONT OF YOU.** `⌘2` showed
// the script on its own, which is the arrangement every tool here is trying
// to beat: PyMOL's log window, ChimeraX's command line, Mol*'s state tree —
// each a PLACE YOU GO rather than something you read while you work. Marc,
// choosing this of the five concepts: "lets go with 1. Margin".
//
// The concept's own words, which this file is accountable to:
//
//     There are no property panels, because every parameter already lives in
//     a sentence, and the sentence is editable in place. The script is a
//     narrow typeset column down the right edge, set like marginalia in a lab
//     notebook.
//
// **A PROPORTIONAL FACE, NOT MONOSPACE.** Every other viewer sets its script
// in a terminal font, which says "this is a log" — the thing GAWP's grammar
// exists to deny. These are sentences, so they are set like sentences, at
// 13/20 with the line numbers tabular in a gutter so they stay a column.
//
// **WHAT THIS VERSION DOES NOT DO YET, SAID PLAINLY** rather than left for
// someone to discover: hovering a line does not light the atoms it affects.
// That needs a transient highlight channel the renderer does not have —
// `CommandLayer.selected` is `private(set)` and set ONLY by the `select`
// verb, so borrowing it for a hover would silently rewrite the user's real
// selection. Tokens are not yet controls either. Both are the next
// increment; what is here is the column, and it is wired.
import SwiftUI
import GAWPGrammar
import GAWPStyle

struct MarginView: View {
    let script: [String]
    let theme: Theme

    /// The concept's 280 pt. Wide enough for `show the protein as cartoon in
    /// deep blue` to set on two lines rather than four.
    static let width: CGFloat = 280

    /// **`ImageRenderer` DRAWS NOTHING INSIDE A `ScrollView`.**
    ///
    /// The snapshot passes `false`. With the scroll view in place the column
    /// rasterises as an empty translucent band -- the material is drawn, the
    /// lines are not -- which is the same class of hole as the `TextField`
    /// and the Metal canvas that `--storeshot` already works around. The
    /// script was measured reaching it (`margin 4 line(s)`) while the render
    /// stayed blank, and that is what ruled out the data and left the view.
    var scrolls: Bool = true

    @ViewBuilder private var lines: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(script.enumerated()), id: \.offset) { i, line in
                MarginLine(number: i + 1, line: line, theme: theme)
                    .id(i)
            }
        }
        .padding(.vertical, CGFloat(IconMetrics.gridUnit))
    }

    var body: some View {
        column
        // `maxHeight: .infinity` is not decoration. A `ScrollView` has no
        // intrinsic height, so inside an HStack it sizes to its content and
        // drags the whole row short with it -- which collapsed the chrome to
        // the top half of the window the first time this was wired.
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(swiftUIColour(theme.border))
                .frame(width: 1)
        }
    }

    @ViewBuilder private var column: some View {
        if scrolls {
            ScrollViewReader { proxy in
                ScrollView { lines }
                    // The newest line stays in view, because a script that
                    // scrolls out of sight while you work is a log again.
                    .onChange(of: script.count) { _, n in
                        guard n > 0 else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(n - 1, anchor: .bottom)
                        }
                    }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                lines
                Spacer(minLength: 0)
            }
        }
    }
}

/// One statement, set as a sentence.
private struct MarginLine: View {
    let number: Int
    let line: String
    let theme: Theme

    /// A continuation (`  frozen …`) belongs to the statement above it and is
    /// set quieter and indented rather than numbered again.
    private var isContinuation: Bool { line.hasPrefix(" ") }

    var body: some View {
        HStack(alignment: .firstTextBaseline,
               spacing: CGFloat(IconMetrics.gridUnit)) {
            // THE GUTTER. Tabular figures so 9 and 10 do not shift the column.
            Text(isContinuation ? "" : "\(number)")
                .font(.system(size: CGFloat(TypeScale.size(.caption)))
                    .monospacedDigit())
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .frame(width: 18, alignment: .trailing)

            Text(Self.typeset(line, theme: theme))
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .lineSpacing(20 - CGFloat(TypeScale.size(.body)))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            // The swatch, in the margin of the margin: a line that sets a
            // colour shows that colour, so "why is this grey?" is answered
            // without reading.
            if let c = Self.colour(of: line) {
                Circle()
                    .fill(Color(red: Double(c.r), green: Double(c.g),
                                blue: Double(c.b)))
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(swiftUIColour(theme.border),
                                             lineWidth: 0.5))
            }
        }
        .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
        .padding(.leading, isContinuation ? CGFloat(IconMetrics.gridUnit) : 0)
        .padding(.vertical, 2)
    }

    /// Both questions go to `MarginTokens`, which is in the library and
    /// therefore under test. The view's job is to draw the answers.
    static func colour(of line: String) -> (r: Float, g: Float, b: Float)? {
        guard let c = MarginTokens.swatch(for: line) else { return nil }
        return (c.r, c.g, c.b)
    }

    /// The style and colour words take weight. The colour word is NOT set in
    /// the colour it names: it was, and `deep blue` on a dark translucent
    /// column is exactly the contrast failure the Okabe-Ito palette and the
    /// colour-vision lens exist to prevent. The swatch carries the hue.
    static func typeset(_ line: String, theme: Theme) -> AttributedString {
        var out = AttributedString(line)
        out.foregroundColor = swiftUIColour(
            line.hasPrefix(" ") ? theme.secondaryText : theme.text)
        for phrase in MarginTokens.emphasised(in: line) {
            guard let r = out.range(of: phrase) else { continue }
            out[r].font = .system(size: CGFloat(TypeScale.size(.body)),
                                  weight: .medium)
        }
        return out
    }
}
