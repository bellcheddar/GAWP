import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE RULER'S BUTTONS AND THE SCRIPT HAVE TO AGREE ON SPELLING.**
///
/// `SequenceColouring.structureStatement` is the sentence a button writes,
/// and the row now reads that map BACKWARDS to find out which button the
/// script's own colour statement corresponds to — it compares the card's
/// line to the statement by string equality.
///
/// That makes the spelling load-bearing in a way it was not before. A
/// statement that is not already in canonical form would be rewritten the
/// moment it was submitted, the comparison would never match again, and
/// the row would simply never follow the figure. Nothing would fail; the
/// feature would be absent.
@Suite("The ruler's statements are canonical, or the row never follows")
struct RulerStatementTests {

    @Test("every button's sentence is its own canonical form",
          arguments: SequenceColouring.allCases)
    func statementsAreCanonical(_ mode: SequenceColouring) throws {
        guard let line = mode.structureStatement else { return }
        let canonical = try Canon.statement(line)
        #expect(canonical == line, """
            the \(mode.label) button writes `\(line)` and GAWP stores that \
            as `\(canonical)`, so a script card will never compare equal \
            to the button's own sentence and the row will never follow the \
            figure
            """)
    }

    /// Reading a map backwards needs it to be injective. Two buttons
    /// sharing a sentence would make `first(where:)` pick by declaration
    /// order, which is not a decision anybody made.
    @Test("no two buttons write the same sentence")
    func theInverseIsUnambiguous() {
        var seen: [String: SequenceColouring] = [:]
        for mode in SequenceColouring.allCases {
            guard let line = mode.structureStatement else { continue }
            if let other = seen[line] {
                Issue.record("""
                    \(mode.label) and \(other.label) both write `\(line)`, \
                    so the row cannot tell which button the script means
                    """)
            }
            seen[line] = mode
        }
        #expect(seen.count == SequenceColouring.allCases.count - 1, """
            \(seen.count) of \(SequenceColouring.allCases.count) modes \
            write a sentence; exactly one — Figure Colours — should write \
            none, because it means "mirror whatever the script says"
            """)
    }

    /// The one that must stay nil, since it has nothing to impose.
    @Test("Figure Colours imposes nothing")
    func figureImposesNothing() {
        #expect(SequenceColouring.figure.structureStatement == nil)
    }
}
