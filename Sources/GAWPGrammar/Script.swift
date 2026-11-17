import Foundation

/// GRAMMAR.md §11 — the `.gawp` file format. Plain text, one statement per line,
/// `#` comments, indented `->` frozen bindings, indented continuation lines.
///
/// Round-trip must be byte-identical: comments and bindings are preserved verbatim,
/// statements are re-rendered canonically.
public struct Script: Equatable, Sendable {

    public enum Line: Equatable, Sendable {
        case blank
        case comment(String)
        case statement(Statement)
    }

    public var locale: ScriptLocale
    public var lines: [Line]

    public var statements: [Statement] {
        lines.compactMap { if case .statement(let s) = $0 { return s } else { return nil } }
    }

    public var text: String {
        var out: [String] = []
        for line in lines {
            switch line {
            case .blank: out.append("")
            case .comment(let c): out.append(c)
            case .statement(let s):
                out.append(s.render(locale: locale))
                for b in s.bindings { out.append(b.render()) }
            }
        }
        return out.joined(separator: "\n")
    }

    // MARK: parsing

    public static func parse(_ text: String) throws -> Script {
        let raw = text.components(separatedBy: "\n")
        var locale = ScriptLocale.enGB
        var lines: [Line] = []

        /// A logical statement under construction: its text plus any bindings.
        var pendingText: String?
        var pendingBindings: [FreezeBinding] = []

        func flush() throws {
            guard let txt = pendingText else { return }
            var st = try Canon.parse(txt)
            st.bindings = pendingBindings
            lines.append(.statement(st))
            pendingText = nil
            pendingBindings = []
        }

        for line in raw {
            let trimmed = line.trimmed

            if trimmed.isEmpty {
                try flush()
                lines.append(.blank)
                continue
            }

            if trimmed.hasPrefix("#") {
                try flush()
                if let l = ScriptLocale.allCases.first(where: { trimmed.contains("locale \($0.rawValue)") }) {
                    locale = l
                }
                lines.append(.comment(line))
                continue
            }

            let indented = line.first == " " || line.first == "\t"

            if indented, trimmed.hasPrefix("->") {
                guard pendingText != nil else {
                    throw GrammarError.malformedBinding(trimmed)
                }
                let body = String(trimmed.dropFirst(2)).trimmed
                pendingBindings.append(FreezeBinding(raw: body))
                continue
            }

            if indented, pendingText != nil, pendingBindings.isEmpty {
                // Continuation line extends the noun phrase (GRAMMAR.md §3).
                pendingText! += " " + trimmed
                continue
            }

            try flush()
            pendingText = trimmed
        }
        try flush()

        return Script(locale: locale, lines: lines)
    }
}
