import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **`show the protein as cartoon by B-factor` COLOURED NOTHING**, found
/// 2026-12-31 by looking at a surface that should have been red and blue.
///
/// The sentence parsed and canonicalised. The parser had read the clause
/// as a colouring since 2026-12-20 and the legend walk treated it as one;
/// the scene recorded it as a ranking, which does nothing without a count.
/// And `Defaults` saw a sentence that colours the protein and withheld the
/// opening look's colouring — so the figure was a plain grey cartoon.
@Suite("show … by a property colours, as colour … by it does")
struct ShowByPropertyTests {

    private func scene(_ lines: String...) throws -> SceneState {
        var scene = SceneState()
        for line in lines { _ = scene.apply(try Canon.parse(line)) }
        return scene
    }

    @Test("the scheme is on the selection", arguments: [
        ("show the protein as cartoon by B-factor", "the protein", "B-factor"),
        ("show the protein as surface by electrostatics", "the protein",
         "electrostatics"),
        ("show the protein as cartoon coloured by chain", "the protein",
         "chain"),
        ("show chain I as sticks by element", "chain I", "element"),
    ])
    func coloured(_ said: String, _ key: String, _ scheme: String) throws {
        let s = try scene(said)
        #expect(s.colourSchemes[key] == scheme,
                "\(String(describing: s.colourSchemes[key]))")
        #expect(s.styles[key] != nil, "and it is still shown")
    }

    @Test("and it is the scheme `colour` would have put there")
    func theSame() throws {
        let shown = try scene("show the protein as cartoon by B-factor from 0 to 60")
        let coloured = try scene("show the protein as cartoon",
                                 "colour the protein by B-factor from 0 to 60")
        #expect(shown.colourSchemes == coloured.colourSchemes)
        #expect(shown.colourRanges == coloured.colourRanges)
        #expect(shown.colourRanges["the protein"] == 0...60)
    }

    @Test("a scheme replaces a flat colour, as it does for `colour`")
    func replacesFlat() throws {
        let s = try scene("colour the protein in red",
                          "show the protein as cartoon by chain")
        #expect(s.colours["the protein"] == nil)
        #expect(s.colourSchemes["the protein"] == "chain")
    }

    /// The control: with a count the clause is a ranking — the five
    /// residues with the highest B-factor — and colours nothing.
    @Test("with a count it is a ranking, and colours nothing")
    func ranked() throws {
        let s = try scene("show the top 5 residues by B-factor as sticks")
        #expect(s.colourSchemes.isEmpty, "\(s.colourSchemes)")
        #expect(s.rankingBy.values.contains("B-factor"), "\(s.rankingBy)")
    }

    @Test("and a show with no such clause changes no colouring")
    func untouched() throws {
        let s = try scene("colour the protein by chain",
                          "show the protein as surface")
        #expect(s.colourSchemes["the protein"] == "chain")
    }
}
