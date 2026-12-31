// MapLegend.swift — the key a density map gets, and the controls on it.
//
// Marc, 2026-12-28: *"On loading density, let[']s add an interactive legend
// with colors to denote map types, toggles them on/off and drop down
// sliders to change sigma, radius and any other obvious settings"*.
//
// **NO UI HERE, for the reason `NavigationPanel` gives at its top.**
// `GAWPStyle` imports no SwiftUI: this file holds the rows, the colours,
// the sliders and — the part with a decision in it — every sentence those
// controls write. `MapLegendOverlay` in `GAWPApp` draws them.
//
// That split is what lets `MapLegendTests` walk each slider's whole range
// and parse the statement it would say at every step. A slider that emits a
// phrase GAWP refuses is worse than no slider, because it fails only when
// dragged; `NavigationControlTests` exists for exactly that and this is the
// same rule applied to the same kind of control.

import Foundation
import GAWPData

/// **THE HUES A CONTOUR IS DRAWN IN, IN ONE PLACE.**
///
/// `SceneRenderer` chose them by index — `PaletteSlots.hue(residual ? 4 : 7)`
/// for the positive lobe and `hue(0)` for the negative — and a legend that
/// picked its swatches by name from `Palette` would have been a second
/// opinion about what colour the density on screen is. Two sources for one
/// fact is this repository's commonest defect; the renderer reads these
/// now, so the key and the mesh cannot drift apart.
///
/// The names are the ones `DifferenceContours` already uses for the signed
/// pair, which is Marc's 2026-12-12 table and thirty years of refinement
/// programs: green for positive, red for negative, blue for 2mFo−DFc.
public enum MapContourColour {
    public static let twoFoFc = "blue"
    public static let positive = DifferenceContours().positive.colour
    public static let negative = DifferenceContours().negative.colour

    /// The palette slot a named hue occupies at the base step, which is
    /// what the renderer uploads and what a swatch must match.
    public static func slot(_ hue: String) -> UInt8 {
        PaletteSlots.hue(Palette.hues.firstIndex(of: hue) ?? 0, step: .base)
    }

    /// The colour itself, for a swatch.
    public static func colour(_ hue: String) -> Colour {
        Palette.colour(hue: hue) ?? Palette.grey(percent: 50)
    }
}

public struct MapLegend: Sendable, Equatable {

    /// One contour the figure draws, with the colour it is drawn in.
    ///
    /// A 2mFo−DFc map has one; a difference map has the signed PAIR, which
    /// `DifferenceContours` keeps symmetric on purpose — *"an asymmetric
    /// pair makes positive and negative density look different sizes when
    /// they are not, which is exactly the judgement a crystallographer is
    /// trying to make"*. So the two lobes are a key and not two switches:
    /// there is no sentence in the grammar that shows one without the
    /// other, and a control that looked as though there were would be a
    /// dead control that looks alive.
    public struct Lobe: Sendable, Equatable {
        public let label: String
        public let hue: String
        public let meaning: String
        /// Through the colour parser, so a contour a script coloured
        /// `light orange` or `dark grey` has the swatch it was drawn in
        /// — a hue name alone knows the twelve hues at one step.
        public var colour: Colour {
            (try? ColourParser.parse(hue)) ?? MapContourColour.colour(hue)
        }
    }

    /// One MAP TYPE, which is what a row toggles.
    ///
    /// **AT MOST ONE IS ON, and the legend says so rather than pretending
    /// otherwise.** `CommandLayer.mapKind` is a single value and
    /// `SceneRenderer` contours one map, so choosing the other row
    /// SWITCHES rather than adding. The note at the foot of the legend
    /// carries that sentence; a pair of checkboxes that silently behaved
    /// as radio buttons would not.
    public struct Kind: Sendable, Equatable {
        public let title: String
        public let shown: Bool
        /// What choosing this row writes when it is off.
        public let show: String
        /// What the eye writes when it is on.
        public let hide: String
        public let lobes: [Lobe]
    }

    public let kinds: [Kind]
    public let controls: [NavigationPanel.Control]
    public let note: String

    /// What the density key is called, on its tab and above it when it
    /// stands alone. One constant, so the tab and the title cannot drift.
    public static let tabTitle = "density"

    /// **THE NOUN A MAP SENTENCE MUST USE, in one place.**
    ///
    /// `show the map at 3 sigma` sets `mapKind` to 2mFo−DFc, because the
    /// scene reads the noun and that is right. So any control that writes
    /// a σ — this legend's slider, and the `Contour` menu on the overlay
    /// line — has to name the map that is ON SCREEN, or changing the
    /// level silently swaps the map out from under the person doing it.
    /// The menu did exactly that, on every difference map, since it was
    /// written.
    public static func noun(for kind: MapKind) -> String {
        kind.isResidual ? "the difference map" : "the map"
    }

