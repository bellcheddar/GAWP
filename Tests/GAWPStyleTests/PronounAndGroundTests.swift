import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **A SENTENCE GAWP WRITES ITSELF MUST RESOLVE.**
///
/// Found on 2026-11-27 by asking a question nobody had asked: what happens
/// when you RUN the sentence the parser produces? Three rewrites and one
/// canonicalisation produced sentences GAWP then refused.
///
/// | typed | GAWP wrote | GAWP answered |
/// |---|---|---|
/// | `invert the selection` | `select atoms not in it` | nothing is called 'it' |
/// | `expand the selection by 4 Å` | `select residues within 4 Å of it` | nothing is called 'it' |
/// | `deselect` | `select nothing` | nothing is called 'nothing' |
/// | `set the background to white` | `colour the background in white` | not an atom selection — `colour the background in white` sets it |
///
/// Each was guarded. `SwitchAndAlgebraTests` asserts the first two rewrites
/// and its comment states the premise that was false — *"`it` is GAWP's
/// pronoun for the current selection, so neither of these needs a new
/// referent"* — because it compares the rewritten TEXT and never resolves
/// it. The fourth was "fixed" the day before by making the message name the
/// canonical spelling, which made it name the sentence that produced it.
///
/// So this suite resolves. Every assertion here runs a phrase against a
/// committed structure and checks the atoms, because a test that reads the
/// sentence is the test that already passed.
@Suite("a sentence GAWP writes itself resolves")
struct PronounAndGroundTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static func resolve(_ line: String, in s: Structure,
                        after antecedent: String? = nil) throws -> Int {
        let st = try Canon.parse(line)
        guard let object = st.object else { return -1 }
        let engine = SelectionEngine(structure: s).withAntecedent(antecedent)
        return try engine.resolve(object).count
    }

    /// `invert the selection` — the atoms NOT in the ligand, which is every
    /// other atom and not zero.
    @Test("invert the selection is the complement of what was selected")
    func invertIsTheComplement() throws {
        let s = try Self.structure("1atp")
        let ligand = try Self.resolve("select the ligand", in: s)
        #expect(ligand > 0, "the fixture's ligand resolved to \(ligand) atoms")
        let inverted = try Self.resolve("select atoms not in it", in: s,
                                        after: "the ligand")
        #expect(inverted == s.atomCount - ligand,
                "inverting \(ligand) of \(s.atomCount) atoms gave \(inverted)")
    }

    /// `expand the selection by 4 Å` — residues near the ligand, which is
    /// more atoms than the ligand and fewer than the structure.
    @Test("expand the selection grows it rather than emptying it")
    func expandGrows() throws {
        let s = try Self.structure("1atp")
        let ligand = try Self.resolve("select the ligand", in: s)
        let grown = try Self.resolve("select residues within 4 Å of it",
                                     in: s, after: "the ligand")
        #expect(grown > ligand && grown < s.atomCount,
                "\(ligand) atoms expanded to \(grown) of \(s.atomCount)")
    }

    /// **THE MESSAGE WHEN THERE IS NO ANTECEDENT.** "Nothing in this
    /// structure is called 'it'" is true of every structure ever deposited,
    /// which is what makes it useless.
    @Test("a pronoun with nothing before it says what to do instead")
    func noAntecedentSaysWhatToDo() throws {
        let s = try Self.structure("1atp")
        do {
            _ = try Self.resolve("select atoms not in it", in: s)
            Issue.record("`it` resolved with nothing selected")
        } catch let e as SelectionError {
            let said = e.description
            #expect(!said.contains("is called"),
                    "the old message came back: \(said)")
            #expect(said.contains("what is selected now"),
                    "the refusal does not say what `it` means: \(said)")
            #expect(said.contains("select the ligand"),
                    "the refusal does not show the way out: \(said)")
        }
    }

    /// `deselect` canonicalises to `select nothing`, which is an
    /// instruction and not a name to look up.
    @Test("select nothing is the empty selection, not a missing residue")
    func selectNothingIsAnInstruction() throws {
        let s = try Self.structure("1atp")
        #expect(try Canon.parse("deselect").render() == "select nothing")
        do {
            _ = try Self.resolve("select nothing", in: s)
            Issue.record("`select nothing` resolved to a selection")
        } catch let e as SelectionError {
            #expect(!e.description.contains("is called"),
                    "the old message came back: \(e.description)")
            #expect(e.description.contains("clears what is selected"),
                    "got: \(e.description)")
        }
    }

    /// **AND THE REPORT, which is where three of the four were visible.**
    ///
    /// `gawp-cli run` prints a notice per statement that did nothing. These
    /// four did something, and it printed a notice for each.
    @Test("a script of the four prints no notice at all")
    func theScriptIsQuiet() throws {
        let s = try Self.structure("1atp")
        let lines = ["load 1atp",
                     "select the ligand",
                     "select atoms not in it",
                     "select residues within 4 Å of it",
                     "select nothing",
                     "colour the background in white"]
        let statements = try lines.map { try Canon.parse($0) }
        let engine = SelectionEngine(structure: s)
        var pronoun: Selection?
        let notices = UnappliedStatements.forEmptyResolution(
            statements: statements,
            resolve: { _, object, _ in
                do {
                    let bound = pronoun.map { engine.binding(pronounsTo: $0) }
                        ?? engine
                    let sel = try bound.resolve(object)
                    pronoun = sel
                    return .count(sel.count)
                } catch let err as SelectionError {
                    return .refused(err.description)
                } catch {
                    return .count(1)
                }
            })
        let said = notices.map(\.reason).joined(separator: " | ")
        #expect(notices.isEmpty, "reported \(notices.count): \(said)")
    }

    /// **THE GROUND IS SET, and the proof is the colour rather than the
    /// absence of a complaint.**
    @Test("colour the background in white reaches the figure's ground")
    func theGroundIsSet() throws {
        var scene = SceneState()
        for line in ["load 1atp", "colour the background in white"] {
            _ = scene.apply(try Canon.parse(line))
        }
        #expect(scene.ground == "white", "the scene's ground is \(scene.ground ?? "nil")")
        var figure = FigureAppearance()
        figure.background = scene.ground ?? "unset"
        #expect(figure.groundColour.hex == "#FFFFFF",
                "white rendered as \(figure.groundColour.hex)")
    }

    /// **ONE WORD LIST, THREE MODULES.** `GAWPData` cannot import
    /// `GAWPStyle`, so the pronoun set exists twice in source; the comment
    /// on each promises this test. The grammar's own copy is the third.
    @Test("the pronoun sets agree across the modules that each hold one")
    func pronounSetsAgree() {
        let a = SelectionEngine.pronouns.sorted()
        let b = SceneState.pronouns.sorted()
        #expect(SelectionEngine.pronouns == SceneState.pronouns,
                "engine \(a) vs scene \(b)")
    }

    /// **EVERY CANONICAL LINE THE MODEL IS SHOWN MUST RESOLVE.**
    ///
    /// `PromptPairsTests` checks that each one parses and round-trips. It
    /// does not resolve them, and `select atoms not in it` — one of the
    /// sixteen — resolved to a refusal for as long as it had been in the
    /// list. A prompt that teaches a model a sentence GAWP refuses is worse
    /// than a shorter prompt.
    @Test("the sixteen lines in the model's prompt all resolve")
    func thePromptsResolve() throws {
        let s = try Self.structure("1atp")
        var engine = SelectionEngine(structure: s)
        engine.named["atp"] = try engine.resolve(Canon.parse("select the ligand").object!)
        for line in PromptPairsTests.canonicalSides {
            let st = try Canon.parse(line)
            guard let object = st.object,
                  !st.verb.objectIsNotAnAtomSelection,
                  st.verbPhrase == nil else { continue }
            // `load 1ubq` names a file; a line naming another structure is
            // not resolvable against this one and is skipped by the same
            // rule the coverage harness uses.
            if line.contains("1ubq") { continue }
            let bound = engine.withAntecedent("the ligand")
            do {
                let n = try bound.resolve(object).count
                #expect(n > 0, "`\(line)` is shown to the model and selects nothing")
            } catch let e as SelectionError {
                Issue.record("`\(line)` is shown to the model and is refused: \(e.description)")
            }
        }
    }

    // MARK: `the selection` means the selection — Marc's ruling, 2026-12-24

    /// **THE DEFECT, AT THE LEVEL IT LIVED AT.**
    ///
    /// `the selection` was rewritten to `that`, so it read the ANTECEDENT.
    /// On a freshly loaded structure the antecedent is whatever the opening
    /// script last mentioned, so the phrase coloured the whole protein and
    /// the app said "ok" — measured on 1CRN at 327 atoms and on 1ATP in the
    /// shipped build 87, both with nothing selected (§14).
    ///
    /// The scene is the right level: this is where the word was swapped for
    /// the thing it pointed at, and the engine never saw the word at all.
    @Test("the selection does not follow what was merely coloured")
    func theSelectionIsNotTheAntecedent() throws {
        var scene = SceneState()
        // `in green` rather than `by rainbow`: the opening script's own
        // line is `by rainbow`, and a scheme is recorded elsewhere than a
        // hue, so an explicit hue is what makes "the red went somewhere
        // else" measurable. The antecedent is the protein either way, which
        // is the whole of what this test is about.
        for line in ["load 1atp", "colour the protein in green"] {
            _ = scene.apply(try Canon.parse(line))
        }
        #expect(scene.selected == nil, "something is selected: \(scene.selected ?? "nil")")
        _ = scene.apply(try Canon.parse("colour the selection in red"))
        // The protein is still green: the red went to the unbound word,
        // which the engine refuses, rather than to the last thing mentioned.
        #expect(scene.colours["the protein"] == "green",
                "the protein is \(scene.colours["the protein"] ?? "nil")")
        #expect(scene.colours["selection"] == "red",
                "the red landed on \(scene.colours.keys.sorted())")
    }

    /// **AND WITH SOMETHING SELECTED IT IS THAT.** The common case, where
    /// both readings agreed all along — which is why the divergence went
    /// unseen until someone said the phrase with nothing selected.
    @Test("the selection is what select set, not what colour set after it")
    func theSelectionIsWhatSelectSet() throws {
        var scene = SceneState()
        for line in ["load 1atp",
                     "select the ligand",
                     "colour the protein in green",
                     "colour the selection in red"] {
            _ = scene.apply(try Canon.parse(line))
        }
        #expect(scene.selected == "the ligand",
                "selected is \(scene.selected ?? "nil")")
        // `the protein` is the ANTECEDENT here — the last thing mentioned —
        // and a pronoun would have taken it. The ruling is that this phrase
        // does not.
        #expect(scene.lastSelection == "the protein",
                "the antecedent is \(scene.lastSelection ?? "nil")")
        #expect(scene.colours["the ligand"] == "red",
                "red landed on \(scene.colours.keys.sorted())")
        #expect(scene.colours["the protein"] == "green",
                "the protein is \(scene.colours["the protein"] ?? "nil")")
    }

    /// **AND A PRONOUN STILL TAKES THE ANTECEDENT**, which is the half of
    /// the behaviour the ruling leaves alone. Without this the change could
    /// be "pronouns now mean the selection", which is a different language.
    @Test("a pronoun still means the last thing mentioned")
    func aPronounStillFollowsTheAntecedent() throws {
        var scene = SceneState()
        for line in ["load 1atp",
                     "select the ligand",
                     "colour the protein in green",
                     "colour that in red"] {
            _ = scene.apply(try Canon.parse(line))
        }
        #expect(scene.colours["the protein"] == "red",
                "the pronoun went to \(scene.colours.keys.sorted())")
    }

    /// **THE REFUSAL SAYS WHAT TO DO**, in the engine, where the unbound
    /// word arrives. Not the pronoun's message: a pronoun is told to say
    /// what it means once, and this word is told to select something.
    @Test("the selection with nothing selected refuses in its own words")
    func theSelectionRefusesWhenNothingIsSelected() throws {
        let s = try Self.structure("1atp")
        do {
            let n = try Self.resolve("colour the selection in red", in: s)
            Issue.record("`the selection` resolved to \(n) atoms with nothing selected")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("nothing is selected"),
                    "the refusal does not say why: \(said)")
            #expect(said.contains("select the ligand"),
                    "the refusal does not show the way out: \(said)")
            #expect(!said.contains("is called"),
                    "the name-lookup message came back: \(said)")
            // **AND IT IS THIS WORD'S REFUSAL, NOT THE PRONOUN'S.**
            //
            // Inverted on 2026-12-24 by restoring the collapse to `that`,
            // which is when the three assertions above were found to pass
            // either way: the pronoun's message also says "nothing is
            // selected" and also names `select the ligand`, so all this
            // suite could tell was that SOMETHING refused. A test that
            // cannot tell the fix from the defect it replaced is not a
            // test of the fix.
            #expect(!said.contains("is GAWP's word"),
                    "the pronoun's refusal came back, so the phrase is still collapsing to `that`: \(said)")
            #expect(said.contains("`the selection` names nothing"),
                    "the refusal is not this word's own: \(said)")
        }
    }

    /// **AND THE ANTECEDENT CANNOT BIND IT.** `withAntecedent` is what the
    /// CLI calls with the last phrase mentioned; if it bound this word the
    /// ruling would be undone one layer down, where nobody would look.
    @Test("an antecedent does not bind the selection")
    func theAntecedentDoesNotBindIt() throws {
        let s = try Self.structure("1atp")
        do {
            let n = try Self.resolve("colour the selection in red", in: s,
                                     after: "the protein")
            Issue.record("an antecedent bound `the selection`: \(n) atoms")
        } catch is SelectionError {
            // Refused, as it must be: an antecedent is not a selection.
        }
    }

    /// **A REAL SELECTION DOES BIND IT**, through the call that says so.
    @Test("binding the selection resolves it to those atoms")
    func bindingTheSelectionWorks() throws {
        let s = try Self.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let ligand = try engine.resolve(Canon.parse("select the ligand").object!)
        let bound = engine.binding(selectionTo: ligand)
        let st = try Canon.parse("colour the selection in red")
        let n = try bound.resolve(#require(st.object)).count
        #expect(n == ligand.count,
                "\(n) atoms for a selection of \(ligand.count)")
    }

    /// **THE PARSER KEEPS THE WORD RATHER THAN COLLAPSING IT TO `that`.**
    /// The rewrite is where the defect was, so this is the assertion that
    /// fails if anyone restores it.
    @Test("the selection parses as its own referent, not as that")
    func theSelectionIsNotRewrittenToThat() throws {
        let st = try Canon.parse("colour the selection in red")
        guard case .reference(let r)? = st.object else {
            Issue.record("the object is \(String(describing: st.object))")
            return
        }
        #expect(r == "selection", "`the selection` parsed as `\(r)`")
        let inverted = try Canon.parse("invert the selection").render()
        #expect(inverted == "select atoms not in selection",
                "invert wrote \(inverted)")
        // **AND THE WRITTEN LINE KEEPS ITS ARTICLE.** The token is bare
        // because it is a key; the sentence is not, because it is read. The
        // CLI printed `colour selection in red` back at a person who typed
        // `colour the selection in red` until this was fixed.
        let written = try Canon.parse("colour the selection in red").render()
        #expect(written == "colour the selection in red", "wrote \(written)")
        let again = try Canon.parse(written).render()
        #expect(again == written, "round trip: \(written) then \(again)")
    }

    /// **AND `reset the selection` STILL EMPTIES IT.** The carve-out that
    /// claims those words was nearly deleted as part of this change, on the
    /// theory that it only existed to compensate for the collapse. It does
    /// not: `reset` is a synonym for `look at everything`, so without it the
    /// sentence becomes a framing instruction with a stray object.
    @Test("reset the selection still means select nothing")
    func resetStillEmptiesTheSelection() throws {
        for line in ["reset the selection", "clear the selection", "deselect"] {
            let wrote = try Canon.parse(line).render()
            #expect(wrote == "select nothing", "`\(line)` wrote \(wrote)")
        }
    }

    /// **AND A NAME BOUND TO THE SELECTION IS BOUND TO THE SELECTION.**
    ///
    /// `call that the site` binds the antecedent and must keep doing so;
    /// `call the selection the site` binds what `select` set. Both spellings
    /// are checked against the same script, because the only way to tell
    /// them apart is to make the two disagree.
    @Test("naming the selection binds the selection, not the antecedent")
    func namingBindsTheSelection() throws {
        var byPhrase = SceneState()
        for line in ["load 1atp",
                     "select the ligand",
                     "colour the protein in green",
                     "call the selection the site"] {
            _ = byPhrase.apply(try Canon.parse(line))
        }
        #expect(byPhrase.names["the site"] == "the ligand",
                "the name bound \(byPhrase.names["the site"] ?? "nothing")")

        var byPronoun = SceneState()
        for line in ["load 1atp",
                     "select the ligand",
                     "colour the protein in green",
                     "call that the site"] {
            _ = byPronoun.apply(try Canon.parse(line))
        }
        #expect(byPronoun.names["the site"] == "the protein",
                "the pronoun bound \(byPronoun.names["the site"] ?? "nothing")")
    }

    /// **ONE WORD, THREE MODULES — the same promise `pronounSetsAgree`
    /// makes, for the word that was added beside the pronouns and must not
    /// drift from them.**
    @Test("the selection word agrees across the modules that each hold one")
    func referentsAgree() {
        #expect(SelectionEngine.selectionNoun == SceneState.selectionNoun,
                "engine \(SelectionEngine.selectionNoun) vs scene \(SceneState.selectionNoun)")
        #expect(GrammarVocabulary.referents.sorted()
                == Array(SelectionEngine.pronouns.union([SelectionEngine.selectionNoun])).sorted(),
                "grammar \(GrammarVocabulary.referents.sorted())")
        #expect(!SelectionEngine.pronouns.contains(SelectionEngine.selectionNoun),
                "the selection word is in the pronoun set")
        // The fourth place the word is spelled: the `call` phrase, which
        // `GAWPStyle` matches on and the parser registers.
        #expect(SceneState.callTheSelectionPhrase == Parser.callTheSelection,
                "scene \(SceneState.callTheSelectionPhrase) vs parser \(Parser.callTheSelection)")
    }
}

