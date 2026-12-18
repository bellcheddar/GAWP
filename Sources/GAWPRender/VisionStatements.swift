import Foundation
import GAWPGrammar
import GAWPStyle

/// **COLOUR VISION AS A SENTENCE, because an accessibility check nobody can
/// write down is a check nobody repeats.**
///
/// `STYLE.md` §9: about one man in twelve has red–green colour vision
/// deficiency, the red/green apo-holo figure is a convention of the field,
/// and the author cannot tell it is illegible because the colours look right
/// to the author. GAWP has had the simulation since 2026-11-20 — the
/// Viénot–Brettel–Mollon transform, a `--simulate` flag and a live toggle in
/// the app, agreeing to 3/255 — and it had **no way to say it in the
/// language**. A figure's script could not record that it had been checked,
/// and a collaborator could not re-run the check by replaying the script.
///
/// **TOLD APART BY THE NOUN IT ENDS IN**, which is how `use` already
/// separates a style sheet from a saved view, and how a reader tells them
/// apart too:
///
///     use the Elora style      — a style sheet
///     use the closed view      — a saved camera
///     use deuteranopia vision  — a lens over the whole picture
///
/// So this needed no new verb and no new modifier: §4's list of verbs stays
/// closed, exactly as `GRAMMAR.md` says it should, and the ability arrives
/// as a noun.
public enum VisionStatements {

    /// The word that turns the lens off. Not a `ColourVision` case, because
    /// normal trichromatic vision is the absence of one rather than a fourth
    /// kind of it.
    public static let normal = "normal"

    /// The lens a `use … vision` statement names.
    ///
    /// Returns `.some(nil)` for `use normal vision` — the statement IS a
    /// vision statement and the lens it asks for is none — and `nil` when
    /// the statement is not about vision at all. The two are different
    /// answers and a caller that conflated them would turn every style sheet
    /// into a lens reset.
    public static func lens(of st: Statement) -> ColourVision?? {
        guard st.verb == .use, case .literal(let text, _)? = st.object else {
            return nil
        }
        var words = text.split(separator: " ").map(String.init)
        guard words.last?.lowercased() == "vision" else { return nil }
        words.removeLast()
        if words.first?.lowercased() == "the" { words.removeFirst() }
        let name = words.joined(separator: " ").lowercased()
        if name == normal { return .some(nil) }
        guard let kind = ColourVision(rawValue: name) else { return nil }
        return .some(kind)
    }

    /// Whether the statement ends in `vision` at all, whatever it names.
    ///
    /// **R2: a lens GAWP cannot read must be LOUD.** `use banana vision`
    /// would otherwise fall through to the style-sheet branch and be
    /// reported as a missing sheet — a true sentence about the wrong thing,
    /// which is the plausible-wrong-answer shape §0 forbids. The executor
    /// uses this to name the real fault.
    public static func namesAVision(_ st: Statement) -> Bool {
        guard st.verb == .use, case .literal(let text, _)? = st.object else {
            return false
        }
        return text.split(separator: " ").last?.lowercased() == "vision"
    }

    /// Every lens that can be named, for a help page or a generated table.
    /// Read from `ColourVision.allCases`, so a page cannot advertise a lens
    /// the viewer does not have.
    public static var allNames: [String] {
        ColourVision.allCases.map(\.rawValue) + [normal]
    }
}
