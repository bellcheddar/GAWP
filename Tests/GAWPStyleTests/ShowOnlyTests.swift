import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **`show only X` IS TWO STATEMENTS**, which is why it lives in the command
/// layer and not the parser. Fable called it "a real language decision" and
/// it is one: the sentence means hide everything else AND show the thing, and
/// no single GAWP statement says both. `Canon.parse` returns ONE statement;
/// `Echo.lines` has always been an array.
///
/// Before today it parsed as a thing called "only the ligand" and answered
/// *nothing in this structure is called 'only the ligand'* — honest, and
/// useless.
@Suite("show only")
struct ShowOnlyTests {

    @Test("it becomes a hide and a show, in that order")
    func twoStatements() {
        let lines = CommandLayer.showOnly("show only the ligand")
        #expect(lines == ["hide atoms not in the ligand", "show the ligand"],
                "got \(lines ?? [])")
        // **THE ORDER MATTERS.** Hide first, then show, so the thing asked
        // for is visible at the end whatever state it was in before.
        #expect(lines?.first?.hasPrefix("hide") == true)
    }

    @Test("the spellings people use")
    func spellings() {
        for line in ["show only the ligand", "show just the ligand",
                     "display only the ligand", "only show the ligand"] {
            #expect(CommandLayer.showOnly(line)?.count == 2,
                    "`\(line)` did not expand")
        }
    }

    /// **A STYLE BELONGS TO THE SHOW, NOT THE HIDE.** `show only the ligand
    /// as sticks` hides everything else and draws the ligand as sticks;
    /// hiding "the ligand as sticks" would be meaningless.
    @Test("a style goes with the show")
    func styleGoesWithTheShow() {
        #expect(CommandLayer.showOnly("show only the ligand as sticks")
                == ["hide atoms not in the ligand",
                    "show the ligand as sticks"])
    }

    @Test("an ordinary sentence is left alone")
    func notEveryShow() {
        #expect(CommandLayer.showOnly("show the ligand") == nil)
        #expect(CommandLayer.showOnly("show the protein as cartoon") == nil)
        #expect(CommandLayer.showOnly("only") == nil)
        #expect(CommandLayer.showOnly("show only") == nil)
        #expect(CommandLayer.showOnly("hide only the ligand") == nil,
                "`hide only` is not a shape GAWP claims to understand")
    }

    /// Both lines go into the script as themselves, so the figure is
    /// reproducible and a reader can see exactly what "only" meant.
    @Test("both lines are canonical GAWP")
    func bothLinesParse() throws {
        let lines = CommandLayer.showOnly("show only the ligand") ?? []
        for line in lines {
            let st = try Canon.parse(line)
            #expect(st.render() == line,
                    "`\(line)` is not canonical: renders as `\(st.render())`")
        }
    }

    /// And the whole thing through `compile`, which is the path the app and
    /// the CLI both take.
    @Test("compile returns both lines")
    func throughCompile() {
        let echo = CommandLayer.compile("show only the ligand")
        #expect(echo.lines.count == 2, "got \(echo.lines)")
        #expect(echo.problem == nil,
                "`show only the ligand` was refused: \(String(describing: echo.problem))")
    }
}