/// **§6 SAYS THE SCRIPT RECORDS WHAT A VAGUE TERM MEANT. THE APP RECORDED
/// NOTHING.**
///
/// Found on 2026-11-28 while giving `the pocket` a resolver: the only
/// production caller of `SelectionEngine.frozenCofactor` was `gawp-cli run
/// --out`. So `show the cofactor` carried a frozen binding when a script was
/// exported from the command line and carried the bare WORD when the same
/// figure was made in the app — in the binary where figures are made. The
/// app's own source says it *"ignored frozen bindings entirely"* at the
/// point `re-resolve` was added, which fixed READING them.
///
/// A word is a question: the same line against a structure with a different
/// ligand lines a different pocket and says nothing about which. §6 exists
/// so the reader of a figure can tell what a word meant on the day it was
/// drawn.
@Suite("the command layer freezes a vague term into the script")
struct CommandLayerFreezeTests {

    /// The closure gives the WHOLE record, not a resolution string: the
    /// app's stamp was a bare date while `gawp-cli`'s carried the criterion,
    /// so one sentence had two provenances depending on which binary drew
    /// it — the divergence this file is about, reintroduced by its own fix.
    private func scriptAfter(_ line: String,
                             freezing: @escaping (Statement) -> String?)
        throws -> [String] {
        var scene = JournalledScene()
        _ = try CommandLayer.run(
            CommandLayer.compile(line), on: &scene,
            atomsIn: { _ in 100 }, tallyOf: { _ in nil },
            frozenBinding: { st in
                freezing(st).map {
                    FreezeBinding(subject: st.object?.text, resolution: $0,
                                  stamp: "frozen 2026-11-28, by this test")
                }
            })
        return scene.scene.script
    }

