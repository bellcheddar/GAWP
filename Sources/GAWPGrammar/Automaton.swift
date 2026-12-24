import Foundation

/// Task 1.14 — grammar → decoding automaton.
///
/// LLM.md §2: constrained decoding is worth more than model scale. This exports the
/// grammar as a state machine the Python decoder masks logits against, so the model
/// **physically cannot** emit an invalid canonical statement.
///
/// The automaton is word-level: states are grammar positions, transitions are
/// vocabulary words or typed placeholders (`<number>`, `<measure>`, `<name>`).
public struct Automaton: Codable, Sendable, Equatable {

    public struct Transition: Codable, Sendable, Equatable {
        /// A literal word, or a placeholder of the form `<number>`, `<measure>`,
        /// `<name>`, `<identifier>`, `<percent>`, `<dimension>`, `<hex>`.
        public var symbol: String
        public var to: String
    }

    public struct State: Codable, Sendable, Equatable {
        public var name: String
        public var accepting: Bool
        public var transitions: [Transition]
    }

    public var version: String
    public var start: String
    public var states: [State]
    /// Terminal vocabulary, grouped so the Python side can pre-tokenise each group.
    public var vocabulary: [String: [String]]

    // MARK: construction

    /// Build the automaton from the live vocabulary tables, so it can never drift
    /// from the parser (LLM.md §8 risk 2).
    public static func build() -> Automaton {
        var states: [State] = []

        func st(_ name: String, accepting: Bool = false, _ t: [Transition]) {
            states.append(State(name: name, accepting: accepting, transitions: t))
        }
        func go(_ symbols: [String], _ to: String) -> [Transition] {
            symbols.map { Transition(symbol: $0, to: to) }
        }

        // start → verb
        //
        // **AND THE VERBLESS MEASUREMENTS, 2026-11-27.** `distance between
        // CA 10 and CA 20` is PyMOL's own `distance` command and the way a
        // person says it out loud; the parser rewrites it into `measure the
        // distance …`, which makes those four words legal openings. The
        // sync test caught the asymmetry immediately: a word the parser
        // accepts and the automaton cannot form is a sentence the
        // fine-tuned model can never emit, even though a user can type it.
        //
        // They go to `afterVerb`, where `measureKinds` is already a
        // transition, so the shape after them is the one `measure` has.
        let verbWords = Vocab.verbPhrases.map(\.0)
            + ["call that", "call those", Parser.callTheSelection, "work on"]
        let verblessMeasurements = Vocab.measureKinds.filter {
            !$0.contains(" ")
        }
        st("start", go(verbWords, "afterVerb")
           + go(verblessMeasurements, "afterVerb"))

        // afterVerb → object | modifier | end
        var afterVerb: [Transition] = []
        afterVerb += go(["the", "a", "an"], "afterArticle")
        afterVerb += go(Vocab.entityPhrases.map(\.0), "afterEntity")
        afterVerb += go(Vocab.referents.sorted(), "afterEntity")
        afterVerb += go(Vocab.flagFilters.sorted(), "afterVerb")      // adjectival
        afterVerb += go(["<identifier>", "<name>", "<number>"], "afterEntity")
        afterVerb += go(["the top", "the best", "the worst", "the first", "the last"], "afterVerb")
        afterVerb += go(Vocab.measureKinds, "afterEntity")
        st("afterVerb", afterVerb)

        st("afterArticle",
           go(Vocab.entityPhrases.map(\.0), "afterEntity")
           + go(["<identifier>", "<name>"], "afterEntity")
           + go(Vocab.flagFilters.sorted(), "afterArticle"))

        // afterEntity → filter | modifier | list | end
        var afterEntity: [Transition] = []
        afterEntity += go(["<identifier>", "<number>"], "afterEntity")   // chain lists
        afterEntity += go([",", "and", "or"], "afterEntity")
        afterEntity += go(Vocab.flagFilters.sorted(), "afterEntity")
        afterEntity += go(["not"], "afterNot")
        afterEntity += go(["in", "of", "named", "touching", "within", "more than",
                           "from", "with", "at frame", "at model", "at seed",
                           "at class", "when", "that moved", "mutated from",
                           "present in", "missing from"], "afterFilterHead")
        afterEntity += go(["as", "in", "by", "with", "to", "over", "between",
                           "about", "for", "at"], "afterModifierHead")
        st("afterEntity", accepting: true, afterEntity)

        st("afterNot", go(Vocab.flagFilters.sorted(), "afterEntity"))

        st("afterFilterHead",
           go(["<identifier>", "<name>", "<number>", "<measure>", "chain", "chains"],
              "afterEntity")
           + go(["the"], "afterFilterHead"))

        var afterMod: [Transition] = []
        afterMod += go(Vocab.stylePhrases, "afterEntity")
        afterMod += go(Vocab.hues + Vocab.neutrals, "afterEntity")
        afterMod += go(Vocab.steps, "afterMod")
        afterMod += go(["their", "the"], "afterMod")
        afterMod += go(Vocab.decorationHeads, "afterEntity")
        afterMod += go(Vocab.properties.map { Vocab.propertyDisplay[$0] ?? $0 }, "afterEntity")
        afterMod += go(["<identifier>", "<name>", "<number>", "<measure>",
                        "<percent>", "<dimension>", "<hex>"], "afterEntity")
        st("afterModifierHead", afterMod)
        st("afterMod", afterMod)

        var vocab: [String: [String]] = [
            "verbs": verbWords,
            "entities": Vocab.entityPhrases.map(\.0),
            "flags": Vocab.flagFilters.sorted(),
            "styles": Vocab.stylePhrases,
            "hues": Vocab.hues,
            "steps": Vocab.steps,
            "neutrals": Vocab.neutrals,
            "properties": Vocab.properties.map { Vocab.propertyDisplay[$0] ?? $0 },
            "decorations": Vocab.decorationHeads,
            "measureKinds": Vocab.measureKinds,
            "pronouns": Vocab.pronouns.sorted(),
            // `selection` is listed apart from the pronouns because
            // it is bound to a different thing: what `select` set,
            // not the last phrase mentioned (`Vocab.selectionNoun`).
            "referents": Vocab.referents.sorted(),
        ]
        vocab["placeholders"] = ["<number>", "<measure>", "<name>", "<identifier>",
                                 "<percent>", "<dimension>", "<hex>"]

        return Automaton(version: GAWPGrammar.specVersion,
                         start: "start", states: states, vocabulary: vocab)
    }

