// UnappliedStatements.swift — what a script asked for that this run cannot do.
//
// **A PLAIN `gawp-cli run script.gawp` SAID NOTHING ABOUT STATEMENTS IT HAD
// NOT APPLIED.** The notices lived inside `executeScript`, which runs only
// when `--out` is given, so:
//
//     $ gawp-cli run spin.gawp
//     ok — 2 statements, locale en-GB, 0 frozen
//
// for a script containing `spin the protein`, which a still figure cannot do.
// Running WITHOUT an export is exactly how someone checks a script before
// committing it, and that is the run that was silent. With `--export` the
// same script printed "spin not applied".
//
// This is the same shape as the 111-of-117 silent spec examples found earlier
// in the v1.2 audit: an instrument that only reports under a flag nobody
// passes when they are just looking.
//
// IT LIVES IN `GAWPStyle` because the rule is worth a test and neither
// `gawp-cli` nor `GAWPApp` can be imported by a test bundle. Both call it.
import Foundation
import GAWPGrammar

public enum UnappliedStatements {

    /// One notice: the statement, and why this run could not honour it.
    public struct Notice: Sendable, Equatable {
        public let verb: String
        public let reason: String
        /// **THE STATEMENT ASKED FOR WHAT IS ALREADY THE CASE.** `show the
        /// biological assembly` on a structure whose assembly is the
        /// deposited chains: nothing changes because nothing needs to, and
        /// "not applied" beside a figure that shows exactly what was asked
        /// for reads as a failure. The reason is the same sentence; only
        /// the tag differs.
        public let alreadySo: Bool
        public init(verb: String, reason: String, alreadySo: Bool = false) {
            self.verb = verb
            self.reason = reason
            self.alreadySo = alreadySo
        }
    }

    /// What a STILL figure cannot do, whatever else the script contains.
    ///
    /// `spin` is the whole list today, and the list is the point: a verb
    /// added later that animation-only gets an entry here rather than
    /// silence.
    ///
    /// - `animating`: true when the caller can actually animate -- the app's
    ///   viewport can, a PNG cannot -- in which case there is nothing to
    ///   report.
    public static func forStill(script: [String],
                                animating: Bool = false) -> [Notice] {
        // Re-parsing is for the caller that holds rendered lines rather than
        // statements. `SceneState.script` is `[String]`; a `Script` hands
        // over `statements` already parsed, and that overload is preferred.
        forStill(statements: script.compactMap { try? Canon.parse($0) },
                 animating: animating)
    }

    public static func forStill(statements: [Statement],
                                animating: Bool = false) -> [Notice] {
        guard !animating else { return [] }
        var out: [Notice] = []
        for st in statements {
            if st.verb == .spin, !out.contains(where: { $0.verb == "spin" }) {
                // THE REASON NAMES THE PLACE IT DOES WORK. The previous
                // wording said "the Timeline workspace is post-v1
                // (BUILD.md §4)", which was true when written and stopped
                // being true the day trajectories landed -- the same stale
                // honesty as the rail's "lasso: not built" note that
                // outlived the lasso. A message a user believes and acts on
                // is worse wrong than absent.
                out.append(Notice(
                    verb: "spin",
                    // **THIS PROMISED `export … as movie`, WHICH DOES NOT
                    // PARSE** — "Expected a format, found movie" — and never
                    // did. A refusal that names a way out has to name one
                    // that exists, so it names the two that do.
                    reason: "a still figure cannot spin. It turns in the "
                        + "app's viewport, and `gawp-cli run --at-seconds "
                        + "<n>` renders the frame that many seconds into "
                        + "the turn; everything else in this script was "
                        + "applied."))
            }
        }
        return out
    }