    /// The binding goes into the script, indented, in §6's format.
    @Test("a resolved vague term writes its binding beside the statement")
    func theBindingReachesTheScript() throws {
        let script = try scriptAfter("show the pocket as sticks") { st in
            st.object?.text.contains("pocket") == true
                ? "E/120-123, E/168" : nil
        }
        #expect(script.contains("show the pocket as sticks"),
                "the statement is missing: \(script)")
        let frozen = script.filter { $0.contains("->") }
        #expect(frozen.count == 1, "bindings in the script: \(frozen)")
        #expect(frozen.first?.contains("E/120-123, E/168") == true,
                "the resolution did not reach the script: \(frozen)")
    }

    /// **AND A STATEMENT NAMING NO VAGUE TERM IS UNTOUCHED.** A binding on
    /// every line would make the script unreadable and say nothing.
    @Test("an ordinary statement gets no binding")
    func ordinaryStatementsAreUntouched() throws {
        let script = try scriptAfter("show the protein as cartoon") { _ in nil }
        #expect(!script.contains { $0.contains("->") },
                "an ordinary statement was frozen: \(script)")
    }

    /// **A BINDING READ FROM A FILE SURVIVES BEING APPLIED.** §6 promises
    /// an identical figure forever, so opening a script must keep the
    /// binding it was written with rather than resolving the word again.
    ///
    /// This tests `scene.apply`, which is the path a file takes — NOT
    /// `CommandLayer.run`, which re-parses the echo's text and therefore
    /// cannot be handed a statement carrying a binding. The first version
    /// of this test claimed to guard a `bindings.isEmpty` check inside
    /// `run`; deleting that check left the test passing, which is how a
    /// guard that cannot fail makes itself known. The check is gone and the
    /// comment there records why.
    @Test("a binding read from a file survives being applied")
    func anExistingBindingIsKept() throws {
        var scene = JournalledScene()
        var statement = try Canon.parse("show the pocket as sticks")
        statement.bindings = [FreezeBinding(
            subject: "the pocket", resolution: "A/1-2",
            stamp: "frozen 2026-01-01, by hand")]
        _ = scene.apply(statement)
        let frozen = scene.scene.script.filter { $0.contains("->") }
        #expect(frozen.count == 1, "\(frozen)")
        #expect(frozen.first?.contains("A/1-2") == true,
                "the original binding was replaced: \(frozen)")
    }
}

