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
// The cause is the usual one in this codebase: the rule lived at one call
// site instead of in a type, so the second call site could not inherit it.
// `Vocabulary.formats` is what the PARSER accepts; this is what the EXPORTER
// can produce; and the gap between them is exactly what has to be refused
// rather than quietly filled with the nearest thing that works.
public enum FigureFormat: String, Sendable, CaseIterable {
    case png, pdf, tiff

    /// The formats a user may ASK for, which is deliberately larger than the
    /// set above: `svg` parses, and is then refused by name. Dropping it from
    /// the grammar would make `export as svg` a syntax error, which tells the
    /// user they wrote it wrongly rather than that GAWP cannot do it yet.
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
    public static let coordinates = ["pdb", "cif", "mmcif"]

    /// Whether a requested format writes coordinates rather than a figure.
    public static func isCoordinates(_ format: String) -> Bool {
        coordinates.contains(format.lowercased())
    }

    public static func named(_ s: String) -> FigureFormat? {
        FigureFormat(rawValue: s.lowercased())
    }

    /// Why a requested format cannot be written, or `nil` if it can be.
    ///
    /// ONE SENTENCE OF REFUSAL, SHARED. Both the script spelling and the
    /// `--out` spelling call this, so they cannot drift apart again, and a
    /// format added to the exporter stops being refused in both at once.
    public static func refusal(for format: String) -> String? {
        let f = format.lowercased()
        if named(f) != nil { return nil }
        guard requestable.contains(f) else { return nil }
        if f == "svg" {
            return "`svg` NOT WRITTEN — GAWP has a vector writer (it is what "
                + "`.pdf` uses) and no SVG container for it. Until there is "
                + "one, writing a PNG under an `.svg` name would be a raster "
                + "sent to a journal that asked for vector. Use `pdf`, which "
                + "is vector for the cartoon and label layers."
        }
        return "`\(f)` is a format GAWP accepts in a script but cannot write."
    }
}
