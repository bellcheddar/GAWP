import Foundation
import GAWPGrammar

/// **WHAT THE EXPORT PANEL ASKS, AND WHAT THE SCRIPT ALREADY SAID.**
///
/// Marc, 2026-12-17: *"On the export figure popup, let's build out the
/// options: pulldown for resolutions, pulldown for common layouts, radio
/// buttons to show legend, and scale bar (off by default)."*
///
/// **TWO OF THE FOUR WERE BUILT AND UNREACHABLE.** `JournalPreset` has held
/// twelve layouts since Phase 4 and `pixelWidth(dpi:)` has taken a resolution
/// for just as long — and the app called it as `pixelWidth()`, with no
/// argument, so every figure ⌘E ever wrote came out at the preset's minimum
/// dpi whatever the script said. `export at 600 dpi` has PARSED since the
/// `at-resolution` clause was added and is read by `gawp-cli` alone;
/// `ExportClause` never looked at it. A figure asked for at 600 dpi was
/// written at 300 and reported as written.
///
/// So the resolution pulldown is a wire, not a feature, and the layout
/// pulldown is a second route to a clause that already exists.
///
/// **THE OTHER TWO ARE A CHANGE OF DEFAULT.** The legend was drawn whenever
/// it had entries and the scale bar was drawn ALWAYS — `if pointsPerAngstrom
/// > 0`, which is true of every figure with a camera. Marc wants the bar off
/// unless asked for. That is a change to what GAWP exports by default and is
/// recorded as one.
public struct FigureOptions: Sendable, Equatable {
    /// Choosing a layout names a page, and a page wins over the script's
    /// pixels — so changing either pulldown in the export panel drops
    /// them. (An initialiser's own assignment does not run `didSet`.)
    public var preset: JournalPreset {
        didSet { if preset != oldValue { pixels = nil } }
    }
    /// Nil means the preset's own minimum, which is what every figure got
    /// before today.
    public var dpi: Int? {
        didSet { if dpi != oldValue { pixels = nil } }
    }
    /// **THE SIZE THE SCRIPT NAMES IN PIXELS, when it names no journal
    /// page.** See `PixelPage`; Marc's decision of 2026-12-31. It is the
    /// script's and only the script's: nothing in the panel sets it.
    public var pixels: PixelPage.Size?
    public var legend: Bool
    public var scaleBar: Bool
    /// The length the script stated for the bar — `show a 10 Å scale bar`
    /// — or nil for the round length that fits. The panel has no field for
    /// it; it is carried so that ticking nothing does not lose it.
    public var scaleBarÅngströms: Double?

    /// The bar as the writers take it.
    public var bar: Furniture.ScaleBar {
        Furniture.ScaleBar(shown: scaleBar,
                           ångströms: scaleBar ? scaleBarÅngströms : nil)
    }

    /// **OFF.** Marc, 2026-12-17: *"scale bar (off by default)"*. A scale bar
    /// is an assertion about distance and most figures are not making one;
    /// drawing it on every figure put a measurement on pictures nobody had
    /// asked to measure.
    public static let scaleBarByDefault = false
    /// **ON.** A legend names the colours in the picture, and a figure
    /// coloured by chain with no legend is a figure a reader cannot decode.
    /// It is still a choice, because a single-colour figure's legend says
    /// nothing worth the corner it occupies.
    public static let legendByDefault = true

    /// What the resolution pulldown offers.
    ///
    /// §8's two numbers — *"300 dpi min, 600 for line art"* — plus the screen
    /// resolution a slide wants and the 1200 an electron-density panel is
    /// sometimes asked for. Not an open field: a dpi nobody's printer can
    /// resolve is a file four times the size and no more detail, and the
    /// pulldown is where that judgement belongs.
    public static let resolutions = [150, 300, 600, 1200]

    public init(preset: JournalPreset = .natureSingle,
                dpi: Int? = nil,
                legend: Bool = legendByDefault,
                scaleBar: Bool = scaleBarByDefault,
                scaleBarÅngströms: Double? = nil,
                pixels: PixelPage.Size? = nil) {
        self.pixels = pixels
        self.preset = preset
        self.dpi = dpi
        self.legend = legend
        self.scaleBar = scaleBar
        self.scaleBarÅngströms = scaleBarÅngströms
    }

    /// The dpi this figure will actually be written at.
    public var effectiveDPI: Int { dpi ?? preset.minimumDPI }

