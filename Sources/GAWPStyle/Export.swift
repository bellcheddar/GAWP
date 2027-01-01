// Task 4.16 — export: journal presets, minimum legible type, hybrid
// vector/raster. `STYLE.md` §8.
//
// Three features, and the middle one is the only one in the document that
// says nobody does it:
//
//     "The exporter WARNS, OR REFUSES, if any label would land below ~5 pt at
//      final size. A figure whose labels end up 4 pt is wasted work, and NO
//      TOOL CURRENTLY CHECKS."
//
// So the type check is the feature, not a validation nicety. Its whole value is
// that it fires BEFORE the work is wasted, which means it has to be computed
// from the preset's physical width rather than from pixels — a label is legible
// or not at a size in millimetres on a page, and pixels only become millimetres
// once you know the dpi and the column width.
//
// `STYLE.md` §8's hybrid rule is the other claim worth encoding precisely:
// "Cartoons, ribbons, labels and measurement lines export as TRUE VECTORS…
// surfaces and volumes raster; the two composite. PyMOL's output is always
// raster, so this is a visible quality difference on any journal page." Which
// layer is which is therefore a property of the content, not a user setting.

import Foundation
import GAWPGrammar

/// §8's shipping set: "Nature · Science · Cell · PNAS · eLife · ACS/JACS ·
/// IUCr · slide · poster · thesis."
/// **How many jittered samples an EXPORT settles over.**
///
/// `gawp-cli` has used 20 since Phase 4 and **the app used 1**, so the same
/// script written by the same person produced an anti-aliased figure from
/// one binary and an aliased one from the other. In a tool whose output is
/// meant for journals, that is the difference between a figure and a draft.
///
/// It is one constant read by both rather than a literal in each, because
/// the comment sitting directly above the app's export call records the
/// previous instance of exactly this: *"a figure composed with `use the
/// Glass style` exported matte from the app and glossy from the CLI — the
/// same scene, two pictures."* Two literals is how that happens.
///
/// A viewport frame is NOT settled this way: §2 budgets 8.3 ms for an
/// interactive frame and tier B accumulates progressively while the camera
/// is still. This is the deliberate, one-off cost of writing a file.
public enum ExportSampling {
    public static let settle = 20
    /// Path-traced exports converge more slowly, so tier C takes more.
    ///
    /// **MEASURED AGAINST A CONVERGED RENDER, NOT GUESSED.** Marc,
    /// 2026-12-13: *"still seeing blotches on your screenshots of
    /// surfaces"*. The denoiser does not run here — `denoiseBelow` is 8
    /// and this is far above it — so what an export writes is raw Monte
    /// Carlo, and 64 samples left grain a reader can see on a flat helix.
    ///
    /// `scripts/noise-vs-reference.py` renders the same figure at 1024 and
    /// measures the RMS difference over the pixels that carry ink, because
    /// local variance cannot tell noise from a crease and a figure is
    /// mostly creases. 1UBQ as a traced cartoon, 1500x1125:
    ///
    /// |    n | RMS from converged | worst pixel | seconds |
    /// |-----:|-------------------:|------------:|--------:|
    /// |   64 |               2.47 |          28 |    0.53 |
    /// |  128 |               1.37 |          15 |    0.84 |
    /// |  256 |               0.89 |           9 |    1.43 |
    /// | 1024 |                  — |           — |    5.23 |
    ///
    /// 256 for a worst-case pixel inside 4% of its converged value, at
    /// under a second and a half. The next doubling buys a third as much
    /// again for twice the time, which is the wrong side of the curve for
    /// a file somebody waits on.
    public static let traced = 256

    /// **AND THE LIVE VIEW CONVERGES NO FASTER THAN THE EXPORT DOES.**
    ///
    /// The viewport asked `hasSettled()` for its verdict, whose default is
    /// `settle` — the RASTER number, 20. A rastered figure is converged at
    /// 20 jittered samples; a path-traced one at 20 is visibly speckled,
    /// because Monte Carlo noise falls as 1/√N and 20 samples is nowhere
    /// near. The constant above says so in its own comment and the live path
    /// did not read it. Marc saw it as stippling on the ribbons.
    ///
    /// Higher than the export's 64, not lower, and the reason is that this
    /// one is FREE once reached: an export pays for every sample it takes,
    /// while the viewport accumulates one per frame and then holds the
    /// finished image without tracing again. 256 at ~57 fps is about four
    /// seconds of refinement after the camera stops, visibly improving
    /// throughout, and nothing after that.
    public static let liveTraced = 256
}

