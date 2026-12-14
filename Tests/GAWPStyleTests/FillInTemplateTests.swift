// **THE TEST THAT `treeTemplates` WAS WRITTEN FOR, AND THAT NOBODY
// WROTE.**
//
// `MenuCatalogue.treeTemplates` carries the doc comment "Every fill-in
// template, for the test that checks each becomes a sentence when its
// blank is filled." There was no such test. `MenuEntry.commands` returns
// `[]` for `.fillIn` with the comment that a template "is deliberately
// not offered for parsing. `fillInTemplates` covers them" — and
// `fillInTemplates` does not exist under that name either.
//
// So every `.fillIn` in the menus shipped unparsed and unchecked: a
// template whose blank sits in the wrong place, or whose words stopped
// being grammar, would reach a user as a menu item that refuses the
// moment they fill it in.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("a fill-in becomes a sentence when its blank is filled")
struct FillInTemplateTests {

    /// What a user might reasonably type into a blank. A template passes
    /// on ANY of these, because the blanks ask for different things — a
    /// B-factor, a contour in sigma, a colour. The point is not which
    /// filler fits but that SOME ordinary filler does: a template no
    /// filler completes is broken grammar, whatever the user types.
    static let fillers = ["30", "2", "1.5", "deep blue", "the ligand",
                          "A", "grey 50"]

    @Test("every template in the menus", arguments: MenuCatalogue.treeTemplates)
    func fillingTheBlankGivesASentence(_ template: String) {
        #expect(template.contains("____"),
                "`\(template)` is listed as a fill-in and has no blank to fill")
        let worked = Self.fillers.filter { f in
            (try? Canon.parse(
                template.replacingOccurrences(of: "____", with: f))) != nil
        }
        let tried = Self.fillers.joined(separator: ", ")
        #expect(!worked.isEmpty,
                "no ordinary filler completes `\(template)`: tried \(tried)")
    }

    /// The control. Without it the suite above passes on an empty list,
    /// which is what it would have done on the day `treeTemplates` was
    /// written and every `.fillIn` could have been deleted unnoticed.
    @Test("and the menus have fill-ins at all")
    func thereAreTemplates() {
        #expect(MenuCatalogue.treeTemplates.count >= 2,
                "only \(MenuCatalogue.treeTemplates.count) fill-in(s) in the menus")
    }
}