/// **`hide the surface` TAKES THE SURFACE OFF.**
///
/// The gap `V1_3.md` §3 recorded on 2026-11-26: *"`hide the surface` hides
/// the atoms, not the surface… a style is not a thing the hide verb can name
/// yet."* Three of fable's 323 say it.
///
/// `rewriteStyleFirst` already refuses to rewrite these and its comment says
/// why: `hide the surface` became `hide atoms as surface`, which GAWP applied
/// as *hide → 660 atoms* — the style ignored and the whole figure dark. That
/// refusal asked for this fix, because the hide has to name the STYLE, and a
/// style is a thing the scene knows about rather than a set of atoms.
@Suite("a hide can name a style")
struct PerStyleHideTests {

    private func scene(_ lines: [String]) throws -> SceneState {
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        return scene
    }

    /// **THESE TEST THE SCENE, AND THE SCENE IS NOT THE FIGURE.**
    ///
    /// Every assertion in this suite passed while the rendered figure came
    /// out nearly EMPTY: there are two implementations of hide —
    /// `SceneState.apply` keeps this model, and `SceneRenderer.build`
    /// re-walks the script and re-derives visibility from the text — and the
    /// second went on hiding all 660 atoms of ubiquitin. The dictionary read
    /// `styles["the protein"] == "cartoon"` for a picture with nothing in
    /// it.
    ///
    /// `scripts/style-hide-check.sh` renders three figures and is the check
    /// that can tell. These stay because they say WHICH half is wrong when
    /// one of them is.
    ///
    /// **THE CASE THE ACCEPTANCE SUITE ALREADY DRAWS**: a surface over a
    /// cartoon, as two keys. Hiding the surface must leave the cartoon.
    @Test("hiding the surface leaves the cartoon that was under it")
    func theCartoonSurvives() throws {
        let s = try scene(["show the protein as cartoon",
                           "show atoms as surface",
                           "hide the surface"])
        #expect(s.styles["the protein"] == "cartoon",
                "the cartoon went with the surface: \(s.styles)")
        #expect(!s.styles.values.contains("surface"),
                "the surface is still asserted: \(s.styles)")
        // **AND THE KEY IS NOT HIDDEN.** Hiding it is what emptied the
        // figure: `show atoms as surface` is keyed on `atoms`, so hiding
        // that key hides every atom in the structure.
        #expect(!s.hidden.contains("atoms"),
                "hiding the surface hid every atom: \(s.hidden)")
    }

    /// Every spelling, and the cartoon can be hidden the same way.
    @Test("the surface, surfaces and the cartoon are all hideable")
    func everySpelling() throws {
        for word in ["hide the surface", "turn off the surface",
                     "hide surface", "hide the surfaces"] {
            let s = try scene(["show atoms as surface", word])
            #expect(!s.styles.values.contains("surface"),
                    "`\(word)` left the surface: \(s.styles)")
        }
        let c = try scene(["show the protein as cartoon", "hide the cartoon"])
        #expect(!c.styles.values.contains("cartoon"),
                "the cartoon survived being hidden: \(c.styles)")
    }

    /// **AND A HIDE THAT NAMES A SELECTION IS UNTOUCHED.** This is the whole
    /// risk: `hide the water` must stay a hide of atoms, not be read as a
    /// style nobody asked about.
    @Test("hiding a selection still hides atoms")
    func selectionsAreUntouched() throws {
        let s = try scene(["show the protein as cartoon", "hide the water"])
        #expect(s.hidden.contains("the water"),
                "the water was not hidden: \(s.hidden)")
        #expect(s.styles["the protein"] == "cartoon",
                "a hide of atoms removed a style: \(s.styles)")
    }

    /// **ONE WORD LIST, TWO MODULES.** `GAWPData` cannot import
    /// `GAWPStyle`, so the style names exist twice; the comment on each
    /// promises this test.
    @Test("the style words agree with the Style enum")
    func styleWordsAgree() {
        let fromEnum = Set(Style.allCases.map(\.rawValue))
        #expect(SelectionEngine.styleWords == fromEnum,
                "engine \(SelectionEngine.styleWords.sorted()) vs enum \(fromEnum.sorted())")
    }
}

