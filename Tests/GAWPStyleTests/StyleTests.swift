import Testing
import Foundation
@testable import GAWPStyle

@Suite("Styles")
struct StyleTests {

    @Test("the set is closed at fourteen, grouped as STYLE.md §2 lists them")
    func closedSet() {
        #expect(Style.allCases.count == 14)
        let byGroup = Dictionary(grouping: Style.allCases, by: \.group)
        #expect(byGroup[.atomic]?.count == 5)
        #expect(byGroup[.polymer]?.count == 5)
        #expect(byGroup[.surface]?.count == 2)
        #expect(byGroup[.volume]?.count == 2)
    }

    /// Legacy jargon is accepted on input and canonicalised to plain English —
    /// a migration feature, and how the vocabulary stays teachable.
    @Test("worm is canonical; putty and sausage are input synonyms")
    func wormSynonyms() {
        #expect(Style.named("worm") == .worm)
        #expect(Style.named("putty") == .worm)
        #expect(Style.named("sausage") == .worm)
        // The canonical spelling is `worm`, not PyMOL's `putty`.
        #expect(Style.worm.rawValue == "worm")
        // Other legacy names from PyMOL and ChimeraX.
        #expect(Style.named("cpk") == .spheres)
        #expect(Style.named("vdw") == .spheres)
        #expect(Style.named("wireframe") == .mesh)
        #expect(Style.named("ball-and-stick") == .ballAndStick)
        #expect(Style.named("ca trace") == .trace)
        // Case and whitespace are not significant on input.
        #expect(Style.named("  Ball And Stick ") == .ballAndStick)
        #expect(Style.named("not a style") == nil)
    }

    /// `STYLE.md` §2: "H-bonds, distances and labels are deliberately not
    /// styles. A hydrogen bond is the visual form of a `measure` result."
    /// Letting them in here would permit a figure showing bonds nobody measured.
    @Test("measurements are not styles")
    func measurementsAreNotStyles() {
        for name in ["hbonds", "hydrogen bonds", "distance", "dashes", "label"] {
            #expect(Style.named(name) == nil, "'\(name)' should not be a style")
        }
    }

    @Test("sphere styles differ only in radius scale, so a buffer need not be rebuilt")
    func radiusScales() throws {
        #expect(Style.spheres.sphereRadiusScale == 1.0)
        let bs = try #require(Style.ballAndStick.sphereRadiusScale)
        let dots = try #require(Style.dots.sphereRadiusScale)
        #expect(bs < 1.0 && bs > 0)
        #expect(dots < bs)
        // A polymer style has no sphere radius.
        #expect(Style.cartoon.sphereRadiusScale == nil)
        // Bond radii only where bonds are drawn.
        #expect(Style.sticks.bondRadius != nil)
        #expect(Style.spheres.bondRadius == nil)
        let bsBond = try #require(Style.ballAndStick.bondRadius)
        let stickBond = try #require(Style.sticks.bondRadius)
        #expect(bsBond < stickBond)
    }

    @Test("style capabilities match what the renderer must build")
    func capabilities() {
        // Only cartoon changes shape with secondary structure: helices as
        // coils, strands as arrows.
        #expect(Style.cartoon.usesSecondaryStructure)
        #expect(!Style.tube.usesSecondaryStructure)
        #expect(!Style.ribbon.usesSecondaryStructure)
        // Only worm varies width with a property.
        #expect(Style.worm.widthFollowsProperty)
        #expect(!Style.cartoon.widthFollowsProperty)
        // Polymer styles need a backbone spline; atomic ones do not.
        for s in Style.allCases {
            #expect(s.needsBackboneSpline == (s.group == .polymer), "\(s.rawValue)")
            #expect(s.needsVolume == (s.group == .volume), "\(s.rawValue)")
        }
    }
}

@Suite("Materials and decorations")
struct MaterialTests {

    @Test("materials are named, and clay is AO-only")
    func materials() {
        // EIGHT since 2026-11-20: `frosted` joined §6's seven, from v1.1
        // scope item 5. The count is pinned on purpose — a material added
        // without a word in `Vocab.materials` is one the grammar cannot say,
        // which is exactly what happened when `frosted` went in, so a
        // failure here is a prompt to check both lists rather than to edit
        // this number. `MaterialVocabularyTests` compares them.
        #expect(Material.allCases.count == 8)
        #expect(Material.default == .matte)
        // `clay` — AO only, no specular — is the best material for reading
        // shape and almost nobody knows to build it by hand.
        #expect(Material.clay.ambientOcclusionOnly)
        #expect(Material.clay.specular == 0)
        #expect(Material.toon.celShaded)
        #expect(Material.glass.transmission > 0)
        #expect(Material.matte.transmission == 0)
        // Glossier means lower roughness.
        #expect(Material.glossy.roughness < Material.matte.roughness)
        #expect(Material.metallic.specular > Material.glossy.specular)
    }

