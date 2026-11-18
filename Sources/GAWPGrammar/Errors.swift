/// GRAMMAR.md §6 — "errors propose, never guess". Every failure names what it saw.
public enum GrammarError: Error, Equatable, CustomStringConvertible {
    case unknownWord(String)
    case unknownVerb(String)
    case nestedBoolean(String)
    case danglingReference(String)
    case expected(String, got: String)
    case unexpectedEnd(String)
    case malformedBinding(String)

    public var description: String {
        switch self {
        case .unknownWord(let w):
            return "I don't know the word \"\(w)\"."
        case .unknownVerb(let w):
            return "\"\(w)\" is not one of the \(Verb.allCases.count) "
                     + "verbs (GRAMMAR.md §4)."
        case .nestedBoolean(let s):
            return """
            Nested boolean logic is not part of the grammar (GRAMMAR.md §5.2): \"\(s)\".
            Filters intersect by juxtaposition; build complex logic as named steps.
            """
        case .danglingReference(let r):
            return "\"\(r)\" has nothing to refer to yet. Select something first."
        case .expected(let want, let got):
            return "Expected \(want), found \"\(got)\"."
        case .unexpectedEnd(let want):
            return "Statement ended while expecting \(want)."
        case .malformedBinding(let s):
            return "Malformed frozen binding: \"\(s)\"."
        }
    }
}
