// Task 4.5 — difference maps get signed, paired contours automatically.
// `SYMMETRY_MAPS.md` §2.2 decision 2.
//
// The decision and its justification, verbatim:
//
//     "Difference maps get signed, paired contours automatically — detect
//      Fo-Fc and set +3σ green / −3σ red symmetrically unasked — the
//      most-used operation in ligand fitting, CURRENTLY FOUR COMMANDS."
//
// Four commands to do the single most common thing in ligand fitting is the
// whole indictment. So this is not a convenience: the default IS the feature,
// and the test that matters is that nobody has to ask.
//
// Three things follow, and each is a decision rather than an implementation
// detail:
//
//   * SYMMETRY. +3σ and −3σ, not +3σ and −2.5σ. An asymmetric pair makes
//     positive and negative density look different sizes when they are not,
//     which is exactly the judgement a crystallographer is trying to make.
//   * COLOUR. Green for positive, red for negative, because that is what every
//     refinement program has done for thirty years. Being original here would
//     be actively harmful.
//   * CARVE. §2.2 decision 1 again — "a whole map is visual fog" — so a
//     difference map carves around the selection by default too.

import Foundation
import GAWPGrammar

/// One signed contour of a difference map.
public struct SignedContour: Sendable, Equatable {
    /// Level in σ. Negative for the negative lobe.
    public let sigmaLevel: Float
    /// The systematic colour name, resolved through `STYLE.md`'s palette
    /// rather than an ad-hoc RGB triple.
    public let colour: String
    public let meaning: String

    public init(sigmaLevel: Float, colour: String, meaning: String) {
        self.sigmaLevel = sigmaLevel
        self.colour = colour
        self.meaning = meaning
    }
}

/// The paired contours a difference map gets without being asked.
public struct DifferenceContours: Sendable, Equatable {
    public let positive: SignedContour
    public let negative: SignedContour
    /// Carve radius in Å. §2.2 decision 1.
    public let carveRadius: Float

    /// §2.2 decision 2's default: +3σ green, −3σ red, symmetric.
    public static let defaultLevel: Float = 3.0

    public init(level: Float = DifferenceContours.defaultLevel,
                carveRadius: Float = 2.0) {
        // The magnitude is taken as given and applied to BOTH lobes, so an
        // asymmetric pair cannot be constructed by accident. A caller wanting
        // one must build the contours individually and say why.
        let m = abs(level)
        self.positive = SignedContour(
            sigmaLevel: m, colour: "green",
            meaning: "unmodelled density — something is there")
        self.negative = SignedContour(
            sigmaLevel: -m, colour: "red",
            meaning: "density where the model has atoms — something is not")
        self.carveRadius = carveRadius
    }

    /// Whether the pair is symmetric. The property the whole decision rests on:
    /// positive and negative lobes must be comparable at a glance, because
    /// comparing them IS the task.
    public var isSymmetric: Bool {
        abs(positive.sigmaLevel) == abs(negative.sigmaLevel)
    }

    /// The frozen record line, in §2.2's own worked format:
    /// `-> +3σ green, −3σ red, carved 2 Å around the ligand`
    public func describe(carvedAround subject: String) -> String {
        let p = Self.format(positive.sigmaLevel)
        let n = Self.format(negative.sigmaLevel)
        return "\(p)σ \(positive.colour), \(n)σ \(negative.colour), "
             + String(format: "carved %.0f Å around ", carveRadius) + subject
    }

    /// `+3` / `−3` with a real minus sign, since this reaches a figure legend.
    static func format(_ v: Float) -> String {
        let rounded = (v * 10).rounded() / 10
        let magnitude = abs(rounded)
        let text = magnitude == magnitude.rounded()
            ? String(Int(magnitude))
            : String(format: "%.1f", magnitude)
        return (rounded < 0 ? "−" : "+") + text
    }
}

public enum DifferenceMapStyling {

    /// What a loaded map should be shown as, without being asked.
    ///
    /// `isDifferenceMap` is supplied by the caller because two independent
    /// signals exist and they answer different questions: the MTZ column
    /// choice (`MapKind.isResidual`) is authoritative when a map came from
    /// reflections, while the statistical test on the samples
    /// (`VolumeMap.looksLikeDifferenceMap`) is all there is for a bare `.mrc`.
    /// Deciding here from only one of them would make the other useless.
    public static func contours(isDifferenceMap: Bool,
                                level: Float = DifferenceContours.defaultLevel,
                                carveRadius: Float = 2.0)
        -> DifferenceContours? {
        guard isDifferenceMap else { return nil }
        return DifferenceContours(level: level, carveRadius: carveRadius)
    }

    /// The canonical GAWP statements this styling corresponds to.
    ///
    /// `INTERFACE.md` §1's invariant applies to automatic behaviour as much as
    /// to anything a user types: "Nothing may change state without writing a
    /// line into the canonical English script." An automatic default that left
    /// no script line would be invisible state — and worse here than
    /// elsewhere, because the whole point is that the user did not ask, so the
    /// script is the only place they can find out what happened.
    public static func scriptLines(_ c: DifferenceContours,
                                   map: String,
                                   carvedAround subject: String) -> [String] {
        let p = DifferenceContours.format(c.positive.sigmaLevel)
        let n = DifferenceContours.format(c.negative.sigmaLevel)
        return [
            "show \(map) at \(p) sigma in \(c.positive.colour)",
            "show \(map) at \(n) sigma in \(c.negative.colour)",
            String(format: "carve \(map) to %.0f Å around ", c.carveRadius)
                + subject,
        ]
    }
}
