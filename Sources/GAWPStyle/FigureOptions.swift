import Foundation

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
    public var preset: JournalPreset
    /// Nil means the preset's own minimum, which is what every figure got
    /// before today.
    public var dpi: Int?
    public var legend: Bool
    public var scaleBar: Bool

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
                scaleBar: Bool = scaleBarByDefault) {
        self.preset = preset
        self.dpi = dpi
        self.legend = legend
        self.scaleBar = scaleBar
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
    public var pixelWidth: Int { preset.pixelWidth(dpi: effectiveDPI) }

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
    /// **THE LEGEND AND THE SCALE BAR ARE NOT IN IT, and that is a gap
    /// rather than a decision.** GAWP's grammar has no word for either —
    /// `Vocab.decorations` carries `outlines`, `hatching`, `shadows` and
    /// eighteen others, and no furniture — so there is no sentence to write.
    /// They are properties of THIS export, recorded in the figure's own
    /// provenance block, and a figure regenerated from that script gets the
    /// defaults rather than what was ticked. Adding `with a legend` and
    /// `without a scale bar` to the decoration vocabulary is what closes it;
    /// it needs the `with` clause to accept an article, which no decoration
    /// currently does, and that is parser work rather than a wire.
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
        return FigureOptions(preset: clause.preset, dpi: clause.dpi)
    }
}