public enum JournalPreset: String, Sendable, Equatable, CaseIterable {
    case natureSingle = "Nature single column"
    case natureDouble = "Nature double column"
    case scienceSingle = "Science single column"
    case cellSingle = "Cell single column"
    case cellDouble = "Cell double column"
    case pnasSingle = "PNAS single column"
    case eLifeSingle = "eLife single column"
    case acsSingle = "ACS single column"
    case iucrSingle = "IUCr single column"
    case slide
    case poster
    case thesis

    /// **THE `--export` SPELLING, IN ONE PLACE.**
    ///
    /// `rawValue.lowercased().replacingOccurrences(of: " ", with: "-")` was
    /// written out five times across the CLI — once where a preset is
    /// resolved from the command line and four times where one is printed —
    /// and `FigureProvenance.Canvas` needed a sixth. A spelling repeated
    /// per call site is the two-sources defect this repository keeps
    /// finding: the WRITER of an identifier and its READER have to agree,
    /// and agreement held by convention is agreement until someone edits
    /// one of them.
    ///
    /// So the identifier a figure records and the identifier `run` accepts
    /// come from here and from `matching(_:)` below, which is the same
    /// prefix rule the command line has always used.
    public var exportID: String {
        rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    /// The preset a `--export` argument names, by the prefix rule: a
    /// command line may say `nature-double` for `nature-double-column`.
    public static func matching(_ id: String) -> JournalPreset? {
        let want = id.lowercased()
        guard !want.isEmpty else { return nil }
        return allCases.first { $0.exportID.hasPrefix(want) }
    }

    /// Final width on the page, in millimetres.
    ///
    /// §8 gives Nature single column as 89 mm; the rest are each journal's
    /// published figure width. These are physical widths because the type
    /// check depends on them — a label's legibility is a fact about
    /// millimetres on paper, not about pixels.
    public var widthMillimetres: Double {
        switch self {
        case .natureSingle: 89
        case .natureDouble: 183
        case .scienceSingle: 55
        case .cellSingle: 85
        case .cellDouble: 174
        case .pnasSingle: 87
        case .eLifeSingle: 85
        case .acsSingle: 83
        case .iucrSingle: 85
        // A 16:9 slide at 254 mm wide, and a poster panel at A0 width.
        case .slide: 254
        case .poster: 841
        case .thesis: 150
        }
    }

    /// §8: Nature wants "300 dpi min, 600 for line art".
    public var minimumDPI: Int {
        switch self {
        case .slide, .poster: 150
        default: 300
        }
    }

    /// For a hybrid export the vector layer has no dpi, but the raster layer
    /// does — and line art held to 600 is §8's own number.
    public var lineArtDPI: Int {
        switch self {
        case .slide, .poster: 150
        default: 600
        }
    }

    public var aspectRatio: Double? {
        switch self {
        case .slide: 16.0 / 9.0
        default: nil
        }
    }

    /// Pixel width of the raster layer at this preset.
    public func pixelWidth(dpi: Int? = nil) -> Int {
        let d = Double(dpi ?? minimumDPI)
        return Int((widthMillimetres / 25.4 * d).rounded())
    }
}

/// Which layer a piece of content belongs in.
///
/// §8: "Cartoons, ribbons, labels and measurement lines export as true
/// vectors… surfaces and volumes raster." A property of the CONTENT, not a
/// user setting — offering it as a choice would let someone raster a cartoon
/// and lose the quality difference §8 exists to deliver.
public enum ExportLayer: String, Sendable, Equatable {
    case vector, raster
}

public enum ExportContent: String, Sendable, Equatable, CaseIterable {
    case cartoon, ribbon, label, measurementLine
    case surface, volume, impostorSpheres

