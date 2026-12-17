import Foundation
import GAWPData

/// **WHAT A CLICK ON A RESIDUE DOES, for every surface that offers one.**
///
/// Marc, 2026-11-27: a click shows a residue's atoms, a second click takes
/// them away, ⌘-click opens several. Marc, 2026-11-29: *"Clicking on ruler
/// sequence should show sticks just the same as it does when clicking on the
/// structure."*
///
/// It did not. A click in the VIEWPORT ran `clickSelect`, which opens the
/// residue — `show residue 45 of chain A as sticks` — and then selects
/// everything open. A click on the RULER ran `handleRibbon`, which wrote a
/// bare `select residue 45 of chain A` and drew no atoms. Two surfaces one
/// above the other, answering the same gesture two different ways, and the
/// one a reader is most likely to click was the one that did less.
///
/// The rule lives here, in `GAWPStyle`, because both callers are in
/// `GAWPApp` — an executable target no test bundle can import — and because
/// a rule written twice is a rule that will be repaired once. It is pure:
/// phrases in, phrases out, no structure and no scene.
public enum ResidueOpening {

    /// The set open after a click, given what was open before.
    ///
    /// Three cases, and the asymmetry in the middle one is deliberate:
    ///
    ///   * **not open** → it opens. ⌘ adds it to the others; a plain click
    ///     replaces them, which is what every viewer does.
    ///   * **already open, plain click** → everything closes. A second click
    ///     on the thing you are looking at means "take it away", and taking
    ///     away one of five while leaving four is not what that reads as.
    ///   * **already open, ⌘-click** → only that one closes, which is what a
    ///     toggle means when several are open.
    public static func after(click phrase: String,
                             open: [String],
                             adding: Bool) -> [String] {
        var open = open
        if let at = open.firstIndex(of: phrase) {
            if adding { open.remove(at: at) } else { open = [] }
            return open
        }
        if adding { open.append(phrase); return open }
        return [phrase]
    }

    /// The set open after a DRAG across several residues.
    ///
    /// A drag is a deliberate range and never a toggle: dragging over a span
    /// that happens to include an open residue should not close it. So the
    /// span opens, replacing what was open unless ⌘ is held.
    ///
    /// Duplicates are dropped in order rather than sorted: the open set is
    /// read back out of the script, and the script's order is the order the
    /// user asked for them in.
    public static func after(drag phrases: [String],
                             open: [String],
                             adding: Bool) -> [String] {
        var out = adding ? open : []
        for p in phrases where !out.contains(p) { out.append(p) }
        return out
    }

    /// **THE SET OPEN AFTER A CLICK ON A PANEL CHIP OR ROW.**
    ///
    /// Marc, 2026-11-29: *"all annotations and chips should be interactive
    /// with the structure on the canvas like the sequence ruler is."*
    ///
    /// A chip names a SET — a metal site, a ligand, the residues making
    /// hydrogen bonds — so it toggles as a set, and it composes without a
    /// modifier key:
    ///
    ///   * **not all open** → the ones that are missing are added. Clicking
    ///     metal site 1 and then metal site 2 shows both, which is what a
    ///     reader comparing two sites is trying to do.
    ///   * **all already open** → exactly those close again, and anything
    ///     opened from another chip stays.
    ///
    /// No ⌘ branch, unlike a click on a single residue. ⌘ exists on the
    /// ruler because a plain click there has to be able to mean "just this
    /// one"; a chip already names exactly what it means, so there is nothing
    /// for the modifier to disambiguate — and a modifier a panel needs and
    /// never shows is a rule nobody can discover.
    public static func after(chip phrases: [String],
                             open: [String]) -> [String] {
        guard !phrases.isEmpty else { return open }
        let have = Set(open)
        if phrases.allSatisfy(have.contains) {
            let drop = Set(phrases)
            return open.filter { !drop.contains($0) }
        }
        var out = open
        for p in phrases where !out.contains(p) { out.append(p) }
        return out
    }

