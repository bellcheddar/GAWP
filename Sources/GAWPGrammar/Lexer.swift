import Foundation

/// GRAMMAR.md §2 — abbreviate on input, prose on output.
///
/// Chunk-based: split on whitespace, then classify each chunk. This handles the
/// shapes the grammar actually uses (`4.5Å`, `60%`, `1200x900`, `boltz_run_7/*.cif`)
/// without a character-level scanner.
struct Token: Equatable {
    enum Kind: Equatable { case word, number, measure, percent, dimension, comma, unit }
    var kind: Kind
    var raw: String
    var lower: String
    /// Numeric payload for number/measure/percent.
    var value: Double?
    var unit: String?

    var isIdentifierish: Bool {
        raw.contains(where: { $0.isUppercase || $0.isNumber || $0 == "." || $0 == "/" || $0 == "*" || $0 == "_" })
    }
}

enum Lexer {
    static func tokenise(_ input: String) throws -> [Token] {
        var out: [Token] = []
        for chunk in input.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }) {
            var s = String(chunk)
            // Trailing comma is its own token (STYLE.md transparency idiom).
            var trailingComma = false
            while s.hasSuffix(",") { s.removeLast(); trailingComma = true }
            // `>5` / `<5` shorthand for `more than 5 Å` / `within 5 Å` (GRAMMAR.md §2).
            if s.count > 1, s.first == ">" || s.first == "<" {
                let more = s.first == ">"
                for w in (more ? ["more", "than"] : ["within"]) {
                    out.append(Token(kind: .word, raw: w, lower: w, value: nil, unit: nil))
                }
                s.removeFirst()
            }
            if !s.isEmpty { out.append(classify(s)) }
            if trailingComma { out.append(Token(kind: .comma, raw: ",", lower: ",", value: nil, unit: nil)) }
        }
        return out
    }

    private static func classify(_ s: String) -> Token {
        let lower = ScriptLocale.fold(s.lowercased())

        // A TYPOGRAPHIC MINUS is a minus. The specs use U+2212 throughout —
        // `sharpen the map by −50 Å²` in SYMMETRY_MAPS.md §2.3 is written with
        // it — and `Double("−50")` is nil, so the token fell through to `.word`
        // and the statement would not parse. The same applies to the Unicode
        // en-dash and hyphen-minus variants people get from word processors and
        // from copying out of a PDF, which is exactly how a user will arrive
        // with this string.
        let normalised = s
            .replacingOccurrences(of: "\u{2212}", with: "-")   // minus sign
            .replacingOccurrences(of: "\u{2013}", with: "-")   // en dash
            .replacingOccurrences(of: "\u{2014}", with: "-")   // em dash
        if normalised != s, let v = Double(normalised) {
            return Token(kind: .number, raw: s, lower: lower,
                         value: v, unit: nil)
        }

        // Å² — a B-factor/sharpening unit, and a single token because that is
        // how it is written.
        if s == "Å²" || lower == "a2" || lower == "ang2" {
            return Token(kind: .unit, raw: s, lower: lower, value: nil,
                         unit: "Å²")
        }
        if s == "Å" || s == "°" {
            return Token(kind: .unit, raw: s, lower: s, value: nil, unit: s)
        }
        if let u = Vocab.units[lower], s.allSatisfy({ !$0.isNumber }) {
            return Token(kind: .unit, raw: s, lower: lower, value: nil, unit: u)
        }
        // 60%
        if s.hasSuffix("%"), let v = Double(s.dropLast()) {
            return Token(kind: .percent, raw: s, lower: lower, value: v, unit: "%")
        }
        // 1200x900
        if s.contains("x"), s.allSatisfy({ $0.isNumber || $0 == "x" }),
           s.split(separator: "x").count == 2 {
            return Token(kind: .dimension, raw: s, lower: lower, value: nil, unit: nil)
        }
        // 4.5
        if let v = Double(s) {
            return Token(kind: .number, raw: s, lower: lower, value: v, unit: nil)
        }
        // 4.5Å / 5A / 5ang / 30deg — digits with a unit suffix
        let digits = s.prefix(while: { $0.isNumber || $0 == "." })
        if !digits.isEmpty, let v = Double(digits) {
            let suffix = String(s.dropFirst(digits.count)).lowercased()
            if suffix == "å" || suffix == "Å" {
                return Token(kind: .measure, raw: s, lower: lower, value: v, unit: "Å")
            }
            if let u = Vocab.units[suffix] {
                return Token(kind: .measure, raw: s, lower: lower, value: v, unit: u)
            }
        }
        return Token(kind: .word, raw: s, lower: lower, value: nil, unit: nil)
    }
}

/// Formats a measure the canonical way: `4.5 Å`, `5 Å`, `30 °`.
func renderMeasure(_ value: Double, _ unit: String) -> String {
    let n = value == value.rounded() ? String(Int(value)) : String(value)
    return "\(n) \(unit)"
}
