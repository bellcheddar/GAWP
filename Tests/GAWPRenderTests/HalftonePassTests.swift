import Testing
import Foundation
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **The second stylisation stage, and the reason there has to be more than
/// one.**
///
/// v1.1 scope item 5's own conclusion is that the honest shape of the
/// painter styles is *"a post-process pass first — halftone, ink wash,
/// brush direction, flat-colour segmentation — and the presets after it"*.
/// With one pass the presets are combinations of a single effect with the
/// seven materials and five lightings, which is the "fifteen combinations
/// wearing painters' names" failure the item was written to avoid.
///
/// Halftone rather than brush direction, of the three left, because it is
/// the one that **cannot move anything** — it re-expresses luminance the
/// renderer already computed, as hatching does, while reading as a
/// completely different idiom.
@Suite("Halftone screens the shading and invents nothing")
struct HalftonePassTests {

    @Test("`with halftone` parses and round-trips")
    func statementParses() throws {
        let line = "show the protein as cartoon with halftone"
        #expect(try Canon.parse(line).render() == line)
        #expect(Decoration.halftone.describing == "with halftone")
        #expect(Decoration.halftone.applies(to: .cartoon))
        #expect(Decoration.halftone.applies(to: .spheres))
    }

    /// **THE SILHOUETTE IS NOT TOUCHED.** A dot that spilled past the edge
    /// would be the effect inventing geometry, which is the one thing a
    /// stylisation pass must not do.
    @Test("nothing is drawn off the subject")
    func stopsAtTheSilhouette() {
        // **THE BACKGROUND IS GREY HERE, not the renderer's white, and that
        // is the whole point of the fixture.** With a white ground this test
        // passed with the depth guard DELETED: white is above the highlight
        // threshold, so the tone test refused the background and the
        // silhouette rule was never the thing being enforced. A guard whose
        // subject is already protected by a different guard has not been
        // tested, which is the trap `gawp-guard-that-cannot-fail` names.
        let w = 64, h = 48, subject = 20..<44
        var colour = [UInt8](repeating: 128, count: w * h * 4)
        var depth = [Float](repeating: 1, count: w * h)
        for y in 0..<h {
            for x in subject {
                let i = y * w + x
                depth[i] = 0.5
                for k in 0..<3 { colour[i * 4 + k] = 90 }
            }
        }
        var screened = colour
        let inked = HalftonePass.apply(to: &screened, depth: depth,
                                       width: w, height: h)
        #expect(inked > 0, "nothing was screened, so this proves nothing")
        for y in 0..<h {
            for x in 0..<w where !subject.contains(x) {
                let o = (y * w + x) * 4
                #expect(screened[o] == 128 && screened[o + 1] == 128
                        && screened[o + 2] == 128,
                        "the screen inked background at \(x),\(y)")
            }
        }
    }

    /// Ink is the local colour darkened, never black: a figure coloured by
    /// chain stays coloured by chain, and its legend still means what it
    /// says. Pure black would make every chain's screen identical and
    /// silently discard what the colour was carrying.
    @Test("the screen keeps the hue it draws over")
    func keepsTheHue() {
        let w = 48, h = 32
        var colour = [UInt8](repeating: 255, count: w * h * 4)
        let depth = [Float](repeating: 0.5, count: w * h)
        // BGRA: a saturated red subject.
        for i in 0..<(w * h) {
            colour[i * 4] = 20; colour[i * 4 + 1] = 30; colour[i * 4 + 2] = 200
        }
        var screened = colour
        HalftonePass.apply(to: &screened, depth: depth, width: w, height: h)
        var changed = 0
        for i in 0..<(w * h) where screened[i * 4 + 2] != 200 {
            changed += 1
            // Red still dominates: the dot is darker red, not grey or black.
            #expect(screened[i * 4 + 2] > screened[i * 4],
                    "the screen flattened the hue it drew over")
        }
        #expect(changed > 0, "nothing was screened, so this proves nothing")
    }

    /// A highlight is bare paper. Screening one would put ink where the
    /// renderer put a specular, which is the opposite of what the tone says.
    ///
    /// Enforced twice over, which is worth knowing before trusting a
    /// mutation of it: above the threshold the tone clamps to zero and the
    /// dot has no radius, so deleting the `lightest` test alone leaves this
    /// passing. Raising the threshold past white is the mutation that
    /// reaches it, and it is the one recorded against this test.
    @Test("highlights are left alone")
    func highlightsStayWhite() {
        let (colour, depth) = HatchPassTests.frame(width: 40, height: 40,
                                                   luma: 250, subject: 0..<40)
        var screened = colour
        let inked = HalftonePass.apply(to: &screened, depth: depth,
                                       width: 40, height: 40)
        #expect(inked == 0, "\(inked) pixels of ink in a highlight")
    }

    /// **AREA CARRIES TONE, which is what makes this a halftone screen and
    /// not a texture.** A dot radius taken straight from the tone screens a
    /// mid grey at a quarter coverage rather than half, so every figure
    /// comes out pale and the dots open only in the shadows.
    @Test("darker tones take more ink, in proportion to area")
    func darkerTakesMoreInk() {
        func coverage(_ luma: UInt8) -> Double {
            let (colour, depth) = HatchPassTests.frame(width: 96, height: 96,
                                                       luma: luma,
                                                       subject: 0..<96)
            var screened = colour
            let inked = HalftonePass.apply(to: &screened, depth: depth,
                                           width: 96, height: 96)
            return Double(inked) / Double(96 * 96)
        }
        let pale = coverage(200), mid = coverage(128), deep = coverage(40)
        let why = "pale \(pale), mid \(mid), deep \(deep)"
        #expect(pale < mid && mid < deep, "\(why)")

        // **AND THE RATIO IS THE TEST, not the ordering.** More ink for a
        // deeper tone is true of a radius taken straight from the tone as
        // well, so the ordering alone does not reach the rule this test is
        // named for. The tones here are 0.129, 0.442 and 0.826 of full, and
        // coverage linear in INK tracks them: measured 0.200, 0.697, 0.982,
        // which is 1.55, 1.58 and 1.19 times the tone — flat until the dots
        // close up. Radius taken from the tone gives 0.026, 0.306, 0.936:
        // 0.20, 0.69, 1.13 times, a figure that is pale everywhere but the
        // shadows.
        //
        // So the mid tone, 3.43 times the pale one, must take between two
        // and five times its ink. Without the square root it takes 11.8.
        #expect(mid > pale * 2 && mid < pale * 5, "\(why)")
    }

    /// Spacing is physical, not pixel — `HatchPass`'s rule, and the scale
    /// bar's before it. A ruling fixed in pixels screens a 300 dpi figure
    /// four times as finely as a screen-resolution one, and nobody sees it
    /// until it is printed.
    @Test("the ruling follows the dpi")
    func rulingFollowsDPI() {
        let (colour, depth) = HatchPassTests.frame(width: 120, height: 120,
                                                   luma: 110, subject: 0..<120)
        var fine = colour, coarse = colour
        let at75 = HalftonePass.apply(to: &fine, depth: depth,
                                      width: 120, height: 120, dpi: 75)
        let at300 = HalftonePass.apply(to: &coarse, depth: depth,
                                       width: 120, height: 120, dpi: 300)
        // The same TONE at both, so the coverage is similar either way; what
        // changes is how many dots carry it. Counted as cells rather than as
        // ink, a finer ruling is more dots of the same total area — so the
        // test is that the pattern differs, and that neither vanished.
        #expect(at75 > 0 && at300 > 0)
        #expect(fine != coarse, "the ruling ignored the dpi")
    }

    /// **THE SCREEN IS AT 45°**, as a press screens a single ink. A lattice
    /// aligned with the pixel grid reads as scan lines rather than as a
    /// screen, and on a figure made of horizontal ribbons it reads as a
    /// property of the molecule.
    @Test("the lattice does not line up with the pixel grid")
    func screenIsRotated() {
        let (colour, depth) = HatchPassTests.frame(width: 96, height: 96,
                                                   luma: 120, subject: 0..<96)
        var screened = colour
        HalftonePass.apply(to: &screened, depth: depth, width: 96, height: 96)
        // Every row carries some ink and some paper. An axis-aligned screen
        // leaves whole rows untouched between its lines; a rotated one
        // cannot.
        for y in 0..<96 {
            var inked = 0
            for x in 0..<96 where screened[(y * 96 + x) * 4] != 120 {
                inked += 1
            }
            #expect(inked > 0 && inked < 96,
                    "row \(y) is \(inked) of 96 inked, so the screen runs with the pixel grid")
        }
    }

    /// **THE TWO INTERIOR PASSES RE-EXPRESS ONE SHADING, not each other's
    /// ink.** Screening the tone out of a buffer hatching has already drawn
    /// into treats the hatch lines as deep shade and opens the dots over
    /// them — the same defect as drawing outlines before hatching, which
    /// disagreed between the two exporters until 2026-11-26.
    @Test("halftone screens the renderer's shading, not hatching's ink")
    func readsTheOriginalShading() {
        let w = 96, h = 96
        let (plain, depth) = HatchPassTests.frame(width: w, height: h,
                                                  luma: 120, subject: 0..<w)
        var hatched = plain
        HatchPass.apply(to: &hatched, depth: depth, width: w, height: h)

        var honest = hatched
        let fromShading = HalftonePass.apply(to: &honest, depth: depth,
                                             width: w, height: h,
                                             source: plain)
        var compounded = hatched
        let fromInk = HalftonePass.apply(to: &compounded, depth: depth,
                                         width: w, height: h)
        #expect(fromShading > 0 && fromInk > 0)
        #expect(fromInk > fromShading,
                "screening \(fromInk) against \(fromShading): the pass reads the same tone either way, so `source` is doing nothing")
    }
}
