// MarginTokens.swift — which words in a statement are controls, and what
// colour a line sets.
//
// **THIS LIVES IN THE LIBRARY SO IT CAN BE TESTED.** It began inside a
// `private struct` in `MarginView`, where the only available check was
// reading the source text back — the weak kind of test this project has been
// replacing all session. The view now asks these two questions and draws the
// answers; the answers are decided here, against the parser.
//
// **THE PARSER DECIDES, NOT A WORD LIST.** A list of hues here would drift
// from the grammar the moment one is added, and worse, it would mark the
// `blue` in a structure named `blue-1` as a colour. Every answer below comes
// from a parsed `Statement`, so a word is only a colour when it is doing a
// colour's job.
import Foundation
import GAWPGrammar

public enum MarginTokens {

    /// The colour a line SETS, or nil.
    ///
    /// Nil for a line with no colour clause, for a continuation line, and for
    /// anything that will not parse — all three are the same answer to the
    /// view: draw no swatch.
    public static func swatch(for line: String) -> Colour? {
        guard !line.hasPrefix(" "), let st = try? Canon.parse(line),
              let m = st.modifiers.first(where: { $0.kind == .inColour })
        else { return nil }
        return try? ColourParser.parse(m.operands.joined(separator: " "))
    }

    /// The phrases the margin sets in medium weight: the STYLE and the
    /// COLOUR, which are the two a reader scans for.
    ///
    /// Returned as phrases rather than ranges because the caller needs to
    /// find them in its own `AttributedString`, and because a phrase is what
    /// a test can assert without reconstructing string indices.
    public static func emphasised(in line: String) -> [String] {
        guard !line.hasPrefix(" "), let st = try? Canon.parse(line) else {
            return []
        }
        return st.modifiers.compactMap { m in
            guard m.kind == .asStyle || m.kind == .inColour else { return nil }
            let phrase = m.operands.joined(separator: " ")
            return phrase.isEmpty ? nil : phrase
        }
    }
}
