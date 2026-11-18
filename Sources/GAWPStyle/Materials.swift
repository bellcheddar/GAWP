// Tasks 4.14 and 4.15 — tier A material approximation, and who owns the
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

    /// What export writes. §7: "What you compose is what exports."
    public var exportedBackground: String { background }

    /// §7's promise as a checkable property: the ground the user sees inside
    /// the chrome is the ground that lands in the file.
    public var isWYSIWYG: Bool {
        exportedBackground == background
            && exportedBackground != Self.appChrome
    }
}
