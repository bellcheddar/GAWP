// FigureFormat.swift — which figure formats GAWP can WRITE, in one place.
//
// **THE GRAMMAR ACCEPTED A FORMAT THE EXPORTER COULD NOT WRITE, AND ONLY ONE
// OF THE TWO WAYS OF ASKING NOTICED.**
//
//     export as svg          refused, exit 2, nothing written   ← correct
//     --out figure.svg       exit 0, a PNG with an .svg name     ← silent
//
// Both spellings mean "I want SVG". The first was guarded, the second fell
// through to the raster writer, so a user who typed the natural command-line
// form got a raster file named `.svg` — which Illustrator will not open and
// which a journal asking for vector would reject, after acceptance.
//
// **SVG IS WRITTEN SINCE 2026-12-05 (task 4b.6)**, so neither line above is
// today's behaviour and both are kept: this type exists because of them.
// What is permanent is the shape — the parser's set, the exporter's set, and
// a refusal rather than the nearest thing that works — and `svg` moving from
// one set to the other is the only change that should ever be needed.
//
// The cause is the usual one in this codebase: the rule lived at one call
// site instead of in a type, so the second call site could not inherit it.
// `Vocabulary.formats` is what the PARSER accepts; this is what the EXPORTER
// can produce; and the gap between them is exactly what has to be refused
// rather than quietly filled with the nearest thing that works.
public enum FigureFormat: String, Sendable, CaseIterable {
    case png, pdf, svg, tiff

    /// The formats a user may ASK for.
    ///
    /// **IT IS NOW THE SAME SET AS `allCases`, and that is the point of
    /// task 4b.6.** This list existed because `svg` parsed and could not be
    /// written: §14 named four formats and the exporter had three. The SVG
    /// container closed the gap, so the two lists agree — and the list stays
    /// rather than being deleted, because the gap it models is the normal
    /// state of a grammar that is ahead of its writers, and `refusal(for:)`
    /// is the thing that must never be silent again.
    public static let requestable = ["png", "pdf", "svg", "tiff"]

    /// **FORMATS THAT ARE NOT A PICTURE AT ALL**, added 2026-11-27 with
    /// `export the ligand as pdb`.
    ///
    /// Here rather than in `GAWPData` beside the writer because this is the
    /// type that already answers "what does this format name mean", and the
    /// question the figure path has to ask is whether to render anything —
    /// which it must be able to ask without importing a structure reader.
    ///
    /// `ExportClause.read` had its OWN copy of the format list, a third
    /// after this one and the parser's. Without this, `export the ligand as
    /// pdb` would have parsed, been read as the default `png`, and written a
    /// PICTURE — the silent wrong answer this file was created to stop, one
    /// release after it was created to stop it.
    public static let coordinates = ["pdb", "cif", "mmcif", "fasta"]

    /// Whether a requested format writes coordinates rather than a figure.
    public static func isCoordinates(_ format: String) -> Bool {
        coordinates.contains(format.lowercased())
    }

    public static func named(_ s: String) -> FigureFormat? {
        FigureFormat(rawValue: s.lowercased())
    }

    /// **WHETHER THIS FORMAT IS DRAWN FROM PATHS RATHER THAN PIXELS**, in
    /// one place.
    ///
    /// Three call sites asked `format == "pdf"` — the CLI's raster branch,
    /// the CLI's writer branch and the app's container guard — and the SVG
    /// container had to be added to all three or it would have been written
    /// and reachable from none, which is this project's commonest defect.
    /// Asking the type instead means a fifth format is wired by adding a
    /// case here.
    public static func isVector(_ format: String) -> Bool {
        switch named(format) {
        case .pdf, .svg: true
        case .png, .tiff, nil: false
        }
    }

    /// Why a requested format cannot be written, or `nil` if it can be.
    ///
    /// ONE SENTENCE OF REFUSAL, SHARED. Both the script spelling and the
    /// `--out` spelling call this, so they cannot drift apart again, and a
    /// format added to the exporter stops being refused in both at once.
    /// **AND IT TAKES THE REQUESTABLE LIST**, so the refusal can be
    /// exercised.
    ///
    /// Task 4b.6 wrote the last format in that list, which makes this
    /// function return `nil` for every input the shipping grammar can
    /// produce — a guard that cannot fail, and this project has a test
    /// suite's worth of notes about those. The seam is the list itself: a
    /// caller passing a format the exporter does not know gets the
    /// refusal, which is exactly the state the next format will arrive in,
    /// and `FigureFormatTests` proves the sentence still comes out.
    public static func refusal(for format: String,
                               in accepted: [String] = requestable)
        -> String? {
        let f = format.lowercased()
        if named(f) != nil { return nil }
        guard accepted.contains(f) else { return nil }
        return "`\(f)` is a format GAWP accepts in a script but cannot write."
    }
}

public extension FigureFormat {

    /// **WHETHER A FIGURE IN THIS FORMAT CAN BE READ BACK INTO A SESSION.**
    ///
    /// Task 4.17's acceptance is "a reviewer can regenerate from the figure",
    /// and `gawp-cli regenerate` has met it since Phase 4. The APP could not:
    /// `open(_:)` had no figure branch at all, so dropping GAWP's own PNG on
    /// its own canvas fell through to `load "<path>"`, the structure reader
    /// refused it, and `withdrawLoad` reported *"`load "…png"` did not load,
    /// so its line is not in the script"* — a true sentence about the wrong
    /// question. Marc, 2026-12-17.
    ///
    /// The four answers are not a preference list. They are what each writer
    /// actually does:
    ///
    ///   * **png** — `PNGTextChunks` writes `iTXt` and reads it back.
    ///   * **svg** — `VectorExport` writes the script as a comment and
    ///     `readSVGProvenance` parses it.
    ///   * **pdf** — `writePDF` DOES embed the script, in the document
    ///     information dictionary, and nothing in GAWP reads that back. A
    ///     PDF is therefore refused with the reason rather than with a PNG
    ///     parser's complaint about a file that is not a PNG; the CLI's
    ///     `regenerate` says the same thing in the same words.
    ///   * **tiff** — `Container.carriesProvenance` is false for TIFF: it has
    ///     no `iTXt`, so the script was never written into it. There is
    ///     nothing to read, and saying "no provenance" would blame the figure
    ///     for a limit of the container.
    static func carriesReadableScript(_ format: String) -> Bool {
        switch named(format) {
        case .png, .svg: true
        case .pdf, .tiff, nil: false
        }
    }

    /// Why a figure in this format cannot be reopened, or nil if it can be.
    ///
    /// Separate sentences for the two refusals, because they are different
    /// situations and a reader can act on only one of them: a PDF holds the
    /// script and GAWP cannot reach it, so exporting the same script again
    /// as `.png` recovers it. A TIFF never held it, so nothing recovers it
    /// and the honest advice is different.
    static func reopenRefusal(for format: String) -> String? {
        switch named(format) {
        case .png, .svg: nil
        case .pdf:
            "a PDF, and GAWP reads a script back from .png and .svg. The "
            + "script IS inside it — `writePDF` puts it in the document "
            + "information dictionary — and nothing here reads that back "
            + "yet. Export the same script as .png or .svg to reopen it."
        case .tiff:
            "a TIFF, which has no text chunk to carry a script, so GAWP "
            + "never wrote one into it. Export as .png or .svg for a "
            + "figure that can be reopened."
        case nil: nil
        }
    }
}