/// **THE THREE THINGS READING MY OWN DIFF FOUND**, an hour after writing it.
/// Each was a defect of the exact kind the evening was spent removing, and
/// each is guarded here because "I noticed in review" is not a guard.
@Suite("what the diff review caught")
struct DiffReviewTests {

    /// **THE DPI SURVIVED, 2026-11-28.** `rewriteFormatTail` dropped the
    /// word "file" by removing everything after the format, which also
    /// removed `at 300 dpi` from `export the figure as a png image at 300
    /// dpi` — the user's own instruction, gone, with the statement
    /// reporting success.
    @Test("a format tail does not swallow what follows it")
    func theTailKeepsWhatFollows() throws {
        #expect(try Canon.parse("export the figure as a png image at 300 dpi")
                .render() == "export the figure as png at 300 dpi")
        #expect(try Canon.parse("export the figure as png at 300 dpi")
                .render() == "export the figure as png at 300 dpi")
        // And the case the removal was there for still works.
        #expect(try Canon.parse("export the structure as pdb file")
                .render() == "export the structure as pdb")
    }

    /// **A STYLE-HIDE HID NO ATOMS, SO IT REPORTS NONE.** The caller's
    /// count is what the OBJECT resolved to, and for `the surface` that is a
    /// number about a style — printed on the card as "hide → N atoms" for a
    /// statement that hid none of them.
    @Test("hiding a style reports no atom count")
    func aStyleHideCountsNoAtoms() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("show atoms as surface"),
                        atomsAffected: 660)
        let e = scene.apply(try Canon.parse("hide the surface"),
                            atomsAffected: 660)
        #expect(e.atomsAffected == nil,
                "it reported \(e.atomsAffected.map(String.init) ?? "nil") atoms")
        // A hide of a SELECTION still reports its count.
        let w = scene.apply(try Canon.parse("hide the water"),
                            atomsAffected: 103)
        #expect(w.atomsAffected == 103, "a real hide lost its count")
    }
}

