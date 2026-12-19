import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Command layer · INTERFACE.md §6")
struct CommandLayerTests {

    /// TASK 3.10'S ACCEPTANCE CRITERION, and §1's single invariant: "Nothing
    /// may change state without writing a line into the canonical English
    /// script."
    ///
    /// Instrumented rather than asserted in prose: the journal counts mutations
    /// and script lines independently, so a future direct-mutation path shows
    /// up as a failing test instead of being discovered later.
    @Test("no state change without a script line")
    func invariant() throws {
        var scene = JournalledScene()
        #expect(scene.invariantHolds)

        for utterance in ["show the protein as cartoon",
                          "colour the protein in light grey",
                          "show ATP as sticks with yellow carbons",
                          "hide water",
                          "show sidechains without hydrogens as sticks"] {
            let echo = CommandLayer.compile(utterance)
            #expect(echo.isRunnable, "\(utterance) did not compile")
            _ = try CommandLayer.run(echo, on: &scene)
            #expect(scene.invariantHolds,
                    "invariant broke after \"\(utterance)\"")
        }
        #expect(scene.mutations == 5)
        #expect(scene.scene.script.count == 5)
        // And the script really is the state.
        #expect(scene.scene.styles["the protein"] == "cartoon")
        #expect(scene.scene.colours["the protein"] == "light grey")
        #expect(scene.scene.hidden.contains("the water"))
    }

    /// §6: "the compiled canonical script echoed BEFORE anything runs".
    /// `run` takes only an `Echo`, so there is no path from an utterance
    /// straight to execution — the structural form of LLM.md's rule that the
    /// model authors and never executes.
    @Test("compiling changes nothing; only running does")
    func echoBeforeRun() throws {
        var scene = JournalledScene()
        let echo = CommandLayer.compile("show the protein as cartoon")
        // Compiled, not run.
        #expect(echo.isRunnable)
        #expect(echo.lines == ["show the protein as cartoon"])
        #expect(scene.mutations == 0, "compiling changed the scene")
        #expect(scene.scene.script.isEmpty)

        _ = try CommandLayer.run(echo, on: &scene)
        #expect(scene.mutations == 1)
    }

    /// Canonical English parses with no model at all (GRAMMAR.md §1), and the
    /// echo must say so: a script that names a model it did not need would
    /// claim a provenance it does not have, which §7's whole stamping design
    /// exists to keep honest.
    @Test("canonical input is compiled without a model")
    func tierOneNeedsNoModel() {
        let echo = CommandLayer.compile(
            "show ATP as sticks with yellow carbons",
            translate: { _ in Issue.record("the translator was called"); return nil },
            model: "some_model")
        #expect(echo.isRunnable)
        #expect(echo.authoredWith == nil, "a model was credited for Tier 1")
    }

    @Test("freeform input goes to the translator and is credited to it")
    func tierTwoCreditsTheModel() throws {
        let echo = CommandLayer.compile(
            "make the protein look like a ribbon",
            translate: { _ in "show the protein as cartoon" },
            model: "gawp_qwen3-1.7b_250k_r2")
        #expect(echo.isRunnable)
        #expect(echo.authoredWith == "gawp_qwen3-1.7b_250k_r2")

        var scene = JournalledScene()
        let card = try CommandLayer.run(echo, on: &scene)
        // The provenance chip names the model.
        #expect(card.chips.contains { $0.source == .authored
                                   && $0.detail == "gawp_qwen3-1.7b_250k_r2" })
        #expect(scene.invariantHolds)
    }

    /// A TRANSLATION MUST ITSELF BE CANONICAL. The model does not get to emit
    /// something the parser merely tolerates — if it did, the echo the user
    /// approved would differ from the line stored in the script.
    @Test("a non-canonical translation is refused, not tolerated")
    func translationMustBeCanonical() {
        // Parses, but is not the canonical rendering ("display" → "show").
        let echo = CommandLayer.compile(
            "ribbon please", translate: { _ in "display the protein as cartoon" },
            model: "m")
        #expect(!echo.isRunnable, "a non-canonical translation was accepted")
        #expect(echo.problem != nil)
    }

    /// A question and a refusal are ANSWERS, not errors. §6 of LLM.md: "A
    /// refusal is always better than a confident wrong residue" — so neither
    /// may change the scene, and neither may be presented as a failure.
    @Test("asking and refusing change nothing and are not errors")
    func asksAndRefusalsAreAnswers() throws {
        var scene = JournalledScene()

        let ask = CommandLayer.compile(
            "colour the important bits",
            translate: { _ in "ask: which residues — by conservation?" },
            model: "m")
        #expect(!ask.isRunnable)
        let askCard = try CommandLayer.run(ask, on: &scene)
        if case .question(let q) = askCard.body {
            #expect(q.contains("conservation"))
        } else {
            Issue.record("an ask did not produce a question card")
        }

        let refuse = CommandLayer.compile(
            "fold this protein",
            translate: { _ in "refuse: GAWP does not fold proteins." },
            model: "m")
        let refuseCard = try CommandLayer.run(refuse, on: &scene)
        if case .refusal(let r) = refuseCard.body {
            #expect(r.contains("does not fold"))
        } else {
            Issue.record("a refusal did not produce a refusal card")
        }

        // Neither touched the scene.
        #expect(scene.mutations == 0)
        #expect(scene.scene.script.isEmpty)
        #expect(scene.invariantHolds)
    }

    /// §6: "Results are inspectable cards… never chat prose."
    @Test("a result card carries structured effects, not prose")
    func cardsAreStructured() throws {
        var scene = JournalledScene()
        let echo = CommandLayer.compile("show the protein as cartoon")
        let card = try CommandLayer.run(echo, on: &scene)
        guard case .effects(let effects) = card.body else {
            Issue.record("not an effects card"); return
        }
        #expect(effects.count == 1)
        #expect(effects[0].verb == .show)
        #expect(effects[0].line == "show the protein as cartoon")
    }

    /// §6: "Placeholder prompt changes per workspace; the layer itself never
    /// moves."
    @Test("the placeholder is per workspace and all four differ")
    func placeholders() {
        let all = Workspace.allCases.map { CommandLayer.placeholder(for: $0) }
        #expect(Set(all).count == Workspace.allCases.count,
                "two workspaces share a placeholder")
        #expect(CommandLayer.placeholder(for: .canvas) == "Ask or command…")
        #expect(CommandLayer.placeholder(for: .sheet) == "Filter the set…")
    }

    @Test("an empty utterance is handled, not crashed on")
    func emptyUtterance() throws {
        var scene = JournalledScene()
        for s in ["", "   ", "\t"] {
            let echo = CommandLayer.compile(s)
            #expect(!echo.isRunnable)
            _ = try CommandLayer.run(echo, on: &scene)
        }
        #expect(scene.mutations == 0)
    }

    /// Running an echo that was never runnable is a PROGRAMMING error and must
    /// fail loudly, not quietly do nothing — a silent no-op is how a UI ends up
    /// showing a success card for an action that never happened.
    @Test("running a hand-made unrunnable echo throws")
    func unrunnableThrows() {
        var scene = JournalledScene()
        let fake = CommandLayer.Echo(utterance: "x", lines: [], problem: nil,
                                     authoredWith: nil, notes: [])
        #expect(throws: CommandLayer.RunError.notRunnable) {
            _ = try CommandLayer.run(fake, on: &scene)
        }
    }

    /// The script the scene emits is a real `.gawp` file: stamped per §7 and
    /// re-parseable. If it were not, "the script is the state" would be a
    /// slogan rather than a fact.
    @Test("the scene emits a stamped, re-parseable script")
    func emittedScriptIsReal() throws {
        var scene = JournalledScene()
        for u in ["show the protein as cartoon in light grey, 60% transparent",
                  "show ATP as sticks with yellow carbons",
                  "hide water"] {
            _ = try CommandLayer.run(CommandLayer.compile(u), on: &scene)
        }
        let text = scene.scene.scriptText(authoredWith: "gawp_qwen3-1.7b_250k_r2")
        #expect(text.hasPrefix("# gawp 0.1 · locale en-GB · authored with "))

        let reparsed = try Script.parse(text)
        #expect(reparsed.statements.count == 3)
        #expect(reparsed.stamp?.authoredWith == "gawp_qwen3-1.7b_250k_r2")
        // Byte-identical round trip of the statement lines.
        #expect(reparsed.statements.map { $0.render() } == scene.scene.script)
    }

    /// A script with no model named claims determinism (§7), so a scene built
    /// entirely from canonical input must not credit one.
    @Test("a scene built from canonical input claims no model")
    func tierOneScriptIsUnstamped() throws {
        var scene = JournalledScene()
        _ = try CommandLayer.run(
            CommandLayer.compile("show the protein as cartoon"), on: &scene)
        let text = scene.scene.scriptText()
        let stamp = try #require(try Script.parse(text).stamp)
        #expect(stamp.isDeterministicReplay)
        #expect(!text.contains("authored with"))
    }
}

