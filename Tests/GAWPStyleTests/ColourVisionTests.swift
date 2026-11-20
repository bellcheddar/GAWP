import Testing
import Foundation
@testable import GAWPStyle

/// COLOUR BLINDNESS AS A LIVE CHECK.
///
/// `STYLE.md` §9: "~8% of men have red–green CVD, and the standard red/green
/// apo-holo figure is illegible to them." A figure carrying its meaning in hue
/// alone fails one reader in twelve, and the author cannot tell — the colours
/// look fine to them. The simulation is how they find out.
@Suite("A figure as a colour-blind reader sees it")
struct ColourVisionTests {

    static let red: (r: Float, g: Float, b: Float) = (0.85, 0.15, 0.15)
    static let green: (r: Float, g: Float, b: Float) = (0.15, 0.70, 0.25)
    static let blue: (r: Float, g: Float, b: Float) = (0.20, 0.40, 0.90)

    /// GREY STAYS GREY. The simulation must not tint a neutral.
    ///
    /// A dichromat sees greys exactly as a trichromat does — the collapse is
    /// along a confusion line through white, so white is a fixed point. If
    /// this drifts, every figure looks subtly wrong under simulation and the
    /// author learns to distrust the tool rather than fix the figure.
    @Test("neutrals are unchanged")
    func neutralsUnchanged() {
        for v in [Float(0), 0.25, 0.5, 0.75, 1.0] {
            for kind in ColourVision.allCases {
                let out = kind.simulate(r: v, g: v, b: v)
                #expect(abs(out.r - v) < 0.02,
                        "\(kind) shifted grey \(v) red to \(out.r)")
                #expect(abs(out.g - v) < 0.02,
                        "\(kind) shifted grey \(v) green to \(out.g)")
                #expect(abs(out.b - v) < 0.02,
                        "\(kind) shifted grey \(v) blue to \(out.b)")
            }
        }
    }

    /// RED AND GREEN COLLAPSE under red–green CVD, which is the whole point.
    ///
    /// If they stayed apart the simulation would be showing the author that
    /// their red/green figure is fine, which is the one answer it must never
    /// give. Measured against the separation the same pair keeps for a
    /// trichromat.
    @Test("red and green merge for a red–green dichromat")
    func redGreenMerges() {
        let trichromat = sqrt(
            pow(Self.red.r - Self.green.r, 2)
            + pow(Self.red.g - Self.green.g, 2)
            + pow(Self.red.b - Self.green.b, 2))
        for kind in [ColourVision.protanopia, .deuteranopia] {
            let seen = kind.separation(Self.red, Self.green)
            #expect(seen < trichromat * 0.5,
                    "\(kind) keeps red and green \(seen) apart of \(trichromat)")
        }
    }

    /// AND BLUE SURVIVES RED–GREEN CVD, so the simulation is not simply
    /// washing everything out.
    ///
    /// Stated separately because a transform that collapsed every pair would
    /// pass the test above and be useless: it would tell an author their
    /// perfectly legible blue/orange figure was unreadable.
    @Test("blue stays distinct from red for a red–green dichromat")
    func blueSurvives() {
        for kind in [ColourVision.protanopia, .deuteranopia] {
            let seen = kind.separation(Self.red, Self.blue)
            #expect(seen > 0.2,
                    "\(kind) collapsed red and blue to \(seen) — too strong")
        }
    }

    /// The transform is its own fixed point: simulating twice changes nothing
    /// more, because the first pass already lies on the dichromat's plane.
    @Test("simulating twice is the same as simulating once")
    func idempotent() {
        for kind in ColourVision.allCases {
            let once = kind.simulate(r: Self.green.r, g: Self.green.g,
                                     b: Self.green.b)
            let twice = kind.simulate(r: once.r, g: once.g, b: once.b)
            let d = sqrt(pow(once.r - twice.r, 2) + pow(once.g - twice.g, 2)
                         + pow(once.b - twice.b, 2))
            #expect(d < 0.03, "\(kind) is not idempotent: moved \(d)")
        }
    }

    /// THE SECONDARY STRUCTURE DEFAULT MUST SURVIVE RED–GREEN CVD.
    ///
    /// `STYLE.md` §9 opens by stating that default categorical palettes are
    /// Okabe–Ito derived, and closes with the reason: *"the standard
    /// red/green apo-holo figure is illegible to them."* The secondary
    /// structure key is the most-used categorical palette GAWP has — it is on
    /// every cartoon figure coloured that way — so if any palette has to be
    /// safe, it is this one.
    ///
    /// Measured the moment the simulation existed, and the measurement
    /// **contradicted my eye**. The simulated 1UBQ looked to me like olive
    /// helix against yellow strand — two shades of one thing. The numbers say
    /// otherwise:
    ///
    /// | pair | protanopia | deuteranopia |
    /// |---|---|---|
    /// | helix · strand | 0.369 | 0.328 |
    /// | helix · loop | 0.275 | 0.296 |
    /// | strand · loop | 0.600 | 0.612 |
    ///
    /// They separate by lightness, which is precisely the channel a dichromat
    /// still has, and which I discounted because I was looking for a hue
    /// difference. **This is why the check is a measurement and not a
    /// glance** — the same reason the helix frame needed numbers rather than
    /// three rounds of looking at renders.
    ///
    /// The floor is 0.20: below every observed value with margin, far above
    /// the ~0.05 a genuinely merged pair gives, so it fails on a real
    /// regression rather than passing whatever ships.
    @Test("helix and strand stay apart under red–green CVD")
    func secondaryStructureSurvives() {
        guard let helix = Palette.colour(hue: "red"),
              let strand = Palette.colour(hue: "yellow"),
              let loop = Palette.colour(hue: "teal") else {
            Issue.record("the secondary structure hues are not in the palette")
            return
        }
        for kind in [ColourVision.protanopia, .deuteranopia] {
            let hs = kind.separation((helix.r, helix.g, helix.b),
                                     (strand.r, strand.g, strand.b))
            let hl = kind.separation((helix.r, helix.g, helix.b),
                                     (loop.r, loop.g, loop.b))
            let sl = kind.separation((strand.r, strand.g, strand.b),
                                     (loop.r, loop.g, loop.b))
            #expect(hs > 0.20,
                    "\(kind): helix and strand are \(hs) apart")
            #expect(hl > 0.20, "\(kind): helix and loop are \(hl) apart")
            #expect(sl > 0.20, "\(kind): strand and loop are \(sl) apart")
        }
    }

    /// AND NO CHAIN COLOUR DISAPPEARS INTO THE PAGE.
    ///
    /// A different failure from two chains merging, and one the pairwise test
    /// below cannot see: a colour that simulates to near-white is invisible
    /// on a white export ground **whatever the other chains do**. The reader
    /// does not confuse it with another chain; they do not see it at all.
    ///
    /// Found by simulating 1HHO under protanopia and noticing one chain had
    /// gone pale. §9's figure ground is white, so white is what to measure
    /// against.
    @Test("no chain colour vanishes into a white page under CVD")
    func chainColoursStayVisible() {
        let white: (r: Float, g: Float, b: Float) = (1, 1, 1)
        for kind in ColourVision.allCases {
            for n in 0..<12 {
                let c = Palette.all[Int(ColourScheme.chainHue(UInt8(n))) - 1]
                let seen = kind.separation((c.colour.r, c.colour.g, c.colour.b),
                                           white)
                let why = "chain \(n) — \(c.name) — is \(seen) from white "
                    + "under \(kind)"
                #expect(seen > 0.25, "\(why)")
            }
        }
    }

    /// THE SHIPPED CHAIN COLOURS SURVIVE RED–GREEN CVD.
    ///
    /// This is the test that earns the feature. `chainHue` strides five hues
    /// apart so consecutive chains differ — but "different" was only ever
    /// checked for a trichromat. Two chains that a third of a lab cannot tell
    /// apart are two chains nobody should be shown.
    @Test("consecutive chain colours stay apart under red–green CVD")
    func chainColoursSurvive() {
        for kind in [ColourVision.protanopia, .deuteranopia] {
            for n in 0..<6 {
                let a = Palette.all[Int(ColourScheme.chainHue(UInt8(n))) - 1]
                let b = Palette.all[Int(ColourScheme.chainHue(UInt8(n + 1))) - 1]
                let seen = kind.separation((a.colour.r, a.colour.g, a.colour.b),
                                           (b.colour.r, b.colour.g, b.colour.b))
                let why = "chains \(n) and \(n + 1) — \(a.name) vs \(b.name) — "
                    + "are \(seen) apart under \(kind)"
                #expect(seen > 0.12, "\(why)")
            }
        }
    }
}
