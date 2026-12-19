import Testing
import Foundation
@testable import GAWPGrammar

/// **`<noun phrase> and <noun phrase>` — GRAMMAR.md §5, amended 2026-11-23.**
///
/// §14's log carried this as an open item for the author from 2026-11-19:
/// §9's own worked example
///
///     show residue 238 of the mutant and the equivalent residue of wild type
///
/// could not parse, because §5 gives `noun-phrase := [count] entity list?
/// filter*` with **no conjunction of noun phrases**. The `equivalent` filter
/// it needs was built on the same day; the `and` joining two clauses sat
/// outside the grammar by one production. Marc authorised the addition.
///
/// Most of this suite is about what must NOT change. `and` is load-bearing
/// in three other places — a modifier's operands, §5's `list` inside one
/// noun phrase, and §5.2's refusal to join filters — and a conjunction that
/// swallowed any of them would be a wider change than the one asked for.
@Suite("noun phrases joined by and")
struct ConjunctionTests {

    static func canon(_ s: String) -> String? {
        (try? Canon.parse(s))?.render()
    }

    // MARK: what the amendment adds

    /// §9's example, verbatim from the spec.
    @Test("§9's cross-structure example parses")
    func specExample() {
        let line = "show residue 238 of the mutant and the equivalent residue of wild type"
        #expect(Self.canon(line) == line, "canon: \(String(describing: Self.canon(line)))")
    }

