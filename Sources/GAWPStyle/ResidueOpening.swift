import Foundation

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

    /// The sentence that selects what is open, so the halo and the sticks
    /// cannot disagree about which residues are being looked at.
    ///
    /// `select nothing` for an empty set, which is a statement and not a
    /// silence: §1 allows no state change without one.
    public static func selectStatement(_ open: [String]) -> String {
        open.isEmpty ? "select nothing"
                     : "select " + open.joined(separator: " and ")
    }
}
