import Testing
import Foundation
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **The third stylisation stage, and the last one v1.1 item 5's own list
/// permits.**
///
/// The item names four post-process passes — halftone, ink wash, brush
/// direction, flat-colour segmentation — and brush direction is the one that
/// would move ink across the figure, which is the criterion `HatchPass` was
/// chosen under and which rules it out rather than in.
///
/// This is the one the largest number of the remaining presets need: the
/// cut-paper, poster and block-print idioms are all a figure reduced to a
/// few flat areas of one colour.
@Suite("Flat colour quantises lightness and nothing else")
struct FlatColourPassTests {

    @Test("`with flat colour` parses and round-trips")
    func statementParses() throws {
        let line = "show the protein as cartoon with flat colour"
        #expect(try Canon.parse(line).render() == line)
        #expect(Decoration.flatColour.describing == "with flat colour")
        #expect(Decoration.flatColour.applies(to: .surface))
        #expect(Decoration.flatColour.applies(to: .spheres))
    }

    /// A grey ground, not the renderer's white, for the reason
    /// `HalftonePass`'s own silhouette test records: a fixture protected by
    /// a different rule does not test the rule it is named for.
    @Test("nothing is flattened off the subject")
    func stopsAtTheSilhouette() {
        let w = 64, h = 48, subject = 20..<44
        var colour = [UInt8](repeating: 128, count: w * h * 4)
        var depth = [Float](repeating: 1, count: w * h)
        for y in 0..<h {
            for x in subject {
                let i = y * w + x
                depth[i] = 0.5
                for k in 0..<3 { colour[i * 4 + k] = UInt8(60 + x * 3) }
            }
        }
        var flat = colour
        let moved = FlatColourPass.apply(to: &flat, depth: depth,
                                         width: w, height: h)
        #expect(moved > 0, "nothing was flattened, so this proves nothing")
        for y in 0..<h {
            for x in 0..<w where !subject.contains(x) {
                #expect(flat[(y * w + x) * 4] == 128,
                        "the background was flattened at \(x),\(y)")
            }
        }
    }

    /// **THE WHOLE POINT: a gradient comes back as bands.** A figure whose
    /// shading still runs smoothly has not been flattened, whatever the
    /// pass reports.
    @Test("a gradient comes back as a few flat bands")
    func gradientBecomesBands() {
        let w = 256, h = 8
        var colour = [UInt8](repeating: 255, count: w * h * 4)
        let depth = [Float](repeating: 0.5, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                // **FROM 1, NOT 0.** A pixel with no light has no
                // lightness to band and is left alone, so a ramp that
                // starts at pure black comes back with a fifth value that
                // is not a band at all — true, and not what this test is
                // about.
                for k in 0..<3 {
                    colour[(y * w + x) * 4 + k] = UInt8(max(1, x))
                }
            }
        }
        var flat = colour
        // **FOUR, SPELLED OUT, not `defaultLevels`.** Asserting against the
        // constant made this a guard that moves with its subject: setting
        // the default to 200 left it passing, because the expectation read
        // the mutated value. Caught by planting exactly that.
        FlatColourPass.apply(to: &flat, depth: depth, width: w, height: h,
                             levels: 4)
        let before = Set((0..<(w * h)).map { colour[$0 * 4] })
        let after = Set((0..<(w * h)).map { flat[$0 * 4] })
        #expect(before.count > 200, "the fixture is not a gradient")
        #expect(after.count <= 4,
                "\(after.count) distinct tones survived four bands")
        #expect(FlatColourPass.defaultLevels == 4,
                "the shipped default is \(FlatColourPass.defaultLevels) bands, which is not what this suite measures")
    }

    /// **LIGHTNESS IS QUANTISED AND CHROMATICITY IS NOT.** Rounding each
    /// channel on its own moves the hue, and a figure coloured by chain
    /// comes back with chains that no longer match their legend — the same
    /// failure the other two stages avoid by darkening the local colour
    /// rather than inking in black.
    @Test("the hue survives the flattening")
    func hueSurvives() {
        let w = 64, h = 16
        var colour = [UInt8](repeating: 255, count: w * h * 4)
        let depth = [Float](repeating: 0.5, count: w * h)
        // BGRA: a red that runs from dark to light across the frame.
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                let t = Float(x) / Float(w - 1)
                colour[o] = UInt8(10 + 40 * t)
                colour[o + 1] = UInt8(20 + 60 * t)
                colour[o + 2] = UInt8(90 + 160 * t)
            }
        }
        var flat = colour
        FlatColourPass.apply(to: &flat, depth: depth, width: w, height: h)
        for i in 0..<(w * h) {
            let o = i * 4
            // Still red-dominant, and in the same order as it went in.
            #expect(flat[o + 2] > flat[o + 1] && flat[o + 1] > flat[o],
                    "the channels changed order at \(i): the hue moved")
            // And the ratio is held to within quantisation: a pixel that
            // went in twice as red as it was green comes out the same.
            let was = Double(colour[o + 2]) / Double(max(colour[o], 1))
            let now = Double(flat[o + 2]) / Double(max(flat[o], 1))
            #expect(abs(now - was) < was * 0.35,
                    "the red/blue ratio moved from \(was) to \(now)")
        }
    }

    /// An interior pass re-expresses the shading the RENDERER computed and
    /// never another interior pass's ink — `HalftonePass`'s rule, and the
    /// pen-order defect of 2026-11-26 in its third costume.
    @Test("flattening reads the renderer's shading, not hatching's ink")
    func readsTheOriginalShading() {
        let w = 96, h = 96
        let (plain, depth) = HatchPassTests.frame(width: w, height: h,
                                                  luma: 120, subject: 0..<w)
        var hatched = plain
        HatchPass.apply(to: &hatched, depth: depth, width: w, height: h)

        var honest = hatched
        FlatColourPass.apply(to: &honest, depth: depth, width: w, height: h,
                             source: plain)
        var compounded = hatched
        FlatColourPass.apply(to: &compounded, depth: depth,
                             width: w, height: h)
        #expect(honest != compounded,
                "the pass reads the same tone either way, so `source` does nothing")

        // **THE OBSERVABLE IS THE RATIO, not the band count.** The subject
        // is one tone, so reading the ORIGINAL scales every pixel by the
        // same factor and the hatch lines keep their contrast against the
        // paper around them. Reading the INK bands the lines separately and
        // pulls them towards their own level, which is the pass flattening
        // another pass's strokes instead of the figure's shading.
        //
        // My first version asserted that the honest pass left FEWER bands,
        // which is false of a uniform fixture and failed on the first run:
        // both orders leave two values, and the question is which two.
        let line = hatched.indices.filter { $0 % 4 == 0 && hatched[$0] < 120 }
        let paper = hatched.indices.filter { $0 % 4 == 0 && hatched[$0] >= 120 }
        let first = try? #require(line.first)
        let second = try? #require(paper.first)
        if let a = first, let b = second {
            let was = Double(hatched[a]) / Double(hatched[b])
            let kept = Double(honest[a]) / Double(honest[b])
            let lost = Double(compounded[a]) / Double(compounded[b])
            #expect(abs(kept - was) < 0.02,
                    "the stroke's contrast moved from \(was) to \(kept) while reading the renderer's shading")
            #expect(abs(lost - was) > abs(kept - was),
                    "reading the ink changed nothing: \(was) -> \(lost)")
        }
    }
}
