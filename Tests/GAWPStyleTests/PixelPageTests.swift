import Testing
@testable import GAWPStyle
import GAWPGrammar

/// A script that names a size in pixels and no journal page is written at
/// that size. Marc's decision of 2026-12-31; see `PixelPage`.
@Suite("a size in pixels is the page, when no journal page is named")
struct PixelPageTests {
    static func asked(_ lines: [String]) -> PixelPage.Size? {
        PixelPage.asked(inLines: lines)
    }

    @Test("the size is read, however it is spelled", arguments: [
        ("export at 1024x768", 1024, 768),
        ("export at 1000 by 800", 1000, 800),
        ("export at 2400 x 2400 pixels as png", 2400, 2400),
        ("export the figure at 1600x600 as png", 1600, 600),
    ])
    func read(said: String, w: Int, h: Int) {
        let got = Self.asked(["load 1atp", said])
        #expect(got?.width == w && got?.height == h,
                "\(said) reads as \(got?.text ?? "no size")")
    }

    @Test("the spellings are one canonical sentence", arguments: [
        ("export at 1000 by 800", "export at 1000x800"),
        ("export at 1000x800 pixels", "export at 1000x800"),
        ("export at 1000 x 800 px as png", "export at 1000x800 as png"),
    ])
    func canon(said: String, want: String) throws {
        let got = try Canon.parse(said).render()
        #expect(got == want, "\(said) reads as \(got)")
    }

    @Test("a journal page anywhere in the script wins")
    func presetWins() {
        #expect(Self.asked(["export at 1000x800 for Nature single column"])
                    == nil)
        #expect(Self.asked(["export at 1000x800",
                            "export for Nature single column"]) == nil)
        #expect(Self.asked(["export for Nature single column",
                            "export at 1000x800"]) == nil)
    }

    @Test("the last size wins, and a format alone names none")
    func last() {
        let got = Self.asked(["export at 800x600", "export at 1000x500"])
        #expect(got?.text == "1000×500", "\(got?.text ?? "none")")
        #expect(Self.asked(["export as png"]) == nil)
        #expect(Self.asked(["export at 300 dpi"]) == nil)
        #expect(Self.asked(["show the ligand as sticks"]) == nil)
    }

    @Test("one number, or a size nothing prints, is not a page", arguments: [
        "1000", "0x0", "8x8", "40000x300", "300x40000", "axb", "10x20x30",
    ])
    func refused(text: String) {
        #expect(PixelPage.parse(text) == nil, "\(text) was read as a size")
    }

    @Test("the plan is the script's width, and the millimetres follow")
    func plan() throws {
        let planned = try Exporter.plan(ExportRequest(
            preset: .natureSingle,
            composedWidthMillimetres: JournalPreset.natureSingle
                .widthMillimetres))
        let sized = planned.sized(pixelWidth: 1024)
        #expect(sized.pixelWidth == 1024 && sized.dpi == planned.dpi)
        #expect(planned.sized(pixelWidth: 1024, dpi: 150).dpi == 150)
        let mm = PixelPage.millimetres(pixels: 1024, dpi: 300)
        #expect(abs(mm - 86.7) < 0.05, "\(mm) mm")
    }

    @Test("a resolution on a pixel page is read from the script")
    func dpi() throws {
        let st = try [Canon.parse("export at 1000x800"),
                      Canon.parse("export at 150 dpi")]
        #expect(PixelPage.dpi(in: st) == 150)
        #expect(PixelPage.dpi(in: [try Canon.parse("export at 1000x800")])
                    == nil)
    }
}

/// `export for Nature single column` is the sentence the command line's own
/// refusal recommends, and until 2026-12-31 neither the command line nor
/// the app read the page out of it.
@Suite("a journal page is a page in either spelling")
struct JournalPageSpellingTests {
    @Test("as a page, or for a page", arguments: [
        ("export as a Nature single column", "Nature single column"),
        ("export for Nature single column", "Nature single column"),
        ("export for Nature double column", "Nature double column"),
        ("export at 1000x400 for Nature single column", "Nature single column"),
    ])
    func page(said: String, want: String) throws {
        let got = PixelPage.journalPage(namedBy: try Canon.parse(said))
        #expect(got == want, "\(said) names \(got ?? "no page")")
    }

