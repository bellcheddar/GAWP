// **`with ambient occlusion`: a phrase three places knew and the parser
// refused.**
//
// `Decoration.ambientOcclusion` carries it, `Style.canonical` renders it,
// the completions offer it — and `GrammarVocabulary.decorations` did not
// list it, so it came back as "neither a decoration GAWP draws nor a
// filter it computes". A phrase the app suggests and the parser rejects
// is worse than one it has never heard of.
//
// It selects `Lighting.ambientOnly`, which has worked since STYLE.md §6
// and could be reached only through the CLI's `--lighting` flag. The app
// has no flags, so the app could not ask for it at all.

import Testing
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

@Suite("ambient occlusion is a decoration the figure can be asked for")
struct AmbientOcclusionTests {

    private func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { s.apply(try Canon.parse(l)) }
        return s
    }

    @Test("the parser takes it")
    func parses() throws {
        let st = try Canon.parse("show the protein as surface with ambient occlusion")
        #expect(UnknownClause.refusal(for: st) == nil,
                "refused: \(UnknownClause.refusal(for: st) ?? "")")
    }

    @Test("it asks for the tracer, because a raster frame has no occlusion")
    func wantsTracing() throws {
        let s = try scene(["show the protein as surface with ambient occlusion"])
        #expect(TracedFigure.wanted(s))
    }

    @Test("and it picks the lighting with no key light in it")
    func picksAmbientOnly() throws {
        let s = try scene(["show the protein as surface with ambient occlusion"])
        #expect(TracedFigure.lighting(s) == .ambientOnly)
    }

    /// The control: everything else is still lit three-point, including
    /// the `with shadows` that every figure opens with.
    @Test("shadows alone still light it three-point")
    func shadowsStayThreePoint() throws {
        let s = try scene(["show the protein as surface with shadows"])
        #expect(TracedFigure.wanted(s))
        #expect(TracedFigure.lighting(s) == .threePoint)
    }

    @Test("and an undecorated figure asks for no trace at all")
    func plainFigure() throws {
        let s = try scene(["show the protein as surface"])
        #expect(!TracedFigure.wanted(s))
        #expect(TracedFigure.lighting(s) == .threePoint)
    }

    /// **THE EXPOSURE ASSUMED A KEY LIGHT CARRIED THE FIGURE.**
    ///
    /// 1.45 puts an open face lit by the key at the colour's own
    /// brightness. With no key the whole budget goes to the sky, which put
    /// the sky at 2.3 and a first bounce reaching it at 1.28 of the
    /// albedo: most of the surface clipped to white, and what clips cannot
    /// show a gradient. The one mode whose whole purpose is reading shape
    /// by occlusion came out flat.
    @Test("a rig with no directional light is not over-exposed")
    func ambientOnlyIsNotOverExposed() {
        let i = Lighting.ambientOnly.intensities
        #expect(i.key == 0 && i.fill == 0,
                "ambient only has a directional light: \(i)")
        let lit = Lighting.threePoint.intensities
        #expect(lit.key > 0, "three point has no key: \(lit)")
    }
}