    /// **A FRAME SCOPE THAT NARROWS, AND IS READ BY NOTHING.**
    ///
    /// `Modifier.Kind.overFrames` is one of two kinds in the whole grammar
    /// that the source tree mentions exactly once, at the line that creates
    /// it. GRAMMAR.md §8.2 specifies the clause — `over frames 1 to 500`,
    /// `over the last 100 frames`, `in every 10th frame` — and v1 applies
    /// none of them. Measured on 1d3z, an NMR ensemble of ten models, where
    /// `colour residues by RMSF` has something to measure:
    ///
    ///     colour residues by RMSF                          16 distinct over 12310 atoms
    ///     colour residues by RMSF over the trajectory      16 distinct over 12310 atoms
    ///     colour residues by RMSF over the first 2 frames  16 distinct over 12310 atoms
    ///     colour residues by RMSF over the last 3 frames   16 distinct over 12310 atoms
    ///
    /// The same figure four times, two of those sentences asking for a
    /// subset of the frames. A caption saying "over the first 2 frames"
    /// above the ten-model number is the R2 substitution again — the same
    /// defect as `align … by their ATOMS`, one modifier along, found by the
    /// same sweep.
    ///
    /// **`over the trajectory` IS NOT REPORTED, because it is not wrong.**
    /// The whole ensemble is exactly what the run uses, so the sentence and
    /// the figure agree. It is also in two committed fixtures of §12.4's
    /// worked example and in the phase-3 training data, which is a second
    /// reason not to touch it: changing what a trained spelling means is a
    /// retraining matter (`V1_4.md` §3b).
    ///
    /// A NOTICE RATHER THAN A REFUSAL, for the narrowing forms too. `over
    /// the open frames` sits in those same fixtures and that same training
    /// data, and refusing it would make this the first refusal added to a
    /// sentence a spec fixture contains. The figure that comes out is still
    /// a true figure OF THE ENSEMBLE; what was missing is anyone saying so.
    public static func forFrameScope(statements: [Statement]) -> [Notice] {
        var seen = Set<String>()
        var out: [Notice] = []
        for st in statements {
            guard let m = st.modifiers.first(where: { $0.kind == .overFrames })
            else { continue }
            // The one scope v1 honours by being the whole of what it reads.
            if m.canonical.lowercased() == "over the trajectory" { continue }
            guard seen.insert(m.canonical).inserted else { continue }
            out.append(Notice(
                verb: st.verb.canonical,
                reason: "`\(m.canonical)` asks for some of the frames, and "
                    + "v1 uses every frame it has loaded. What this statement "
                    + "produced is of the WHOLE ensemble, not of that subset, "
                    + "so a caption repeating the sentence would describe a "
                    + "figure GAWP did not make. `at model 1` picks ONE "
                    + "member and does work — `at frame 1` is refused in as "
                    + "many words, naming the model form, because v1 has no "
                    + "trajectory reader and reads an NMR ensemble as models. "
                    + "`over the trajectory` is what this run already did."))
        }
        return out
    }

    /// Formatted the way the CLI prints every other notice: a padded tag,
    /// then the sentence.
    public static func lines(_ notices: [Notice]) -> [String] {
        notices.map { n in
            let tag = n.verb.padding(toLength: max(9, n.verb.count),
                                     withPad: " ", startingAt: 0)
            return n.alreadySo
                ? "\(tag) already so — \(n.reason)"
                : "\(tag) not applied — \(n.reason)"
        }
    }
}

extension UnappliedStatements {

    /// What resolving an object came to: a number of atoms, or the engine's
    /// own reason for refusing it. Not `Result`, because the failure is a
    /// SENTENCE for the user rather than an error to rethrow, and
    /// `Result<Int, String>` would need `String: Error`.
    public enum EmptyOrCount: Sendable, Equatable {
        case count(Int)
        case refused(String)
    }

    /// **A STATEMENT THAT RESOLVED TO NOTHING, reported rather than counted
    /// as applied.** Marc's ruling of 2026-11-26.
    ///
    /// `gawp-cli run script.gawp` answered
    ///
    ///     ok — 5 statements, locale en-GB, 0 frozen
    ///
    /// for a script in which three of the five selected no atoms. "ok" and
    /// a count, for a figure that did not change. This is the same shape as
    /// the `spin` silence above and the 111-of-117 silent spec examples: the
    /// instrument reports what it DID, and says nothing about what it
    /// didn't.
    ///
    /// Fable measured the band: of 323 plausible sentences, 36.5% did what
    /// was meant and **21.4% parsed and then resolved to nothing** — the
    /// largest single group, and the one a user cannot tell from success.
    ///
    /// `resolve` is supplied by the caller because resolving needs a
    /// structure and this module must not import `GAWPData` — the same
    /// reason this file lives in `GAWPStyle` at all. It answers the number
    /// of atoms, or the engine's own reason for refusing.

