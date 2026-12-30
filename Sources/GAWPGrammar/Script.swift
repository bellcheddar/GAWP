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
        // THE FILE'S TERMINATING NEWLINE IS NOT A BLANK LINE.
        //
        // `"a\nb\n".components(separatedBy: "\n")` is `["a", "b", ""]`, and
        // that final empty string became a `.blank` line — which `text` then
        // re-emitted with a terminator of its own. So **every save/load/save
        // added one newline**, and task 1.8's acceptance is "byte-identical
        // save/load/save". Ten saves, ten blank lines.
        //
        // ALL trailing empties, not just the terminator.
        //
        // `text` joins its lines WITHOUT a terminator, so a trailing blank
        // line has no representation it can survive: write it out and the
        // next parse cannot tell it from the file's own newline. Dropping
        // exactly one made the first round trip right and the second wrong.
        //
        // Normalising them away is the stable choice, and the defensible
        // one: §1 makes the SCRIPT the state, and trailing whitespace is not
        // state. Blank lines INSIDE a script are structure — they separate
        // stanzas — and are preserved.
        var raw = text.components(separatedBy: "\n")
        while raw.last == "" { raw.removeLast() }
        var locale = ScriptLocale.enGB
        var lines: [Line] = []

        /// A logical statement under construction: its text plus any bindings.
        var pendingText: String?
        var pendingBindings: [FreezeBinding] = []

        // Which line `pendingText` began on, so an error can say.
        var pendingLine = 0
        func flush() throws {
            guard let txt = pendingText else { return }
            // One line of another viewer's can be several of GAWP's;
            // the script keeps GAWP's. Bindings belong to the last.
            var sts: [Statement]
            do {
                sts = try Canon.parseAll(txt)
            } catch let e as GrammarError {
                throw GrammarError.onLine(number: pendingLine,
                                          text: txt, e)
            }
            if !sts.isEmpty {
                sts[sts.count - 1].bindings = pendingBindings
            }
            for st in sts { lines.append(.statement(st)) }
            pendingText = nil
            pendingBindings = []
        }

        for (atLine, line) in raw.enumerated() {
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
                    throw GrammarError.onLine(
                        number: atLine + 1, text: trimmed,
                        .malformedBinding(trimmed))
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
            pendingLine = atLine + 1
        }
        try flush()

        return Script(locale: locale, lines: lines)
    }
}
