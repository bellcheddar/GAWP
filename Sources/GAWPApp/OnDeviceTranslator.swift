// OnDeviceTranslator.swift — Tier 2 for the app, which had none.
//
// **THE CLI COULD TRANSLATE ENGLISH AND THE APP COULD NOT.**
//
// `CommandLayer.compile` takes a `translate:` closure — the seam is right
// there, and `gawp-cli` fills it at `main.swift` with a resident MLX process
// serving a 3.2 GB fused checkpoint. The app passed NOTHING at all three of
// its call sites, so the app's command bar was canonical English only:
//
//     gawp-cli translate "make the protein look like a cartoon"
//         -> show the protein as cartoon
//
//     the same words typed into the app's command bar
//         -> refused
//
// That gap was not an oversight. A sandboxed App Store build cannot spawn
// Python and cannot ship 3.2 GB, so there was no way to fill the seam.
//
// **Foundation Models removes both obstacles.** The model is on the machine,
// there is nothing to ship, and an unpublished structure's vocabulary never
// leaves it — which is the same promise `DATASOURCES.md` makes about
// coordinates. Measured on this machine before any of this was written: five
// freeform requests, five correct canonical statements, all five parsing
// unchanged through `Canon.parse`.
//
// **ASYNC, AND THEREFORE NOT THE `translate:` CLOSURE.** That closure is
// synchronous because the CLI's transport is a blocking read on a pipe. The
// app cannot block: its compile runs on the main actor between a keystroke
// and the next frame. So this is NOT wired into `compile`. The app compiles
// synchronously as it always did, and only when the result is
// `.notUnderstood` does it ask the model, off the main actor, and offer what
// comes back.
//
// **THE ANSWER IS OFFERED, NEVER APPLIED.** `LLM.md` §7 and the CLI both
// require the canonical sentence to be shown before it is committed, and a
// model that is wrong about a structure the user has not published is worse
// than one that says nothing. So this returns a suggestion; the user presses
// Return. Nothing here writes a script line.
import Foundation
import GAWPGrammar

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Translates freeform English into one canonical GAWP statement, on device.
///
/// Available only where the system model is.
///
/// **THIS COMMENT WAS TRUE FOR ONE DAY.** It read "the package still builds
/// and ships for macOS 14, and a machine without the model simply never
/// gets a suggestion" — written while the framework was weak-linked so an
/// older Mac could still launch. Marc raised the deployment target to macOS
/// 26 on 2026-11-24 for Liquid Glass and for this, so the framework is now
/// STRONGLY linked (`LC_LOAD_DYLIB`, checked on the built binary) and there
/// is no macOS 14 build to protect.
///
/// The `#if canImport` and `#available` below are therefore always true and
/// are kept anyway: they cost nothing, they are what makes this file
/// readable without knowing the manifest, and lowering the target again
/// would need them back. What the availability check still earns is the
/// case that remains real — Apple Intelligence switched off, or the model
/// still downloading, on a machine that has the framework.
enum OnDeviceTranslator {