    /// **THE SCENE-AWARE FORM, which is the one a script needs.**
    ///
    /// Three sentences in the corpus are understood by the app and were
    /// reported as failures by `gawp-cli run`, because `run` resolved each
    /// statement in isolation and the meaning of two of them depends on what
    /// came before:
    ///
    /// | sentence | `run` said | the app does |
    /// |---|---|---|
    /// | `invert the selection` | nothing is called 'it' | inverts |
    /// | `deselect` | nothing is called 'nothing' | clears it |
    /// | `set the background to white` | the background is not an atom selection | sets the ground |
    ///
    /// `gawp-cli parity` exists to catch exactly this divergence and had
    /// never been run on a script containing any of the three.
    ///
    /// Which statements are the ground and which clear the selection is
    /// asked of `SceneState`, not re-decided here: the comment on
    /// `Verb.objectIsNotAnAtomSelection` records what the third copy of a
    /// rule cost last time.
    ///
    /// **THE PRONOUN CHAIN IS THE CALLER'S**, because it is made of atoms:
    /// `SelectionEngine.binding(pronounsTo:)` carries the selection forward
    /// from one statement to the next, and this function needs none of it.
    /// What the scene contributes is knowing which statements are not
    /// selections at all.
    ///
    /// **THE STATEMENT IS HANDED OVER, NOT JUST ITS OBJECT, SINCE
    /// 2026-12-24.** A caller keeping a chain now has to keep TWO — the
    /// antecedent, which every verb sets, and the selection, which only
    /// `select` sets — and the object alone cannot tell it which statement
    /// it is looking at. Marc's ruling separated `the selection` from `that`
    /// (`GRAMMAR.md` §14); a caller that cannot see the verb can only bind
    /// them to the same thing, which is the defect the ruling was about.
    ///
    /// `defaults`: the opening look's statements for a load or a `use the
    /// opening look` whose script goes on to say `horizon` — the CLI does
    /// not write them into the file, so they are not in `statements`, and
    /// `hide the sticks of the small molecules` was reported NOT APPLIED
    /// beside a figure it had just taken the sticks off (2027-01-01). The
    /// app writes them as cards, so its statements already hold them.
    ///
    /// `overlaps(a, b)`: whether any atom of selection `a` is in `b`. With
    /// none given, a style taken off a part is taken on trust.
    /// **WHETHER A STATEMENT NAMES ATOMS AT ALL** — 2027-01-02. The legend,
    /// the unit cell, the ground, a look: each is drawn or set, and none
    /// is a selection, so "affected no atoms" beside one is a failure
    /// report about something that worked. The app asked this in two
    /// places with the verb alone, and `show the legend …` has the verb
    /// of `show the protein`.
    ///
    /// Asked of `forEmptyResolution` rather than decided again: a
    /// statement it never hands over to be resolved, and says nothing
    /// about, is not a selection.
    public static func namesAtoms(_ st: Statement) -> Bool {
        var asked = false
        let said = forEmptyResolution(
            statements: [st],
            resolve: { _, _, _ in asked = true; return .count(1) })
        return asked || !said.isEmpty
    }

