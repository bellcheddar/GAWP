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

        Colour goes after `in`, as in `in deep blue`. A property ramp goes \
        after `by`, as in `by chain` or `by B-factor`.

        A finish goes after `with`: \(decorations.joined(separator: ", ")).

        A noun can be narrowed. `of chain A`, `within 4 Å of the ligand`, \
        `touching ATP`, `named CYS`, `with B-factor above 40`.

        Adjectives before a noun: \(flags.joined(separator: ", ")). They \
        describe residues, as in `select hydrophobic residues`.

        A residue name in English is a noun: `cysteines`, `lysines`. An \
        atom name goes before `atoms`: `CB atoms`, `CA atoms`.

        `everything` and `all` mean `atoms`, which is every atom in the \
        structure.

        If the request does not name WHICH thing to change, or is only a \
        statement of taste with no definite action, reply with `ask:` \
        followed by the one question you would need answered. Never guess a \
        noun the request did not name.

        If the request asks for two things, translate only the first.

        Examples:
          show the protein as cartoon
          hide water
          colour the protein by chain
          show the ligand as sticks in yellow
          measure the distance between residue 10 and residue 20
        """
    }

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
            guard let out = try? await session.respond(to: request) else {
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
