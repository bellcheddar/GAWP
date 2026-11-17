/// GRAMMAR.md §2 — the canonicaliser. Tier 1 input in, canonical English out.
public enum Canon {

    /// Parse a single statement to its AST.
    public static func parse(_ input: String) throws -> Statement {
        try Parser.statement(input)
    }

    /// Canonicalise a single statement. Idempotent: `canon(canon(x)) == canon(x)`.
    public static func statement(_ input: String,
                                 locale: ScriptLocale = .enGB) throws -> String {
        try parse(input).render(locale: locale)
    }
}
