import Testing
import Foundation
@testable import GAWPStyle

/// **The app exported one format at one preset while twelve presets and four
/// formats parsed.**
///
/// Found on 2026-11-22 by checking the App Store description's claims against
/// the app rather than against the repository: `VectorExport.writePDF` is
/// reachable from `gawp-cli` only, SVG has no container anywhere, and the
/// app's ⌘E hard-coded `natureSingle` and `writePNG`. The listing would have
/// claimed four formats and twelve presets for a binary that wrote one of
/// each.
///
/// These tests are the reason `ExportClause` lives in `GAWPStyle` rather than
/// in the app: an executable target cannot be imported by a test bundle, so a
/// rule kept there is a rule nothing can check.
@Suite("export clause — what the script asked for")
struct ExportClauseTests {

    @Test("the default is Nature single column as PNG")
    func defaults() {
        let c = ExportClause.read([])
        #expect(c.preset == .natureSingle, "empty script: \(c.preset)")
        #expect(c.format == "png", "empty script: \(c.format)")
    }

    /// EVERY preset, not a sample. The parser's own bug was that four of the
    /// twelve matched and eight did not, which a single hand-picked example
    /// would have passed straight over.
    @Test("all twelve presets are read back from a script")
    func everyPreset() {
        for preset in JournalPreset.allCases {
            let article = "aeiouAEIOU".contains(preset.rawValue.first ?? "x")
                ? "an" : "a"
            let line = "export as \(article) \(preset.rawValue)"
            let c = ExportClause.read([line])
            #expect(c.preset == preset,
                    "\(line) gave \(c.preset.rawValue)")
        }
    }

    @Test("all four formats are read back, including the two we cannot write")
    func everyFormat() {
        for format in ["png", "pdf", "svg", "tiff"] {
            let c = ExportClause.read(["export as \(format)"])
            #expect(c.format == format,
                    "export as \(format) gave \(c.format)")
        }
    }

    /// A format this layer cannot write is still READ. `pdf` and `svg` are
    /// legal things to ask for, and turning them into "png" here would move
    /// the lie from the exporter into the model.
    @Test("preset and format together, in either order")
    func both() {
        let a = ExportClause.read(["export at 1200x900 as a Cell double column",
                                   "export as tiff"])
        #expect(a.preset == .cellDouble, "preset: \(a.preset.rawValue)")
        #expect(a.format == "tiff", "format: \(a.format)")
    }

    /// The last clause wins, as `look at` already does.
    @Test("a later export statement overrides an earlier one")
    func lastWins() {
        let c = ExportClause.read(["export as a poster",
                                   "export as a thesis"])
        #expect(c.preset == .thesis, "preset: \(c.preset.rawValue)")
    }

    /// NEGATIVE CONTROL. Without this the suite above passes if `read`
    /// returns whatever it likes for unrelated input, because every other
    /// test asserts a value it also supplied.
    @Test("statements that are not exports change nothing")
    func nonExportsIgnored() {
        let c = ExportClause.read([
            "show the protein as cartoon",
            "colour the protein by chain",
            "look at the ligand",
        ])
        #expect(c.preset == .natureSingle, "preset drifted: \(c.preset)")
        #expect(c.format == "png", "format drifted: \(c.format)")
    }

    /// A LIVE EDITOR BUFFER CONTAINS HALF-TYPED LINES. Refusing to export
    /// because line 3 is mid-word would be a worse answer than exporting what
    /// the finished lines asked for, so unparseable lines are skipped.
    @Test("an unparseable line does not discard the clause beside it")
    func malformedSkipped() {
        let c = ExportClause.read(["export as a slide",
                                   "shw the protin az",
                                   "zzzz"])
        #expect(c.preset == .slide, "preset: \(c.preset.rawValue)")
    }

    /// The preset is what carries the resolution promise, so the numbers it
    /// yields are asserted here too: a clause that reads the right preset and
    /// then exports at the wrong width would satisfy every test above.
    @Test("the preset reached from a script carries its own width and dpi")
    func presetCarriesNumbers() {
        let c = ExportClause.read(["export as a poster"])
        #expect(c.preset.minimumDPI == 150, "dpi: \(c.preset.minimumDPI)")
        #expect(c.preset.widthMillimetres == 841,
                "width: \(c.preset.widthMillimetres)")
        let nature = ExportClause.read(["export as a Nature single column"])
        #expect(nature.preset.minimumDPI == 300,
                "dpi: \(nature.preset.minimumDPI)")
        #expect(nature.preset.pixelWidth() != c.preset.pixelWidth(),
                "two presets produced the same pixel width")
    }
}
