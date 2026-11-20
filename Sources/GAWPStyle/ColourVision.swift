import Foundation
import simd

/// COLOUR BLINDNESS AS A LIVE CHECK, not an afterthought.
///
/// `STYLE.md` §9: *"~8% of men have red–green CVD, and the standard red/green
/// apo-holo figure is illegible to them."* A figure that carries its meaning
/// in hue alone is not a figure for one reader in twelve, and the author has
/// no way to know — the colours look fine to them.
///
/// This is the same argument `ANNOTATION.md` §7 makes when it encodes trust as
/// texture rather than colour: **never put information in hue alone when it
/// can be avoided.** The simulation is how an author finds out they did.
///
/// The transform is Viénot–Brettel–Mollon: convert to LMS, collapse the
/// missing cone's response onto the plane the remaining two span, convert
/// back. It is the standard used by Coblis, Sim Daltonism and Color Oracle,
/// so a figure checked here and a figure checked by a reviewer's tool agree.
public enum ColourVision: String, Sendable, CaseIterable {
    /// Red-blind: no long-wavelength cone. ~1% of men.
    case protanopia
    /// Green-blind: no medium-wavelength cone. ~1.3% of men, and the
    /// commonest severe form when combined with its anomalous variant.
    case deuteranopia
    /// Blue-blind: no short-wavelength cone. Rare, and not sex-linked.
    case tritanopia

    /// How this reads in a figure's own chrome.
    public var displayLabel: String {
        switch self {
        case .protanopia:   "protanopia (red-blind)"
        case .deuteranopia: "deuteranopia (green-blind)"
        case .tritanopia:   "tritanopia (blue-blind)"
        }
    }

    // MARK: - sRGB ↔ linear
    //
    // THE TRANSFORM IS LINEAR-LIGHT. Applying it to gamma-encoded values is
    // the common mistake and it produces colours that are too dark and too
    // saturated — plausible enough to ship, wrong enough to mislead the
    // author about how bad their figure actually is.

    static func toLinear(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func toSRGB(_ c: Float) -> Float {
        let v = max(0, min(1, c))
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    /// Hunt–Pointer–Estévez LMS, normalised to D65.
    static let rgbToLMS = simd_float3x3(rows: [
        SIMD3<Float>(0.31399022, 0.63951294, 0.04649755),
        SIMD3<Float>(0.15537241, 0.75789446, 0.08670142),
        SIMD3<Float>(0.01775239, 0.10944209, 0.87256922),
    ])

    static let lmsToRGB = simd_float3x3(rows: [
        SIMD3<Float>(5.47221206, -4.64196010, 0.16963708),
        SIMD3<Float>(-1.12524190, 2.29317094, -0.16789520),
        SIMD3<Float>(0.02980165, -0.19318073, 1.16364789),
    ])

    /// The projection that collapses the missing cone.
    ///
    /// Each row expresses one cone's response in terms of the other two, on
    /// the plane spanned by the two anchor stimuli a dichromat confuses with
    /// white — Viénot–Brettel–Mollon's constants.
    /// Public because the live viewport pass needs the same matrix the CLI
    /// check uses. Two copies of Viénot-Brettel-Mollon's constants would
    /// drift, and the viewport and the exported check would then disagree
    /// about what a deuteranope sees — which is the one thing this tool must
    /// never do.
    public var projection: simd_float3x3 {
        switch self {
        case .protanopia:
            simd_float3x3(rows: [
                SIMD3<Float>(0, 1.05118294, -0.05116099),
                SIMD3<Float>(0, 1, 0),
                SIMD3<Float>(0, 0, 1),
            ])
        case .deuteranopia:
            simd_float3x3(rows: [
                SIMD3<Float>(1, 0, 0),
                SIMD3<Float>(0.9513092, 0, 0.04866992),
                SIMD3<Float>(0, 0, 1),
            ])
        case .tritanopia:
            simd_float3x3(rows: [
                SIMD3<Float>(1, 0, 0),
                SIMD3<Float>(0, 1, 0),
                SIMD3<Float>(-0.86744736, 1.86727089, 0),
            ])
        }
    }

    /// What this colour looks like to a reader with this dichromacy.
    public func simulate(r: Float, g: Float, b: Float)
        -> (r: Float, g: Float, b: Float) {
        let linear = SIMD3<Float>(Self.toLinear(r), Self.toLinear(g),
                                  Self.toLinear(b))
        let lms = Self.rgbToLMS * linear
        let collapsed = projection * lms
        let back = Self.lmsToRGB * collapsed
        return (Self.toSRGB(back.x), Self.toSRGB(back.y), Self.toSRGB(back.z))
    }

    /// How far apart two colours remain under this dichromacy.
    ///
    /// Euclidean in sRGB after simulation. Crude as a perceptual metric and
    /// deliberately so: the question is not "how different do these look" but
    /// "have they collapsed onto each other", and for that a distance that
    /// goes to zero when they merge is the whole requirement.
    public func separation(_ a: (r: Float, g: Float, b: Float),
                           _ b: (r: Float, g: Float, b: Float)) -> Float {
        let x = simulate(r: a.r, g: a.g, b: a.b)
        let y = simulate(r: b.r, g: b.g, b: b.b)
        return simd_length(SIMD3(x.r - y.r, x.g - y.g, x.b - y.b))
    }
}
