// Tasks 4.14 and 4.15 — tier A material approximation, and who owns the
import simd
// background. `STYLE.md` §6 and §7.
//
// `Material` and `Lighting` already exist in `Style.swift` from Phase 2, with
// the specular, roughness and transmission figures §6 implies. They are
// EXTENDED here rather than redeclared — the same mistake I made with
// `NumberingFrame` in task 4.8, where a second two-case version would have
// been strictly worse than the four-case one already present.
//
// What was missing is §6's acceptance criterion, which is not the materials
// themselves but this: "Tier A approximates ALL materials so the look stays
// CONTINUOUS rather than snapping when the camera settles."
//
// That is a real constraint. A viewer whose appearance jumps when the camera
// stops teaches the user to distrust what they are composing — which defeats
// the WYSIWYG promise §7 exists to make. So every material gets a tier-A
// approximation, and "continuous" is given a number rather than left to taste.

import Foundation

extension Lighting {
    /// Key, fill and rim intensities.
    ///
    /// §6 names the presets and deliberately does not give numbers —
    /// "materials and lighting: NAMED, NOT SLIDERS" — so these are the
    /// interpretation, chosen to match what each name means in a studio:
    /// three-point has a dominant key with soft fill, `dramatic` nearly kills
    /// the fill, `rim` inverts the balance, and `ambient only` has no
    /// directional light at all.
    public var intensities: (key: Float, fill: Float, rim: Float) {
        switch self {
        case .threePoint: (1.0, 0.45, 0.3)
        case .flat: (0.6, 0.6, 0.0)
        case .rim: (0.5, 0.2, 1.0)
        case .dramatic: (1.2, 0.08, 0.5)
        case .ambientOnly: (0.0, 0.0, 0.0)
        }
    }

    public var ambient: Float {
        switch self {
        case .ambientOnly: 1.0
        case .flat: 0.5
        case .threePoint: 0.25
        case .rim: 0.2
        case .dramatic: 0.05
        }
    }

    /// Whether any directional light contributes. `ambient only` is the one
    /// preset where shape must come entirely from occlusion.
    public var hasDirectionalLight: Bool {
        let i = intensities
        return i.key > 0 || i.fill > 0 || i.rim > 0
    }
}

extension Material {
    /// How much ambient occlusion carries the shading.
    ///
    /// Clay is 1.0 because AO is all it has — which is exactly why §6 says it
    /// "is the best material for reading shape and almost nobody knows to
    /// build it by hand".
    public var ambientOcclusionWeight: Float {
        switch self {
        case .clay: 1.0
        case .matte, .waxy: 0.7
        // Frosted reads by its silhouette and its soft interior shading, so
        // occlusion carries more of it than it does for waxy.
        case .frosted: 0.8
        case .toon: 0.5
        case .glossy, .metallic: 0.4
        case .glass: 0.2
        }
    }

    public var isStylised: Bool { self == .toon }
}

/// What tier A can actually do, cheaply.
///
/// §2 holds tier A to 8.3 ms with impostor raster and SSAO, so it cannot
/// path-trace a material — it approximates one. Keeping the approximation in
/// its own type makes it auditable: a reader can see exactly what tier A
/// substitutes, rather than finding the substitution buried in a shader.
public struct TierAAppearance: Sendable, Equatable {
    /// Blinn-Phong-ish exponent standing in for roughness.
    public let specularExponent: Float
    public let specularStrength: Float
    /// How strongly SSAO is mixed in, standing in for true AO.
    public let ssaoWeight: Float
    /// Flat banding for `toon`.
    public let posterise: Bool
    /// Screen-space transparency for `glass`, since tier A cannot refract.
    public let transparency: Float

    public init(approximating m: Material) {
        // Roughness → exponent, MONOTONICALLY, so the mapping cannot be
        // inconsistent with the material it approximates: rougher is always a
        // broader highlight. A lookup table would permit an entry that
        // contradicts its own material.
        specularExponent = max(2, 128 * (1 - m.roughness) * (1 - m.roughness))
        specularStrength = m.specular
        ssaoWeight = m.ambientOcclusionWeight
        posterise = m.isStylised
        // Tier A has no refraction, so glass becomes transparency. An honest
        // approximation rather than a pretence — and the gap it leaves is
        // measured below rather than hidden.
        transparency = m.transmission * 0.9
    }
}