    /// The raster width in pixels: the preset's physical width at this dpi.
    ///
    /// **THE TWO NUMBERS COMPOSE, which is why there are two pulldowns and
    /// not one.** A layout is a width in millimetres on a page — Nature's
    /// single column is 89 mm whatever resolution it is printed at — and a
    /// resolution is how finely that width is sampled. Offering "pixels"
    /// instead would make the reader do the division, and getting it wrong
    /// is the submission failure §8's whole preset table exists to prevent.
    public var pixelWidth: Int {
        pixels?.width ?? preset.pixelWidth(dpi: effectiveDPI)
    }

    /// The height a pixel page fixes. Nil leaves it to the caller: the
    /// command line's 4:3, or the app's window.
    public var pixelHeight: Int? { pixels?.height }

    /// Whether the chosen dpi is below what this layout requires.
    ///
    /// Said rather than refused: the user asked for a figure and gets one.
    /// What they also get is the sentence, which is the rule the legibility
    /// warning in the same exporter already follows.
    public var isBelowPresetMinimum: Bool { effectiveDPI < preset.minimumDPI }

    /// **THE SENTENCE THESE CHOICES ARE, so the script states them.**
    ///
    /// §1 allows no change to the figure without a line behind it, and both
    /// of these clauses already parse: `export as <preset>` is read by
    /// `ExportClause` today and `at <N> dpi` has parsed since the
    /// `at-resolution` clause was written.
    ///
    /// **THE LEGEND AND THE SCALE BAR ARE NOT IN THIS SENTENCE, because
    /// they are sentences of their own** — `show the scale bar`, `hide the
    /// legend` — since 2026-12-30. Until then they were properties of one
    /// export with no line behind them, and a figure regenerated from its
    /// script got the defaults rather than what was ticked. See
    /// `statements(changedFrom:)`, which is what the app writes, and
    /// `Furniture`, which is what reads them back.
    /// **THE ARTICLE IS NOT OPTIONAL AND THE ORDER IS NOT FREE.**
    /// `export as Nature single column` is *Expected a format, found
    /// "Nature"* — the parser's `as` branch reads a FORMAT unless an article
    /// marks a preset, which is why `GrammarVocabulary.journalPresets`
    /// documents itself as *"for `export as a <preset>`"*. And `as` comes
    /// before `at` in canonical order. Both were found by this type's own
    /// round-trip test, which failed on all twelve presets before the
    /// article was there.
    ///
    /// `a` is written for every preset; the canonicaliser corrects it to
    /// `an` for eLife, ACS and IUCr, so this does not have to know which.
    public var sentence: String {
        "export as a \(preset.rawValue) at \(effectiveDPI) dpi"
    }

    /// What the script already asks for.
    ///
    /// The LAST `export` wins, as `ExportClause.read` already decides for the
    /// preset and the format — a second clause is the user changing their
    /// mind, not asking for a second figure.
    public static func read(_ script: [String]) -> FigureOptions {
        let clause = ExportClause.read(script)
        // **AND THE FURNITURE, which the script can say now.** A script
        // that says nothing gets the defaults above; one that says `show
        // the scale bar` opens the panel with the bar ticked, so exporting
        // it does not silently drop what the script asked for.
        let furniture = Furniture.read(script)
        return FigureOptions(
            preset: clause.preset, dpi: clause.dpi,
            legend: furniture.legend ?? legendByDefault,
            scaleBar: furniture.scaleBar?.shown ?? scaleBarByDefault,
            scaleBarÅngströms: furniture.scaleBar?.ångströms,
            pixels: PixelPage.asked(inLines: script))
    }

    /// **EVERY LINE THESE CHOICES NEED, given what the script says now.**
    ///
    /// §1 allows no change to the figure without a line behind it. The
    /// layout and resolution are one `export` sentence; each radio button
    /// that was moved is one more. Only what differs, so exporting twice at
    /// the same settings adds nothing.
    public func statements(changedFrom old: FigureOptions) -> [String] {
        var out: [String] = []
        if scaleBar != old.scaleBar {
            out.append(scaleBar ? "show the scale bar" : "hide the scale bar")
        }
        if legend != old.legend {
            out.append(legend ? "show the legend" : "hide the legend")
        }
        if preset != old.preset || dpi != old.dpi {
            out.append(sentence)
        }
        return out
    }
}
