import Testing
import Foundation
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **The first real stylisation stage, and the reason it had to come before
/// the artist presets.**
///
/// v1.1 scope item 5 estimated molart's fifteen painter styles as "roughly
/// fifteen new presets on existing machinery", from counting words in the
/// source. The counts were real and meant something else: `posterise` is a
/// boolean on the `toon` material, and `hatch` is `HonestyTexture.hatched`,
/// the texture for alternate conformations. There was no post-process stage
/// at all, so there was nothing to hang a preset on.
///
/// Hatching rather than a brush or swirl effect, because it **cannot move
/// anything** — it re-expresses luminance the renderer already computed. A
/// style that is beautiful and quietly dishonest is the failure this scope
/// item exists to avoid, and an effect with nowhere to hide a lie is the
/// cheapest way to avoid it.
@Suite("Hatching re-expresses shading and invents nothing")
struct HatchPassTests {

    /// A mid-grey subject over a background, as the renderer writes it: BGRA,
    /// depth 1 where nothing was drawn.
    static func frame(width: Int, height: Int, luma: UInt8,
                      subject: Range<Int>) -> ([UInt8], [Float]) {
        var colour = [UInt8](repeating: 255, count: width * height * 4)
        var depth = [Float](repeating: 1, count: width * height)
        for y in 0..<height {
            for x in subject {
                let i = y * width + x
                depth[i] = 0.5
                for k in 0..<3 { colour[i * 4 + k] = luma }
            }
        }
        return (colour, depth)
    }

    @Test("`with hatching` parses and round-trips")
    func statementParses() throws {
        let line = "show the protein as cartoon with hatching"
        #expect(try Canon.parse(line).render() == line)
        #expect(Decoration.hatching.describing == "with hatching")
        #expect(Decoration.hatching.applies(to: .cartoon))
        #expect(Decoration.hatching.applies(to: .spheres))
    }

    /// **THE SILHOUETTE IS NOT TOUCHED.** Hatching that spilled past the
    /// subject's edge would be the effect inventing geometry, which is the
    /// one thing it must not do — and the one thing that would make it the
    /// dishonest style this item was written to avoid.
    @Test("nothing is drawn off the subject")
    func backgroundUntouched() {
        let (c0, depth) = Self.frame(width: 60, height: 40, luma: 90,
                                     subject: 20..<40)
        var c = c0
        let inked = HatchPass.apply(to: &c, depth: depth,
                                    width: 60, height: 40)
        #expect(inked > 0, "nothing was hatched at all")
        for y in 0..<40 {
            for x in 0..<60 where depth[y * 60 + x] >= 1 {
                let o = (y * 60 + x) * 4
                let unchanged = c[o] == c0[o] && c[o + 1] == c0[o + 1]
                    && c[o + 2] == c0[o + 2]
                #expect(unchanged, "background pixel \(x),\(y) was inked")
            }
        }
    }

    /// **Ink is the local colour darkened, not black.** A figure coloured by
    /// chain has to stay coloured by chain, or the legend beside it stops
    /// meaning anything — and black ink would make every chain's hatching
    /// identical while looking, at a glance, like it had worked.
    @Test("hatching keeps the hue it draws over")
    func hueSurvives() {
        var colour = [UInt8](repeating: 255, count: 40 * 40 * 4)
        var depth = [Float](repeating: 0.5, count: 40 * 40)
        _ = depth
        for i in 0..<(40 * 40) {
            // A saturated red, BGRA.
            colour[i * 4] = 20; colour[i * 4 + 1] = 30; colour[i * 4 + 2] = 200
        }
        depth = [Float](repeating: 0.5, count: 40 * 40)
        var c = colour
        let inked = HatchPass.apply(to: &c, depth: depth, width: 40, height: 40)
        #expect(inked > 0)
        var checked = 0
        for i in 0..<(40 * 40) where c[i * 4 + 2] != colour[i * 4 + 2] {
            checked += 1
            // Still red: the red channel stays well above the other two.
            let r = c[i * 4 + 2], g = c[i * 4 + 1], b = c[i * 4]
            let why = "inked pixel is \(r)/\(g)/\(b) — the hue is gone"
            #expect(r > g && r > b, "\(why)")
        }
        #expect(checked > 0, "no pixel was actually darkened")
    }

    /// A highlight is white paper in this idiom, so the lightest tones carry
    /// no line at all — that is what makes the shading readable rather than a
    /// uniform screen over the figure.
    @Test("highlights are left alone")
    func highlightsUntouched() {
        let (c0, depth) = Self.frame(width: 60, height: 40, luma: 250,
                                     subject: 0..<60)
        var c = c0
        let inked = HatchPass.apply(to: &c, depth: depth,
                                    width: 60, height: 40)
        #expect(inked == 0, "\(inked) pixels inked over a highlight")
    }

