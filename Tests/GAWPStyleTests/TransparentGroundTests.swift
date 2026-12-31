import Testing
@testable import GAWPStyle
import GAWPGrammar

/// A figure written with no ground. Marc's decision of 2026-12-31 ("Do
/// them all"); see `TransparentGround`.
@Suite("a figure asked for with no ground")
struct TransparentGroundTests {
    static func lines(_ said: String) throws -> [String] {
        if let foreign = try ForeignCommand.read(said) {
            return foreign.sentences.map {
                (try? Canon.parse($0).render()) ?? $0
            }
        }
        return [try Canon.parse(said).render()]
    }

    @Test("English and PyMOL say one sentence", arguments: [
        "render the image with a transparent background",
        "save a transparent background image",
        "make the background transparent",
        "use a transparent background",
        "set the background to transparent",
        "transparent background",
        "set ray_opaque_background, 0",
        "set ray_opaque_background, off",
        "set opaque_background, 0",
    ])
    func oneSentence(said: String) throws {
        let got = try Self.lines(said)
        #expect(got == ["export with a transparent background"],
                "\(said) reads as \(got)")
    }

    @Test("and the sentence asks for it", arguments: [
        "export with a transparent background",
        "export as png with a transparent background",
        "export at 900x500 with a transparent background",
        "export the figure as png with transparent background",
        "export as png with transparency",
        "export with no background",
    ])
    func asked(said: String) throws {
        let st = try Canon.parse(said)
        #expect(TransparentGround.asked(by: st),
                "\(said) does not ask for a transparent ground")
        #expect(UnknownClause.refusal(for: st) == nil,
                "\(said) is refused: \(UnknownClause.refusal(for: st) ?? "")")
    }

    @Test("ChimeraX's option is the clause, and keeps the file")
    func chimerax() throws {
        let got = try Self.lines("save image.png transparentBackground true")
        #expect(got.count == 1, "it reads as \(got)")
        let st = try Canon.parse(got[0])
        #expect(TransparentGround.asked(by: st), "it reads as \(got)")
        #expect(got[0].contains("image.png"), "the file is gone: \(got)")
        let off = try Self.lines("save image.png transparentBackground false")
        #expect(!TransparentGround.asked(inLines: off),
                "false reads as \(off)")
    }

    /// The rule fires only when the sentence says nothing else. One that
    /// names a size, a file, a selection or a real colour is left to be
    /// read as itself.
    @Test("a sentence that says more is not swallowed", arguments: [
        ("export as png at 1200x900 with a transparent background",
         "export as png at 1200x900 with a transparent background"),
        ("make the surface 50% transparent",
         "show the surface, 50% transparent"),
        ("colour the background in white", "colour the background in white"),
        ("use a white background", "colour the background in white"),
        ("a dark blue background", "colour the background in dark blue"),
    ])
    func leftAlone(said: String, want: String) throws {
        let got = try Canon.parse(said).render()
        #expect(got == want, "\(said) reads as \(got)")
    }

    @Test("a sentence that ends in the word is not a colour")
    func sentenceIsNotAColour() {
        #expect(throws: (any Error).self) {
            _ = try Canon.parse(
                "make the ligand transparent on a white background")
        }
    }

    @Test("nothing else asks for it", arguments: [
        "export as png", "export at 900x500",
        "colour the background in white",
        "show the surface, 50% transparent",
        "show chain A with a transparent background",
    ])
    func notAsked(said: String) throws {
        let st = try Canon.parse(said)
        #expect(!TransparentGround.asked(by: st),
                "\(said) asks for a transparent ground")
    }

    @Test("any other clause on an export is still refused")
    func othersRefused() throws {
        let st = try Canon.parse("export as png with sparkles")
        #expect(UnknownClause.refusal(for: st) != nil,
                "`with sparkles` is taken by an export")
    }

    @Test("PyMOL's setting switched on is what a figure already is")
    func opaqueIsAlready() throws {
        let read = try ForeignCommand.read("set ray_opaque_background, 1")
        #expect(read?.sentences.isEmpty == true,
                "it reads as \(read?.sentences ?? [])")
        #expect(read?.notes.isEmpty == false, "and says nothing about it")
    }
}