    public var layer: ExportLayer {
        switch self {
        case .cartoon, .ribbon, .label, .measurementLine: .vector
        case .surface, .volume, .impostorSpheres: .raster
        }
    }
}

/// §8's minimum legible type check.
public struct TypeLegibility: Sendable, Equatable {
    /// §8: "below ~5 pt at final size".
    public static let minimumPoints: Double = 5.0

    public let labelPoints: Double
    public let preset: JournalPreset
    /// The width the figure was composed at, in the same units as the label
    /// size — so the check knows how much the figure will be scaled down.
    public let composedWidthMillimetres: Double

    public init(labelPoints: Double, preset: JournalPreset,
                composedWidthMillimetres: Double) {
        self.labelPoints = labelPoints
        self.preset = preset
        self.composedWidthMillimetres = composedWidthMillimetres
    }

    /// How much the figure shrinks on its way to the page.
    ///
    /// This is the step that makes the check worth having. A label set at 9 pt
    /// in a figure composed 180 mm wide and placed in an 89 mm column lands at
    /// 4.45 pt — illegible, and invisible to anyone eyeballing the figure at
    /// composition size. That is exactly the wasted work §8 describes.
    public var scale: Double {
        guard composedWidthMillimetres > 0 else { return 1 }
        return preset.widthMillimetres / composedWidthMillimetres
    }

    /// The label's size on the printed page.
    public var finalPoints: Double { labelPoints * scale }

    public var isLegible: Bool { finalPoints >= Self.minimumPoints }

    /// The size the label must be composed at to survive the scaling.
    public var requiredComposedPoints: Double {
        scale > 0 ? Self.minimumPoints / scale : Self.minimumPoints
    }

    public var message: String {
        String(format:
            "%.1f pt composed at %.0f mm becomes %.1f pt in a %@ (%.0f mm). "
            + "Minimum legible is %.0f pt; compose at %.1f pt or larger.",
            labelPoints, composedWidthMillimetres, finalPoints,
            preset.rawValue, preset.widthMillimetres, Self.minimumPoints,
            requiredComposedPoints)
    }
}

/// What the exporter does about an illegible label.
///
/// §8 says "warns, OR REFUSES", and both are offered rather than one chosen,
/// because the right answer depends on the user's intent: a draft for a lab
/// meeting is not a submission. The DEFAULT is to refuse, because §8's whole
/// argument is that a 4 pt label is wasted work — so the safe default is the
/// one that prevents the waste, and the override is explicit.
public enum IllegibleTypePolicy: String, Sendable, Equatable {
    case refuse, warn

    public static let `default` = IllegibleTypePolicy.refuse
}

public enum ExportError: Error, CustomStringConvertible, Equatable {
    case illegibleType([String])
    case dpiBelowPreset(requested: Int, minimum: Int, preset: String)

    public var description: String {
        switch self {
        case .illegibleType(let messages):
            "Refusing to export: "
            + "\(messages.count) label\(messages.count == 1 ? "" : "s") "
            + "would be illegible at final size.\n"
            + messages.map { "  " + $0 }.joined(separator: "\n")
        case .dpiBelowPreset(let r, let m, let p):
            "\(r) dpi is below \(p)'s minimum of \(m) dpi."
        }
    }
}

public struct ExportRequest: Sendable {
    public var preset: JournalPreset
    public var composedWidthMillimetres: Double
    /// Point sizes of every label in the figure.
    public var labelPoints: [Double]
    public var dpi: Int?
    public var policy: IllegibleTypePolicy = .default
    public var contents: Set<ExportContent> = []

    public init(preset: JournalPreset, composedWidthMillimetres: Double,
                labelPoints: [Double] = [], dpi: Int? = nil,
                policy: IllegibleTypePolicy = .default,
                contents: Set<ExportContent> = []) {
        self.preset = preset
        self.composedWidthMillimetres = composedWidthMillimetres
        self.labelPoints = labelPoints
        self.dpi = dpi
        self.policy = policy
        self.contents = contents
    }
}

public struct ExportPlan: Sendable, Equatable {
    public let pixelWidth: Int
    public let dpi: Int
    public let vectorContents: Set<ExportContent>
    public let rasterContents: Set<ExportContent>
    /// Labels that will be too small, when the policy is to warn rather than
    /// refuse. Always populated, so a warning cannot be silently dropped.
    public let warnings: [String]