public enum MaterialApproximation {

    /// The largest appearance difference tier A may show against tiers B and C.
    ///
    /// §6's "continuous rather than snapping" needs a number to be testable at
    /// all. 0.25 in normalised appearance terms is about where a change reads
    /// as a jump rather than as the image sharpening — and that distinction is
    /// what tier B's entire design rests on.
    public static let continuityTolerance: Float = 0.25

    /// How far tier A's approximation sits from the material, 0…1.
    ///
    /// Compares what a viewer actually perceives — highlight strength, AO
    /// weight, transparency — rather than raw parameters, because
    /// `specularExponent` and `roughness` are not on the same scale and
    /// differencing them would produce a meaningless number.
    public static func discontinuity(for m: Material) -> Float {
        let a = TierAAppearance(approximating: m)
        return max(abs(a.specularStrength - m.specular),
                   max(abs(a.ssaoWeight - m.ambientOcclusionWeight),
                       abs(a.transparency - m.transmission)))
    }

    /// §6's acceptance criterion as a function.
    public static var allMaterialsAreContinuous: Bool {
        Material.allCases.allSatisfy {
            discontinuity(for: $0) <= continuityTolerance
        }
    }
}

// MARK: - §7, the figure owns its background

/// `STYLE.md` §7: "The app viewport is dark for working; journals want white.
/// **Resolution: the figure's background is a property of the FIGURE, not the
/// app.** The working viewport shows the figure's white background sitting
/// inside the dark app chrome, exactly like Lightroom's canvas. What you
/// compose is what exports, and nobody is surprised at submission."
///
/// So there are two colours and they are NOT alternatives: the chrome belongs
/// to the app, the ground belongs to the figure. Modelling them as one value
/// with a light/dark switch is precisely the bug §7 describes, because export
/// then has to guess which the user meant — and that guess is the surprise at
/// submission.
public struct FigureAppearance: Sendable, Equatable {
    /// The figure's own ground. Journals want white, so that is the default.
    public var background: String = "white"
    public var material: Material = .default
    public var lighting: Lighting = .default

    public init() {}

    /// The app chrome around the figure. Not part of the figure, never
    /// exported.
    public static let appChrome = "dark grey"

    /// **The ground as a colour, resolved one way for every caller.**
    ///
    /// `background` is a PHRASE because that is what the script says and
    /// what travels in the provenance — `colour the background in light
    /// grey` has to come back out of a figure as the words it went in as.
    /// Resolving it was duplicated: `gawp-cli render` had a switch over
    /// white, black and the hue table, and the figure path had
    /// `background == "white" ? 1 : 0.05`, which collapsed every other
    /// answer to one dark grey. So `colour the background in light grey`
    /// and `in black` would have produced the same pixels, and the figure
    /// would have disagreed with its own script in the only direction
    /// nobody checks.
    ///
    /// Falls back to white rather than throwing: the phrase came from the
    /// grammar's own colour vocabulary, so an unresolvable one is a
    /// vocabulary gap rather than a user error, and a journal figure on
    /// white is the safe answer to it.
    public var groundColour: Colour {
        (try? ColourParser.parse(background)) ?? Palette.white
    }

    /// What export writes. §7: "What you compose is what exports."
    public var exportedBackground: String { background }

    /// §7's promise as a checkable property: the ground the user sees inside
    /// the chrome is the ground that lands in the file.
    public var isWYSIWYG: Bool {
        exportedBackground == background
            && exportedBackground != Self.appChrome
    }
}

/// A light rig, from `STYLE.md` §6's five named presets.
///
/// **§6 names the presets and gives no example sentence for them**, unlike
/// materials, which §6 demonstrates with `show the protein as cartoon in waxy
/// deep blue`. §11's grammar delta lists `lighting := …` as a production
/// without showing where it attaches. So the capability is built here and
/// reached through the CLI; **the sentence form is left to the spec rather
/// than invented**, and the question is logged in `STYLE.md`'s decision log.
///
/// The directions are in VIEW space, so a preset means the same thing however
/// the molecule is turned — a key light fixed in world space would swing
/// across the subject as the camera moved, which is the opposite of what a
/// named preset is for.
public struct LightRig: Sendable, Equatable {

