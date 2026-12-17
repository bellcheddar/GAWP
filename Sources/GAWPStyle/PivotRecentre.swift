// PivotRecentre.swift — what a double-tap on an atom writes.
//
// **CONCEPT D's "CENTRE OF ROTATION" ROW**, which Marc chose on 2026-12-17:
// *double-tap a residue* on a Magic Mouse, *two-finger double-tap* on a
// trackpad, ⌘J from the keyboard.
//
// **AND THE DECISION SHEET ANSWERED MARC'S ⌃-DRAG EXAMPLE WITH THIS.** His
// example was *"control-click drag on a residue should allow translation in
// XY"*, and the sheet's answer, given once because it held under all four
// concepts:
//
// > **A drag should be free XY, not a re-centre.** Snapping the pivot onto
// > the clicked residue at drag start is a jump at exactly the moment the
// > hand expects continuity — the same shape as the "lurch" defect already
// > fixed in the orbit path. … **A click or double-tap with no drag should
// > re-centre** the pivot on that residue.
//
// So the drag keeps doing what it already did, and the re-centre goes on the
// gesture that has no continuity to break.
//
// **`pan the view to`, NOT `look at`, and the difference is the whole
// point.** `look at` re-FRAMES: it moves the target and the distance, so the
// molecule changes size. A centre of rotation is the target alone — the view
// swings around a new point at the same zoom. Writing `look at` here would
// answer a request to re-centre by zooming, which is the kind of almost-right
// that is worse than nothing.
//
// It is in `GAWPStyle` and not in the app for the usual reason: the app
// target is not testable, and the one thing worth asserting about a
// re-centre is the sentence it writes.
import Foundation

public enum PivotRecentre {

    /// The sentence a double-tap on an atom at this position writes.
    ///
    /// **ONE DECIMAL, BECAUSE THAT IS WHAT THE GRAMMAR KEEPS**, and finding
    /// that out is why this was worth a test.
    ///
    /// It was written with `CommandLayer.coordinate`, the formatter the drag
    /// uses, on the reasoning that a dragged pan and a double-tapped pan
    /// should not write `12.50` and `12.5` for one point. Then
    /// `PivotRecentreTests` asked whether the sentence canonicalises to
    /// itself, and it does not: `coordinate` emits TWO decimals and
    /// `pan the view to` parses to ONE, so `pan the view to 12.5 3 -4.25`
    /// reads back as `… -4.3`.
    ///
    /// **SO THE DRAG HAS THE SAME MISMATCH, and it is older than this
    /// file.** `CommandLayer.coordinate`'s own comment calls two decimals
    /// *"the same two-decimal form the drag's own sentence uses"*, while
    /// `CommandLayer.angstroms` three lines below it is one decimal and is
    /// documented as *"the same shape the camera's own sentences use"*. One
    /// of the two camera formatters disagrees with the parser, and the
    /// discrepancy is at most 0.05 Å — invisible in the viewport, and a
    /// script line that says something other than what the camera did,
    /// which §1 makes the state.
    ///
    /// Not fixed here. Changing `coordinate` changes every dragged pan GAWP
    /// has ever written and the records that carry them, which is a decision
    /// about existing figures rather than about this gesture.
    /// `PivotRecentreTests` pins the mismatch so it cannot be closed by
    /// accident in the wrong direction, and it is reported to Marc.
    public static func sentence(x: Float, y: Float, z: Float) -> String {
        "pan the view to \(angstrom(x)) \(angstrom(y)) \(angstrom(z))"
    }

    /// One decimal and no trailing `.0`, which is what `pan the view to`
    /// parses to — so this sentence canonicalises to itself and the script
    /// card says what the camera did.
    static func angstrom(_ v: Float) -> String {
        let r = (v * 10).rounded() / 10
        // `-0` is a real Float and reads as a typo in a script.
        let z = r == 0 ? 0 : r
        return z == z.rounded() ? String(Int(z)) : String(format: "%.1f", z)
    }

    /// **WHETHER A DOUBLE-TAP ON NOTHING MEANS ANYTHING.** It does not.
    ///
    /// A single click on the background clears the selection — every viewer
    /// does that, and it is what makes the halo dismissable. A double-tap on
    /// the background has no target to centre on, and inventing one (the
    /// molecule's centre, say) would move the view in answer to a gesture
    /// that named nothing. Nil, and the app writes no line.
    public static func sentence(atom: Int?, x: Float, y: Float, z: Float)
        -> String? {
        guard atom != nil else { return nil }
        return sentence(x: x, y: y, z: z)
    }
}
