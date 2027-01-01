import Foundation
import GAWPGrammar

/// Where a script's own `export` statement says the figure goes.
///
/// See the call site in `main.swift` for why this exists: the statement
/// used to decide the format and never whether anything was written.
public enum ImpliedExport {
    /// The path, or nil when the script exports no FIGURE.
    ///
    /// `export the structure as pdb` and `save the session` are exports of
    /// something else. They are written beside a figure and named after
    /// it, so on their own they imply no figure and get no path here —
    /// otherwise a script that saves its session would start writing a
    /// picture nobody asked for.
    public static func path(for script: Script,
                            scriptAt scriptPath: String) -> String? {
        // An export GAWP refuses implies no file: `export with transparent
        // background` is refused aloud, and a white-ground figure arriving
        // anyway would be the answer to a different sentence.
        guard let st = script.statements.last(where: {
            $0.verb == .export && isFigure($0)
                && UnknownClause.refusal(for: $0) == nil
        }) else { return nil }
        let folder = (scriptPath as NSString).deletingLastPathComponent
        func beside(_ name: String) -> String {
            if (name as NSString).isAbsolutePath || folder.isEmpty { return name }
            return (folder as NSString).appendingPathComponent(name)
        }
        // `… to out.tiff` names the file outright.
        if let target = st.modifiers.first(where: { $0.kind == .toTarget })?
            .operands.first, looksLikeAFile(target) {
            return beside(target)
        }
        // `export figure.png`: the object is the file.
        if let object = st.object?.text, looksLikeAFile(object) {
            return beside(object)
        }
        // Otherwise the script's own stem, in the format the statement
        // asked for — `export as pdf` — and a PNG where it asked for none.
        //
        // **THE EXTENSION IS NOT OPTIONAL.** The first version of this
        // returned the bare stem "so the format the statement asked for is
        // the one that is written", and the writer takes its format from
        // the extension: `fig.gawp` wrote a PNG called `fig`, with no
        // extension, beside it. The file check in `verb_checks.py` looked
        // for a figure, found a file that was not named like one, and
        // scored thirteen exports as silent — correctly.
        let stem = ((scriptPath as NSString).lastPathComponent as NSString)
            .deletingPathExtension
        let asked = st.modifiers.flatMap(\.operands)
            .map { $0.lowercased() }
            .first { formats.contains($0) }
        let ext = asked == "tif" ? "tiff" : (asked ?? "png")
        return beside((stem.isEmpty ? "figure" : stem) + "." + ext)
    }

    static func isFigure(_ st: Statement) -> Bool {
        // An export of atoms is not an export of a picture. Before
        // 2026-12-31 `export chain I as pdb` passed this test, so the
        // script “asked for a figure” and got one.
        if CoordinateExport.ask(st) != nil { return false }
        let object = (st.object?.text ?? "").lowercased()
        return !["structure", "session", "coordinates", "sequence"]
            .contains { object.contains($0) }
    }

    static let formats = ["png", "pdf", "svg", "tiff", "tif"]

    static func looksLikeAFile(_ text: String) -> Bool {
        let ext = (text as NSString).pathExtension.lowercased()
        return !text.contains(" ") && formats.contains(ext)
    }
}