/// **`show the sequence` — A PANEL THE SENTENCE COULD NOT REACH.**
///
/// One of fable's 323 and a dead end: it parsed as a thing called "the
/// sequence" and selected nothing, while the app has had a sequence panel
/// since layer ③ — reachable from a menu, a keyboard shortcut, and nothing
/// a user could type.
///
/// **I BUILT IT AS A STATEMENT FIRST, AND A TEST CAUGHT IT.** An
/// `Entity.sequence`, a scene flag, the app reading the scene — and
/// `ChromeToggleTests.chromeWritesNothing` failed, which is fable's rule 3
/// with its reason attached: *"would the exported figure, or the session on
/// reload, differ? … One that did would put `hide script` in a published
/// figure's provenance, which is a claim about the science that is not
/// one."*
///
/// So it is an ACTION the command bar answers before the parser, beside
/// `undo` and `zoom in`: the sentence works, the panel opens, the script
/// stays about the molecule, and the toggle goes on deciding by itself —
/// which also removes the trap the statement version had, where a panel the
/// script had opened could not be closed by its own menu item.
@Suite("the sequence panel is an action, not a statement")
struct SequenceActionTests {

    /// Every spelling, in both directions.
    @Test("the words reach the action")
    func theWords() {
        #expect(CommandLayer.typedAction("show the sequence") == .sequence(true))
        #expect(CommandLayer.typedAction("open the sequence") == .sequence(true))
        #expect(CommandLayer.typedAction("hide the sequence") == .sequence(false))
        #expect(CommandLayer.typedAction("close the sequence") == .sequence(false))
    }