@Suite("Command layer · parsing is not executability")
struct ResolutionTests {

    /// The finding that made `known:` necessary. `colour the important bits`
    /// PARSES — `colour <name>` is valid grammar for a previously-named
    /// selection and `consumeName` is greedy — so Tier 1 would have claimed it
    /// and the translator would never have seen it. At run time the name
    /// resolves to nothing, and an empty selection is precisely the PyMOL
    /// failure `INTERFACE.md` §0 lists as tell 7: "errors surface as empty
    /// selections, not messages".
    @Test("a vague phrase that happens to parse is not treated as Tier 1")
    func vaguePhraseGoesToTheTranslator() {
        var translatorSaw: String?
        let echo = CommandLayer.compile(
            "colour the important bits",
            translate: { s in
                translatorSaw = s
                return "ask: which residues — by conservation?"
            },
            model: "m")
        #expect(translatorSaw == "colour the important bits",
                "the translator never saw it, so Tier 1 swallowed it")
        #expect(!echo.isRunnable)
        if case .question = echo.problem {} else {
            Issue.record("expected a question, got \(String(describing: echo.problem))")
        }
    }

    /// A name the user HAS defined resolves, and must stay Tier 1 — otherwise
    /// `call that the pocket` followed by `colour the pocket` would need the
    /// model for something the parser handles alone.
    @Test("a name the user defined resolves without the model")
    func definedNameIsTierOne() {
        let echo = CommandLayer.compile(
            "colour the pocket in yellow",
            known: ["the pocket"],
            translate: { _ in Issue.record("translator called"); return nil })
        #expect(echo.isRunnable)
        #expect(echo.authoredWith == nil)
        #expect(echo.lines == ["colour the pocket in yellow"])
    }

    /// Accessions, ligand codes and filenames are referable without having
    /// been declared — they name things outside the session.
    @Test("accessions, ligand codes and paths resolve on sight")
    func externalNamesResolve() {
        for s in ["show 1ubq as cartoon",
                  "show ATP as sticks",
                  "load mutant.cif as the mutant",
                  "load 1ubq"] {
            let echo = CommandLayer.compile(s, translate: { _ in nil })
            #expect(echo.isRunnable, "\(s) was not accepted as Tier 1")
        }
    }

    /// Grammar-defined nouns always resolve: they are not names.
    @Test("grammar nouns need no declaration")
    func nounsAlwaysResolve() {
        for s in ["show the protein as cartoon",
                  "show chain A as cartoon",
                  "select residues within 5 Å of ATP",
                  "hide water",
                  "show sidechains without hydrogens as sticks"] {
            let echo = CommandLayer.compile(s, translate: { _ in nil })
            #expect(echo.isRunnable, "\(s) was not accepted as Tier 1")
        }
    }

    /// With no translator available, an unresolvable name is reported rather
    /// than run. Silently running it is the failure mode; silently dropping it
    /// is the other one.
    /// **A CANONICAL STATEMENT RUNS EVEN WHEN A NAME IN IT IS UNKNOWN, and
    /// the CALLER reports what it resolved to.**
    ///
    /// This asserted the opposite: not runnable, an error card, no mutation.
    /// That behaviour made the app refuse `hide the catalytic triad`, which
    /// `phase123-audit.sh` check 1.4 requires to be APPLIED and reported as
    /// "HID NOTHING" -- a Phase 1-3 acceptance criterion the app violated
    /// for as long as it existed, because the criterion only ever ran
    /// against `gawp-cli`.
    ///
    /// `resolves` is not typo protection in `compile`: it decides whether to
    /// hand the line to the TRANSLATOR, on the reasoning that a line naming
    /// something unknown might be freeform English a model can make sense
    /// of. With no translator there is nothing to hand it to, and refusing
    /// was the wrong half of that choice.
    ///
    /// `CommandLayer` has no structure and cannot say what a phrase resolves
    /// to, so the report belongs to whoever does -- `gawp-cli` has always
    /// printed it, and the app now does too.
    @Test("a canonical statement runs even when a name is unknown")
    func unresolvableWithoutTranslator() throws {
        var scene = JournalledScene()
        let echo = CommandLayer.compile("colour the important bits")
        #expect(echo.isRunnable,
                "a canonical statement was refused for naming something unknown")
        #expect(echo.lines == ["colour the important bits"],
                "lines: \(echo.lines)")
        _ = try CommandLayer.run(echo, on: &scene)
        #expect(scene.mutations == 1,
                "the statement was not applied: \(scene.mutations) mutation(s)")
    }

    /// **The translator is still consulted when there IS one.** Without this
    /// the change above would read as "unknown names are always fine", and
    /// Tier 2 would be silently bypassed.
    @Test("an unknown name still reaches the translator when one exists")
    func unresolvableWithTranslator() throws {
        var asked: String?
        let echo = CommandLayer.compile(
            "colour the important bits",
            translate: { asked = $0; return "colour the protein by chain" })
        #expect(asked == "colour the important bits",
                "the translator was not consulted: \(String(describing: asked))")
        #expect(echo.lines == ["colour the protein by chain"],
                "lines: \(echo.lines)")
    }
}
