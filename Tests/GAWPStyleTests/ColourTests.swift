import Testing
import Foundation
@testable import GAWPStyle

@Suite("OKLCH palette")
struct PaletteTests {

    /// Task 2.9's acceptance criterion, and the reason the palette is defined
    /// in OKLCH at all: colour six chains and none dominates. In sRGB, nominal
    /// "yellow" and "blue" differ by a factor of three in perceived lightness.
    @Test("every hue at a step has the same measured perceived lightness")
    func equalLightnessPerStep() {
        for step in Palette.Step.allCases {
            let measured = Palette.hues.map {
                Palette.colour(hue: $0, step: step)!.measuredLightness
            }
            let spread = measured.max()! - measured.min()!
            // Measured AFTER the full OKLCH → gamut map → sRGB round trip, not
            // asserted on the input coordinates.
            #expect(spread < 0.002, "\(step.rawValue) spread \(spread)")
            for m in measured {
                #expect(abs(m - step.lightness) < 0.002,
                        "\(step.rawValue) measured \(m), target \(step.lightness)")
            }
        }
    }

    /// The load-bearing detail. Clamping RGB channels is the obvious way to
    /// reach sRGB and it changes lightness, which destroys the only property
    /// the palette exists to provide.
    @Test("gamut mapping reduces chroma and never lightness")
    func gamutMappingPreservesLightness() {
        var mappedCount = 0
        for step in Palette.Step.allCases {
            for hue in Palette.hues {
                let c = Palette.colour(hue: hue, step: step)!
                if c.gamutMapped {
                    mappedCount += 1
                    // Chroma was reduced…
                    #expect(c.C < step.chroma, "\(hue) \(step.rawValue)")
                    // …and lightness was not.
                    #expect(abs(c.measuredLightness - step.lightness) < 0.002)
                } else {
                    #expect(abs(c.C - step.chroma) < 1e-4)
                }
            }
        }
        // If nothing were ever mapped the test would be vacuous.
        #expect(mappedCount > 0, "no colour needed gamut mapping — suspicious")
    }

    @Test("steps run light to dark, and all 60 entries are distinct")
    func stepsAndDistinctness() {
        let order = Palette.Step.allCases
        for k in 0..<(order.count - 1) {
            #expect(order[k].lightness > order[k + 1].lightness,
                    "\(order[k].rawValue) should be lighter than \(order[k + 1].rawValue)")
        }
        let all = Palette.all
        #expect(all.count == 60)
        #expect(Set(all.map(\.name)).count == 60)
        #expect(Set(all.map(\.colour.hex)).count == 60, "two entries share a hex")
    }

    @Test("the base step has no word, the others do")
    func stepNaming() {
        #expect(Palette.Step.base.word == nil)
        #expect(Palette.Step.pale.word == "pale")
        // So the canonical name is `blue`, not `base blue`.
        #expect(Palette.all.map(\.name).contains("blue"))
        #expect(!Palette.all.map(\.name).contains("base blue"))
        #expect(Palette.all.map(\.name).contains("deep blue"))
    }

    @Test("greys are neutral and sit at the stated perceived lightness")
    func greys() {
        for pct in [Float(0), 10, 20, 50, 80, 90, 100] {
            let g = Palette.grey(percent: pct)
            #expect(abs(g.r - g.g) < 1e-5)
            #expect(abs(g.g - g.b) < 1e-5)
            // `grey 50%` is the midpoint of PERCEIVED lightness, which is what
            // someone asking for mid-grey means — not sRGB byte 128.
            #expect(abs(g.measuredLightness - pct / 100) < 0.005,
                    "grey \(pct)% measured \(g.measuredLightness)")
        }
        #expect(Palette.white.hex == "#FFFFFF")
        #expect(Palette.black.hex == "#000000")
        // And mid-grey is NOT #808080, which is the sRGB midpoint.
        #expect(Palette.grey(percent: 50).hex != "#808080")
    }

    @Test("hex parses, round-trips, and reports its own OKLCH")
    func hex() throws {
        let c = try ColourParser.hex("#5B9CFF")
        #expect(c.hex == "#5B9CFF")
        #expect(c.L > 0 && c.L < 1)
        #expect(c.C > 0)
        #expect(c.H > 180 && c.H < 320, "a blue should have a blue hue angle")
        // CSS shorthand.
        #expect(try ColourParser.hex("#abc").hex == "#AABBCC")
        #expect(throws: ColourError.self) { _ = try ColourParser.hex("#12345") }
        #expect(throws: ColourError.self) { _ = try ColourParser.hex("not a colour") }
    }

    @Test("canonical colour phrases resolve; unknown ones explain themselves")
    func parsing() throws {
        #expect(try ColourParser.parse("blue") == Palette.colour(hue: "blue")!)
        #expect(try ColourParser.parse("deep blue")
                == Palette.colour(hue: "blue", step: .deep)!)
        #expect(try ColourParser.parse("pale cyan")
                == Palette.colour(hue: "cyan", step: .pale)!)
        #expect(try ColourParser.parse("grey 80%").hex == Palette.grey(percent: 80).hex)
        #expect(try ColourParser.parse("white") == Palette.white)
        #expect(try ColourParser.parse("#5B9CFF").hex == "#5B9CFF")
        // American spelling of the neutral.
        #expect(try ColourParser.parse("gray 20%").hex == Palette.grey(percent: 20).hex)

        // `base blue` is not a phrase the grammar produces.
        #expect(throws: ColourError.self) { _ = try ColourParser.parse("base blue") }
        let err = #expect(throws: ColourError.self) {
            _ = try ColourParser.parse("chartreuse")
        }
        // The message must list what IS available, not just refuse.
        #expect(err?.description.contains("hue") == true)
        #expect(err?.description.contains("magenta") == true)
    }

    /// The point of equal lightness, stated as a test: a six-chain figure has
    /// no dominant member.
    @Test("a six-chain categorical set has no dominant member")
    func noDominantChain() {
        let six = ["blue", "orange", "green", "magenta", "teal", "red"]
            .map { Palette.colour(hue: $0)!.measuredLightness }
        #expect(six.max()! - six.min()! < 0.002)
    }
}
