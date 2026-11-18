import Testing
import Foundation
import GAWPGrammar
@testable import GAWPCorpus

@Suite("Generator ④ · ambiguity, refusal, multi-turn")
struct AmbiguityTests {

    /// LLM.md §6: "A refusal is always better than a confident wrong residue."
    /// The two output channels must therefore be UNCONFUSABLE — an `.ask` or
    /// `.refuse` target that happened to parse as GAWP would be executable
    /// prose, which is the exact failure the set exists to prevent.
    @Test("the script and prose channels cannot be confused")
    func channelsAreDistinct() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 2000, multiTurn: 800)
        let r = AmbiguityGenerator.report(turns)
        #expect(r.proseThatParses.isEmpty,
                "prose that parses as GAWP: \(r.proseThatParses)")
        #expect(r.answerProblems.isEmpty,
                "answer targets that are not canonical: \(r.answerProblems)")
    }

    /// Every `.answer` target is canonical GAWP, checked against the parser.
    @Test("answer targets are canonical GAWP")
    func answersAreCanonical() throws {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 1500, multiTurn: 600)
        let answers = turns.filter { $0.kind == .answer }
        #expect(!answers.isEmpty)
        for t in answers.prefix(500) {
            let rendered = try #require(try? Canon.parse(t.target).render())
            #expect(rendered == t.target,
                    "\(t.target) canonicalises to \(rendered)")
        }
    }

    /// THE COUNTERWEIGHT, and the reason this test exists at all.
    ///
    /// §6 gates ask-rate ≥90% on the ambiguous set. A model that asks about
    /// EVERYTHING passes that gate and is useless, so the corpus has to contain
    /// plenty of vague-SOUNDING requests that do have determinate answers —
    /// `the interface`, `the pocket` and `buried` all look subjective and are
    /// defined. My first compositional version produced 15,004 asks against
    /// 456 answers, which would have taught exactly the wrong lesson.
    @Test("vague-sounding but determinate requests are answered, not asked")
    func counterweightExists() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 6000, multiTurn: 2000)
        let single = turns.filter { $0.context.isEmpty }
        let asks = single.filter { $0.kind == .ask }.count
        let answers = single.filter { $0.kind == .answer }.count
        #expect(answers > 0)
        // The ask set must not swamp the determinate set.
        #expect(Double(asks) / Double(max(1, answers)) < 4.0,
                "\(asks) asks against only \(answers) determinate answers")
        // And the determinate answers really are determinate.
        for t in single.filter({ $0.kind == .answer }).prefix(200) {
            #expect((try? Canon.parse(t.target).render()) == t.target)
        }
    }

    /// Pronoun resolution is DETERMINISTIC (GRAMMAR.md §5.3: "The parser keeps
    /// a deterministic last-result register. No model needed."), so a
    /// multi-turn target must KEEP the pronoun. A model that expanded `them`
    /// into a residue list would be inventing a binding the register already
    /// owns — and that expansion is precisely where a wrong residue enters.
    @Test("multi-turn targets keep the pronoun rather than expanding it")
    func pronounsSurvive() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 1000, multiTurn: 3000)
        let multi = turns.filter { !$0.context.isEmpty }
        #expect(multi.count > 500, "only \(multi.count) multi-turn examples")
        for t in multi {
            // Each has real context.
            #expect(!t.context[0].isEmpty)
            // The target refers back rather than restating a selection.
            let refersBack = t.target.contains("them") || t.target.contains("that")
                          || t.target.contains("those") || t.target.contains("it")
            #expect(refersBack,
                    "multi-turn target \"\(t.target)\" expanded the pronoun")
            // No target smuggles in a residue number the register should own.
            #expect(!t.target.contains(" residue "),
                    "\(t.target) names a residue the register should resolve")
        }
    }

    /// A dangling pronoun with an EMPTY register is an ask; the same pronoun
    /// after a real statement is an answer. Both must be present, or the model
    /// learns that pronouns mean ask.
    @Test("an empty register asks, a filled one answers")
    func registerBoundary() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 4000, multiTurn: 2000)
        let danglingAsks = turns.filter {
            $0.context.isEmpty && $0.kind == .ask
                && ($0.input.contains("them") || $0.input.contains("those")
                    || $0.input.contains(" it"))
        }
        let resolvedAnswers = turns.filter {
            !$0.context.isEmpty && $0.kind == .answer
        }
        #expect(!danglingAsks.isEmpty, "no dangling-pronoun asks")
        #expect(!resolvedAnswers.isEmpty, "no resolved-pronoun answers")
    }

    /// Refusals name what GAWP does instead. A refusal that leaves the user
    /// stuck is only half an answer.
    @Test("refusals are specific and point somewhere")
    func refusalsAreUseful() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 4000, multiTurn: 500)
        let refusals = turns.filter { $0.kind == .refuse }
        #expect(!refusals.isEmpty)
        for t in refusals {
            // Says what it is, not just "no".
            #expect(t.target.count > 25, "terse refusal: \(t.target)")
            #expect(t.target.contains("GAWP"), "unattributed refusal: \(t.target)")
        }
        // Out-of-scope requests must never be answered with a script.
        for t in refusals.prefix(300) {
            #expect((try? Canon.parse(t.target)) == nil,
                    "a refusal that parses as a script: \(t.target)")
        }
    }

    /// Asks are questions about CRITERIA, not "what do you mean?". A question
    /// that does not tell the user what would unblock them wastes the turn.
    @Test("asks name the criterion that would resolve them")
    func asksAreActionable() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 4000, multiTurn: 500)
        let asks = turns.filter { $0.kind == .ask }
        #expect(!asks.isEmpty)
        for t in asks.prefix(400) {
            let a = t.target
            let actionable = a.contains("?") || a.contains("name ")
                          || a.contains("no ") || a.contains("there is no")
            #expect(actionable, "unactionable ask: \(a)")
            #expect(!a.lowercased().contains("what do you mean"),
                    "lazy ask: \(a)")
        }
    }

    /// THE BUG THIS GUARD EXISTS FOR, and the reason it is checked both ways.
    ///
    /// `answer.scoped.structure` called `pick(hues)` TWICE — once building the
    /// input, once building the target — so the user asked for magenta and the
    /// label said yellow. Both statements were individually well-formed and
    /// the target was perfectly canonical, so every other check passed it. It
    /// reached the evaluation and surfaced as a **6.25% silent wrong-residue
    /// rate** against a gate whose threshold is zero: the model answering
    /// correctly and being marked wrong.
    ///
    /// The other direction is the same error mirrored. Eight `definedTerms`
    /// labels invented a style or colour — `show the protein` was labelled
    /// `show the protein as cartoon`, though `show the protein` is itself
    /// canonical and the spec names no default style — which teaches the model
    /// to invent a choice the user never made.
    @Test("a label that contradicts its input is caught, in both directions")
    func inconsistentLabelsAreCaught() {
        // Planted: the input asks for magenta, the label says yellow.
        let dropped = Turn(input: "colour sidechains of 2rh1 magenta",
                           target: "colour sidechains of 2rh1 in yellow",
                           kind: .answer, id: "planted.drop")
        let r1 = AmbiguityGenerator.report([dropped])
        #expect(!r1.inconsistentPairs.isEmpty,
                "a dropped colour went undetected")

        // Planted: the label invents a style the input never asked for.
        let invented = Turn(input: "show the protein",
                            target: "show the protein as cartoon",
                            kind: .answer, id: "planted.invent")
        let r2 = AmbiguityGenerator.report([invented])
        #expect(!r2.inconsistentPairs.isEmpty,
                "an invented style went undetected")

        // Context LICENSES a token without requiring it: a follow-up that
        // replaces the colour is correct, not inconsistent.
        let followUp = Turn(context: ["colour the protein in teal"],
                            input: "now colour those orange",
                            target: "colour them in orange",
                            kind: .answer, id: "ok.followup")
        #expect(AmbiguityGenerator.report([followUp]).inconsistentPairs.isEmpty,
                "a legitimate colour replacement was flagged")
    }

    /// And the whole generated set is clean.
    @Test("no generated label contradicts its input")
    func generatedLabelsAreConsistent() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 8000, multiTurn: 4000)
        let r = AmbiguityGenerator.report(turns)
        let detail = r.inconsistentPairs.prefix(5).joined(separator: " | ")
        #expect(r.inconsistentPairs.isEmpty,
                "\(r.inconsistentPairs.count) inconsistent: \(detail)")
    }

    @Test("the set reaches the sizes task 3.5 asks for")
    func reachesTargetSize() {
        var g = AmbiguityGenerator()
        let turns = g.generate(ambiguous: 30_000, multiTurn: 20_000)
        let r = AmbiguityGenerator.report(turns)
        #expect(r.multiTurn >= 19_000, "only \(r.multiTurn) multi-turn")
        #expect(turns.count >= 45_000, "only \(turns.count) turns")
        // Variety, not one request repeated.
        #expect(r.distinctRequests > 800,
                "only \(r.distinctRequests) distinct responses")
        #expect(r.answerProblems.isEmpty)
        #expect(r.proseThatParses.isEmpty)
        #expect(r.inconsistentPairs.isEmpty)
    }
}
