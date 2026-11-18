// The two themes (`INTERFACE.md` §7.2, task 2.15).
//
// Light and dark are designed independently, NOT inverted. §7.2 calls this
// "the single most visible instance of the general rule", and the reason is
// concrete: an inverted dark theme produces grey mush on a light viewport,
// because the depth cue that reads as recession against black reads as haze
// against white.
//
// The ribbon depth ramp is where that bites hardest, so it is the thing this
// file gets exactly right:
//
//   dark   26% → 68% lightness as geometry comes toward the viewer
//   light  74% → 32% lightness, and GAINS SATURATION instead
//
// Note the light theme's second half. Inverting the dark ramp would give
// 68% → 26%, which on a light ground reads as a flat grey wash; the fix is to
// let chroma carry the cue that lightness cannot, so near geometry becomes
// more colourful rather than merely darker.

import Foundation

public struct Theme: Sendable, Equatable {
    public enum Appearance: String, Sendable, CaseIterable { case light, dark }

    public let appearance: Appearance
    /// The viewport ground. `STYLE.md` §7 says the figure owns its background,
    /// so this is the app chrome's ground, not the figure's.
    public let viewportGround: Colour
    /// Window and panel ground behind the chrome.
    public let chromeGround: Colour
    /// Translucent inspector material's base, before it samples the backdrop.
    public let glass: Colour
    /// Chips, pills and inline controls.
    public let chip: Colour
    public let border: Colour
    public let text: Colour
    public let secondaryText: Colour
    /// One accent hue (§7.1). Semantic colour is kept separate from it.
    public let accent: Colour
    /// Ribbon depth ramp: the colour of geometry at the FAR plane and at the
    /// NEAR plane. Interpolated in OKLCH between them.
    public let depthFar: Colour
    public let depthNear: Colour

    /// Whether this theme's depth ramp gets lighter toward the viewer.
    public var depthLightensTowardViewer: Bool {
        depthNear.L > depthFar.L
    }
    /// Whether it gains chroma toward the viewer.
    public var depthGainsChromaTowardViewer: Bool {
        depthNear.C > depthFar.C + 0.005
    }

    /// Depth cue for a normalised depth, 0 at the near plane and 1 at the far.
    public func depthColour(_ t: Float) -> Colour {
        let u = max(0, min(1, t))
        let L = depthNear.L + (depthFar.L - depthNear.L) * u
        let C = depthNear.C + (depthFar.C - depthNear.C) * u
        // Hue is held: the depth cue is lightness and chroma, never a hue
        // shift, which would recolour the molecule as it rotated.
        return OKLab.resolve(L: L, C: C, H: depthNear.H)
    }

    // MARK: - the two palettes

    /// Dark. The ramp runs 26% → 68% lightness toward the viewer.
    public static let dark = Theme(
        appearance: .dark,
        viewportGround: Palette.grey(percent: 8),
        chromeGround: Palette.grey(percent: 14),
        glass: Palette.grey(percent: 22),
        chip: Palette.grey(percent: 26),
        border: Palette.grey(percent: 34),
        text: Palette.grey(percent: 95),
        secondaryText: Palette.grey(percent: 66),
        accent: OKLab.resolve(L: 0.72, C: 0.14, H: 248),
        depthFar: OKLab.resolve(L: 0.26, C: 0.035, H: 248),
        depthNear: OKLab.resolve(L: 0.68, C: 0.045, H: 248))

    /// Light. The ramp runs 74% → 32% lightness toward the viewer AND gains
    /// chroma, because on a light ground lightness alone reads as haze.
    public static let light = Theme(
        appearance: .light,
        viewportGround: Palette.grey(percent: 97),
        chromeGround: Palette.grey(percent: 93),
        glass: Palette.grey(percent: 88),
        chip: Palette.grey(percent: 84),
        border: Palette.grey(percent: 76),
        text: Palette.grey(percent: 16),
        secondaryText: Palette.grey(percent: 42),
        accent: OKLab.resolve(L: 0.52, C: 0.16, H: 248),
        depthFar: OKLab.resolve(L: 0.74, C: 0.025, H: 248),
        depthNear: OKLab.resolve(L: 0.32, C: 0.095, H: 248))

    public static func of(_ appearance: Appearance) -> Theme {
        appearance == .dark ? .dark : .light
    }

    public init(appearance: Appearance, viewportGround: Colour,
                chromeGround: Colour, glass: Colour, chip: Colour,
                border: Colour, text: Colour, secondaryText: Colour,
                accent: Colour, depthFar: Colour, depthNear: Colour) {
        self.appearance = appearance
        self.viewportGround = viewportGround
        self.chromeGround = chromeGround
        self.glass = glass
        self.chip = chip
        self.border = border
        self.text = text
        self.secondaryText = secondaryText
        self.accent = accent
        self.depthFar = depthFar
        self.depthNear = depthNear
    }

    /// Contrast ratio between two colours, by WCAG's relative luminance.
    ///
    /// Not an accessibility box-tick: a secondary label that fails contrast in
    /// one theme and passes in the other is exactly the bug that independent
    /// design is supposed to prevent, and it is invisible until someone reads
    /// the app on a bright desk.
    public static func contrast(_ a: Colour, _ b: Colour) -> Float {
        func luminance(_ c: Colour) -> Float {
            func channel(_ v: Float) -> Float {
                v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(c.r) + 0.7152 * channel(c.g)
                 + 0.0722 * channel(c.b)
        }
        let la = luminance(a), lb = luminance(b)
        let hi = max(la, lb), lo = min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }
}

/// The icon set's fixed metrics (`INTERFACE.md` §7.1).
///
/// One monoline set at a single stroke weight, everywhere. §7.3 lists
/// "toolbars of 16px icons stacked three rows deep" as the first Python tell,
/// and the defence against it creeping back is that there is exactly one size
/// and one stroke width and they are constants rather than per-call arguments.
public enum IconMetrics {
    public static let size: Float = 17
    public static let strokeWidth: Float = 1.6
    /// 8pt grid, obeyed without exception (§7.1).
    public static let gridUnit: Float = 8

    /// Snaps a dimension to the grid. Used so a layout cannot drift off it by
    /// accumulating odd paddings.
    public static func snap(_ value: Float) -> Float {
        (value / gridUnit).rounded() * gridUnit
    }
    public static func isOnGrid(_ value: Float) -> Bool {
        abs(value - snap(value)) < 0.001
    }
}
