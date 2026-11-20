import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("STYLE.md §6 — materials, named not slid")
struct NamedMaterialTests {

    /// **The scene recorded the colour and dropped the material.**
    ///
    /// The grammar gained `in waxy deep blue` in §14 on 2026-11-17 —
    /// specifically because `STYLE.md` was written after the grammar and
    /// added syntax rather than vocabulary — and the scene took
    /// `operands.first` as a colour. So `waxy deep blue` set a colour named
    /// "waxy deep blue", which matched nothing, and every figure rendered
    /// matte however it asked.
    @Test("a material prefix is separated from its colour")
    func materialIsSeparated() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse(
            "show the protein as surface in waxy deep blue"))
        #expect(scene.materials["the protein"] == "waxy",
                "\(scene.materials)")
        #expect(scene.colours["the protein"] == "deep blue",
                "\(scene.colours)")
    }

    /// A colour with no material leaves the material unset rather than
    /// guessing, and a material with no colour is still a material.
    @Test("either half may be absent")
    func halvesAreIndependent() throws {
        var plain = SceneState()
        _ = plain.apply(try Canon.parse("colour the protein in red"))
        #expect(plain.colours["the protein"] == "red")
        #expect(plain.materials["the protein"] == nil,
                "a material appeared from nowhere: \(plain.materials)")
    }

    /// **`Material` is a closed set of seven**, which is what makes the
    /// prefix form unambiguous: no colour in the palette begins with "waxy",
    /// so a leading word naming a material is a material.
    @Test("every material is recognised and nothing else is")
    func allMaterialsParse() {
        for m in Material.allCases {
            let (material, colour) = SceneState.splitMaterial(
                ["\(m.rawValue) deep blue"])
            #expect(material == m.rawValue, "\(m) was not separated")
            #expect(colour == "deep blue", "\(m) ate its colour")
        }
        // A colour that merely starts with a word is untouched.
        let (none, colour) = SceneState.splitMaterial(["deep blue"])
        #expect(none == nil, "a material was invented")
        #expect(colour == "deep blue")
    }

    /// §6: tier A must approximate the materials **continuously** — the
    /// appearance may differ from tiers B and C, but not by enough to read as
    /// a jump when the image settles. `MaterialApproximation` has carried the
    /// number since Phase 2.
    @Test("tier A's approximation stays within tolerance")
    func approximationIsContinuous() {
        #expect(MaterialApproximation.allMaterialsAreContinuous,
                "some material snaps between tiers")
        for m in Material.allCases {
            let d = MaterialApproximation.discontinuity(for: m)
            #expect(d <= MaterialApproximation.continuityTolerance,
                    "\(m.rawValue) jumps by \(d)")
        }
    }

    /// The materials must actually differ in their shading parameters, or
    /// "named, not sliders" names seven things that look alike.
    @Test("the seven materials are visually distinct")
    func materialsDiffer() {
        var seen = Set<String>()
        for m in Material.allCases {
            let a = TierAAppearance(approximating: m)
            seen.insert("\(a.specularExponent)/\(a.specularStrength)"
                        + "/\(a.posterise)/\(a.transparency)")
        }
        // SEVEN, MEASURED. The floor was `>= 6` in a test whose own message
        // says "7 materials" — so two materials could have collapsed to the
        // same tier-A appearance and this would still have passed. All seven
        // are distinct, so the floor is seven.
        #expect(seen.count >= 7,
                "\(seen.count) distinct appearances for 7 materials")
        // Toon is the one that posterises; nothing else may.
        let posterising = Material.allCases.filter {
            TierAAppearance(approximating: $0).posterise
        }
        #expect(posterising == [.toon], "\(posterising) posterise")
        // Glass is the one that is transparent.
        #expect(TierAAppearance(approximating: .glass).transparency > 0)
        #expect(TierAAppearance(approximating: .matte).transparency == 0)
    }
}
