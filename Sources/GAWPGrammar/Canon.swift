/// GRAMMAR.md §2 — the canonicaliser. Tier 1 input in, canonical English out.
public enum Canon {

    /// Parse a single statement to its AST.
    public static func parse(_ input: String) throws -> Statement {
        var st = try Parser.statement(input)
        // **`fetch the electron density` IS NOT A FILENAME.**
        //
        // Marc, 2026-12-12: *"All show synonyms should work ('display',
        // 'fetch', 'add', 'draw')."* `fetch` is a spelling of `load`,
        // which is right for `fetch 1atp` and wrong for a map: the map
        // is not a file on disk, it is a thing GAWP goes and gets, and
        // `show the map` is the sentence that gets it. The CLI answered
        // "the map NOT FOUND"; the app silently did nothing.
        //
        // **HERE, because here is the only place every path shares.** I
        // fixed this twice before this — once in the CLI's loader, once
        // in the app's `submit` — and both times the other half of the
        // app still had the bug, because opening a `.gawp` file does not
        // go through `submit` and never touched either. Three consumers
        // and two fixes is the defect this repository keeps finding in
        // itself. A statement that should not exist is best deleted
        // where statements are made.
        if st.verb == .load, let o = st.object,
           o.text == "the map" || o.text == "the difference map" {
            st = try Parser.statement(
                o.text == "the difference map"
                ? "show the difference map" : "show the map")
        }
        // **A `by` THAT WILL DECIDE A COLOUR MUST NAME A COLOURING.**
        //
        // `colour the protein by bananas` parsed, canonicalised unchanged,
        // was written into the script, and coloured nothing — the figure
        // came out in whatever the load default had chosen with nothing
        // said about the line at all.
        //
        // HERE, for the reason the rewrite above is here: this is the only
        // place every path shares. The CLI, the app's `submit`, and opening
        // a `.gawp` file are three consumers, and the comment above records
        // what fixing two of them cost last time.
        //
        // The test is NOT the verb. `colour` always colours; `show` colours
        // too (`show the protein by b-factor as cartoon` is §4's own form)
        // EXCEPT when the object carries a count, which makes the `by` a
        // ranking — §12.3's `show the top 5 predictions by ipTM as cartoon`,
        // still sayable after Marc's `props: build-four-drop-two` ruling
        // took ipTM out of the colouring list. Closing the slot by verb
        // alone would refuse that sentence.
        // **A DEFAULT WITH A NOTE, NEVER A REFUSAL.** Marc's ruling of
        // 2026-12-18, `default-not-refusal`. Supplied HERE rather than in
        // the renderer, which is the whole point: the canonical form has to
        // carry the default or the script stops being the state, and
        // `ViewStatements` already proved what the alternative looks like —
        // a bare `look at` hits `guard let object … else { continue }` and
        // a bare `turn` hits the same thing for its axis, so both
        // canonicalised to themselves and moved no camera at all.
        //
        // The axis is `y` because that is the turntable every viewer in the
        // field spins about, and the object is `atoms` because that is what
        // `look at everything` already canonicalises to — neither invents a
        // spelling this grammar did not have.
        if st.verb == .turn,
           !st.modifiers.contains(where: { $0.kind == .aboutAxis }) {
            st.modifiers.append(Modifier(kind: .aboutAxis,
                                         canonical: "about y",
                                         operands: ["y"]))
            st.supplied.append("no axis was named, so y was used")
        }
        if st.verb == .lookAt, st.object == nil,
           !st.modifiers.contains(where: { $0.kind == .alongAxis }) {
            st.object = .noun(NounPhrase(entity: .atoms))
            st.supplied.append("nothing was named to look at, so the whole "
                               + "structure was framed")
        }

        let willColour: Bool
        switch st.verb {
        case .colour: willColour = true
        case .show:   willColour = st.object?.nounCount == nil
        default:      willColour = false
        }
        if willColour,
           let m = st.modifiers.first(where: { $0.kind == .byProperty }),
           let said = m.operands.first,
           // `sharpen the map by -50 Å²` carries a signed quantity in this
           // same modifier kind, so a number is never a property name.
           Double(said.replacingOccurrences(of: "-", with: "")) == nil,
           ColourProperty.canonical(said) == nil {
            throw GrammarError.notAColouring(st.render(), said: said)
        }
        return st
    }

    /// Canonicalise a single statement. Idempotent: `canon(canon(x)) == canon(x)`.
    public static func statement(_ input: String,
                                 locale: ScriptLocale = .enGB) throws -> String {
        try parse(input).render(locale: locale)
    }
}
