import Testing
import Foundation
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **The fourth stage, and the one that completes v1.1 item 5's own list.**
///
/// The estimate names halftone, ink wash, brush direction and flat-colour
/// segmentation. Brush direction is the one that would move ink across the
/// figure, which is `HatchPass`'s criterion applied against it.
///
/// The four built are one quantity treated four ways — lightness as line
/// density, as dot area, in bands, and softened — and none of them touches
/// chromaticity. That is not a convention observed four times: it is the
/// reason each effect was picked over the one it beat.
@Suite("A wash softens the modelling and moves no colour")
struct WashPassTests {

    @Test("`with a wash` parses and round-trips")
    func statementParses() throws {
        let line = "show the protein as cartoon with a wash"
        #expect(try Canon.parse(line).render() == line)
        #expect(Decoration.wash.describing == "with a wash")
        #expect(Decoration.wash.applies(to: .surface))
    }

    /// **THE ARTICLE IS PART OF THE OPERAND, and that made the pass a
    /// silent no-op on its first run.** `with a wash` arrives as `a wash`,
    /// the way `with a base ladder` arrives as `a base ladder`, so an
    /// equality test against `wash` is false: the statement parsed,
    /// round-tripped, printed *"decoration with a wash: not applied in v1"*
    /// to stderr and changed nothing. Found by rendering the figure.
    @Test("the decoration survives being asked for with its article")
    func articleDoesNotHideIt() throws {
        let parsed = try Canon.parse("show the protein as cartoon with a wash")
        let operands = parsed.modifiers
            .filter { $0.kind == .withDecoration }
            .compactMap { $0.operands.first }
        #expect(operands == ["a wash"],
                "the operand is \(operands), so the exporters' match must allow for it")
    }

    /// Only subject pixels contribute, so the edge is the average of the
    /// figure beside it and never of the paper beyond it. A blur that read
    /// the background would fade the silhouette outwards into a halo, which
    /// is the effect inventing geometry.
    @Test("nothing is softened off the subject, and the edge does not fade")
    func stopsAtTheSilhouette() {
        let w = 64, h = 48, subject = 20..<44
        var colour = [UInt8](repeating: 128, count: w * h * 4)
        var depth = [Float](repeating: 1, count: w * h)
        for y in 0..<h {
            for x in subject {
                let i = y * w + x
                depth[i] = 0.5
                for k in 0..<3 { colour[i * 4 + k] = UInt8(40 + (x - 20) * 8) }
            }
        }
        var washed = colour
        let moved = WashPass.apply(to: &washed, depth: depth,
                                   width: w, height: h)
        #expect(moved > 0, "nothing was softened, so this proves nothing")
        for y in 0..<h {
            for x in 0..<w where !subject.contains(x) {
                #expect(washed[(y * w + x) * 4] == 128,
                        "the wash reached the background at \(x),\(y)")
            }
        }
    }

    /// **THE SOFTENING IS THE POINT.** A pass that reported pixels and left
    /// the modelling as sharp as it found it would satisfy any count.
    @Test("a hard step comes back as a gradual one")
    func thestepSoftens() {
        let w = 96, h = 16
        var colour = [UInt8](repeating: 255, count: w * h * 4)
        let depth = [Float](repeating: 0.5, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let v: UInt8 = x < w / 2 ? 60 : 200
                for k in 0..<3 { colour[(y * w + x) * 4 + k] = v }
            }
        }
        var washed = colour
        WashPass.apply(to: &washed, depth: depth, width: w, height: h)
        // Across the step, the sharp version has two values and the washed
        // one has a run of intermediate ones.
        let row = h / 2
        func values(_ px: [UInt8]) -> Set<UInt8> {
            var out = Set<UInt8>()
            for x in (w / 2 - 8)..<(w / 2 + 8) {
                out.insert(px[(row * w + x) * 4])
            }
            return out
        }
        let sharp = values(colour), soft = values(washed)
        #expect(sharp.count == 2, "the fixture is not a step: \(sharp.count)")
        #expect(soft.count > 4,
                "the step still has \(soft.count) values across it: nothing was softened")
    }

    /// The hue is where the renderer put it. A wash over COLOUR bleeds a
    /// ligand's orange into the protein beside it and the legend stops
    /// being exact at the boundaries a reader is looking at; a wash over
    /// LIGHTNESS cannot.
    @Test("a boundary between two colours does not bleed")
    func coloursDoNotBleed() {
        let w = 64, h = 16
        var colour = [UInt8](repeating: 0, count: w * h * 4)
        let depth = [Float](repeating: 0.5, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                // BGRA: blue on the left, orange on the right, at the same
                // lightness so only the hue distinguishes them.
                if x < w / 2 { colour[o] = 200; colour[o + 1] = 90; colour[o + 2] = 30 }
                else { colour[o] = 30; colour[o + 1] = 120; colour[o + 2] = 220 }
            }
        }
        var washed = colour
        WashPass.apply(to: &washed, depth: depth, width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                if x < w / 2 {
                    #expect(washed[o] > washed[o + 2],
                            "blue stopped being blue at \(x),\(y): the wash moved colour")
                } else {
                    #expect(washed[o + 2] > washed[o],
                            "orange stopped being orange at \(x),\(y): the wash moved colour")
                }
            }
        }
    }
}