    /// The same plan at a width the SCRIPT names in pixels. See
    /// `PixelPage`: with no journal page named, the script's size is the
    /// figure's.
    public func sized(pixelWidth: Int, dpi: Int? = nil) -> ExportPlan {
        ExportPlan(pixelWidth: pixelWidth, dpi: dpi ?? self.dpi,
                   vectorContents: vectorContents,
                   rasterContents: rasterContents, warnings: warnings)
    }

    public var isHybrid: Bool {
        !vectorContents.isEmpty && !rasterContents.isEmpty
    }
}

public enum Exporter {

    /// Plans an export, or refuses it.
    ///
    /// Refusal is the default for illegible type because §8's argument is that
    /// the figure is wasted work otherwise — a warning that can be clicked
    /// through at the end of an afternoon is not much better than no check.
    public static func plan(_ request: ExportRequest) throws -> ExportPlan {
        let dpi = request.dpi ?? request.preset.minimumDPI
        guard dpi >= request.preset.minimumDPI else {
            throw ExportError.dpiBelowPreset(
                requested: dpi, minimum: request.preset.minimumDPI,
                preset: request.preset.rawValue)
        }

        var problems: [String] = []
        for pt in request.labelPoints {
            let check = TypeLegibility(
                labelPoints: pt, preset: request.preset,
                composedWidthMillimetres: request.composedWidthMillimetres)
            if !check.isLegible { problems.append(check.message) }
        }
        if !problems.isEmpty, request.policy == .refuse {
            throw ExportError.illegibleType(problems)
        }

        var vector = Set<ExportContent>()
        var raster = Set<ExportContent>()
        for c in request.contents {
            if c.layer == .vector { vector.insert(c) } else { raster.insert(c) }
        }

        return ExportPlan(pixelWidth: request.preset.pixelWidth(dpi: dpi),
                          dpi: dpi, vectorContents: vector,
                          rasterContents: raster, warnings: problems)
    }
}

/// **What an `export` clause in a script actually asks for.**
///
/// All twelve presets parse (`export as a Cell double column`) and §14's four
/// formats parse, and the APP honoured neither: ⌘E hard-coded `natureSingle`
/// and wrote PNG whatever the script said. That is this project's recurring
/// finding — reachable from `gawp-cli` and from no script — reaching the one
/// binary a user is given, and it was found by checking the App Store
/// description's claims against the app rather than against the repository.
///
/// It lives in `GAWPStyle` and not in the app because `Package.swift` says
/// the app "holds no behaviour of its own", and because a function in an
/// executable target cannot be tested: there is no way for a test bundle to
/// import `GAWPApp`. A rule that cannot be tested where it lives is a rule
/// that will drift from the CLI's copy of it, which is how the two diverged
/// in the first place.
public struct ExportClause: Sendable, Equatable {
    public let preset: JournalPreset
    /// **The size the script asked for, if it named one.**
    ///
    /// `export at 1200x900` is `GRAMMAR.md` §12.1's own worked example. The
    /// PRESET still wins — it is what a journal requires — but §1 makes the
    /// script the state, so a script saying one size and a file being another
    /// has to be STATED. `gawp-cli` says it; the app ignored the clause
    /// entirely and wrote the preset's size in silence.
    public let askedSize: String?
    /// Lower-cased, one of §14's `png | pdf | svg | tiff`. Deliberately a
    /// `String` rather than a raster container: `pdf` and `svg` are things a
    /// script may legally ASK for and this layer must not pretend they are
    /// writable. Who can write what is answered by the caller, loudly.
    public let format: String