    public static func forEmptyResolution(
        statements: [Statement],
        defaults: ([Statement]) -> [Statement] = { _ in [] },
        overlaps: ((String, String) -> Bool)? = nil,
        resolve: (Statement, ObjectPhrase, String?) -> EmptyOrCount
    ) -> [Notice] {
        var out: [Notice] = []
        // Which selection each style was put on, so `hide the sticks of
        // ATP` can be told from one naming a selection that never had
        // them. `SceneState.apply` compares the same two keys.
        var styled: [String: String] = [:]
        func wear(_ sts: [Statement]) {
            for d in sts where d.verb == .show {
                if let t = d.object?.text,
                   let style = d.modifiers
                    .first(where: { $0.kind == .asStyle })?.operands.first {
                    styled[SceneState.bareKey(t)] = style
                }
            }
        }
        wear(defaults(OpeningLookStatement.horizonAtLoad(in: statements)))
        for (index, st) in statements.enumerated() {
            // The scene applies it, and every style above it is gone —
            // so nothing above it is a style a later `hide the sticks
            // of …` could take off; the defaults that follow it are.
            // Not resolved as atoms: it names a look.
            if OpeningLookStatement.names(st) {
                styled = [:]
                wear(defaults(OpeningLookStatement.horizon(
                    after: index, in: statements)))
                continue
            }
            if st.verb == .show, let t = st.object?.text,
               let style = st.modifiers
                .first(where: { $0.kind == .asStyle })?.operands.first {
                styled[SceneState.bareKey(t)] = style
            }
            if st.verb == .hide, let t = st.object?.text,
               let part = SceneState.styleOfSelection(t) {
                let key = SceneState.bareKey(part.of)
                // A part of what wears it: see `SceneState.apply`, which
                // re-keys every selection in that style and cannot count.
                // This can, when it is given the means.
                let wearers = Style(rawValue: part.style)?.group == .atomic
                    ? styled.filter { $0.value == part.style }.map(\.key)
                        .filter { overlaps?($0, part.of) ?? true }
                    : []
                if styled[key] == part.style {
                    styled.removeValue(forKey: key)
                } else if !wearers.isEmpty {
                    for k in wearers {
                        styled.removeValue(forKey: k)
                        styled[SceneState.bareKey(
                            SceneState.excluding(part.of, from: k))]
                            = part.style
                    }
                } else {
                    out.append(Notice(
                        verb: "hide",
                        reason: "`\(st.render())` — nothing in \(part.of) "
                            + "is shown as \(part.style). `hide the "
                            + "\(part.style)` takes the style off "
                            + "everything, and nothing was hidden"))
                }
                continue
            }
            let ground = SceneState.declaredGround(st)
            // **THE GROUND IS NOT AN ATOM SELECTION AND IS NOT A FAILURE.**
            // `colour the background in white` sets the figure's ground in
            // the app and in `executeScript`; only this reporting path
            // called it unapplied, and the refusal it printed named the
            // sentence that had just produced it as the cure.
            if ground != nil { continue }
            // **`hide the labels` TAKES THE LABELS OFF**, and a label is a
            // decoration rather than atoms — so the report said "nothing in
            // this structure is called 'the labels'" about a statement the
            // scene had just honoured. The third time this exact shape has
            // appeared tonight: the scene does the work, the report resolves
            // the words, and the two disagree.
            if st.verb == .hide,
               let t = st.object?.text,
               SceneState.namesTheLabels(t)
                || SceneState.namesAStyle(t) != nil { continue }
            // The scale bar and the legend, shown or hidden: the scene
            // switches them and there are no atoms to count.
            if st.verb == .show || st.verb == .hide || st.verb == .label,
               let t = st.object?.text, Furniture.names(t) { continue }
            // `colour the map in blue` is the contour's colour, which the
            // scene holds and the mesh is drawn in: `SceneState.mapColour`.
            if st.verb == .colour, let t = st.object?.text,
               SceneState.namesTheMap(t) || SceneState.namesTheLabels(t),
               st.modifiers.contains(where: { $0.kind == .inColour }) {
                continue
            }
            // A question — `show the version` — is answered, and has no
            // atoms either.
            if Report.kind(of: st) != nil { continue }
            // `select nothing` / `deselect`: the scene clears the selection,
            // which is the whole effect. Nothing to resolve.
            if st.verb == .select,
               let t = st.object?.text.lowercased(),
               t == "nothing" || t == "none" { continue }
            // **A VERB WITH NOTHING AFTER IT.** `hide`, on its own, parses.
            // It ran, changed no pixel (0.0000% of the figure) and printed
            // no line; so did `show`, `colour`, `label` and `select`. The
            // documentation corpus reached it through `close`, which is
            // `hide` to GAWP. A statement with a clause and no object is a
            // different thing — `show, 50% transparent` is about what is
            // on screen — so this is only the bare verb.
            if st.object == nil, st.modifiers.isEmpty, st.verbPhrase == nil,
               [.show, .hide, .colour, .label, .select].contains(st.verb) {
                let verb = st.verb.rawValue
                out.append(Notice(
                    verb: verb,
                    reason: "`\(st.render())` names nothing to \(verb), so "
                        + "the figure is as it was — `\(verb) the ligand` "
                        + "names something, and `atoms` is everything"))
                continue
            }
            guard let object = st.object else { continue }
            // **VERBS WHOSE OBJECT NAMES A KIND, NOT A SELECTION.** `compute
            // the solvent accessible surface` names what to compute and
            // `load 1ubq` names a file; resolving either here would print a
            // reason for a question nobody asked.
            //
            // This list used to be written out here, and its own comment
            // warned that "the app's own copy is `explainEmptyResult`, and
            // the two must agree — which is an argument for this function
            // existing rather than a third copy being written later". A
            // third copy WAS written later, and then the camera's four verbs
            // were added to none of the three: four working statements, five
            // false reports. It is `Verb.objectIsNotAnAtomSelection` now,
            // and the switch there is exhaustive, so a verb added tomorrow
            // cannot be forgotten — it will not compile until somebody
            // decides which kind it is.
            //
            // **A COUNT OF ZERO IS AN ANSWER, NOT A FAILURE.** `count the
            // disulfides` on a structure with none answers "0 cysteines in
            // disulphides", which is the correct answer and the whole point
            // of asking. Reporting it as "left the figure as it was" would
            // be true of every count ever written and useless in all of
            // them. A REFUSAL still reports — "nothing is called 'chain A'"
            // is a different thing from "there are none".
            if st.verb == .count {
                if case .refused(let why) = resolve(st, object,
                                                   st.bindings.first?.resolution) {
                    out.append(Notice(
                        verb: st.verb.rawValue,
                        reason: "`\(st.render())` — \(why)"))
                }
                continue
            }
            if st.verb.objectIsNotAnAtomSelection { continue }
            // **AND A STATEMENT WHOSE OBJECT IS NOT A SELECTION**, which is
            // a different thing from a verb whose object never is.
            //
            // `show the symmetry mates` sets a scene property — §1.2 makes
            // an instance a transform rather than atoms — and this reporter
            // was resolving the noun anyway and printing the engine's
            // refusal, whose own text says "`show the symmetry mates` draws
            // them". A message telling the user to run the statement it had
            // just refused.
            //
            // Here rather than at the 35 places that resolve a selection
            // across nine files: this is the ONE reporter both the app and
            // the CLI use, which is why `declaredGround` is a shared
            // predicate too.
            if SceneState.namesSymmetryMates(st) { continue }
            // **AND THE THREE OTHER THINGS A `show` DRAWS THAT ARE NOT
            // ATOMS.** The comment above was written for the symmetry
            // mates and the same defect stayed for the rest: `show the
            // unit cell` printed *not applied — 'the unit cell' is not an
            // atom selection… `show the unit cell` turns it on* directly
            // above `cell      the unit cell composited, 3996 pixels`. The
            // map did the same above its `mesh` line. Each of these has a
            // renderer that reports for itself, including when it has
            // nothing to draw, so this reporter has nothing true to add.
            if [.show, .hide, .sharpen, .slice].contains(st.verb),
               case .noun(let n) = object,
               [.map, .differenceMap, .unitCell, .ramachandran]
                   .contains(n.entity) { continue }
            // **A STYLE MADE TRANSPARENT IS APPLIED TO THE STYLE.** `show
            // the surface, 50% transparent` printed *not applied — 'the
            // surface' is not an atom selection* above `transparent the
            // surface at 50% · 688 pixels blended`.
            if st.verb == .show, SceneState.namesAStyle(object.text) != nil,
               st.modifiers.contains(where: { $0.kind == .transparency }) {
                continue
            }
            // **AND SO IS A STYLE THAT IS COLOURED.** `colour the surface
            // by hydrophobicity` printed *not applied — 'the surface' is
            // not an atom selection* two lines above `colour by
            // hydrophobicity → 4 distinct over 3070 atoms`. The colour
            // reporter says what was painted and on how many atoms, and
            // says NOT DRAWN or NOT APPLIED itself when it was not — so
            // there is nothing true for this one to add. It also decided
            // whether the model's suggestion was offered: with this line
            // present, `colour the surface by …` could never be suggested.
            if st.verb == .colour, SceneState.namesAStyle(object.text) != nil {
                continue
            }
            if st.verbPhrase != nil { continue }   // `call that X` names
            // **THE STATEMENT'S OWN RECORD TRAVELS WITH IT.** §6: a
            // frozen binding answers where today's resolver refuses, so the
            // figure draws — and this reporter resolved without the record
            // and printed a refusal for a statement that had just worked. A
            // figure that is right beside a message saying it is wrong is
            // worse than either.
            switch resolve(st, object, st.bindings.first?.resolution) {
            // **THE SENTENCE READS AFTER THE TAG, not on its own.**
            // `lines` prefixes every notice with "not applied —", so a
            // reason that also says "changed nothing" printed *select not
            // applied — `…` changed nothing: …*, saying it twice. The
            // reason states the CAUSE and lets the prefix carry the
            // outcome.
            case .count(let n) where n == 0:
                out.append(Notice(
                    verb: st.verb.rawValue,
                    reason: "`\(object.text)` selects no atoms, so "
                        + "`\(st.render())` left the figure as it was"))
            case .refused(let why):
                // The engine's own two sentences for an assembly that is
                // on screen both say `already`; see `Notice.alreadySo`.
                let assembly = object.text.lowercased().contains("assembly")
                out.append(Notice(
                    verb: st.verb.rawValue,
                    reason: "`\(st.render())` — \(why)",
                    alreadySo: st.verb == .show && assembly
                        && why.contains("already")))
            case .count:
                continue
            }
        }
        return out
    }
}
