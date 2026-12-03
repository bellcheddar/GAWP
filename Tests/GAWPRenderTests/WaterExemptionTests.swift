import Testing
@testable import GAWPRender

/// **A CLICK IS NOT A STATEMENT ABOUT WATER.**
///
/// Waters draw at the non-bonded radius unless a style names them, because
/// `show water as spheres` is a thing people mean and the bigger radius is
/// the point of saying it.
///
/// Clicking a water writes `show residue 305 of chain A as sticks` — also a
/// style, also touching a water — so the exemption fired and that water
/// jumped to its full van der Waals radius: six times the area, from a click
/// that was asking about it rather than restyling it.
///
/// **Marc reported this three times.** The first repair stopped one click
/// resizing EVERY water in the structure and left the clicked one resizing,
/// which is what he kept seeing. This is the rule that separates the two.
@Suite("which styles exempt a water from its non-bonded radius")
struct WaterExemptionTests {

    /// A sentence naming water as a class means the bigger radius.
    @Test("a class noun exempts")
    func classNouns() {
        for key in ["water", "the water", "the solvent", "atoms",
                    "the protein", "everything", "chain A"] {
            #expect(SceneRenderer.styleExemptsWater(key: key),
                    "'\(key)' no longer exempts, so `show water as spheres` draws them small")
        }
    }

    /// A residue phrase names one molecule and says nothing about how
    /// water should be drawn.
    @Test("a residue phrase does not exempt")
    func residuePhrases() {
        for key in ["residue 305 of chain A", "residue 635 of chain E",
                    "residues 10 to 20", "residue 1",
                    "Residue 305 of chain A"] {
            #expect(!SceneRenderer.styleExemptsWater(key: key),
                    "'\(key)' exempts, so clicking a water makes it six times bigger")
        }
    }

    /// Whitespace is not meaning.
    @Test("padding does not change the answer")
    func padded() {
        #expect(!SceneRenderer.styleExemptsWater(key: "  residue 305 of chain A  "))
        #expect(SceneRenderer.styleExemptsWater(key: "  water  "))
    }
}
