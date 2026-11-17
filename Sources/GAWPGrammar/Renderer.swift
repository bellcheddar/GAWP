/// Canonical rendering. GRAMMAR.md §2 — prose on output.
enum Renderer {

    static func noun(_ n: NounPhrase) -> String {
        var parts: [String] = []
        if let c = n.count {
            if let s = c.superlative { parts.append(s) }
            if let num = c.number { parts.append(String(num)) }
        }
        if n.definite, n.count?.superlative == nil, !n.entity.canonical.hasPrefix("the ") {
            parts.append("the")
        }
        for a in n.adjectives { parts.append(a.render()) }
        parts.append(n.plural ? n.entity.canonical : n.entity.singular)
        if !n.list.isEmpty {
            if n.list.count == 1 {
                parts.append(n.list[0])
            } else {
                let head = n.list.dropLast().joined(separator: ", ")
                parts.append("\(head) \(n.listIsUnion ? "and" : "or") \(n.list.last!)")
            }
        }
        for f in n.postFilters { parts.append(f.render()) }
        return parts.joined(separator: " ")
    }

    static func statement(_ s: Statement, locale: ScriptLocale = .enGB) -> String {
        var line = s.verbPhrase ?? s.verb.canonical
        if let o = s.object { line += " " + o.text }
        for m in s.modifiers {
            line += m.commaPrefixed ? ", " + m.canonical : " " + m.canonical
        }
        if let c = s.trailingComment { line += "  # " + c }
        return localise(line, locale)
    }

    /// Fold internal en-GB vocabulary to the script's locale on render.
    static func localise(_ text: String, _ locale: ScriptLocale) -> String {
        guard locale == .enUS else { return text }
        return text.split(separator: " ", omittingEmptySubsequences: false)
            .map { word -> String in
                let w = String(word)
                // Preserve trailing punctuation while folding the word itself.
                let trailing = w.last.map { ",.;:".contains($0) ? String($0) : "" } ?? ""
                let core = trailing.isEmpty ? w : String(w.dropLast())
                return locale.render(core) + trailing
            }
            .joined(separator: " ")
    }
}
