import Testing
import Foundation
@testable import GAWPStyle

@Suite("Themes")
struct ThemeTests {

    /// `INTERFACE.md` §7.2's central claim, as numbers. Dark runs 26% → 68%
    /// lightness toward the viewer; light runs 74% → 32%.
    @Test("the ribbon depth ramp matches §7.2's stated lightnesses")
    func depthRampLightnesses() {
        let d = Theme.dark
        #expect(abs(d.depthFar.L - 0.26) < 0.01, "dark far \(d.depthFar.L)")
        #expect(abs(d.depthNear.L - 0.68) < 0.01, "dark near \(d.depthNear.L)")

        let l = Theme.light
        #expect(abs(l.depthFar.L - 0.74) < 0.01, "light far \(l.depthFar.L)")
        #expect(abs(l.depthNear.L - 0.32) < 0.01, "light near \(l.depthNear.L)")
    }

    /// The ramp INVERTS between themes. Dark lightens toward the viewer; light
    /// darkens. An inverted dark theme produces grey mush on a light viewport,
    /// which §7.2 calls the single most visible instance of the general rule.
    @Test("the depth ramp inverts between the two themes")
    func rampInverts() {
        #expect(Theme.dark.depthLightensTowardViewer)
        #expect(!Theme.light.depthLightensTowardViewer)
        // So the two ramps run in opposite directions, not one scaled copy.
        let darkDelta = Theme.dark.depthNear.L - Theme.dark.depthFar.L
        let lightDelta = Theme.light.depthNear.L - Theme.light.depthFar.L
        #expect(darkDelta > 0 && lightDelta < 0)
    }

    /// The part that makes the light ramp work rather than merely reverse.
    /// Inverting dark's ramp would give 68% → 26%, a flat grey wash on a light
    /// ground; the fix is to let CHROMA carry the cue lightness cannot.
    @Test("the light ramp gains saturation toward the viewer")
    func lightRampGainsChroma() {
        #expect(Theme.light.depthGainsChromaTowardViewer)
        let gain = Theme.light.depthNear.C - Theme.light.depthFar.C
        #expect(gain > 0.05, "chroma gain is only \(gain)")
        // Dark relies on lightness, so its chroma barely moves.
        let darkGain = abs(Theme.dark.depthNear.C - Theme.dark.depthFar.C)
        #expect(darkGain < gain / 2, "dark chroma moves \(darkGain)")
    }

