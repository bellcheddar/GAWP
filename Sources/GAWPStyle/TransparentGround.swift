import Foundation
import GAWPGrammar

/// **A FIGURE WRITTEN WITH NO GROUND — Marc, 2026-12-31.**
///
/// `export as png with a transparent background`. Until now the clause was
/// refused, correctly: nothing read it, and a figure on a white ground
/// would have been called done. The ground a figure is exported on is §7's
/// business and a slide's is not white, so the other two viewers both have
/// a way to say this and their users reach for it in the first hour.
///
/// **HOW, AND WHY NOT BY KEYING OUT THE GROUND COLOUR.** A pixel on a
/// silhouette's edge is part figure and part ground, and one render cannot
/// say how much of each: a pale edge on white is either a thin sliver of a
/// dark atom or the whole of a light one. So the figure is rendered TWICE,
/// on white and on black. Where a pixel is the same in both, it is all
/// figure; where it is white in one and black in the other, it is all
/// ground; in between, the difference IS the ground's share. The black
/// render is, exactly, the figure's colour already multiplied by its
/// coverage — which is what a PNG's alpha channel stores.
///
/// Measured on 1ATP before a line of this was written: 84.4% of the frame
/// clear, 12.3% opaque, 3.3% spread smoothly across the edge, and no pixel
/// brighter on black than on white — the ground does not light the figure.
///
/// The furniture — legend, scale bar, labels, title — is not rendered
/// twice. It is drawn by CoreGraphics into a layer of its own that starts
/// clear, so its edges carry their own coverage, and laid over the figure.
public enum TransparentGround {
    /// The decorations that ask for it, as the parser spells them.
    static let words: Set<String> = [
        "transparent background", "transparent ground",
        "transparency", "no background", "no ground",
    ]

    static func names(_ m: Modifier) -> Bool {
        guard m.kind == .withDecoration else { return false }
        var text = m.canonical.lowercased()
        for lead in ["with ", "a ", "the "] where text.hasPrefix(lead) {
            text = String(text.dropFirst(lead.count))
        }
        for lead in ["a ", "the "] where text.hasPrefix(lead) {
            text = String(text.dropFirst(lead.count))
        }
        return words.contains(text)
    }

    public static func asked(by st: Statement) -> Bool {
        st.verb == .export && st.modifiers.contains(where: names)
    }

    /// Whether any `export` in the script asks for it. An export is a
    /// declaration of how the figure is written, and the last word on the
    /// SIZE is the last statement's — but nobody writes a second export to
    /// take a transparent ground back, so one asking is enough.
    public static func asked(in statements: [Statement]) -> Bool {
        statements.contains(where: asked)
    }

    public static func asked(inLines lines: [String]) -> Bool {
        asked(in: lines.compactMap { try? Canon.parse($0) })
    }

    /// The figure's own layer: premultiplied BGRA with its coverage in the
    /// fourth byte, from the same frame rendered on white and on black.
    ///
    /// `onWhite` may have had the ink passes run over it (outlines,
    /// hatching), which the black render has not. So the COLOUR is taken
    /// from the white render — `F = W − (1 − A)·white` — and the alpha is
    /// the larger of the two estimates: the difference between the
    /// renders, which is exact for the geometry, and the darkness of the
    /// white render's DARKEST channel, which is all there is to go on for
    /// ink drawn outside the silhouette and is the least coverage that
    /// could have produced the pixel at all: nothing laid over white at
    /// 20% can take a channel below 80%. Laid back over white, the
    /// result is `onWhite` to the byte, whatever the passes did.
    ///
    /// (The first version took the BRIGHTEST channel. Every real figure
    /// came out right, because for a real pair of renders the difference
    /// is the larger estimate; the round-trip test over arbitrary pixels
    /// is what said the bound was the wrong one.)
    public static func layer(onWhite w: [UInt8], onBlack b: [UInt8])
        -> [UInt8] {
        precondition(w.count == b.count && w.count % 4 == 0,
                     "the two renders are not one size")
        var out = [UInt8](repeating: 0, count: w.count)
        var i = 0
        while i < w.count {
            var spread = 0          // the ground's share, by the two renders
            var darkest = 255       // channel of the white render
            for c in 0..<3 {
                spread = max(spread, Int(w[i + c]) - Int(b[i + c]))
                darkest = min(darkest, Int(w[i + c]))
            }
            let byDifference = 255 - min(255, max(0, spread))
            let byDarkness = 255 - darkest
            let a = max(byDifference, byDarkness)
            for c in 0..<3 {
                out[i + c] = UInt8(max(0, min(a, Int(w[i + c]) - (255 - a))))
            }
            out[i + 3] = UInt8(a)
            i += 4
        }
        return out
    }

    /// `top` over `bottom`, both premultiplied with alpha in the fourth
    /// byte.
    public static func over(_ top: [UInt8], _ bottom: [UInt8]) -> [UInt8] {
        precondition(top.count == bottom.count && top.count % 4 == 0,
                     "the two layers are not one size")
        var out = [UInt8](repeating: 0, count: top.count)
        var i = 0
        while i < top.count {
            let keep = 255 - Int(top[i + 3])
            for c in 0..<4 {
                let v = Int(top[i + c]) + (Int(bottom[i + c]) * keep + 127) / 255
                out[i + c] = UInt8(min(255, v))
            }
            i += 4
        }
        return out
    }

    /// The fraction of a layer that is fully clear, and that is fully
    /// opaque — what the report says, so "transparent" is a number.
    public static func coverage(of layer: [UInt8])
        -> (clear: Double, opaque: Double) {
        var clear = 0, opaque = 0
        var i = 3
        while i < layer.count {
            if layer[i] == 0 { clear += 1 } else if layer[i] == 255 { opaque += 1 }
            i += 4
        }
        let n = Double(max(1, layer.count / 4))
        return (Double(clear) / n, Double(opaque) / n)
    }
}
