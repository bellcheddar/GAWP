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
    /// For a fact a reader must not miss: unobserved residues, a predicted
    /// model. SEMANTIC, so it is not the accent — the accent means "this is
    /// interactive", and a colour that means two things means neither.
    ///
    /// Amber (H 70) rather than red: these are caveats about what a figure
    /// can support, not errors. Red would read as "something broke", which
    /// would be a lie about a perfectly good structure that simply has a
    /// disordered loop. It keeps the accent's lightness in each theme, so it
    /// carries the same contrast against the same grounds.
    public let warning: Colour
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
        warning: OKLab.resolve(L: 0.78, C: 0.15, H: 70),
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
        warning: OKLab.resolve(L: 0.48, C: 0.14, H: 70),
        depthFar: OKLab.resolve(L: 0.74, C: 0.025, H: 248),
        depthNear: OKLab.resolve(L: 0.32, C: 0.095, H: 248))

    public static func of(_ appearance: Appearance) -> Theme {
        appearance == .dark ? .dark : .light
    }

    /// **The palette to draw, given what the user chose and what macOS says.**
    ///
    /// §7.2 builds two palettes independently and selects between them. That
    /// was implemented against the system appearance ALONE, so one of the two
    /// finished palettes could only be reached by changing the appearance of
    /// the user's entire Mac. `nil` means follow the system, which is the
    /// default and the behaviour that existed before; anything else is the
    /// user overriding it.
    ///
    /// A function rather than a computed property on the view, because a rule
    /// kept in `GAWPApp` cannot be tested: it is an executable target and no
    /// test bundle can import it.
    public static func of(preference: Appearance?,
                          system: Appearance) -> Theme {
        of(preference ?? system)
    }

    public init(appearance: Appearance, viewportGround: Colour,
                chromeGround: Colour, glass: Colour, chip: Colour,
                border: Colour, text: Colour, secondaryText: Colour,
                accent: Colour, warning: Colour,
                depthFar: Colour, depthNear: Colour) {
        self.appearance = appearance
        self.viewportGround = viewportGround
        self.chromeGround = chromeGround
        self.glass = glass
        self.chip = chip
        self.border = border
        self.text = text
        self.secondaryText = secondaryText
        self.accent = accent
        self.warning = warning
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
/// The type scale — `INTERFACE.md` §7.1: "A real type scale with weight
/// contrast. `font-variant-numeric: tabular-nums` on every number."
///
/// Closes §7.3's tell 5, "11px system font, no hierarchy". Nothing encoded a
/// scale before, which meant the tell could only be checked by eye on an app
/// that does not exist yet — so the one visual decision §7.1 states in words
/// had no representation in the code at all.
///
/// A scale, not a list of sizes: each step is a fixed ratio from the body
/// size, so the hierarchy survives someone changing the base. 1.2 (minor
/// third) because a protein viewer's chrome needs many steps close together
/// rather than a few dramatic ones — a 1.414 scale reaches 32pt by the third
/// heading and a dense inspector has nowhere left to go.
public enum TypeScale {
    /// The body size. Not 11: §7.3 names "11px system font" as the tell.
    public static let body: Float = 13
    /// Minor third.
    public static let ratio: Float = 1.2

    public enum Role: String, Sendable, CaseIterable {
        case caption, secondary, body, emphasis, title, display
    }

    /// **INTEGERS, AND NOTHING UNDER 11 ON GLASS.**
    ///
    /// The pure 1.2 ratio gave `caption` 9.03 pt and `secondary` 10.83 —
    /// both fractional, and both below the 11 pt §7.3 names as the tell of
    /// a cramped inspector. Caption is used 41 times across the app,
    /// including every line number, every "in force" row and every chip, and
    /// four places derived a 7 pt from it. Over a moving 3D scene that is
    /// the size half of Marc's "text that cannot be read"; the colour-scheme
    /// mismatch was the other half.
    ///
    /// Fable's review of 2026-11-28 set these numbers. The ratio stays for
    /// the upper steps, where it reads correctly; the lower two are stated
    /// outright rather than derived, because a scale that derives an
    /// illegible number is a scale with a wrong bottom.
    public static func size(_ role: Role) -> Float {
        switch role {
        case .caption:   11
        case .secondary: 12
        case .body:      body                       // 13
        case .emphasis:  body                       // same size, more weight
        case .title:     16
        case .display:   19
        }
    }

    /// WEIGHT CONTRAST, which is the half of §7.1 that a size scale alone does
    /// not provide. `emphasis` is the proof the two axes are independent: the
    /// same size as body, heavier — hierarchy without taking more space, which
    /// is what a dense inspector needs.
    public static func weight(_ role: Role) -> Int {
        switch role {
        // Caption carries labels and numbers over glass, where 400 at 11 pt
        // reads thin. Medium costs no space and is the cheapest legibility
        // there is.
        case .caption: 500
        case .secondary: 400
        case .body: 400
        case .emphasis: 600
        case .title: 600
        case .display: 700
        }
    }

    /// §7.1: "tabular-nums on every number." Not a preference — a column of
    /// residue numbers that shifts as digits change is unreadable, and a
    /// B-factor that jitters while a slider moves looks like a bug.
    public static let tabularFigures = true
}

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
