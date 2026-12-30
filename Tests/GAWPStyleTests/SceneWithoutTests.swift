import Testing
import GAWPGrammar
@testable import GAWPStyle

/// **`without shadows` TAKES SHADOWS OFF — Marc's ruling of 2026-12-30.**
///
/// The sentence parsed for months and did the opposite of nothing. The
/// scene stored the word `without shadows`; the trace asked whether the
/// set contained `shadows` exactly and so ignored it, and the pen passes
/// asked `hasSuffix(" outlines")` and so read `without outlines` as a
/// request FOR outlines. Three suites pinned the refusal that followed
/// from it. These hold what replaced the refusal.
@Suite("without a decoration · the scene takes the pass off")
struct SceneWithoutTests {

    func scene(_ lines: [String]) throws -> SceneState {
        var scene = SceneState()
        for line in lines { _ = scene.apply(try Canon.parse(line)) }
        return scene
    }

    func asked(_ scene: SceneState) -> Set<String> {
        scene.decorations.values.reduce(into: Set<String>()) {
            $0.formUnion($1)
        }
    }

    @Test("a pass asked for and then taken off is not in the scene",
          arguments: ["shadows", "outlines", "ambient occlusion"])
    func takenOff(_ pass: String) throws {
        let on = try scene(["show atoms with \(pass)"])
        #expect(asked(on).contains(pass),
                "the control: `with \(pass)` puts \(pass) in the scene")
        let off = try scene(["show atoms with \(pass)",
                             "show atoms without \(pass)"])
        #expect(!asked(off).contains { $0 == pass || $0.hasSuffix(" \(pass)") },
                "after `without \(pass)` the scene holds \(asked(off))")
        #expect(off.withheld == [pass])
    }

    /// The default asks for shadows on one subject and the author takes
    /// them off on another. A pass is drawn over the whole figure, so it
    /// is taken off the whole figure.
    @Test("off for one subject is off for the figure")
    func figureWide() throws {
        let s = try scene(["show the protein as cartoon with shadows",
                           "show the ligand as sticks with shadows",
                           "show everything without shadows"])
        #expect(asked(s).isEmpty, "still asked for: \(asked(s))")
    }

    @Test("and asking again puts it back")
    func putBack() throws {
        let s = try scene(["show atoms with outlines",
                           "show atoms without outlines",
                           "show atoms with outlines"])
        #expect(asked(s).contains("outlines"))
        #expect(s.withheld.isEmpty)
    }

    /// **SWITCHING A PASS IS NOT SHOWING THE ATOMS.** The object of
    /// `show atoms with outlines` is a default nobody typed, and the
    /// renderer un-hid 103 waters on the strength of it.
    @Test("a pass switch is a statement about the figure", arguments: [
        ("show atoms with outlines", true),
        ("show atoms without shadows", true),
        ("show atoms with flat lighting", true),
        ("show atoms with ambient occlusion", true),
        ("show atoms", false),
        ("show atoms as sticks with outlines", false),
        ("show the water with shadows", false),
        ("show the protein as cartoon without arrows", false),
        ("show atoms with hydrogens", false),
    ])
    func figureStatements(_ line: String, _ expected: Bool) throws {
        let st = try Canon.parse(line)
        #expect(SceneState.isFigureStatement(st) == expected,
                "\(line) → \(st.render())")
    }

    /// A material alone sets the material and leaves the colour, which
    /// is why the legend that describes the colours survives it.
    @Test("a material with no colour changes the material only")
    func materialOnly() throws {
        let s = try scene(["colour the protein in red",
                           "colour the protein in glossy"])
        #expect(s.materials["the protein"] == "glossy")
        #expect(s.colours["the protein"] == "red",
                "the colour was \(s.colours["the protein"] ?? "nil")")
        #expect(SceneState.splitMaterial(["glossy"]).colour == nil)
        #expect(SceneState.splitMaterial(["glossy grey"]).colour == "grey")
    }

    /// **`without arrows` IS NOT A PASS, AND IS STORED.** It is a cartoon
    /// option kept under that spelling and read by `Decoration`; taking it
    /// out of the set, as the first draft of this change did for every
    /// `without`, would have switched the arrows back on.
    @Test("a cartoon option said with `without` is still stored")
    func cartoonOptionsStay() throws {
        let s = try scene(["show the protein as cartoon without arrows"])
        #expect(asked(s).contains("without arrows"),
                "the scene holds \(asked(s))")
        #expect(s.withheld.isEmpty)
    }
}