    /// The legend for a scene, or nil when no map is in the figure.
    ///
    /// **NIL AND NOT AN EMPTY LEGEND.** Marc, 2026-12-23, of the structure
    /// key: *"hide the right margin glass panel and ensure nothing shows
    /// through (i.e. old legends…)"*. A key for a map nobody asked for is
    /// the same furniture, so the caller has one thing to test.
    public static func of(_ s: SceneState) -> MapLegend? {
        guard s.mapShown else { return nil }
        let residual = s.mapKind.isResidual
        // **THE NOUN THE SENTENCES MUST USE.** `show the map at 3 sigma`
        // sets `mapKind` to 2mFo−DFc — the scene reads the noun, which is
        // right — so a σ slider that said `the map` while a difference map
        // was on screen would quietly swap the map out from under the
        // person dragging it. Every template below is built from this.
        let noun = noun(for: s.mapKind)
        // **A ROW THAT IS OFF SHOWS ITS OWN CONVENTION, not the level the
        // OTHER map is contoured at.** `s.mapSigma` belongs to the map in
        // the figure. Reading it for both rows put `+1 σ · −1 σ` beside
        // `mFo−DFc` while a 2mFo−DFc map sat at 1 σ — a difference map at
        // 1 σ is a screen of noise, and the row was advertising it as the
        // thing clicking would get. `MapKind.defaultSigma` is the level
        // the scene itself moves to when the kind changes under a script
        // that never named one, so this row says what will happen.
        let level = { (kind: MapKind) -> Float in
            s.mapKind == kind ? abs(s.mapSigma) : kind.defaultSigma
        }
        let plain = DifferenceContours.format(level(.twoFoFc))
            .replacingOccurrences(of: "+", with: "")
        let pair = DifferenceContours(level: level(.difference))
        let twoFoFc = Kind(
            title: "2mFo−DFc",
            shown: !residual,
            show: "show the map",
            hide: "hide the map",
            lobes: [Lobe(label: "\(plain) σ",
                         hue: s.mapColour ?? MapContourColour.twoFoFc,
                         meaning: "the model and the data together")])
        let difference = Kind(
            title: "mFo−DFc",
            shown: residual,
            show: "show the difference map",
            hide: "hide the map",
            lobes: [
                Lobe(label: DifferenceContours
                        .format(pair.positive.sigmaLevel) + " σ",
                     hue: MapContourColour.positive,
                     meaning: pair.positive.meaning),
                Lobe(label: DifferenceContours
                        .format(pair.negative.sigmaLevel) + " σ",
                     hue: MapContourColour.negative,
                     meaning: pair.negative.meaning),
            ])
        return MapLegend(
            kinds: [twoFoFc, difference],
            controls: controls(noun: noun, scene: s, residual: residual),
            note: "GAWP contours one map at a time, so choosing the other "
                + "row switches rather than adding.")
    }

    /// **THE SLIDERS, AND WHY THESE THREE.**
    ///
    /// Marc asked for *"sigma, radius and any other obvious settings"*.
    /// The third is sharpening: it is the only other number in
    /// `CommandLayer` a map statement writes that the app then acts on —
    /// `reloadMapIfSharpenChanged` refetches the coefficients for it.
    ///
    /// **`as mesh` IS NOT HERE, and that is deliberate.** The grammar
    /// takes `show the map as mesh` and `as surface`, and the contour is
    /// built by `MapIsosurface` either way: nothing downstream reads the
    /// style for a map. A fourth control writing a sentence that changes
    /// no pixel is the dead control this file's header refuses.
    static func controls(noun: String, scene s: SceneState,
                         residual: Bool) -> [NavigationPanel.Control] {
        // The ranges are Marc's own table of 2026-12-12: 1.0 σ for
        // 2mFo−DFc with a common range of 0.8–1.5, ±3.0 σ for mFo−DFc with
        // 2.5–3.5. The sliders are wider than the common range at both
        // ends — a slider that cannot leave the convention cannot be used
        // to find out why the convention is there — and they do not
        // overlap, because 1 σ on a difference map is a screen of noise.
        let sigma = NavigationPanel.Control(
            label: "contour", unit: " σ",
            lowest: residual ? 1.0 : 0.3,
            highest: residual ? 6.0 : 3.0,
            step: 0.1,
            start: Double(abs(s.mapSigma)),
            template: "show \(noun) at %@ sigma")
        // The carve is what §2.2 decision 1 calls the cure for *"a whole
        // map is visual fog"*, so its floor is not zero: 0 Å carves the
        // map away entirely and the control would have an end that blanks
        // the figure without saying so.
        let carved = s.carve.first { $0.key.lowercased().contains("map") }
        let carve = NavigationPanel.Control(
            label: "carve", unit: " Å",
            lowest: 1.0, highest: 12.0, step: 0.5,
            start: Double(carved?.value.radius ?? 2.0),
            template: "show \(noun) with %@ Å carve")
        let sharpen = NavigationPanel.Control(
            label: "sharpen", unit: " Å²",
            lowest: -150, highest: 150, step: 10,
            start: Double(s.mapSharpenB),
            // **THE MAP, NOT THE DIFFERENCE MAP.** `sharpen` takes the
            // coefficients apart and reapplies them; the verb names the
            // data, and `sharpen the difference map` is a sentence the
            // vocabulary does not have. The kind is untouched by it,
            // which is why this one template is right for both rows.
            template: "sharpen the map by %@ Å²")
        return [sigma, carve, sharpen]
    }

    /// Every sentence this legend can write, for a scene. **The test reads
    /// this**, so a control added to the legend and not to this list — or
    /// the reverse — is caught rather than shipped.
    public var statements: [String] {
        kinds.flatMap { [$0.show, $0.hide] }
            + controls.flatMap { c in
                c.values.compactMap { c.sentence(at: $0, basis: nil) }
            }
    }
}