    @Test("lighting presets are named too")
    func lighting() {
        #expect(Lighting.allCases.count == 5)
        #expect(Lighting.default == .threePoint)
        #expect(Lighting.threePoint.rawValue == "three point")
    }

    /// A decoration applied to a style it cannot affect is a user error worth
    /// reporting, not something to silently ignore.
    @Test("decorations know which styles they apply to")
    func applicability() {
        #expect(Decoration.carbons("yellow").applies(to: .sticks))
        #expect(!Decoration.carbons("yellow").applies(to: .cartoon))
        #expect(Decoration.flatSheets.applies(to: .cartoon))
        #expect(!Decoration.flatSheets.applies(to: .spheres))
        #expect(Decoration.carve(2).applies(to: .surface))
        #expect(!Decoration.carve(2).applies(to: .sticks))
        #expect(Decoration.sidechains.applies(to: .cartoon))
        #expect(!Decoration.sidechains.applies(to: .spheres))
        // These apply everywhere.
        for s in Style.allCases {
            #expect(Decoration.outlines.applies(to: s))
            #expect(Decoration.transparency(0.5).applies(to: s))
        }
    }

    @Test("decorations render back to their canonical phrasing")
    func phrasing() {
        #expect(Decoration.carbons("yellow").describing == "with yellow carbons")
        #expect(Decoration.carve(2).describing == "with 2 Å carve")
        #expect(Decoration.probe(1.4).describing == "with a 1.4 Å probe")
        #expect(Decoration.transparency(0.6).describing == "60% transparent")
        #expect(Decoration.withoutArrows.describing == "without arrows")
    }

    @Test("an appearance reports decorations that cannot apply")
    func appearanceValidation() {
        let good = Appearance(style: .cartoon, decorations: [.flatSheets, .outlines])
        #expect(good.inapplicableDecorations.isEmpty)

        let bad = Appearance(style: .spheres,
                             decorations: [.flatSheets, .carve(2), .outlines])
        #expect(bad.inapplicableDecorations.count == 2)
        // The valid one survives.
        #expect(!bad.inapplicableDecorations.contains(.outlines))

        #expect(Appearance(style: .surface,
                           decorations: [.transparency(0.5)]).transparency == 0.5)
        #expect(Appearance(style: .surface).transparency == 0)
    }
}

@Suite("Defaults")
struct DefaultsTests {

    /// "If you load an AlphaFold or Boltz model, the first thing you should see
    /// is which parts to believe. A uniform colour invites over-trust, the
    /// field's current systemic problem."
    @Test("a predicted model is coloured by pLDDT by default")
    func predictedDefault() {
        let a = Defaults.appearance(chainCount: 1, isPredicted: true)
        #expect(a.ramp?.name == "pLDDT")
        #expect(a.colour == nil, "a flat colour would invite over-trust")
        #expect(a.style == .cartoon)
    }

    @Test("one chain is light grey; several get the categorical ramp")
    func experimentalDefaults() {
        let one = Defaults.appearance(chainCount: 1, isPredicted: false)
        #expect(one.style == .cartoon)
        #expect(one.ramp == nil)
        #expect(one.colour?.C == 0, "light grey is neutral")

        let many = Defaults.appearance(chainCount: 4, isPredicted: false)
        #expect(many.ramp?.kind == .categorical)
        #expect(many.colour == nil)
    }

    // **`ligandDefault` WAS HERE AND IT WAS THE ONLY CALLER.**
    //
    // It asserted that `Defaults.ligandAppearance` returns sticks with
    // themed carbons, which it did — and nothing in `Sources/` ever asked
    // it. The rule it was holding reached no figure, so every stick figure
    // in the app was one flat colour until 2026-12-02. The function is
    // gone and the rule is in `SceneRenderer`, where `ElementDefaultTests`
    // asks the question of a BUILT SCENE rather than of a value nobody
    // reads.
}
