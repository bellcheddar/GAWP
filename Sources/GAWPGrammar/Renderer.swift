/// Canonical rendering. GRAMMAR.md §2 — prose on output.
enum Renderer {

    /// Whether a filter's entity word names the phrase's own entity, so the
    /// filter already says what the head would say.
    static func entityMatches(_ e: Entity, _ word: String) -> Bool {
        let w = word.lowercased()
        return w == e.canonical || w == e.singular
            || "the \(w)" == e.canonical
    }

    static func noun(_ n: NounPhrase) -> String {
        // **`the equivalent <entity> of <structure>` RENDERS AS ITSELF.**
        //
        // §5.1 writes it as a filter and it names its own entity inside its
        // own text, so a noun phrase headed by it would otherwise render the
        // entity twice:
        //
        //     show the residue the equivalent residue of wild type
        //
        // which is not what anyone typed and does not parse back. §9's
        // example is the phrase in full, so the phrase in full is the canon.
        if n.postFilters.count == 1, n.adjectives.isEmpty, n.list.isEmpty,
           n.count == nil, let only = n.postFilters.first,
           only.kind == .equivalent, !only.negated,
           only.operands.count == 2,
           entityMatches(n.entity, only.operands[0]) {
            return only.render()
        }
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
        if let o = s.object {
            // **THE ARTICLE GOES BACK ON FOR THE WRITTEN LINE.**
            //
            // `the selection` collapses to one token so the rest of the
            // grammar sees a single referent, and `ObjectPhrase.text` is
            // that token — it is the KEY the command layer, `ScriptNames`
            // and the measurement dispatch all compare against, so it stays
            // bare. What the person typed was `the selection`, and the
            // journal, the cards and every report are what they read back:
            // `colour selection in red` is not a sentence anybody wrote.
            //
            // Round-trips: the parser's own rewrite turns the article and
            // the noun back into this token, so `Canon.parse(render())` is
            // the statement it started as — asserted by the round-trip
            // suite, which is why this is here and not in `text`.
            if case .reference(Vocab.selectionNoun) = o {
                line += " the " + Vocab.selectionNoun
            } else {
                line += " " + o.text
            }
        }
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
