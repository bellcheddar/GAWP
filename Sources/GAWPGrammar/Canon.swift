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
        return st
    }

    /// Canonicalise a single statement. Idempotent: `canon(canon(x)) == canon(x)`.
    public static func statement(_ input: String,
                                 locale: ScriptLocale = .enGB) throws -> String {
        try parse(input).render(locale: locale)
    }
}