    public func json() throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try enc.encode(self), as: UTF8.self)
    }

    /// Word-level acceptance check, used to prove every corpus statement is
    /// reachable through the automaton (BUILD.md task 1.14 acceptance criterion).
    ///
    /// Memoised depth-first search over (state, word index). Multi-word terminals
    /// consume all their words in one transition.
    public func accepts(_ statement: String) -> Bool {
        let words = statement.split(separator: " ").map { $0.lowercased() }
        var seen = Set<String>()
        var stack: [(String, Int)] = [(start, 0)]

        while let (name, n) = stack.popLast() {
            let key = "\(name)#\(n)"
            if seen.contains(key) { continue }
            seen.insert(key)

            guard let state = states.first(where: { $0.name == name }) else { continue }
            if n == words.count {
                if state.accepting { return true }
                continue
            }

            for t in state.transitions {
                if t.symbol.hasPrefix("<") {
                    if matchesPlaceholder(t.symbol, words[n]) { stack.append((t.to, n + 1)) }
                    continue
                }
                let parts = t.symbol.split(separator: " ").map(String.init)
                guard n + parts.count <= words.count else { continue }
                if Array(words[n..<(n + parts.count)]) == parts {
                    stack.append((t.to, n + parts.count))
                }
            }
        }
        return false
    }

    private func matchesPlaceholder(_ sym: String, _ word: String) -> Bool {
        switch sym {
        case "<number>": return Double(word) != nil
        case "<measure>": return word.contains("Å") || word.contains("°")
        case "<percent>": return word.hasSuffix("%")
        case "<dimension>": return word.contains("x") && word.allSatisfy { $0.isNumber || $0 == "x" }
        case "<hex>": return word.hasPrefix("#")
        case "<identifier>", "<name>":
            return !word.isEmpty && !Vocab.articles.contains(word.lowercased())
        default: return false
        }
    }
}
