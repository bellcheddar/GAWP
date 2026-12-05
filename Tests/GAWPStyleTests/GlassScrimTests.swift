import Testing
import Foundation
@testable import GAWPStyle

/// **THE SCRIM'S COMMENT MAKES A CONTRAST CLAIM; THIS IS THE MEASUREMENT.**
///
/// `Chrome.scrim` carried the sentence "0.60 is fable's measured floor: in
/// dark, primary text clears 4.6:1 against the worst case of pure white
/// behind the panel" for a fortnight, and nothing computed it. When Marc
/// asked for more transparency on 2026-12-04 the only way to know what was
/// being spent was to re-derive the figure — and it came back 4.60, so the
/// claim had been true and the floor had been real.
///
/// A number that states a measurement should be measured, or the next
/// person to move it is moving a number whose cost nobody knows.
@Suite("the glass scrim's contrast is what its comment says")
struct GlassScrimTests {

    /// sRGB-encoded value of a neutral `Palette.grey`.
    ///
    /// For C = 0 the OKLab→linear-sRGB matrix collapses to the identity on
    /// L³ — all three channels come out equal — so a neutral grey's linear
    /// luminance is exactly `L³` and this is the standard transfer curve
    /// applied to it.
    static func encoded(greyPercent L: Double) -> Double {
        let linear = pow(L / 100, 3)
        return linear <= 0.0031308
            ? 12.92 * linear
            : 1.055 * pow(linear, 1 / 2.4) - 0.055
    }

    static func linear(_ encoded: Double) -> Double {
        encoded <= 0.04045
            ? encoded / 12.92
            : pow((encoded + 0.055) / 1.055, 2.4)
    }

    /// WCAG contrast between two relative luminances.
    static func ratio(_ a: Double, _ b: Double) -> Double {
        let hi = max(a, b), lo = min(a, b)
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Primary text against the panel, with `behind` showing through it.
    ///
    /// **COMPOSITED IN sRGB, not in linear light.** That is what reproduces
    /// the 4.6:1 the old comment recorded; compositing linearly gives a
    /// different number, and the one that matches what was measured on
    /// screen is the one this uses.
    static func textContrast(scrim: Double, behind: Double) -> Double {
        let ground = encoded(greyPercent: 14)   // Theme.dark.chromeGround
        let text = encoded(greyPercent: 95)     // Theme.dark.text
        let panel = scrim * ground + (1 - scrim) * behind
        return ratio(linear(text), linear(panel))
    }

    @Test("0.60 really was the 4.5:1 floor the old comment claimed")
    func theOldFloorWasReal() {
        let worst = Self.textContrast(scrim: 0.60, behind: 1.0)
        #expect(abs(worst - 4.6) < 0.1,
                "0.60 against white gives \(worst), not the 4.6 claimed")
        #expect(worst >= 4.5, "0.60 was described as clearing AA and gives \(worst)")
        // And one step more transparent does not clear it, which is what
        // makes it a floor rather than a round number.
        let justBelow = Self.textContrast(scrim: 0.58, behind: 1.0)
        #expect(justBelow < 4.5,
                "0.58 gives \(justBelow); then 0.60 was not a floor")
    }

    @Test("the numbers in Chrome.scrim's table are the numbers")
    func theTableIsTrue() {
        // Exactly the table written above `Chrome.scrim`. If somebody
        // moves the constant without re-deriving these, this fails and
        // names the row.
        let rows: [(scrim: Double, white: Double)] = [
            (0.60, 4.6), (0.58, 4.3), (0.55, 3.8), (0.52, 3.5),
        ]
        for row in rows {
            let got = Self.textContrast(scrim: row.scrim, behind: 1.0)
            #expect(abs(got - row.white) < 0.05,
                    "scrim \(row.scrim) against white is \(got), table says \(row.white)")
        }
        let mid = Self.textContrast(scrim: 0.52, behind: 0.5)
        #expect(abs(mid - 8.7) < 0.1,
                "scrim 0.52 against mid-grey is \(mid), table says 8.7")
    }

    /// **WHAT SHIPPED, AND WHAT IT COSTS.**
    ///
    /// Not an assertion that 0.52 is good — Marc asked for it knowing the
    /// trade. It pins the two facts a future reader needs: the shipped
    /// value is below AA for normal text against the worst case, and above
    /// the 3:1 AA asks of large text. If either stops being true the
    /// comment above `Chrome.scrim` has stopped describing the code.
    @Test("the shipped scrim is where the comment says it is")
    func shippedValue() {
        #expect(Chrome.scrim == 0.52)
        let worst = Self.textContrast(scrim: Chrome.scrim, behind: 1.0)
        #expect(worst < 4.5, "the comment says this is below AA normal text")
        #expect(worst >= 3.0,
                "\(worst) is below 3:1, which the comment does not claim")
        // A well is a step above the panel it sits in, not an opaque patch
        // on a transparent one.
        #expect(Chrome.wellFill > Chrome.scrim)
        #expect(Chrome.wellFill - Chrome.scrim <= 0.12,
                "the well has become a solid tile on glass")
    }
}
