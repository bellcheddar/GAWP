import Testing
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **`use deuteranopia vision` — the accessibility check, sayable.**
///
/// GAWP has had the Viénot–Brettel–Mollon simulation since 2026-11-20 and
/// no way to ask for it in the language: a `--simulate` flag and a menu
/// toggle, neither of which a script could record. So a figure could not
/// say it had been checked and a collaborator could not re-run the check by
/// replaying it. Marc asked for the statement on 2026-12-18.
@Suite struct VisionStatementTests {

    private func lens(_ line: String) throws -> ColourVision?? {
        VisionStatements.lens(of: try Canon.parse(line))
    }

    @Test(arguments: ["protanopia", "deuteranopia", "tritanopia"])
    func eachLensIsNamed(_ name: String) throws {
        let got = try lens("use \(name) vision")
        #expect(got ?? nil == ColourVision(rawValue: name),
                "`use \(name) vision` must name that lens")
    }

    /// **`.some(nil)` AND `nil` ARE DIFFERENT ANSWERS.** One says "this
    /// statement asks for no lens", the other says "this statement is not
    /// about vision". A caller that flattened them would turn every style
    /// sheet in every script into a lens reset.
    @Test func normalIsALensStatementThatAsksForNone() throws {
        let off = try lens("use normal vision")
        #expect(off != nil, "`use normal vision` IS a vision statement")
        #expect(off ?? ColourVision.protanopia == nil,
                "and the lens it asks for is none")

        let sheet = try lens("use the Elora style")
        #expect(sheet == nil, "a style sheet is not a vision statement")
        let view = try lens("use the closed view")
        #expect(view == nil, "a saved view is not a vision statement")
    }

    /// R2: a lens GAWP cannot read must be loud, and must not be mistaken
    /// for a missing style sheet — a true sentence about the wrong thing.
    @Test func anUnknownLensIsRecognisedAsALensAndRefused() throws {
        let st = try Canon.parse("use banana vision")
        #expect(VisionStatements.namesAVision(st),
                "it ends in `vision`, so the fault is the lens and not a missing sheet")
        #expect(VisionStatements.lens(of: st) == nil,
                "and it names no lens GAWP has")
    }

    @Test func theNounIsWhatDistinguishesIt() throws {
        #expect(try lens("use deuteranopia vision") != nil)
        #expect(VisionStatements.namesAVision(
            try Canon.parse("use the deuteranopia style")) == false,
                "a sheet called deuteranopia is still a sheet")
    }

    /// The list a help page or the web site renders comes from the enum, so
    /// a page cannot advertise a lens the viewer does not have.
    @Test func theNamesComeFromTheEnum() {
        #expect(VisionStatements.allNames
                == ColourVision.allCases.map(\.rawValue) + ["normal"],
                "got \(VisionStatements.allNames)")
    }

    /// Case is not meaning: a capital must reach the same lens.
    @Test func caseDoesNotMatter() throws {
        #expect(try lens("use Deuteranopia vision") ?? nil == .deuteranopia)
    }
}
