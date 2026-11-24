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

    /// **THE THING A LINE ACTS ON**, as the selection text the renderer
    /// resolves, or nil when the line acts on nothing nameable.
    ///
    /// This is what the margin hands over when the pointer crosses a line:
    /// `show the protein as cartoon in deep blue` lights the protein. Nil
    /// for `load 1ubq` and for a continuation, because neither names atoms
    /// — and nil means NO highlight rather than every atom, which is the
    /// answer `GPUGeometry` already settled for the halo: "no halo rather
    /// than every halo".
    public static func subject(of line: String) -> String? {
        guard !line.hasPrefix(" "), let st = try? Canon.parse(line),
              let object = st.object else { return nil }
        // `load`, `export` and `use` take a FILE, an accession or a preset,
        // not a selection. Resolving one would either fail or, worse, match
        // something by coincidence.
        switch st.verb {
        case .load, .export, .use: return nil
        default: break
        }
        let text = object.text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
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
