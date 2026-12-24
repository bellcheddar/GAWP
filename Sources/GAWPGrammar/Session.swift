/// Conversation state for Tier 1 parsing: the last-result register (GRAMMAR.md
/// §5.3), named steps (§5.4) and the working structure (§7.3).
///
/// `work on` is **input-only** — it is expanded away so every emitted statement is
/// self-contained and safe to reorder.
public struct Session: Sendable {
    public var lastResult: String?
    public var names: [String: String] = [:]
    public var workingStructure: String?
    public var locale: ScriptLocale = .enGB
    public private(set) var structures: [String] = []

    public init(locale: ScriptLocale = .enGB) { self.locale = locale }

    public mutating func canonicalise(_ input: String) throws -> String {
        let trimmed = input.trimmed

        // Input-only directive — never reaches the script (GRAMMAR.md §7.3).
        if trimmed.lowercased().hasPrefix("work on ") {
            var name = String(trimmed.dropFirst("work on ".count)).trimmed
            if !name.hasPrefix("the ") && !structures.contains(name),
               structures.contains("the " + name) { name = "the " + name }
            workingStructure = name
            return ""
        }

        var st = try Canon.parse(trimmed)

        // Pronouns need something to refer to — never guess (GRAMMAR.md §5.3).
        if case .reference(let r) = st.object,
           Vocab.referents.contains(r.split(separator: " ").first.map(String.init) ?? r),
           lastResult == nil {
            throw GrammarError.danglingReference(r)
        }

        // `load X as the mutant` registers a structure name.
        if st.verb == .load, let m = st.modifiers.first(where: { $0.kind == .asName }) {
            structures.append(m.operands[0])
        } else if st.verb == .load, case .literal(let lit, _)? = st.object {
            structures.append(lit)
        } else if st.verb == .load, case .smiles(let text)? = st.object {
            // **A TYPED MOLECULE IS A STRUCTURE TOO**, so `colour CCO by
            // element` finds it. Registered under the string itself when
            // no `as` name was given: that is what the reader has to refer
            // to it by, because it is what they typed.
            structures.append(text)
        }

        // Expand the working structure into an explicit `of` filter.
        if let ws = workingStructure, case .noun(var np)? = st.object,
           !np.filters.contains(where: { $0.kind == .ofStructure }),
           np.entity != .protein, np.entity != .both {
            np.postFilters.append(Filter(kind: .ofStructure, negated: false,
                                        canonical: "of \(ws)", operands: [ws]))
            st.object = .noun(np)
        }

        let out = st.render(locale: locale)

        switch st.verb {
        case .select, .compute, .measure, .align, .compare:
            lastResult = out
        case .call:
            guard let name = st.object?.text else { break }
            guard let prior = lastResult else {
                throw GrammarError.danglingReference(st.verbPhrase ?? "call that")
            }
            names[name] = prior
        default: break
        }
        return out
    }
}