/// The arithmetic: one frame drawn on white and on black, BGRA.
@Suite("figure and ground are told apart by two renders")
struct TransparentLayerTests {
    static func px(_ b: UInt8, _ g: UInt8, _ r: UInt8) -> [UInt8] {
        [b, g, r, 255]
    }

    @Test("a pixel the same on both grounds is all figure")
    func figure() {
        let p = Self.px(40, 120, 230)
        #expect(TransparentGround.layer(onWhite: p, onBlack: p)
                    == [40, 120, 230, 255])
    }

    @Test("a pixel that is the ground on both is clear")
    func ground() {
        #expect(TransparentGround.layer(onWhite: Self.px(255, 255, 255),
                                        onBlack: Self.px(0, 0, 0))
                    == [0, 0, 0, 0])
    }

    /// A red atom covering half a pixel: on white (255+0)/2, (255+0)/2,
    /// (255+255)/2 in BGR; on black half the atom.
    @Test("an edge carries its share, and the colour times that share")
    func edge() {
        let got = TransparentGround.layer(onWhite: Self.px(128, 128, 255),
                                          onBlack: Self.px(0, 0, 127))
        #expect(got[3] == 127, "alpha is \(got[3])")
        #expect(got[0] == 0 && got[1] == 0, "blue and green are \(got)")
        #expect(got[2] == 127, "red is \(got[2])")
    }

    /// The property the whole method rests on, over every kind of pixel
    /// including ones no pair of renders would produce.
    @Test("laid back over white it is the white render, to the byte")
    func roundTrip() {
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> UInt8 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return UInt8(truncatingIfNeeded: seed >> 33)
        }
        var white: [UInt8] = [], black: [UInt8] = []
        for _ in 0..<4_000 {
            let w = [next(), next(), next()]
            white += w + [255]
            // On black a pixel is never brighter than on white.
            black += w.map { UInt8(Int($0) * Int(next()) / 255) } + [255]
        }
        let layer = TransparentGround.layer(onWhite: white, onBlack: black)
        let page = [UInt8](repeating: 255, count: white.count)
        let back = TransparentGround.over(layer, page)
        var worst = 0
        for i in stride(from: 0, to: white.count, by: 4) {
            for c in 0..<3 {
                worst = max(worst, abs(Int(back[i + c]) - Int(white[i + c])))
            }
        }
        #expect(worst == 0, "the worst channel is \(worst) levels out")
    }

    @Test("no colour is brighter than its own coverage")
    func premultiplied() {
        let layer = TransparentGround.layer(
            onWhite: Self.px(200, 255, 10) + Self.px(90, 90, 90),
            onBlack: Self.px(10, 250, 0) + Self.px(0, 0, 0))
        for i in stride(from: 0, to: layer.count, by: 4) {
            for c in 0..<3 {
                #expect(layer[i + c] <= layer[i + 3], "pixel \(i / 4): \(layer)")
            }
        }
    }

    @Test("ink drawn outside the silhouette is kept")
    func inkOutside() {
        // An outline pass darkened a pixel the black render shows as
        // ground: the difference says clear, the darkness says ink.
        let got = TransparentGround.layer(onWhite: Self.px(20, 20, 20),
                                          onBlack: Self.px(0, 0, 0))
        #expect(got[3] == 235, "alpha is \(got[3])")
    }

    @Test("furniture over the figure, both with their coverage")
    func over() {
        let opaque: [UInt8] = [10, 20, 30, 255]
        let clear: [UInt8] = [0, 0, 0, 0]
        let figure: [UInt8] = [100, 100, 100, 200]
        #expect(TransparentGround.over(opaque, figure) == opaque)
        #expect(TransparentGround.over(clear, figure) == figure)
        #expect(TransparentGround.over(clear, clear) == clear)
    }

    @Test("the report's shares are counted, not assumed")
    func coverage() {
        let layer: [UInt8] = [0, 0, 0, 0,  1, 1, 1, 255,
                              0, 0, 0, 0,  5, 5, 5, 9]
        let share = TransparentGround.coverage(of: layer)
        #expect(share.clear == 0.5 && share.opaque == 0.25)
    }
}
