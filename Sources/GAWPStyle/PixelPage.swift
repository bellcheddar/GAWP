import Foundation
import GAWPGrammar

/// **A SIZE IN PIXELS IS THE AUTHOR CHOOSING THE PAGE — Marc, 2026-12-31.**
///
/// GRAMMAR.md §4 has had `export at 1200x900` since November and it was
/// only ever reported. With a journal preset named, the preset wins,
/// because it is what the journal requires. With none named, the command
/// line refused to write anything — *"the preset decides the figure's
/// physical width and dpi, so GAWP will not choose one for you"* — and the
/// app wrote a Nature single column while saying the preset had won.
///
/// Marc's decision (the decisions page, `pixel-size-rule`: "Write the
/// figure at the size the script names"): with no preset, the script's
/// pixels are the figure. This is the one place that says when that is.
public enum PixelPage {
    public struct Size: Equatable, Sendable {
        public let width: Int
        public let height: Int
        public var text: String { "\(width)×\(height)" }
        public var aspect: Double { Double(width) / Double(height) }
    }

    /// The largest side a script may ask for. A typo of one digit too many
    /// is a 100-megapixel allocation; nothing is printed that large.
    public static let largestSide = 16_384

    /// `1000x800` → 1000 by 800. Nil for anything else, including a bare
    /// width: one number is not a size.
    public static func parse(_ text: String) -> Size? {
        let parts = text.lowercased()
            .replacingOccurrences(of: "×", with: "x")
            .split(separator: "x")
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]),
              w >= 16, h >= 16, w <= largestSide, h <= largestSide
        else { return nil }
        return Size(width: w, height: h)
    }

    /// **THE JOURNAL PAGE AN `export` NAMES, IN EITHER SPELLING.**
    ///
    /// `export as a Nature single column` arrives as an `as` clause.
    /// `export for Nature single column` arrives as a `for` clause, the one
    /// a duration also uses — and until 2026-12-31 nothing read it there.
    /// The command line looked only at `as`, so the sentence its own
    /// refusal told the author to write (*"Say which: `export for Nature
    /// single column`"*) was answered with the same refusal; the app
    /// looked only at `as` too and wrote a single column for a script that
    /// asked for a double. Found by asking for a size beside a page and
    /// getting the size.
    public static func journalPage(namedBy st: Statement) -> String? {
        guard st.verb == .export else { return nil }
        for m in st.modifiers
        where m.kind == .asName || m.kind == .forDuration {
            guard let o = m.operands.first else { continue }
            if let hit = GrammarVocabulary.journalPresets.first(where: {
                $0.caseInsensitiveCompare(o) == .orderedSame }) {
                return hit
            }
        }
        return nil
    }

    /// The size the script's LAST sized `export` names, when NO `export`
    /// statement names a journal page. Nil when a page is named — the
    /// preset wins, as before — and nil when no size is.
    public static func asked(in statements: [Statement]) -> Size? {
        var size: Size?
        for st in statements where st.verb == .export {
            if journalPage(namedBy: st) != nil { return nil }
            if let s = st.modifiers.first(where: { $0.kind == .atSize })?
                .operands.first.flatMap(parse) {
                size = s
            }
        }
        return size
    }

    /// A size the script asks for and GAWP will not write, with the reason.
    /// Nil when there is none, or when a journal page decides the size
    /// anyway.
    public static func refusal(in statements: [Statement]) -> String? {
        if statements.contains(where: { journalPage(namedBy: $0) != nil }) {
            return nil
        }
        for st in statements.reversed() where st.verb == .export {
            guard let text = st.modifiers
                .first(where: { $0.kind == .atSize })?.operands.first
            else { continue }
            if parse(text) != nil { return nil }
            return "`at \(text)` is not a size GAWP writes: a size is "
                + "WIDTHxHEIGHT in pixels, each side from 16 to "
                + "\(largestSide)"
        }
        return nil
    }

    /// The same, from a live editor buffer: lines that do not parse are
    /// skipped, as `ExportClause.read` skips them.
    public static func asked(inLines lines: [String]) -> Size? {
        asked(in: lines.compactMap { try? Canon.parse($0) })
    }

    /// The resolution the script's last `export … at N dpi` names. On a
    /// pixel page it changes no pixel: it is how large the figure prints,
    /// and so how large its type is drawn.
    public static func dpi(in statements: [Statement]) -> Int? {
        statements.compactMap { st -> Int? in
            guard st.verb == .export else { return nil }
            return st.modifiers.first(where: { $0.kind == .atResolution })?
                .operands.first.flatMap(Int.init)
        }.last
    }

    /// The width in millimetres a pixel width prints at.
    public static func millimetres(pixels: Int, dpi: Int) -> Double {
        Double(pixels) / Double(max(dpi, 1)) * 25.4
    }
}