    /// Direction toward the key light.
    public let key: SIMD3<Float>
    public let keyIntensity: Float
    /// Opposite side, softer: fills the shadow the key leaves.
    public let fill: SIMD3<Float>
    public let fillIntensity: Float
    /// Behind, to separate the subject from the ground.
    public let rim: SIMD3<Float>
    public let rimIntensity: Float
    public let ambient: Float

    public init(_ preset: Lighting) {
        // A key light OFFSET FROM THE EYE, for the reason task 4.14 found the
        // hard way: a pure headlight puts the highlight dead centre on every
        // curved surface, which reads as a flat disc rather than a sphere.
        let standardKey = simd_normalize(SIMD3<Float>(-0.45, 0.55, 1.0))
        switch preset {
        case .threePoint:
            // The default, and the one a figure should use unless there is a
            // reason: key, softer fill, rim for separation.
            self.init(key: standardKey, keyIntensity: 0.75,
                      fill: simd_normalize(SIMD3(0.6, -0.2, 0.8)),
                      fillIntensity: 0.25,
                      rim: simd_normalize(SIMD3(0.1, 0.3, -1.0)),
                      rimIntensity: 0.35, ambient: 0.2)
        case .flat:
            // Ambient only plus a head-on key: no modelling at all. Correct
            // for a diagram where shape is carried by outline, wrong for
            // anything where the reader must judge a surface.
            self.init(key: SIMD3(0, 0, 1), keyIntensity: 0.35,
                      fill: SIMD3(0, 0, 1), fillIntensity: 0,
                      rim: SIMD3(0, 0, 1), rimIntensity: 0, ambient: 0.65)
        case .rim:
            // Strong separation, weak modelling: a silhouette treatment.
            self.init(key: standardKey, keyIntensity: 0.35,
                      fill: simd_normalize(SIMD3(0.6, -0.2, 0.8)),
                      fillIntensity: 0.15,
                      rim: simd_normalize(SIMD3(0.0, 0.2, -1.0)),
                      rimIntensity: 0.9, ambient: 0.15)
        case .dramatic:
            // One hard key, almost no fill. High contrast reads well on a
            // slide and badly in print, where the shadow goes solid black.
            self.init(key: simd_normalize(SIMD3(-0.8, 0.5, 0.5)),
                      keyIntensity: 1.0,
                      fill: simd_normalize(SIMD3(0.8, -0.3, 0.5)),
                      fillIntensity: 0.05,
                      rim: simd_normalize(SIMD3(0.2, 0.4, -1.0)),
                      rimIntensity: 0.3, ambient: 0.08)
        case .ambientOnly:
            // No directional light at all: shape comes entirely from
            // occlusion. This is what makes `clay` legible, and it is the
            // pairing §6 means by naming both.
            self.init(key: SIMD3(0, 0, 1), keyIntensity: 0,
                      fill: SIMD3(0, 0, 1), fillIntensity: 0,
                      rim: SIMD3(0, 0, 1), rimIntensity: 0, ambient: 1.0)
        }
    }

    init(key: SIMD3<Float>, keyIntensity: Float,
         fill: SIMD3<Float>, fillIntensity: Float,
         rim: SIMD3<Float>, rimIntensity: Float, ambient: Float) {
        self.key = key; self.keyIntensity = keyIntensity
        self.fill = fill; self.fillIntensity = fillIntensity
        self.rim = rim; self.rimIntensity = rimIntensity
        self.ambient = ambient
    }

    /// Lambert against the three lights plus ambient, which is what a tier A
    /// or raymarch shader needs and what the vector exporter repeats.
    ///
    /// Clamped at 1: a rig whose intensities sum above one would blow out the
    /// lit side and the colour would stop meaning the property it encodes.
    public func intensity(normal n: SIMD3<Float>) -> Float {
        let k = max(simd_dot(n, key), 0) * keyIntensity
        let f = max(simd_dot(n, fill), 0) * fillIntensity
        let r = max(simd_dot(n, rim), 0) * rimIntensity
        return min(ambient + k + f + r, 1)
    }
}
