import Foundation
import GAWPGrammar

/// **WHAT THE SECOND CLICK OF THE SURFACE BUTTON MEANS.**
///
/// Marc, 2026-12-14: *"add a 'Surface' button … a second click hides the
/// surface"*. Marc, 2026-12-17: *"The second click of the 'surface' button
/// displays spheres; it should just hide the surface and revert to how the
/// structure was."*
///
/// **WHY IT SHOWED SPHERES.** A style is keyed by the phrase it applies to, so
/// `show the protein as surface` writes `styles["the protein"] = "surface"`
/// over the load default's `"cartoon"` — the SAME KEY. `hide the surface`
/// then takes the surface away and the key is left naming nothing, so the
/// renderer falls back to its default, which is spheres. The off switch
/// removed the surface correctly and removed the cartoon with it, silently,
/// because the cartoon had already been overwritten by the time it ran.
///
/// The button's own doc comment chose `hide` deliberately — *"the off switch
/// has to put back whatever the figure was, and only the author knows what
/// that was"*. That was the wrong conclusion from a right premise. **The app
/// does know what the figure was: the script says so.** `show the protein as
/// cartoon` is still line 2, and §1 makes the script the state — so the
/// inverse of adding a line is REMOVING THAT LINE, after which
/// `rebuildFromScript` replays the cartoon that was always still there.
///
/// That is the same asymmetry a residue opening already has, for the same
/// reason, documented in `setOpenResidues`: *"adding is a statement and
/// removing is a deletion … GAWP has no per-style hide."*
///
/// **THE THIRD CASE IS REAL, NOT DEFENSIVE.** `--surface` applies
/// `show the protein as surface` to the SCENE and writes no script line
/// (`GAWPApp.swift`, the `launchSurface` branch: *"applied to the scene
/// only"*). A surface with no line behind it cannot be withdrawn, and
/// `hide the surface` is then the honest answer — it is also what a user who
/// typed the line themselves and then disabled its card is left with.
public enum SurfaceToggle {

    public enum Action: Equatable {
        /// Nothing is surfaced: submit this sentence.
        case show(String)
        /// A surface this script asked for: delete THIS line and rebuild,
        /// which puts back whatever the lines before it said.
        case withdraw(String)
        /// Surfaced, but no line of ours to take back. `hide the surface` is
        /// all that is left, and it is correct here.
        case hide
    }

    /// The sentence `hide` means, in one place so the button and the tests
    /// cannot disagree about the wording.
    public static let hideSentence = "hide the surface"

    /// Whether anything in the scene is currently drawn as a surface.
    ///
    /// Reads the style VALUES rather than looking for a line, because the
    /// scene is the thing the user is looking at and a line may have been
    /// disabled, undone or never written (`--surface`).
    public static func isSurfaced(styles: [String: String]) -> Bool {
        styles.values.contains("surface")
    }

    /// What a click on the Surface button should do.
    ///
    /// `lines` are the script's ACTIVE lines in order — a disabled card is
    /// not in the figure and must not be withdrawn, or the button would
    /// delete a line that was already doing nothing and leave the surface on
    /// screen.
    public static func next(styles: [String: String],
                            lines: [String],
                            subject: String) -> Action {
        guard isSurfaced(styles: styles) else {
            return .show("show \(subject) as surface")
        }
        // **THE LAST ONE, not the first.** A script may surface the protein,
        // hide it, and surface it again; the line holding the surface that is
        // on screen now is the last one, exactly as `ExportClause.read` takes
        // the last `export` and `look at` takes the last framing.
        guard let line = lines.last(where: isSurfaceStatement) else {
            return .hide
        }
        return .withdraw(line)
    }

    /// Whether a line is a `show … as surface`.
    ///
    /// **PARSED, NOT MATCHED ON TEXT.** `line.contains("as surface")` would
    /// also claim `colour the surface in orange`, `hide the surface` and a
    /// `label` whose text happens to contain the words — and would miss a
    /// line the user wrote with different spacing. The grammar already knows
    /// what a statement is; a second opinion about it is the two-sources
    /// defect this repository keeps paying for.
    static func isSurfaceStatement(_ line: String) -> Bool {
        guard let st = try? Canon.parse(line), st.verb == .show else {
            return false
        }
        return st.modifiers.contains {
            $0.kind == .asStyle && $0.canonical == "as surface"
        }
    }
}
