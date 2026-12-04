import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **THE HELP PAGE'S "COMPLETE LIST OF ALL GRAMMAR" MUST BE COMPLETE.**
///
/// Marc, 2026-12-03 asked for *"a complete list of all grammar with
/// example commands for each"*. A hand-written list is complete the day
/// it is written; this one is `Verb.allCases`, and these tests are what
/// stop it quietly becoming a list of most of them.
@Suite("the help page's grammar list")
struct HelpContentTests {

    /// **EVERY VERB, NOT MOST OF THEM.**
    @Test("every verb in the language has a row")
    func everyVerb() {
        let rows = HelpContent.grammar()
        #expect(rows.count == Verb.allCases.count,
                "\(rows.count) rows for \(Verb.allCases.count) verbs")
        let listed = Set(rows.map(\.verb))
        for v in Verb.allCases {
            #expect(listed.contains(v.canonical),
                    "`\(v.canonical)` is missing from the help page")
        }
    }

    /// **AND EACH EXAMPLE REALLY USES THE VERB IT IS FILED UNDER.**
    ///
    /// Filing `colour the protein by chain` under `show` would be a
    /// plausible wrong answer — the kind R2 names — and nothing on the
    /// page itself would look wrong to a reader.
    @Test("an example parses, and parses to its own verb")
    func examplesUseTheirVerb() throws {
        for row in HelpContent.grammar() {
            guard let example = row.example else { continue }
            let parsed = try Canon.parse(example)
            #expect(parsed.verb.canonical == row.verb,
                    "`\(example)` is filed under \(row.verb) but parses as \(parsed.verb.canonical)")
        }
    }

    /// **A VERB WITH NO EXAMPLE IS STILL LISTED**, with the gap stated.
    /// Dropping it would make the list silently incomplete, which is the
    /// one outcome worse than an admitted gap.
    @Test("a verb with no menu sentence keeps its row")
    func gapsAreKept() {
        let rows = HelpContent.grammar()
        let withoutExample = rows.filter { $0.example == nil }
        // Not an assertion that there are none — there are, and the page
        // says so. The assertion is that they are still rows.
        for row in withoutExample {
            #expect(!row.verb.isEmpty)
        }
        #expect(rows.count == Verb.allCases.count,
                "a verb was dropped for having no example")
    }

    /// The order is the verb's spelling, so the page is the same twice
    /// running and a reader can find a verb in it. Declaration order is
    /// the order features were added, which means nothing to a reader.
    @Test("the list is in a stable, findable order")
    func stableOrder() {
        let once = HelpContent.grammar().map(\.verb)
        let twice = HelpContent.grammar().map(\.verb)
        #expect(once == twice, "two calls gave two different pages")
        #expect(once == once.sorted(), "the list is not in verb order")
    }

    /// Six panels, because Marc asked for six and the margin draws six.
    @Test("the six panels are described")
    func sixPanels() {
        #expect(HelpContent.panels.count == 6,
                "\(HelpContent.panels.count) panels described")
        for panel in HelpContent.panels {
            #expect(!panel.title.isEmpty)
            #expect(panel.says.count > 40,
                    "`\(panel.title)` is described in \(panel.says.count) characters, which is not a description")
        }
    }
}
