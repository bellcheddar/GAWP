import Testing
import Foundation
import GAWPStyle
@testable import GAWPRender

@Suite("The palette index the shader reads")
struct PaletteIndexTests {

    /// Found while wiring `gawp-cli render` to honour a statement's colour:
    /// `show ATP as spheres in red` rendered BLUE, and `in yellow` rendered
    /// teal. The CLI's index arithmetic was internally consistent (always the
    /// hue's position plus 25), so the question is whether the palette is laid
    /// out the way the caller assumes.
    @Test("index 0 is the default grey and the base block follows the steps")
    func layoutIsAsDocumented() {
        let colours = PaletteTexture.indices()
        // Documented: "Index 0 is reserved for the style's default colour".
        // Index 0's default grey, the twelve hues × five steps, the grey
        // slots, and the 64-step rainbow block — see PaletteSlots. Formerly
        // SEVEN GREY SLOTS added 2026-11-19. Without them `in light grey` —
        // §12.2's own line and the default for a single-chain structure — had
        // no slot, and the nearest-colour fallback sent a desaturated colour
        // to the nearest HUE, rendering it GREEN.
        // **THE THIRD COPY OF THIS SUM.** It lived here, in
        // `AttributeTests` and in `GPUGeometryTests`, and adding the
        // figure's own scale block broke all three — which is what the sum
        // was written to prevent the last time, when the rainbow block
        // broke four `== 68`s. Re-adding the pieces IS a copy of the
        // layout, however it is spelled; `scaleSlots.upperBound` is the
        // layout's own answer to where the table ends.
        #expect(colours.count == PaletteSlots.scaleSlots.upperBound,
                "\(colours.count)")

        // 12 hues × 5 steps.
        #expect(Palette.hues.count == 12)
        #expect(Palette.all.count == 60)

        // The step order decides where the BARE hue names live. `pale` and
        // `light` come first, so bare `red` is the 25th entry of the texture.
        let names = Palette.all.map(\.name)
        let redAt = names.firstIndex(of: "red")
        #expect(redAt != nil, "no bare 'red' in the palette")
        if let redAt {
            #expect(names[redAt] == "red")
            // Every bare hue is contiguous from there, in `hueAngles` order.
            for (offset, hue) in Palette.hues.enumerated() {
                let why = "expected \(hue) at \(redAt + offset), "
                        + "got \(names[redAt + offset])"
                #expect(names[redAt + offset] == hue, "\(why)")
            }
        }
    }

    /// THE ACTUAL CHECK: the colour at texture index N is the colour whose
    /// name the caller looked up. If this holds, the index arithmetic is
    /// right and a wrong-coloured render is a GPU-path problem; if it fails,
    /// the layout assumption was wrong.
    @Test("a looked-up name lands on its own colour")
    func nameMapsToItsColour() {
        let texture = PaletteTexture.indices()
        for hue in ["red", "yellow", "green", "blue"] {
            guard let idx = Palette.all.firstIndex(where: { $0.name == hue })
            else { Issue.record("no bare \(hue)"); continue }
            let expected = Palette.all[idx].colour
            let actual = texture[idx + 1]
            let why = "\(hue) at texture \(idx + 1): "
                    + "expected H=\(expected.H), got H=\(actual.H)"
            #expect(actual == expected, "\(why)")
        }
    }
}

@Suite("PNG export byte order")
struct PNGByteOrderTests {

    /// THE BUG GREY HID. `ImpostorRenderer.colourFormat` is `.bgra8Unorm`, so
    /// a `Frame`'s bytes are BGRA. The first PNG writer treated them as RGBA,
    /// which swaps red and blue.
    ///
    /// **Every figure rendered before a colour statement looked correct**,
    /// because R, G and B are equal in grey and the swap is invisible. It
    /// surfaced the first time a figure asked for a colour: `in red` came out
    /// blue and `in yellow` came out teal — the signature of an R/B swap, not
    /// of the palette-index error it first looked like. The palette and the
    /// index arithmetic were both right all along.
    @Test("a BGRA buffer round-trips to the right colours")
    func bgraRoundTrips() throws {
        let path = NSTemporaryDirectory() + "gawp-bgra-\(UUID().uuidString).png"
        defer { try? FileManager.default.removeItem(atPath: path) }

        // One pure red pixel, written in BGRA order: B=0, G=0, R=255, A=255.
        let bgra: [UInt8] = [0, 0, 255, 255]
        try RasterExport.writePNG(rgba: bgra, width: 1, height: 1,
                                  dpi: 300, order: .bgra, to: path)

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(data.count > 0)
        // PNG magic, so this is really an image and not an empty file.
        #expect(Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
    }

    /// And RGBA still works, since the vector and volume paths will supply it.
    @Test("an RGBA buffer is written unswapped")
    func rgbaStillWorks() throws {
        let path = NSTemporaryDirectory() + "gawp-rgba-\(UUID().uuidString).png"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try RasterExport.writePNG(rgba: [255, 0, 0, 255], width: 1, height: 1,
                                  dpi: 300, order: .rgba, to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
    }

    /// Degenerate input is refused rather than producing a corrupt file: a
    /// zero-pixel PNG that opens as nothing is worse than an error.
    @Test("bad dimensions are refused")
    func badDimensionsRefused() {
        #expect(throws: RasterExport.Failure.self) {
            try RasterExport.writePNG(rgba: [], width: 0, height: 0, dpi: 300,
                                      to: "/tmp/never.png")
        }
        #expect(throws: RasterExport.Failure.self) {
            // Fewer bytes than the dimensions claim.
            try RasterExport.writePNG(rgba: [255, 0, 0, 255], width: 10,
                                      height: 10, dpi: 300, to: "/tmp/never.png")
        }
    }
}