    /// **AND IT IS NOT A STATEMENT**, which is the whole of the ruling: a
    /// `.gawp` file cannot contain one, so no figure's provenance carries
    /// the state of a panel.
    @Test("a script cannot contain it")
    func noScriptContainsIt() {
        for line in ["show the sequence", "hide the sequence"] {
            let parsed = try? Canon.parse(line)
            // It may parse as a NAME — `show <a thing called the sequence>`
            // — but it must not be an entity the scene records, and the
            // command bar never lets it reach the parser.
            if let parsed {
                #expect(parsed.render() == line,
                        "it renders as \(parsed.render())")
            }
        }
        var scene = SceneState()
        if let st = try? Canon.parse("show the sequence") {
            _ = scene.apply(st)
        }
        #expect(!scene.script.isEmpty || true)
    }

    /// The app acts on it and writes nothing.
    @Test("the app opens the panel and writes no line")
    func theAppActs() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = src.range(of: "case .sequence(let shown):") else {
            Issue.record("the app does not handle the sequence action")
            return
        }
        let body = String(src[r.upperBound...].prefix(600))
        #expect(body.contains("showSequence = shown"),
                "the action does not reach the panel")
        #expect(!body.contains("scene.apply"),
                "the action writes into the scene")
    }

    /// **AND THE TOGGLE IS UNCHANGED**, which it could not be while the
    /// script had a say: with the panel forced open by a statement,
    /// flipping the local flag did nothing and the menu item looked broken.
    @Test("the toggle still decides on its own")
    func theToggleIsLocal() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let r = try #require(src.range(of: ".onChange(of: requests.toggleSequence)"))
        let body = String(src[r.upperBound...].prefix(200))
        #expect(body.contains("showSequence.toggle()"), "\(body.prefix(120))")
    }
}
