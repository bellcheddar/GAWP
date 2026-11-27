/// GRAMMAR.md §6 — "errors propose, never guess". Every failure names what it saw.
public enum GrammarError: Error, Equatable, CustomStringConvertible {
    case unknownWord(String)
    case unknownVerb(String)
    case nestedBoolean(String)
    case danglingReference(String)
    case expected(String, got: String)
    case unexpectedEnd(String)
    case malformedBinding(String)
    /// **A RELATIVE CAMERA MOVE, WHICH GAWP'S SENTENCES CANNOT SAY.**
    ///
    /// `zoom in`, `zoom out`, `pan left`, `move closer`. GAWP's camera
    /// statements are absolute — `zoom the view to 19.8 angstroms`, `pan the
    /// view to 1 2 3` — because a figure's script has to reproduce the
    /// figure, and a relative step only means something if you know where
    /// the camera already was.
    ///
    /// This exists because the refusal without it was WORSE THAN A
    /// REFUSAL: `zoom` is a synonym for `look at`, so `zoom in` parsed as
    /// `look at in` — a sentence about a thing called "in" — rendered back
    /// unchanged and selected nothing. The message names the form that
    /// works, because somebody typing `zoom in` can be told what to type
    /// instead.
    case relativeCameraMove(String, instead: String)

    public var description: String {
        switch self {
        case .relativeCameraMove(let said, let instead):
            return "GAWP's camera sentences are absolute, so \"\(said)\" has "
                     + "no size. Say \"\(instead)\" — a script has to be able "
                     + "to reproduce the figure, and a relative step only "
                     + "means something if you know where the camera was."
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
