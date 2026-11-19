// Public view of the vocabulary tables.
//
// The corpus generator and the style layer need these lists, and they must read
// the SAME tables the parser uses. A generator with its own copy of the style
// names drifts the moment a style is added, and the drift shows up as training
// data for a vocabulary the parser rejects — which is the worst possible
// failure, because the labels look fine.
//
// Exposed read-only and by value, so nothing outside the module can mutate the
// grammar's own tables.

import Foundation

public enum GrammarVocabulary {

    /// Decorations the language RECOGNISES — not the ones it draws.
    ///
    /// Exposed because the executor must tell an unrecognised `with` clause
    /// from a recognised one: `show residues with clashes as sticks` styled
    /// **all 660 atoms** while reporting "with clashes: not applied in v1",
    /// which reads as a skipped flourish rather than as an ignored
    /// selection.
    public static var decorations: Set<String> { Vocab.decorations }

    /// STYLE.md §8's journal presets, for `export as a <preset>`.
    public static var journalPresets: [String] { Vocab.journalPresets }

    /// Whether a word is a pronoun (GRAMMAR.md §5.3). Needed outside the
    /// grammar module because the Script workspace has to know which lines
    /// depend on their predecessor and so cannot be freely reordered.
    public static func isPronoun(_ w: String) -> Bool {
        Vocab.pronouns.contains(w.lowercased())
    }

    public static var styles: [String] { Vocab.stylePhrases }
    public static var hues: [String] { Vocab.hues }
    public static var steps: [String] { Vocab.steps }
    public static var neutrals: [String] { Vocab.neutrals }
    public static var materials: [String] { Vocab.materials }
    /// Canonical display forms, which is what a target must use: `ipTM`, not
    /// `iptm`. The generator emitted the lowercase keys and its own
    /// canonicality check caught it.
    public static var properties: [String] {
        Vocab.properties.map { Vocab.propertyDisplay[$0] ?? $0 }
    }
    public static var comparators: [String] { Vocab.comparators }
    public static var measureKinds: [String] { Vocab.measureKinds }
    public static var decorationHeads: [String] { Vocab.decorationHeads }
    public static var filterHeads: [String] { Vocab.filterHeads }
    public static var flags: [String] { Vocab.flagFilters.sorted() }
    public static var pronouns: [String] { Vocab.pronouns.sorted() }
    public static var articles: [String] { Vocab.articles.sorted() }
    /// Legacy names accepted on input and canonicalised (`STYLE.md` §1).
    public static var legacyColours: [String: String] { Vocab.legacyColours }

    /// Canonical verbs. The planner needs these in its context (LLM.md §2:
    /// "the planner only decides *what*, with the grammar and tool schemas in
    /// context"), and reading them from the live table is what stops the
    /// planner's prompt from drifting out of step with the parser.
    public static var verbs: [String] {
        Array(Set(Vocab.verbPhrases.map(\.0))).sorted()
    }

    /// Entity phrases a noun slot accepts.
    public static var entities: [String] {
        Array(Set(Vocab.entityPhrases.map(\.0))).sorted()
    }

    /// Filter keywords, for the planner's context.
    public static var filterKeywords: [String] { Vocab.filterHeads }

    /// What `measure` accepts — a CLOSED set.
    ///
    /// Exposed because the planner invented `measure distances from the ligand
    /// to the pocket residues` while holding the verb list in context. A verb
    /// list says `measure` is a word; it cannot say that `measure` takes one of
    /// ten named quantities. Read from the live table for the same reason as
    /// the rest: a hand-written copy in the prompt would drift.
    public static var measurables: [String] { Vocab.measureKinds }

    /// Measurables whose canonical form carries the definite article.
    ///
    /// Exposed for the `.pml` converter, which emitted `measure distance
    /// between …` and so had its scripts silently dropped by generator ③'s
    /// cleanliness guard. A hard-coded list in the converter would drift from
    /// the parser the moment a measurable was added.
    public static var measurablesTakingArticle: Set<String> {
        Vocab.articledMeasureKinds
    }
}
