import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Materials, lighting, and the figure's background · STYLE.md §6–§7")
struct MaterialsTests {

    /// §6's ACCEPTANCE CRITERION: "Tier A approximates ALL materials so the
    /// look stays CONTINUOUS rather than snapping when the camera settles."
    ///
    /// A real constraint, not a nicety: a viewer whose appearance jumps when
    /// the camera stops teaches the user to distrust what they are composing,
    /// which defeats the WYSIWYG promise §7 exists to make.
    @Test("every material's tier A approximation stays within tolerance")
    func allMaterialsContinuous() {
        #expect(MaterialApproximation.allMaterialsAreContinuous)
        for m in Material.allCases {
            let d = MaterialApproximation.discontinuity(for: m)
            #expect(d <= MaterialApproximation.continuityTolerance,
                    "\(m.rawValue) jumps by \(d) between tiers")
        }
    }

    /// The approximation must be MONOTONIC in roughness, or it could contradict
    /// the material it approximates: rougher must always mean a broader
    /// highlight. A lookup table would permit an entry that disagrees with its
    /// own material.
    @Test("rougher materials always get broader highlights")
    func monotonicInRoughness() {
        let sorted = Material.allCases.sorted { $0.roughness < $1.roughness }
        var previous: Float = .greatestFiniteMagnitude
        for m in sorted {
            let e = TierAAppearance(approximating: m).specularExponent
            let why = "\(m.rawValue) at roughness \(m.roughness) got "
                    + "exponent \(e), above the rougher material's \(previous)"
            #expect(e <= previous + 1e-4, "\(why)")
            previous = e
        }
    }

    /// §6 singles this one out: "`clay` — AO only, NO SPECULAR — is the best
    /// material for reading shape and almost nobody knows to build it by
    /// hand." Zero specular is the definition, not a tuning choice, and it has
    /// to survive into tier A or clay stops being clay while composing.
    @Test("clay is AO-only in both tiers")
    func clayIsAOOnly() {
        #expect(Material.clay.specular == 0)
        #expect(Material.clay.ambientOcclusionOnly)
        #expect(Material.clay.ambientOcclusionWeight == 1.0)
        let a = TierAAppearance(approximating: .clay)
        #expect(a.specularStrength == 0, "clay gained a highlight in tier A")
        #expect(a.ssaoWeight == 1.0)
    }

    /// Tier A cannot refract, so glass becomes transparency. The point is that
    /// the gap is MEASURED rather than hidden — an honest approximation, not a
    /// pretence.
    @Test("glass is approximated by transparency, and the gap is bounded")
    func glassIsApproximated() {
        #expect(Material.glass.transmission > 0)
        let a = TierAAppearance(approximating: .glass)
        #expect(a.transparency > 0, "glass became opaque in tier A")
        #expect(MaterialApproximation.discontinuity(for: .glass)
                <= MaterialApproximation.continuityTolerance)
    }

    /// `toon` is the one material that is not a physical description, so it
    /// must carry its banding through to tier A rather than being approximated
    /// as a smooth surface.
    @Test("toon posterises in tier A too")
    func toonIsStylised() {
        #expect(Material.toon.isStylised)
        #expect(TierAAppearance(approximating: .toon).posterise)
        #expect(!TierAAppearance(approximating: .matte).posterise)
    }

    /// §6 names five lighting presets and deliberately gives no numbers —
    /// "named, not sliders" — so the interpretation has to match what each
    /// name means.
    @Test("each lighting preset means what its name says")
    func lightingPresetsAreDistinct() {
        // Every preset is distinguishable; two that produced the same light
        // would make one of the names a lie.
        let all = Lighting.allCases.map { "\($0.intensities)\($0.ambient)" }
        #expect(Set(all).count == Lighting.allCases.count)

        // `ambient only` has no directional light at all — shape must come
        // entirely from occlusion.
        #expect(!Lighting.ambientOnly.hasDirectionalLight)
        #expect(Lighting.ambientOnly.ambient == 1.0)
        // `dramatic` nearly kills the fill; `flat` balances key and fill.
        #expect(Lighting.dramatic.intensities.fill < 0.1)
        #expect(Lighting.flat.intensities.key == Lighting.flat.intensities.fill)
        // `rim` inverts the balance.
        #expect(Lighting.rim.intensities.rim > Lighting.rim.intensities.key)
        // The default is three point, per §6.
        #expect(Lighting.default == .threePoint)
        #expect(Material.default == .matte)
    }

    /// §7's RESOLUTION: "the figure's background is a property of the FIGURE,
    /// not the app."
    ///
    /// Two colours that are not alternatives. Modelling them as one value with
    /// a light/dark switch is precisely the bug §7 describes, because export
    /// then has to guess which the user meant — and that guess is the surprise
    /// at submission.
    @Test("the figure owns its background and the app owns its chrome")
    func figureOwnsItsBackground() {
        var f = FigureAppearance()
        // Journals want white, so that is the default.
        #expect(f.background == "white")
        // The chrome is a separate, app-level value.
        #expect(FigureAppearance.appChrome != f.background)
        // What exports is the figure's ground, never the chrome.
        #expect(f.exportedBackground == "white")
        #expect(f.isWYSIWYG)

        // Composing on a dark ground exports a dark ground — the figure's
        // choice travels, whatever the app chrome is.
        f.background = "black"
        #expect(f.exportedBackground == "black")
        #expect(f.isWYSIWYG)
        #expect(f.exportedBackground != FigureAppearance.appChrome)
    }

    /// §7: "What you compose is what exports, and nobody is surprised at
    /// submission." The chrome must never be able to leak into a figure.
    @Test("the app chrome can never become the exported background")
    func chromeNeverExports() {
        var f = FigureAppearance()
        for ground in ["white", "black", "pale grey"] {
            f.background = ground
            #expect(f.exportedBackground == ground)
            #expect(f.isWYSIWYG,
                    "\(ground) did not survive to export")
        }
    }

    /// The materials are reachable from the grammar — §6's own example is
    /// `show the protein as cartoon in waxy deep blue`, where the material
    /// prefixes the colour.
    @Test("every material is sayable in the grammar")
    func materialsAreSayable() throws {
        for m in Material.allCases {
            let line = "show the protein as cartoon in \(m.rawValue) deep blue"
            #expect(try Canon.parse(line).render() == line,
                    "\(line) did not round-trip")
        }
    }
}