    /// The sentence that selects what is open, so the halo and the sticks
    /// cannot disagree about which residues are being looked at.
    ///
    /// `select nothing` for an empty set, which is a statement and not a
    /// silence: §1 allows no state change without one.
    public static func selectStatement(_ open: [String]) -> String {
        // **ONE PHRASE PER CHAIN, not one per residue.** This joined every
        // open residue with `and`, and a drag across the ruler therefore
        // wrote a conjunction as long as the drag: the parser's lookahead
        // recurses through the tail, so sixty of them overflowed the stack
        // and twelve of them took fourteen seconds. `ResiduePhrase.listed`
        // writes §5's list production instead — `residues 45 and 46 and 47
        // of chain A` — which is flat, and leaves the conjunction for
        // joining chains, where the count is two or three.
        open.isEmpty ? "select nothing"
                     : "select " + ResiduePhrase.listed(open)
    }

    /// **THE SENTENCE THAT PUTS WHAT WAS OPENED IN FRONT OF THE READER.**
    ///
    /// Marc, 2026-12-02: *"clicking on a residue should zoom and center on
    /// that residue, same for when i click on the sequence in the ruler,
    /// use 'look at' specs"*, and the same for a click on an annotation
    /// chip.
    ///
    /// `look at NOUN` is §4's own framing verb — `GRAMMAR.md` §12.1's
    /// worked example — so this is the sentence a user would have typed,
    /// and it lands in the script, the margin and the export exactly as if
    /// they had. Not a camera poke: §1 allows no state change without a
    /// line, and a click that moved the camera silently would make the
    /// script a thing that no longer reproduces the figure.
    ///
    /// Nil when nothing is open. Closing the last residue leaves the camera
    /// where it is: `look at nothing` is not a sentence, and jumping back
    /// to the whole molecule because a reader deselected something would
    /// undo the framing they had just arrived at.
    ///
    /// The same `ResiduePhrase.listed` as the selection, so the two lines a
    /// click writes name the same residues in the same words — and so a
    /// span dragged across the ruler frames as one flat list rather than a
    /// conjunction as long as the drag.
    public static func lookStatement(_ open: [String]) -> String? {
        open.isEmpty ? nil : "look at " + ResiduePhrase.listed(open)
    }
}

public extension ResidueOpening {

    /// **WHETHER A STYLED SELECTION IS A RESIDUE A CLICK OPENED.**
    ///
    /// Marc, 2026-12-17: *"Label the residue in three-letter code format with
    /// a number … when a residue is clicked on"*. Clicking already wrote
    /// `show residue 45 of chain A as sticks` and drew the atoms; nothing put
    /// the residue's NAME on the figure, so the one surface where a reader
    /// finds out which residue they just clicked was the sequence row, beside
    /// the molecule rather than on it.
    ///
    /// **DERIVED, NOT A SECOND SET.** The scene's styles are keyed by the
    /// phrase they apply to (`CommandLayer`: `styles[key] = style`), so the
    /// open set is exactly the sticks keys that name a single residue. A list
    /// of labelled residues kept alongside would disagree with the figure the
    /// first time a card was disabled or undone — which is the same reasoning
    /// `openResiduePhrases` already gives for reading the open set out of the
    /// script rather than holding it.
    ///
    /// **A SINGLE RESIDUE, which is what the click is about.** `show the
    /// sidechains within 4.5 Å of ATP as sticks` is a hundred residues and a
    /// hundred labels is the Christmas tree `ANNOTATION.md` §9 opens by
    /// warning about. The pocket button's sticks are therefore NOT labelled,
    /// and that is a limit of this rule rather than an oversight: a set has
    /// one label in `placeAnnotations`, and this is not that.
    static func isClickedResidue(key: String, style: String) -> Bool {
        style == "sticks" && key.hasPrefix("residue ")
            && !key.contains(" to ")
            && !key.contains(" and ")
    }
}