    /// Independently designed, not inverted. If one theme were the other's
    /// inversion, every pair of corresponding lightnesses would sum to about 1.
    @Test("the themes are not inversions of each other")
    func notInverted() {
        let pairs: [(Colour, Colour)] = [
            (Theme.dark.viewportGround, Theme.light.viewportGround),
            (Theme.dark.chromeGround, Theme.light.chromeGround),
            (Theme.dark.glass, Theme.light.glass),
            (Theme.dark.chip, Theme.light.chip),
            (Theme.dark.border, Theme.light.border),
            (Theme.dark.accent, Theme.light.accent),
        ]
        var inversionLike = 0
        for (d, l) in pairs where abs((d.L + l.L) - 1.0) < 0.04 {
            inversionLike += 1
        }
        // Some pairs may land near a sum of 1 by coincidence; most must not.
        #expect(inversionLike < pairs.count / 2,
                "\(inversionLike) of \(pairs.count) pairs look inverted")
        // The accents in particular are designed apart: the light theme needs a
        // darker, more saturated accent to hold against a bright ground.
        #expect(Theme.light.accent.L < Theme.dark.accent.L)
        #expect(Theme.light.accent.C > Theme.dark.accent.C)
    }

    /// A secondary label that passes contrast in one theme and fails in the
    /// other is exactly the bug independent design is meant to prevent, and it
    /// is invisible until someone reads the app on a bright desk.
    @Test("text contrast holds in both themes")
    func contrastInBothThemes() {
        for theme in [Theme.dark, Theme.light] {
            let primary = Theme.contrast(theme.text, theme.chromeGround)
            let secondary = Theme.contrast(theme.secondaryText, theme.chromeGround)
            // WCAG AA for body text is 4.5:1; large text is 3:1.
            #expect(primary >= 7.0,
                    "\(theme.appearance.rawValue) primary text \(primary):1")
            #expect(secondary >= 3.0,
                    "\(theme.appearance.rawValue) secondary text \(secondary):1")
            // Borders need to be visible but not shout.
            let border = Theme.contrast(theme.border, theme.chromeGround)
            #expect(border > 1.2 && border < 4.5,
                    "\(theme.appearance.rawValue) border \(border):1")
        }
    }

    /// A WARNING NOBODY CAN READ IS WORSE THAN NO WARNING.
    ///
    /// `theme.warning` carries "this figure has unobserved residues" and
    /// "this is a prediction, not a measurement" — the two facts §9 will not
    /// let a figure omit. If it fails contrast on one theme's chrome the
    /// caveat is invisible to exactly the reader it was written for, and the
    /// figure then looks MORE trustworthy than it is.
    ///
    /// It must also be distinguishable from the accent: the accent means
    /// "interactive" and a colour meaning two things means neither. Measured
    /// by hue separation, which is what the eye actually sorts them by.
    @Test("the warning colour is legible and not mistakable for the accent")
    func warningIsLegible() {
        for theme in [Theme.dark, Theme.light] {
            let name = theme.appearance.rawValue
            let onChrome = Theme.contrast(theme.warning, theme.chromeGround)
            #expect(onChrome >= 3.0, "\(name) warning on chrome \(onChrome):1")
            // And on the viewport, since the overlay floats over the figure
            // wherever the user has rotated it.
            let onViewport = Theme.contrast(theme.warning, theme.viewportGround)
            #expect(onViewport >= 3.0,
                    "\(name) warning on viewport \(onViewport):1")
            // Not the accent. A 60° hue gap is the minimum that survives the
            // common forms of colour blindness, and amber-to-blue is ~178°.
            let gap = abs(theme.warning.H - theme.accent.H)
            #expect(min(gap, 360 - gap) >= 60,
                    "\(name) warning and accent are \(gap)° apart")
        }
    }

    /// The viewport is the darkest thing in dark and the lightest in light, so
    /// the figure sits on a ground that does not compete with it.
    @Test("the viewport ground is the extreme of each theme")
    func viewportGround() {
        let d = Theme.dark
        for other in [d.chromeGround, d.glass, d.chip, d.border] {
            #expect(d.viewportGround.L <= other.L)
        }
        let l = Theme.light
        for other in [l.chromeGround, l.glass, l.chip, l.border] {
            #expect(l.viewportGround.L >= other.L)
        }
    }

    @Test("the depth cue holds hue, interpolating only lightness and chroma")
    func depthHoldsHue() {
        for theme in [Theme.dark, Theme.light] {
            let near = theme.depthColour(0)
            let mid = theme.depthColour(0.5)
            let far = theme.depthColour(1)
            // A hue shift would recolour the molecule as it rotated.
            #expect(abs(near.H - far.H) < 1, "hue drifts \(near.H) → \(far.H)")
            #expect(abs(mid.H - near.H) < 1)
            // And the cue is monotonic in lightness across the range.
            if theme.depthLightensTowardViewer {
                #expect(near.L > mid.L && mid.L > far.L)
            } else {
                #expect(near.L < mid.L && mid.L < far.L)
            }
            // Out-of-range depths clamp rather than extrapolate.
            #expect(theme.depthColour(-1) == near)
            #expect(theme.depthColour(2) == far)
        }
    }

    /// §7.3's first "Python tell" is toolbars of 16px icons stacked three rows
    /// deep. The defence against it creeping back is that there is exactly one
    /// size and one stroke width, as constants.
    @Test("the icon metrics are single-valued, and the grid is 8pt")
    func iconMetrics() {
        #expect(IconMetrics.size == 17)
        #expect(IconMetrics.strokeWidth == 1.6)
        #expect(IconMetrics.gridUnit == 8)
        // Snapping keeps a layout from drifting off the grid by accumulating
        // odd paddings.
        #expect(IconMetrics.snap(13) == 16)
        #expect(IconMetrics.snap(3) == 0)
        #expect(IconMetrics.snap(20) == 24)
        #expect(IconMetrics.isOnGrid(24))
        #expect(!IconMetrics.isOnGrid(23))
    }

    @Test("both appearances are reachable by name")
    func lookup() {
        #expect(Theme.of(.dark) == Theme.dark)
        #expect(Theme.of(.light) == Theme.light)
        #expect(Theme.Appearance.allCases.count == 2)
    }
}