    /// Whether a suggestion can be asked for at all.
    ///
    /// Three ways this is false and all of them are ordinary: the OS is older
    /// than the framework, Apple Intelligence is off, or the model is still
    /// downloading. None is an error worth a card — the command bar simply
    /// behaves as it did before.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            if case .available = SystemLanguageModel.default.availability {
                return true
            }
        }
        #endif
        return false
    }

    /// **THE GRAMMAR, GIVEN TO THE MODEL RATHER THAN HOPED FOR.**
    ///
    /// Built from `Vocab` at runtime instead of typed out here, so a verb or
    /// a style added to the grammar reaches the model without anyone
    /// remembering to update a prompt. A hand-typed list is how this project
    /// has advertised things it could not do more than once.
    ///
    /// The examples are deliberately the shapes a user actually types, not a
    /// tour of the grammar: a request with a style, one with a colour, a
    /// hide, and a measurement.
    ///
    /// **TWO OF THESE LINES WERE LEARNED FROM MEASUREMENT, NOT GUESSED.**
    /// Seven freeform requests were put through the model on this machine
    /// before any of it was wired. Five came back right. The two that did
    /// not are the reason for the two paragraphs above:
    ///
    ///   - `colour everything by b factor` returned `colour the nucleic acid
    ///     by B-factor`. It invented a noun the request never named, and —
    ///     this is the dangerous part — THE RESULT PARSES, so the validator
    ///     below could not have caught it. Naming `everything` and `all` as
    ///     `atoms` fixed it; the model now answers `colour all by B-factor`,
    ///     which canonicalises to `colour atoms by B-factor`.
    ///   - `make it look nice` returned `show the protein as surface`,
    ///     inventing a definite action for a request that had none. Asking
    ///     for `ask:` fixed it; the model now answers with a question.
    ///
    /// Both failures were the same failure: filling a gap the request left.
    /// A model that guesses a noun is exactly what R2 forbids, and it is why
    /// the answer is offered rather than applied.
    static func instructions(verbs: [String],
                             entities: [String],
                             styles: [String],
                             decorations: [String] = [],
                             flags: [String] = []) -> String {
        """
        You translate a request about a molecular figure into exactly ONE \
        statement of a controlled language. Reply with the statement alone: \
        no explanation, no quotes, no full stop.

        The only verbs are: \(verbs.joined(separator: ", ")).

        Nouns are phrases such as: \(entities.joined(separator: ", ")).

        After `as`, the styles are: \(styles.joined(separator: ", ")).

        Colour goes after `in`, as in `in deep blue`. The hues are: \
        \(GrammarVocabulary.hues.joined(separator: ", ")); each alone, or \
        after one of \(GrammarVocabulary.steps.joined(separator: ", ")). \
        Also \(GrammarVocabulary.neutrals.joined(separator: ", ")).

        A property ramp goes after `by`, as in `by chain`. The properties \
        are: \(ColourProperty.names.joined(separator: ", ")).

        To measure, write `measure KIND between A and B`. The kinds are: \
        \(GrammarVocabulary.measureKinds.joined(separator: ", ")).

        A finish goes after `with`: \(decorations.joined(separator: ", ")).

        A noun can be narrowed. `of chain A`, `within 4 Å of the ligand`, \
        `touching ATP`, `named CYS`, `with B-factor above 40`.

        Adjectives before a noun: \(flags.joined(separator: ", ")). They \
        describe residues, as in `select hydrophobic residues`.

        A residue name in English is a noun: `cysteines`, `lysines`. An \
        atom name goes before `atoms`: `CB atoms`, `CA atoms` — or in Greek, \
        `alpha carbons`, `beta carbons`. An element is a noun of its own: \
        `the carbons`, `sulfur atoms`, `the manganese`.

        `everything`, `all`, `every`, `any` and `each` mean every atom.

        Other nouns that resolve: `the cofactor` (matched against PDBe's \
        list), `the disulfides`, `the N terminus`, `the C terminus`, \
        `heteroatoms`, `the solvent`, `ions`, `the strands`.

        `near X` is `within 5 Å of X`. `in contact with X` is `touching X`. \
        `coordinating X` is `within 2.8 Å of X`. Always write the explicit \
        form.

        If the request does not name WHICH thing to change, or is only a \
        statement of taste with no definite action, reply with `ask:` \
        followed by the one question you would need answered. Never guess a \
        noun the request did not name.

        If the request asks for two things, translate only the first.

        What a request can say, and the statement it becomes:
        \(pairs.map { "  \($0.said) → \($0.canonical)" }
               .joined(separator: "\n"))
        """
    }

    /// **WHAT THE MODEL IS SHOWN, AND EVERY LINE OF IT PARSES.**
    ///
    /// Fable's E.5 #19. The prompt used to end in five canonical examples,
    /// which taught the model the SHAPE of a statement and nothing about the
    /// gap it exists to cross: a user's words on the left, GAWP's sentence
    /// on the right. These pairs are that gap, one per kind of difference —
    /// a verb the grammar does not have, a style said the other way round,
    /// a distance word, a class of residue, a request that must be refused.
    ///
    /// **THE RIGHT-HAND SIDE IS ROUND-TRIP TESTED.** A prompt example that
    /// does not parse, or that renders differently from how it is written,
    /// teaches the model to emit something GAWP will refuse — and nothing
    /// would have caught it, because the prompt is a string. `PromptPairs`
    /// in the test bundle parses every one of these and checks it renders as
    /// itself.
    static let pairs: [(said: String, canonical: String)] = [
        ("make the protein a cartoon", "show the protein as cartoon"),
        ("give me a surface", "show atoms as surface"),
        ("paint chain E blue", "colour chain E in blue"),
        ("delete the waters", "hide the water"),
        ("fetch 1ubq from the PDB", "load 1ubq"),
        ("zoom on the ligand", "look at the ligand"),
        ("turn y 90", "turn the view 90 degrees about y"),
        ("save an image", "export the figure"),
        // **A QUESTION IS A REQUEST.** These left-hand sides are what a
        // person actually types, and they do not parse — which is the
        // point: the pair teaches the model what such a request BECOMES.
        ("which residues are near the ligand",
         "select residues within 5 Å of the ligand"),
        ("what is in contact with the ATP",
         "select residues touching ATP"),
        ("select all acidic residues", "select acidic residues"),
        ("show me the cb atoms", "show atoms named CB"),
        ("colour the alpha carbons red", "colour atoms named CA in red"),
        ("select residues 40-50", "select residues from 40 to 50"),
        ("select everything except the water", "select atoms not in water"),
        ("invert the selection", "select atoms not in it"),
        // **THE HALF OF THE LANGUAGE THE PROMPT NEVER SHOWED, 2026-12-01.**
        //
        // Measured, one request per member of the vocabulary — 174 with a
        // definite answer. Every style and every colour came back right.
        // `measure` came back right for NONE of its seventeen kinds: the
        // prompt named the verb and never its shape, so the model wrote
        // `compute the difference map by chain E and chain I` for a
        // dihedral. `compare`, `call that`, `save the view` and `more than
        // … from` were each answered with a different verb that parses.
        // One pair per shape that failed, and nothing for a shape that
        // already worked.
        ("how far is residue 72 from the ligand",
         "measure the distance between residue 72 and the ligand"),
        ("what hydrogen bonds join chain A and chain B",
         "measure hydrogen bonds between chain A and chain B"),
        ("superimpose the mutant onto wild type",
         "align the mutant to wild type"),
        ("how different is the mutant from wild type",
         "compare the mutant to wild type"),
        ("name that selection the rim", "call that the rim"),
        ("remember this viewpoint as front", "save the view as front"),
        ("keep it rotating", "spin"),
        ("residues further than 10 angstroms from the ligand",
         "select residues more than 10 Å from the ligand"),
        ("residues whose B-factor is higher than 40",
         "select residues with B-factor above 40"),
        ("the residues that belong to chain E", "select residues in chain E"),
        ("shade the helices by how conserved they are",
         "colour helices by conservation"),
        ("a see-through surface at 60 percent",
         "show atoms as surface, 60% transparent"),
        ("look at the ligand from above", "look at the ligand from the top"),
        ("write out a picture 1200 by 900", "export at 1200x900"),
    ]

    /// One suggestion, or nil.
    ///
    /// Nil covers every failure identically — unavailable, refused, timed
    /// out, or an answer that does not parse — because the command bar's
    /// behaviour is the same in all of them: it says what the parser said and
    /// offers nothing.
    ///
    /// **THE ANSWER IS PARSED BEFORE IT IS SHOWN.** A model that returns
    /// prose, or a verb that does not exist, must not reach the user as a
    /// suggestion they might accept. The parser is the authority here exactly
    /// as it is for typed input, which is also what makes a wrong model
    /// harmless rather than dangerous.
    static func suggestion(for request: String,
                           verbs: [String],
                           entities: [String],
                           styles: [String],
                           decorations: [String] = [],
                           flags: [String] = [],
                           validate: @Sendable (String) -> String?)
        async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard isAvailable else { return nil }
            let session = LanguageModelSession(
                instructions: instructions(verbs: verbs, entities: entities,
                                           styles: styles,
                                           decorations: decorations,
                                           flags: flags))
            // **THE METER'S SIGNAL.** Recorded around the real call, so the
            // bar reflects a request GAWP actually made rather than a guess
            // at what the Neural Engine is doing — which a sandboxed app
            // cannot read at all.
            await MainActor.run { ModelMeter.shared.began() }
            let answer = try? await session.respond(to: request)
            await MainActor.run { ModelMeter.shared.ended() }
            guard let out = answer else {
                return nil
            }
            let line = out.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`."))
            // The RAW answer, behind an environment variable. Without it a
            // model that returns prose and a model that returns a verb the
            // grammar lacks are both just `nil`, and the two need different
            // fixes — one is a prompt, the other is the grammar.
            if ProcessInfo.processInfo.environment["GAWP_LLM_DEBUG"] != nil {
                FileHandle.standardError.write(
                    Data("llm raw: \(line)\n".utf8))
            }
            guard !line.isEmpty else { return nil }
            // **AN `ask:` IS PASSED THROUGH, NOT PARSED.** It is a question,
            // not a statement, and the whole point of instructing the model
            // to produce one is that a request with no definite action gets
            // a question instead of an invented noun.
            if line.lowercased().hasPrefix("ask:") { return line }
            // Rendered by the PARSER, not echoed from the model, so what the
            // user is offered is exactly what would run.
            return validate(line)
        }
        #endif
        return nil
    }
}