    @Test("two plain noun phrases join")
    func plainPair() {
        #expect(Self.canon("show water and the ligand") == "show the water and the ligand",
                "canon: \(String(describing: Self.canon("show water and the ligand")))")
    }

    /// THE OBJECT IS A CONJUNCTION, not a noun phrase that swallowed a word.
    @Test("the parse is a conjunction of two parts")
    func shape() throws {
        let st = try Canon.parse("show water and the ligand")
        let object = try #require(st.object)
        #expect(object.parts.count == 2, "parts: \(object.parts.count)")
        guard case .conjunction = object else {
            Issue.record("the object is \(object), not a conjunction")
            return
        }
    }

    /// `the equivalent <entity> of <structure>` stands alone too, so one
    /// phrase does not mean two things depending on where it sits.
    @Test("the equivalent phrase stands on its own")
    func equivalentAlone() {
        let line = "show the equivalent residue of wild type"
        #expect(Self.canon(line) == line, "canon: \(String(describing: Self.canon(line)))")
    }

    /// Modifiers still attach to the whole statement.
    @Test("a conjunction takes modifiers")
    func withModifiers() {
        let line = "colour the protein and the ligand by element"
        #expect(Self.canon(line) == line, "canon: \(String(describing: Self.canon(line)))")
    }

    // MARK: what must not change

    /// §5's `list` — ONE noun phrase, not two. `chains A and B` is a list of
    /// identifiers inside a single phrase and was legal long before this.
    @Test("a list inside one noun phrase is still a list")
    func listIsNotAConjunction() throws {
        let st = try Canon.parse("show chains A and B as cartoon")
        let object = try #require(st.object)
        #expect(object.parts.count == 1,
                "`chains A and B` became \(object.parts.count) phrases; it is one")
        let np = try #require(object.nounPhrase)
        #expect(np.list == ["A", "B"], "list: \(np.list)")
    }

    /// A MODIFIER'S OPERANDS. `measure … between X and Y` joins two operands
    /// of one modifier, and the object is `the distance`.
    @Test("between X and Y is still a modifier")
    func betweenIsNotAConjunction() throws {
        let line = "measure the distance between residue 10 of chain A and residue 30 of chain A"
        #expect(Self.canon(line) == line, "canon: \(String(describing: Self.canon(line)))")
        let st = try Canon.parse(line)
        let object = try #require(st.object)
        #expect(object.parts.count == 1,
                "the measure object became \(object.parts.count) phrases")
    }

    /// §5.2 — `and` NEVER joins filters, and that is unchanged.
    @Test("and joining two filters is still refused")
    func filterConjunctionRefused() {
        #expect(Self.canon("show residues within 5 angstroms of ATP and buried") == nil,
                "a filter conjunction parsed, which §5.2 forbids")
    }

    /// `or` WAS NOT ADDED. No disjunction of noun phrases was authorised,
    /// and inventing one would be the parser writing grammar.
    @Test("or does not join noun phrases")
    func orNotAdded() {
        #expect(Self.canon("show the protein or the ligand") == nil,
                "`or` joined two noun phrases; only `and` was added")
    }

    /// A DANGLING `and` IS NOT A CONJUNCTION. It must not silently become a
    /// one-part union, which would make a typo look like a figure.
    @Test("a trailing and is refused")
    func danglingAnd() {
        #expect(Self.canon("show the ligand and") == nil,
                "a trailing `and` parsed")
    }

    // MARK: a comma joins too — 2026-12-19

    /// **`select residues named ASP, GLU and HIS` CAME BACK ABOUT A CLAUSE
    /// THE USER HAD NOT TYPED.**
    ///
    /// *Expected a transparency percentage, found "GLU"* — the comma was read
    /// as the start of `show X, 50% transparent`. The `and` spelling worked
    /// all along, and NOTHING distributes a head: a bare residue code is
    /// itself a noun phrase (`select GLU` is `select residues named GLU`), so
    /// the conjunction was only ever joining phrases parsed on their own. The
    /// comma needed to join them too.
    @Test("a comma joins noun phrases", arguments: [
        "select residues named ASP, GLU and HIS",
        "select residues named ASP, GLU, HIS",
    ])
    func commaJoins(_ said: String) {
        #expect(Self.canon(said)
                    == "select residues named ASP and residues named GLU "
                     + "and residues named HIS",
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// Three parts, not two — a comma list that silently dropped its middle
    /// would be R2's plausible wrong answer, and the count is the only thing
    /// that can see it.
    @Test("every part of a comma list is in the parse")
    func commaKeepsEveryPart() throws {
        let st = try Canon.parse("select residues named ASP, GLU and HIS")
        let parts = try #require(st.object).parts
        #expect(parts.count == 3, "a three-part list parsed as \(parts.count)")
    }

    /// **THE TRANSPARENCY CLAUSE IS WHAT THE RESTORE PROTECTS.** `show the
    /// ligand, 50% transparent` is canonical GAWP and its comma is not a
    /// conjunction; a separator whose follower is not a noun phrase must put
    /// the parser back and leave the clause to the statement.
    @Test("a comma before a transparency is not a conjunction", arguments: [
        "show the ligand, 50% transparent",
        "show the surface, 50% transparent",
        "show the protein as cartoon, 30% transparent",
    ])
    func commaBeforeTransparency(_ said: String) {
        #expect(Self.canon(said) == said,
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// And the comma lists that were already inside ONE noun phrase keep
    /// their own meaning — a chain list is a union written with commas, and
    /// reading it as a conjunction of phrases would change what it says.
    @Test("a list inside one noun phrase is untouched by this", arguments: [
        ("select chains A, B", "select chains A or B"),
        ("select chain A, B and C", "select chain A, B and C"),
        ("select residues 10, 20 and 30", "select residues 10, 20 and 30"),
    ])
    func listsInsideAPhrase(_ said: String, _ want: String) {
        #expect(Self.canon(said) == want,
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// The canonical form must re-parse to itself, which is §1's whole
    /// claim: the script IS the state.
    @Test("a comma list round-trips through its canonical form")
    func commaRoundTrips() throws {
        let once = try #require(Self.canon("select residues named ASP, GLU and HIS"))
        let twice = try #require(Self.canon(once))
        #expect(once == twice, "`\(once)` became `\(twice)`")
    }

    // MARK: `with A and B` — 2026-12-19

    /// **`with outlines AND labels`, WHICH NO SPELLING REACHED.**
    ///
    /// `show the protein with outlines with labels` is the canonical form and
    /// has always parsed — repeating the preposition is how GAWP writes two
    /// decorations. Nobody types it that way. `with outlines and labels`
    /// answered *Expected end of statement, found "and"*, and so did `label
    /// residues by name and number`, one of the corpus's 323 lines.
    ///
    /// Each item becomes its own `withDecoration`, so the canonical form is
    /// the repeated-`with` spelling that already worked and already
    /// round-tripped. Nothing downstream learns a new shape.
    @Test("with takes a list", arguments: [
        ("show the protein with outlines and labels",
         "show the protein with outlines with labels"),
        ("show the protein with shadows and outlines",
         "show the protein with shadows with outlines"),
        ("show the protein with outlines, labels",
         "show the protein with outlines with labels"),
        ("label residues by name and number",
         "label residues with name with number"),
    ])
    func withTakesAList(_ said: String, _ want: String) {
        #expect(Self.canon(said) == want,
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// **THE SEPARATOR'S FOLLOWER MUST BE A WORD**, because `show the ligand,
    /// 50% transparent` is a comma before a TRANSPARENCY and not a second
    /// decoration. The number after it is what tells the two apart; without
    /// that test the clause eats the transparency and refuses the sentence.
    @Test("a comma before a transparency is still not a decoration list",
          arguments: [
        "show the ligand, 50% transparent",
        "show the surface, 50% transparent",
        "show the protein as cartoon, 30% transparent",
    ])
    func transparencyNotADecoration(_ said: String) {
        #expect(Self.canon(said) == said,
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// And the other `and`s in the language are untouched: `between` reads
    /// its own, and a noun-phrase conjunction is a different clause entirely.
    @Test("the other ands still mean what they meant", arguments: [
        ("measure the distance between residue 45 and residue 184",
         "measure the distance between residue 45 and residue 184"),
        ("select the ligand and the protein", "select the ligand and the protein"),
        ("show atoms with their names", "show atoms with their names"),
    ])
    func otherAndsSurvive(_ said: String, _ want: String) {
        #expect(Self.canon(said) == want,
                "`\(said)` → `\(Self.canon(said) ?? "refused")`")
    }

    /// **WHAT `label … by name and number` ACTUALLY DRAWS**, recorded
    /// because I briefly read it as a defect. `ViewportLabels.label` renders
    /// a FIXED format — `COMPID NUM/CHAIN`, as in `ARG 45/A` — under the R2
    /// ruling that dropping the chain would be a confident wrong answer on a
    /// structure where chains A, E and I each have a residue 45. The label
    /// already carries the name AND the number, so this sentence asks for
    /// exactly what the figure draws.
    ///
    /// Measured: on 1ATP, labels change 2,235 pixels against no label, and
    /// `by name` differs from `by number` by **1 pixel** — two identical
    /// labels, which is the right answer for a fixed format and not a
    /// property being dropped.
    @Test("the property list is a request the fixed label format satisfies")
    func labelFormatIsFixed() throws {
        let st = try #require(try? Canon.parse("label residues by name and number"))
        let props = st.modifiers.filter { $0.kind == .withDecoration }
        #expect(props.count == 2,
                "two properties were asked for, parsed \(props.count)")
    }
}
