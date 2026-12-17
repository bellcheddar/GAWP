// FigureReopen.swift — a figure dropped on the canvas is its own script.
//
// **WHAT MARC DID, AND WHAT HE WAS TOLD.** 2026-12-17: load 1ATP from the
// splash screen, File ▸ Export, then drag the resulting PNG onto the canvas.
// The answer was
//
//     `load "/Users/…/1atp.png"` did not load, so its line is not in the script.
//
// Every word of that is true and none of it is about the thing that happened.
// `open(_:)` branched on maps, DCD trajectories, PyMOL scripts, ChimeraX
// scripts and `.gawp` files, and everything else became `load "<path>"` — so a
// GAWP figure was handed to the structure reader, which refused it, and
// `withdrawLoad` correctly took the line back out again.
//
// **THE READER WAS ALREADY WRITTEN AND ALREADY SHIPPING.** `gawp-cli
// regenerate <figure.png>` has met task 4.17's acceptance — *"a reviewer can
// regenerate from the figure"* — since Phase 4, using `PNGTextChunks.read`
// and `VectorExport.readSVGProvenance`, both of which this module owns. The
// capability existed in the binary WITHOUT the File menu and was missing from
// the binary WITH it, which is this repository's signature defect and is
// recorded in `open(_:)`'s own doc comment about `.gawp` files and about
// PyMOL scripts. This is the same defect, a third time, in the format GAWP
// invented the provenance block for.
//
// **A VALUE, NOT A BRANCH IN A VIEW.** The decision — is this a figure, does
// it carry a script, and if not what is the honest reason — is four cases of
// arithmetic on a path and a dictionary, and `GAWPApp` is an executable
// target no test bundle can import. So it lives here, where a test can ask it
// about a figure this module's own exporter has just written. `DragRouting`,
// `ScrollZoom` and `ResidueOpening` were moved out of their closures on the
// same reasoning.
import Foundation
import GAWPStyle

public enum FigureReopen {

    /// What a path turned out to be.
    public enum Outcome: Equatable {
        /// Not a figure container at all: the caller's other branches, and
        /// finally `load`, should see it. This is the common case — every
        /// `.cif` dropped on the canvas lands here.
        case notAFigure
        /// A figure, and this is the script it was made from.
        case script(String)
        /// A figure GAWP can read, carrying no GAWP script. Someone else's
        /// PNG, or one of ours from before the provenance block existed.
        case noProvenance
        /// A figure whose format cannot be read back, with the reason.
        /// See `FigureFormat.reopenRefusal`.
        case cannotRead(String)
        /// The file is a figure and could not be opened or parsed at all.
        case unreadable(String)
    }

    /// Whether this path names a figure container, readable or not.
    ///
    /// **ALL FOUR, including the two that cannot be read.** Answering `true`
    /// only for PNG and SVG would send a dropped PDF down the `load` path and
    /// reproduce the original complaint one format along — the caller needs
    /// to know it is holding a figure precisely so it can say why this one
    /// will not open.
    public static func isFigure(_ url: URL) -> Bool {
        FigureFormat.named(url.pathExtension) != nil
    }

    /// The script a figure was made from, or why there is none.
    ///
    /// The container decides how the script is read, which is the correction
    /// task 4b.6 made to `gawp-cli regenerate`: before it, `PNGTextChunks.read`
    /// was called on whatever path was given, so an SVG figure failed with a
    /// PNG parser's complaint about a file that carries its script in plain
    /// text. That fix is not re-derived here — this is the one place both
    /// binaries can ask.
    public static func script(at url: URL) -> Outcome {
        guard let format = FigureFormat.named(url.pathExtension) else {
            return .notAFigure
        }
        if let why = FigureFormat.reopenRefusal(for: format.rawValue) {
            return .cannotRead(why)
        }
        let entries: [String: String]
        do {
            switch format {
            case .svg: entries = try VectorExport.readSVGProvenance(url.path)
            default: entries = try PNGTextChunks.read(url.path)
            }
        } catch {
            return .unreadable("\(error)")
        }
        guard let script = entries[FigureProvenance.Key.script.rawValue],
              !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return .noProvenance
        }
        return .script(script)
    }
}
