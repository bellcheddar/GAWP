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
    ///
    /// **STILL THROWN, AND NO LONGER WHAT THE COMMAND BAR DOES.** Since
    /// 2026-11-27 `zoom in` means a fifth closer, resolved against the live
    /// camera by `CommandLayer.relativeZoom` and written into the script as
    /// `zoom the view to <N> angstroms`. The parser is what reads a FILE, and
    /// a file has no camera to be relative to, so this refusal is what a
    /// relative line in a `.gawp` file gets — along with `pan left`, whose
    /// step size nobody has chosen.
    case relativeCameraMove(String, instead: String)
    /// **A SENTENCE THAT MEANS TWO STATEMENTS.**
    ///
    /// `show only the ligand` is a hide and a show. The command bar expands
    /// it, because `Echo.lines` is an array; a STATEMENT cannot be two
    /// statements, so a script file containing that line had it read as a
    /// thing called "only the ligand" — parsed, resolved to nothing, and
    /// until this session said nothing.
    ///
    /// The message names both lines, so somebody writing a script by hand
    /// is told exactly what to write instead of being told no.
    case meansTwoStatements(String, first: String, second: String)
    /// **A MEASUREMENT NAMED WITHOUT THE TWO THINGS IT IS BETWEEN.**
    ///
    /// `show hydrogen bonds` is a real request and not a sentence: a
    /// hydrogen bond is between two things, and GAWP will not pick them.
    /// `show the hydrogen bonds between the ligand and the protein` is a
    /// measurement and is rewritten into one (see `rewriteShowAMeasurement`),
    /// which draws the dashed lines and records the criteria that produced
    /// them — §3's whole argument, since PyMOL, ChimeraX and PISA report
    /// different counts for the same structure.
    ///
    /// The message names the form, because a refusal that does not is where
    /// a user stops.
    case measurementNeedsTwo(String, kind: String)

    /// **TOO MANY NOUN PHRASES JOINED BY `and` IN ONE SENTENCE.**
    ///
    /// Each one costs a frame of the parser's lookahead, so a long enough
    /// chain overflows the stack — and a crash is not a refusal. The limit
    /// is far beyond anything a person types and the message names the
    /// shorter sentence, which is also the one GAWP writes for itself:
    /// §5's list, `residues 45 and 46 and 47 of chain A`, is ONE noun
    /// phrase and has no limit worth stating.
    case tooManyConjuncts(limit: Int)

    /// **A SENTENCE THAT IS FINISHED AND HAS MORE WORDS AFTER IT.**
    ///
    /// Reads exactly like `expected` and differs in one thing: no further
    /// word can repair it. `call that the rim in` is not the start of
    /// anything; `select residues more` is the start of `more than`. The
    /// constrained-decoding mask (`Continuations.viability`) has to tell
    /// the two apart, and it guesses from the word the parser stopped at —
    /// a preposition reads as "a clause is opening". For these refusals
    /// that guess is wrong every time, and a mask that calls a dead prefix
    /// viable lets a decoder walk into it and never get out.
    /// **A COLOURING BY SOMETHING THAT IS NOT A COLOURING.**
    ///
    /// `colour the protein by bananas` parsed, canonicalised unchanged and
    /// was written into the script. The figure then came out in whatever
    /// the load default had chosen, with nothing said about the line — the
    /// author asked for a colouring and got identity. §4 rule ② exists
    /// because an uninterpretable figure is worse than no figure, and a
    /// figure that quietly ignores a statement is the same fault earlier in
    /// the pipeline.
    ///
    /// **THE SLOT STAYS OPEN FOR EVERYTHING THAT IS NOT A COLOURING.**
    /// `compare the models by RMSD` and §12.3's `show the top 5 predictions
    /// by ipTM as cartoon` name data `ColourProperty` does not own, and
    /// Marc's 2026-12-18 `props: build-four-drop-two` ruling moved ipTM and
    /// pTM out of the colouring list while leaving them sayable as
    /// rankings. So the test is not the verb: it is whether the `by` will
    /// decide a COLOUR, which `show` does only when the object carries no
    /// count.
    ///
    /// The message offers the list, because a refusal that does not name
    /// the answers is where a user stops — the same rule `unknownRamp` was
    /// fixed to follow the same day after naming six of thirteen.
    case notAColouring(String, said: String)
    case nothingMayFollow(String, got: String)
    /// **WHICH LINE, AND WHAT IT SAID.**
    ///
    /// A script is many statements and the grammar's errors name none of
    /// them: `Expected end of statement, found "K".` is exact about the
    /// word and silent about where. Opening a six-line script in the app
    /// said only *"… is not a valid GAWP script"*, because `openScript`
    /// wrote `try?` and threw the reason away — so the reader got neither
    /// the line nor the reason. Seen from the outside on 2026-12-14, on a
    /// script written by hand with one bad statement in it.
    indirect case onLine(number: Int, text: String, GrammarError)

    public var description: String {
        switch self {
        case .onLine(let n, let text, let why):
            return "Line \(n), \"\(text)\": \(why.description)"
        case .nothingMayFollow(let want, let got):
            return "Expected \(want), found \"\(got)\"."
        case .tooManyConjuncts(let limit):
            return "More than \(limit) things joined by \"and\" in one "
                     + "statement. Residues of the same chain go in one "
                     + "phrase — `select residues 45 and 46 and 47 of chain "
                     + "A` — which has no such limit; or name the set once "
                     + "with `call … ` and use the name."
        case .meansTwoStatements(let said, let first, let second):
            return "\"\(said)\" is two statements, and a line is one. Write:"
                     + "\n  \(first)\n  \(second)"
        case .notAColouring(let sentence, let said):
            return "\"\(sentence)\" colours by \"\(said)\", which is not "
                     + "a colouring GAWP knows, so the figure would come out "
                     + "in whatever colour it already had. Pick one of: "
                     + "\(ColourProperty.names.joined(separator: ", ")). To "
                     + "RANK by \"\(said)\" rather than colour by it, give "
                     + "the object a count — `show the top 5 … by \(said)`."
        case .measurementNeedsTwo(let said, let kind):
            return "\"\(said)\" names a measurement without the two things "
                     + "it is between, and GAWP will not choose them. Say "
                     + "\"measure \(kind) between <this> and <that>\" — for "
                     + "example `measure \(kind) between the ligand and the "
                     + "protein`. The dashed lines are drawn and the criteria "
                     + "that produced them travel with the figure."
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