    /// Darker tones get more line, which is the whole mechanism: a constant
    /// line weight would flatten the shading it is meant to carry.
    @Test("darker tones take more ink")
    func darkerTakesMoreInk() {
        var counts: [Int] = []
        for luma in [200, 140, 60] as [UInt8] {
            var (c, depth) = Self.frame(width: 90, height: 90, luma: luma,
                                        subject: 0..<90)
            counts.append(HatchPass.apply(to: &c, depth: depth,
                                          width: 90, height: 90))
        }
        let why = "ink by tone, light to dark: \(counts)"
        #expect(counts[0] < counts[1], "\(why)")
        #expect(counts[1] < counts[2], "\(why)")
    }

    /// **Spacing is physical, not pixel.** A spacing fixed in pixels hatches
    /// a 300 dpi figure four times as finely as a screen-resolution one —
    /// the scale bar's mistake in another costume, and invisible until
    /// someone prints it.
    @Test("line spacing follows the dpi")
    func spacingFollowsDPI() {
        var fine = [UInt8](repeating: 128, count: 120 * 120 * 4)
        var coarse = fine
        let depth = [Float](repeating: 0.5, count: 120 * 120)
        let at75 = HatchPass.apply(to: &fine, depth: depth,
                                   width: 120, height: 120, dpi: 75)
        let at300 = HatchPass.apply(to: &coarse, depth: depth,
                                    width: 120, height: 120, dpi: 300)
        // MORE INK, NOT FOUR TIMES THE INK, and the difference is worth
        // stating. My first assertion was `at75 > at300 * 2`, reasoning that
        // a quarter the dpi is a quarter the spacing and so four times the
        // lines. It failed, because the spacing is clamped to a minimum of
        // two pixels and the four interleaved phase sets collapse onto each
        // other once the spacing is that small — at spacing 2 the phases
        // `(k * 2) / 4` are 0, 0, 1, 1. The arithmetic was right about
        // spacing and wrong about pixels.
        let why = "75 dpi inked \(at75), 300 dpi inked \(at300)"
        #expect(at75 > at300, "\(why)")
    }

    /// **THE PEN GOES ROUND THE SHAPE LAST, and until 2026-11-26 one of the
    /// two exporters did it the other way.**
    ///
    /// Both call sites carried a comment saying hatching runs first because
    /// an outline drawn before it is hatched over, and the app's test asserted
    /// it — *reading the app's source, while its own doc comment called the
    /// rule "the CLI's own rule"*. `gawp-cli` ran outlines first. The guard
    /// covered the file the rule was written in rather than the rule, which
    /// is the shape `WiringTests` was widened for two days ago.
    ///
    /// Asserted in PIXELS here rather than only in source order, because the
    /// claim is about the figure: every pixel the outline pass inks reads as
    /// the outline's own ink when the pen goes last, and some of them do not
    /// when it goes first.
    @Test("outlines drawn last keep the ink the outline pass gave them")
    func theEdgeSurvivesTheHatching() {
        let w = 64, h = 32
        // Mid-dark, so there is tone at the edge for hatching to re-express.
        // A pale subject would hatch nowhere near the edge and the two orders
        // would agree, which would make this test pass for the wrong reason.
        let (plain, depth) = HatchPassTests.frame(width: w, height: h,
                                                  luma: 90, subject: 8..<56)

        // The edge mask, measured rather than assumed: the pixels the outline
        // pass changes when it runs on its own.
        var edgesOnly = plain
        let edged = OutlinePass.apply(to: &edgesOnly, depth: depth,
                                      width: w, height: h)
        let mask = (0..<(w * h)).filter { i in
            (0..<3).contains { edgesOnly[i * 4 + $0] != plain[i * 4 + $0] }
        }
        #expect(edged > 0 && mask.count == edged,
                "the fixture has no edge, so this test cannot see the order")

        // The order both comments describe, and the one the app had.
        var pen = plain
        HatchPass.apply(to: &pen, depth: depth, width: w, height: h)
        OutlinePass.apply(to: &pen, depth: depth, width: w, height: h)
        let uniform = mask.filter { i in
            (0..<3).allSatisfy { pen[i * 4 + $0] == 40 }
        }
        #expect(uniform.count == mask.count,
                "\(mask.count - uniform.count) of \(mask.count) edge pixels are not the outline's ink, with the pen drawn last")

        // The order `gawp-cli` had, which hatches the edge it has just drawn.
        var reversed = plain
        OutlinePass.apply(to: &reversed, depth: depth, width: w, height: h)
        HatchPass.apply(to: &reversed, depth: depth, width: w, height: h)
        let hatchedOver = mask.filter { i in
            (0..<3).contains { reversed[i * 4 + $0] != 40 }
        }
        #expect(!hatchedOver.isEmpty,
                "hatching after outlines left every edge pixel alone, so the order does not matter and this rule should go")
    }
}
