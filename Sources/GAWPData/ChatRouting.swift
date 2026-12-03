import Foundation

/// **A TYPED LINE IS EITHER A COMMAND OR A QUESTION, AND THE GRAMMAR
/// DECIDES WHICH.**
///
/// Marc, 2026-12-02, on the first margin tab: the chat answers questions
/// like *"What is the molecular weight of this protein?"* **and** *"it will
/// also function like the current command panel for driving the main
/// structure on the canvas"*. One box, two jobs, so something has to route.
///
/// **THE RULE IS THE VERB LIST, because that list is closed.** `GRAMMAR.md`
/// §4 fixes the verbs a statement may begin with, and `Verb` is the enum
/// that holds them. A line starting with one of them is a command and goes
/// to the same funnel the command bar uses — §1 allows no state change
/// without a script line, and that holds for a line typed into a chat box
/// exactly as it holds for one typed into the bar.
///
/// Anything else is a question for the fact index. Getting this backwards
/// matters: `show me the cysteines` and `how many cysteines` both mention
/// cysteine, and only one of them is asking.
public enum ChatRouting: Sendable, Equatable {
    /// Run it: it begins with a verb, so the grammar owns it.
    case command(String)
    /// Ask the fact index.
    case question(String)
    /// Nothing was typed.
    case nothing

    /// The words a statement may begin with, lowercased. Derived from the
    /// grammar's own enum rather than copied, because a list copied here
    /// is a list that will be corrected in one place.
    public static func route(_ line: String, verbs: Set<String>)
        -> ChatRouting {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .nothing }
        // **A QUESTION MARK OVERRIDES THE VERB.** "show me the cysteines?"
        // is asking, and the only signal that separates it from "show the
        // cysteines" is the mark the writer put there deliberately.
        if trimmed.hasSuffix("?") { return .question(trimmed) }
        let first = trimmed.lowercased()
            .split(whereSeparator: { !$0.isLetter })
            .first.map(String.init) ?? ""
        return verbs.contains(first) ? .command(trimmed) : .question(trimmed)
    }
}
