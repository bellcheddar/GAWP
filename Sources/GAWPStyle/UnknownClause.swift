// UnknownClause.swift — a `with …` neither drawn nor computed, refused by BOTH.
//
// **AN UNKNOWN FILTER IS THE MOST DANGEROUS THING THE GRAMMAR CAN ACCEPT,
// because dropping it selects EVERYTHING.** `show residues with clashes as
// sticks` on a structure GAWP cannot compute clashes for does not style a
// subset and fail quietly -- it styles all 660 atoms. A figure of the whole
// protein, captioned as a subset, which is the substitution R2 exists to
// forbid.
//
// `gawp-cli` has refused these since the clause was written, with a sentence
// that names what WOULD have happened. The app applied them: it has no
// equivalent check, so every `with <unknown>` in the app produced the wrong
// figure silently. Found by the parity sweep, which isolated it after the
// larger divergence class was closed.
//
// The rule lives here so the two binaries cannot disagree about what counts
// as a known decoration -- the CLI's copy was a nested function inside
// `executeScript`, reachable by nothing else.
import Foundation
import GAWPData
import GAWPGrammar

public enum UnknownClause {

    /// True when a `with …` modifier names a decoration GAWP actually draws.
    ///
    /// THE LAST OPERAND, NOT THE FIRST. `with yellow carbons` parses to
    /// operands ["yellow", "carbons"], and checking `.first` refused the one
    /// decoration `STYLE.md` §12.1's own migration example depends on.
    public static func isKnownDecoration(_ m: Modifier) -> Bool {
        // A size, not a pass: `with stick radius 0.3`, read by
        // `SceneState` and drawn by `SceneRenderer`. Named here rather
        // than in the decoration vocabulary, which is what the model is
        // offered — and this is not a sentence without its number.
        if FigureSize.read(m) != nil { return true }
        // A key the author states, read by `Furniture` off a legend.
        if Furniture.statedKey(m) != nil { return true }
        if let noun = m.operands.last,
           GrammarVocabulary.decorations.contains(noun) { return true }
        // Parameterised forms whose noun sits inside a longer phrase:
        // `with 2 Å carve around the ligand`, `with 1.4 Å probe`.
        let c = m.canonical
        if GrammarVocabulary.decorations.contains(where: { c.contains($0) }) {
            return true
        }
        return c.hasPrefix("with their ")
    }

    /// Why this statement must not run, or nil when it may.
    ///
    /// Returns the CLI's own sentences verbatim, because they are good and
    /// because two binaries explaining one refusal differently is the
    /// divergence this type exists to end.
    /// What an export is whether or not it is asked for.
    static let exportIsAlready: Set<String> = [
        "with ray tracing", "with raytracing", "with path tracing",
    ]

    public static func refusal(for statement: Statement) -> String? {
        let noun = statement.object?.text ?? "atom"
        // **A KEY IS STATED ON THE LEGEND**, 2027-01-02. The clause is
        // known, so the check below would pass it on anything: `show the
        // protein with red at 1 and blue at 2` showed the protein and
        // said nothing of the rest.
        if let key = statement.modifiers.first(where: {
               Furniture.statedKey($0) != nil }),
           !(statement.verb == .show && Furniture.isLegend(noun)) {
            return "`\(key.canonical)` states a colour key, and a key is "
                 + "stated on the legend: `show the legend "
                 + "\(key.canonical)`. On `\(noun)` it would have been "
                 + "dropped and the rest called done."
        }
        if [.show, .colour].contains(statement.verb),
           let bad = statement.modifiers.first(where: {
               $0.kind == .withDecoration && !isKnownDecoration($0) }) {
            return "`\(bad.canonical)` is neither a decoration GAWP draws "
                 + "nor a filter it computes. Applied as written it would "
                 + "style EVERY \(noun), which is what it did until now — a "
                 + "figure of the whole protein captioned as a subset. "
                 + "Decorations: `with outlines`, `with <colour> carbons`, "
                 + "`with N Å carve around X`. Filters: `buried`, `exposed`, "
                 + "`with SASA above N`, `within N Å of X`."
        }
        // **AND A LABEL'S CLAUSE, 2026-12-30.** Same shape, same home.
        if let why = LabelContent.refusal(for: statement) { return why }
        if statement.verb == .select,
           let bad = statement.modifiers.first(where: {
               $0.kind == .withDecoration }) {
            return "`\(bad.canonical)` is not a filter GAWP knows. It "
                 + "would otherwise have selected EVERY \(noun) — the whole "
                 + "point of the clause discarded. Computed filters that do "
                 + "work: `buried`, `exposed`, `with SASA above N`, `not well "
                 + "supported by density`, `within N Å of X`."
        }
        // **AND `align … by their <not an atom set>`, 2026-12-22.** Same
        // shape as the two above and the same home, so the app and the CLI
        // cannot disagree: a clause the executor will not read must be
        // refused, not dropped. See `AlignmentClause.swift` for what four
        // identical RMSDs looked like before it was.
        if let why = AtomSelector.refusal(for: statement) { return why }
        // **AND `export … with <anything>`, 2026-12-29.** §4's export is
        // `export [at WxH] [as FORMAT]`, with a resolution and a target:
        // no `with`. The clause parses, because `with` takes any words,
        // and nothing reads it — `export with transparent background`
        // wrote a figure on a white ground and printed no line about the
        // half of the sentence it had dropped. `with ray tracing` is the
        // one that is true whatever is done about it: an export is traced.
        if statement.verb == .export,
           let bad = statement.modifiers.first(where: {
               $0.kind == .withDecoration
                   // Read since 2026-12-31: see `TransparentGround`.
                   && !TransparentGround.names($0)
                   && !exportIsAlready.contains($0.canonical.lowercased()) }) {
            return "`\(bad.canonical)` is not something an export takes, so "
                 + "the figure would have been written without it and "
                 + "called done. An export takes a size (`at 1200x900`), a "
                 + "resolution (`at 600 dpi`), a format (`as pdf`), a "
                 + "file (`to figure.png`) and no ground at all (`with a "
                 + "transparent background`). A ground of some colour is "
                 + "its own statement: `colour the background in white`."
        }
        return nil
    }
}