    @Test("a format, a size and a duration are not pages", arguments: [
        "export as png", "export at 1000x800", "spin the protein for 5 seconds",
    ])
    func notAPage(said: String) throws {
        #expect(PixelPage.journalPage(namedBy: try Canon.parse(said)) == nil)
    }

    @Test("the app's export clause reads the page from `for` too")
    func clause() {
        let double = ExportClause.read(["export for Nature double column"])
        #expect(double.preset == .natureDouble,
                "read as \(double.preset.rawValue)")
        let asA = ExportClause.read(["export as a Nature double column"])
        #expect(asA.preset == .natureDouble)
        let png = ExportClause.read(["export as png"])
        #expect(png.preset == .natureSingle && png.format == "png")
    }

    @Test("a size nothing prints is refused by name, unless a page decides")
    func refusal() throws {
        let big = [try Canon.parse("export at 40000x300")]
        #expect(PixelPage.refusal(in: big)?.contains("40000x300") == true)
        #expect(PixelPage.refusal(
            in: [try Canon.parse("export at 1000x800")]) == nil)
        #expect(PixelPage.refusal(in: [
            try Canon.parse("export at 40000x300 for Nature single column"),
        ]) == nil)
    }
}

@Suite("the export panel and the script's pixels")
struct PixelPageOptionsTests {
    @Test("the options carry the script's size")
    func carried() {
        let o = FigureOptions.read(["load 1atp", "export at 1000x800"])
        #expect(o.pixelWidth == 1000 && o.pixelHeight == 800,
                "\(o.pixelWidth) by \(o.pixelHeight.map(String.init) ?? "nil")")
    }

    @Test("with a page named, the page's width and no fixed height")
    func page() {
        let o = FigureOptions.read(["export at 1000x800 for Nature double column"])
        #expect(o.pixels == nil && o.pixelHeight == nil)
        #expect(o.pixelWidth == JournalPreset.natureDouble.pixelWidth(dpi: 300),
                "\(o.pixelWidth) px")
    }

    @Test("choosing a layout or a resolution in the panel names a page")
    func panel() {
        var layout = FigureOptions.read(["export at 1000x800"])
        layout.preset = .natureDouble
        #expect(layout.pixels == nil && layout.pixelWidth != 1000)
        var resolution = FigureOptions.read(["export at 1000x800"])
        resolution.dpi = 600
        #expect(resolution.pixels == nil && resolution.pixelWidth != 1000)
        // Ticking the legend is not choosing a page.
        var legend = FigureOptions.read(["export at 1000x800"])
        legend.legend.toggle()
        #expect(legend.pixelWidth == 1000 && legend.pixelHeight == 800)
        // And setting a pulldown to what it already says changes nothing.
        var same = FigureOptions.read(["export at 1000x800"])
        let asItWas = same.preset
        same.preset = asItWas
        #expect(same.pixelWidth == 1000)
    }
}

@Suite("another viewer's window size is the figure's size")
struct WindowSizeTests {
    @Test("English, PyMOL and ChimeraX say one sentence", arguments: [
        "set the window size to 1000 by 800",
        "set the viewport to 1000 by 800",
        "set the window size to 1000 by 800 pixels",
        "windowsize 1000 800",
        "viewport 1000,800",
        "ray 1000, 800",
    ])
    func oneSentence(said: String) throws {
        let lines: [String]
        if let foreign = try ForeignCommand.read(said) {
            lines = foreign.sentences.map {
                (try? Canon.parse($0).render()) ?? $0
            }
        } else {
            lines = [try Canon.parse(said).render()]
        }
        #expect(lines == ["export at 1000x800"], "\(said) reads as \(lines)")
    }

    @Test("a size that is not two numbers is not rewritten", arguments: [
        "set the window size to large", "set the background to white",
    ])
    func untouched(said: String) {
        let got = (try? Canon.parse(said))?.render()
        #expect(got?.hasPrefix("export at") != true,
                "\(said) reads as \(got ?? "refused")")
    }
}