    /// **`export at 600 dpi`, WHICH THIS NEVER READ.**
    ///
    /// The clause has parsed since `at-resolution` was added — `ParserClauses`
    /// discriminates it from `at 1200x900` one word along, under a comment
    /// saying *"without it the `at` branch took `300` as a SIZE … which is how
    /// this looked built"* — and `gawp-cli` reads it. `ExportClause` did not,
    /// and the app called `preset.pixelWidth()` with no argument, so **every
    /// figure ⌘E ever wrote came out at the preset's minimum dpi whatever the
    /// script asked for**. A clause that parses, round-trips, writes a card
    /// and changes nothing, whose entire content is a number the exporter is
    /// supposed to use.
    ///
    /// Nil when the script says nothing, which is the common case and means
    /// the preset's own minimum — unchanged for every script that never
    /// mentions dpi.
    public let dpi: Int?

    public init(preset: JournalPreset = .natureSingle, format: String = "png",
                askedSize: String? = nil, dpi: Int? = nil) {
        self.preset = preset
        self.format = format
        self.askedSize = askedSize
        self.dpi = dpi
    }

    /// Whether the figure will come out at a different size from the one the
    /// script names. False when no size was named, which is the common case.
    public var sizeDiffersFromPreset: Bool {
        guard let askedSize else { return false }
        return !askedSize.lowercased()
            .hasPrefix("\(preset.pixelWidth())x")
    }

    /// **WHAT THE LAST `export` NAMED, if it named anything.**
    ///
    /// `export the ligand as pdb` writes the ligand; `export as pdb` writes
    /// whatever is selected. Only a coordinate export has an object worth
    /// reading — `export the ligand as png` renders the whole figure, because
    /// a picture is of the scene and not of a selection — so this is read by
    /// the coordinate path alone and the figure path is untouched.
    public static func objectOf(_ script: [String]) -> String? {
        var out: String?
        for line in script {
            guard let st = try? Canon.parse(line), st.verb == .export,
                  let text = st.object?.text, !text.isEmpty else { continue }
            out = text
        }
        return out
    }

    /// The LAST `export` statement wins, as `look at` already does: a second
    /// clause is the user changing their mind, not adding a second figure.
    ///
    /// A line that does not parse is skipped rather than raising. This reads
    /// a live editor buffer, where half-typed lines are normal, and a figure
    /// that refuses to export because line 3 is mid-word would be a worse
    /// answer than one that exports what the finished lines asked for.
    public static func read(_ script: [String]) -> ExportClause {
        var preset = JournalPreset.natureSingle
        var format = "png"
        var askedSize: String?
        var dpi: Int?
        // **ONE LIST, which this had its own copy of.** A format added to
        // the grammar and not to this set was read as the default `png`, so
        // `export the ligand as pdb` would have written a picture. See
        // `FigureFormat.coordinates`.
        let formats = Set(FigureFormat.requestable + FigureFormat.coordinates)
        for line in script {
            guard let st = try? Canon.parse(line), st.verb == .export else {
                continue
            }
            // Both arrive as `.asName`: the parser puts a preset and a format
            // through the same `as` branch, so they are told apart here by
            // which vocabulary the operand belongs to, exactly as the parser
            // told them apart on the way in.
            if let size = st.modifiers.first(where: { $0.kind == .atSize })?
                .operands.first {
                askedSize = size
            }
            // **AND THE RESOLUTION, which is a different `at`.** The parser
            // already tells the two apart — a number followed by `dpi` is a
            // print resolution and one followed by nothing is a pixel count —
            // and reading one as the other would write a 300-pixel-wide figure
            // and report success.
            if let n = st.modifiers.first(where: { $0.kind == .atResolution })?
                .operands.first, let v = Int(n) {
                dpi = v
            }
            // The page, in either spelling: see `PixelPage.journalPage`.
            if let page = PixelPage.journalPage(namedBy: st),
               let p = JournalPreset(rawValue: page) {
                preset = p
            }
            var stated = false
            for m in st.modifiers where m.kind == .asName {
                guard let operand = m.operands.first else { continue }
                if formats.contains(operand.lowercased()) {
                    format = operand.lowercased()
                    stated = true
                }
            }
            // `export the water to wat.pdb`: the file's name says it, and
            // no `as` does. Read as `png`, it was a picture.
            if !stated, let atoms = CoordinateExport.ask(st) {
                format = atoms.format.rawValue
            }
        }
        return ExportClause(preset: preset, format: format,
                            askedSize: askedSize, dpi: dpi)
    }
}
