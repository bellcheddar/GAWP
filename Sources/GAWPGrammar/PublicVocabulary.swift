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

    /// The axes a `turn` or a `spin` may NAME, negatives included.
    ///
    /// Exposed for exactly the reason at the top of this file. `Generator`
    /// kept its own `["x", "y", "z"]`, and its own comment called that list
    /// "a FOURTH spelling of one thing" after a case mismatch dropped all
    /// 19,000 multi-turn corpus items. Marc's ruling of 2026-12-18 added
    /// `-x`, `-y` and `-z`; teaching the model the three the parser no
    /// longer limits itself to would have been the same defect a third time.
    public static var turnAxes: [String] { Vocab.turnAxes }

    /// Decorations the language RECOGNISES — not the ones it draws.
    ///
    /// Exposed because the executor must tell an unrecognised `with` clause
    /// from a recognised one: `show residues with clashes as sticks` styled
    /// **all 660 atoms** while reporting "with clashes: not applied in v1",
    /// which reads as a skipped flourish rather than as an ignored
    /// selection.
    public static var decorations: Set<String> { Vocab.decorations }

    /// Whether a sentence opens with a verb or one of a verb's synonyms.
    ///
    /// For `CommandLayer.joinedByAnd`, which splits a typed line at an
    /// `and` only when what follows could be a sentence of its own. The
    /// extra words are verbs the rewrites take that the tables do not
    /// list, because they become something else before the table is read.
    public static func beginsWithAVerb(_ said: String) -> Bool {
        guard let first = said.split(separator: " ").first?.lowercased()
        else { return false }
        if Vocab.verbPhrases.contains(where: {
            $0.0.split(separator: " ").first.map(String.init) == first
        }) { return true }
        if Vocab.verbSynonyms[first] != nil { return true }
        return ["color", "set", "make", "turn", "rotate", "zoom", "centre",
                "center", "focus", "find", "draw", "render", "ray", "add",
                "store", "restore", "recall", "reset", "name", "rock",
                "stop", "enable", "disable", "switch"].contains(first)
    }

    /// STYLE.md §8's journal presets, for `export as a <preset>`.
    public static var journalPresets: [String] { Vocab.journalPresets }

    /// The verb a first word means, in GAWP's own spelling: `color` is
    /// `colour`, `fetch` is `load`. Nil for a word that is not one. Read
    /// by `Help`, which was answering *no sentences with `color` in them*
    /// to the spelling most of its readers use.
    public static func verb(for word: String) -> String? {
        // The American spelling is folded by the lexer's own rule in a
        // sentence, and a bare word never reaches it.
        let w = word.lowercased()
            .replacingOccurrences(of: "color", with: "colour")
        if Verb.allCases.contains(where: { $0.canonical == w }) { return w }
        return Vocab.verbSynonyms[w]
    }

    /// Whether a word refers back rather than describing atoms (GRAMMAR.md
    /// §5.3). Needed outside the grammar module because the Script workspace
    /// has to know which lines depend on their predecessor and so cannot be
    /// freely reordered.
    ///
    /// **`selection` ANSWERS YES, AND THE NAME OF THIS FUNCTION IS WHY IT
    /// NEARLY DID NOT.** It is not a pronoun — it binds to what `select` set
    /// rather than to the last phrase mentioned — but the question this
    /// function is actually asked is "does something outside this statement
    /// decide what it refers to", and for `selection` the answer is yes. A
    /// line reordered past its `select` would mean something else.
    public static func isPronoun(_ w: String) -> Bool {
        Vocab.referents.contains(w.lowercased())
    }

    /// The atom set `align … by their ATOMS` names, canonicalised, or nil
    /// when the words name none of the three a superposition can use.
    ///
    /// Exposed for the same reason `decorations` is: the executor has to tell
    /// a recognised subset from an unrecognised one, and until 2026-12-22 it
    /// did neither — every spelling, recognised or not, was silently replaced
    /// by CA. See `Vocab.atomSetSynonyms`.
    public static func atomSet(_ said: String) -> String? {
        Vocab.atomSetSynonyms[said.lowercased()]
    }

    /// Every spelling `atomSet` accepts, for a refusal that lists them and
    /// for the corpus generator.
    public static var atomSets: [String] {
        Array(Set(Vocab.atomSetSynonyms.values)).sorted()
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
    public static var referents: [String] { Vocab.referents.sorted() }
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

    /// **THE ENTITY A PHRASE NAMES, read from the parser's own table.**
    ///
    /// `SelectionEngine` keeps a table of the nouns that may be a filter's
    /// TARGET, and it has been topped up by hand twice — once for `the
    /// cofactor`, once for `the metal` — each time with a comment saying a
    /// word that resolves as a noun must resolve as a target. It still did
    /// not hold: of 162 entity spellings the parser accepts as an object, 65
    /// answered *nothing in this structure is called …* after `within 5 Å
    /// of`. `select the strands` worked and `select residues within 5 Å of
    /// the strands` did not.
    ///
    /// A second list cannot be kept level with the first by remembering to.
    /// This is the first list, asked directly: with its article or without,
    /// through `entitySynonyms` as the parser goes.
    public static func entity(named phrase: String) -> Entity? {
        let key = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        let bare = key.hasPrefix("the ") ? String(key.dropFirst(4)) : key
        for k in [key, bare, "the " + bare] where k != "ball and stick" {
            if let e = Vocab.entityPhrases.first(where: { $0.0 == k })?.1 {
                return e
            }
            if let syn = Vocab.entitySynonyms[k],
               let e = Vocab.entityPhrases.first(where: { $0.0 == syn })?.1 {
                return e
            }
        }
        return nil
    }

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
