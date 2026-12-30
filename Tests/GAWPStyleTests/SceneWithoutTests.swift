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

    /// **ONE RIG, THE LAST SAID.** Two were kept in a `Set` and the
    /// renderer took whichever the process's hash seed put first — one
    /// script, two figures. The count is what a single process can
    /// assert; the six-run comparison is in BENCHMARKS.md.
    @Test("a second lighting rig replaces the first, in either order",
          arguments: [("flat", "three point"), ("three point", "flat"),
                      ("rim", "dramatic")])
    func oneLightingRig(_ first: String, _ last: String) throws {
        let s = try scene(["show atoms with \(first) lighting",
                           "show everything with \(last) lighting"])
        let rigs = s.decorations.values.flatMap { $0 }
            .filter { $0.hasSuffix(" lighting") }
        #expect(rigs == ["\(last) lighting"], "\(s.decorations)")
    }

    /// **A REFERENT IS PUT BACK WHEREVER IT STANDS.** Only an object
    /// that WAS the referent used to be resolved; `atoms not in it` went
    /// to the renderer as written, where nothing is selected.
    @Test("a referent is resolved alone and at the end of a phrase",
          arguments: [
        ("selection", "the ligand"), ("it", "chain E"), ("them", "chain E"),
        ("atoms not in the selection", "atoms not in the ligand"),
        ("atoms not in selection", "atoms not in the ligand"),
        ("atoms not in it", "atoms not in chain E"),
        ("residues within 4 Å of it", "residues within 4 Å of chain E"),
        // Nothing to resolve, and nothing that only looks like it.
        ("the ligand", "the ligand"), ("chain E", "chain E"),
    ])
    func referents(_ raw: String, _ wanted: String) {
        #expect(SceneState.resolvingReferent(
            raw, selected: "the ligand", antecedent: "chain E") == wanted)
    }

    @Test("unbound, the word is left for the engine to refuse",
          arguments: ["selection", "it", "atoms not in it",
                      "atoms not in the selection"])
    func unboundReferents(_ raw: String) {
        #expect(SceneState.resolvingReferent(
            raw, selected: nil, antecedent: nil) == raw)
    }

    /// `invert the selection` is `select atoms not in it`, and is about
    /// the selection whatever was last shown.
    @Test("a select reads the selection for its pronoun")
    func aSelectReadsTheSelection() throws {
        #expect(SceneState.resolvingReferent(
            "atoms not in it", selected: "the ligand", antecedent: "chain E",
            selecting: true) == "atoms not in the ligand")
        let s = try scene(["select the ligand", "show chain I as sticks",
                           "select atoms not in it"])
        #expect(s.selected == "atoms not in the ligand")
        // And what is stored for a colour is the resolved phrase.
        let c = try scene(["select the ligand",
                           "colour atoms not in the selection in black"])
        #expect(c.colours["atoms not in the ligand"] == "black",
                "\(c.colours)")
    }

    /// A size is held where the renderer reads it, is a figure
    /// statement — so replaying it does not un-hide the atoms it is
    /// written on — and is not left among the decorations.
    @Test("a stick radius is a figure setting, not a decoration of atoms")
    func stickRadiusIsAFigureSetting() throws {
        let s = try scene(["show the ligand as sticks",
                           "show atoms with stick radius 0.3"])
        #expect(s.stickRadius == 0.3)
        #expect(SceneState.isFigureStatement(
            try Canon.parse("show atoms with stick radius 0.3")))
        #expect(!s.decorations.values.contains { $0.contains {
            $0.contains("stick radius") } }, "\(s.decorations)")
        // The last one said wins, and none said leaves the style's own.
        let again = try scene(["show atoms with stick radius 0.3",
                               "show atoms with stick radius 0.1"])
        #expect(again.stickRadius == 0.1)
        // The other size is held apart from it.
        let both = try scene(["show atoms with sphere scale 0.5",
                              "show atoms with stick radius 0.3"])
        #expect(both.sphereScale == 0.5 && both.stickRadius == 0.3)
        #expect(again.sphereScale == nil)
        // And the third, which sizes type and not atoms.
        let labels = try scene(["label the ligand",
                                "show atoms with label size 12"])
        #expect(labels.labelSize == 12)
        #expect(labels.labelPoints == 12)
        #expect(labels.stickRadius == nil && labels.sphereScale == nil)
        #expect(again.labelSize == nil)
        #expect(again.labelPoints == 7, "the usual size is 7 pt")
        #expect(labels.labelled == ["the ligand"],
                "a size written on `atoms` labelled the atoms")
        #expect(try scene(["show the ligand as sticks"]).stickRadius == nil)
        // And the clause is one `UnknownClause` knows is read.
        #expect(UnknownClause.refusal(for: try Canon.parse(
            "show atoms with stick radius 0.3")) == nil)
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
