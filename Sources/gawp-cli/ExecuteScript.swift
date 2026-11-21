// Running a .gawp script to produce the figure it describes.
//
// `run` validated a script and printed "ok — 4 statements". `render` took a
// single statement. So THE WORKFLOW THE WHOLE TOOL EXISTS FOR — a .gawp script
// in, a figure out — did not exist. INTERFACE.md §3 calls the script "the
// artifact handed to a reviewer"; a reviewer had no way to hand it back.

import Foundation
import simd
import GAWPData
import GAWPGrammar
import GAWPRender
import GAWPStyle
import Metal

/// Executes every statement in `script` and writes the figure.
///
/// The statements go through `SceneState`, which is the same model the app
/// mutates, and the scene goes through `SceneRenderer`, which is the same
/// path the app draws. Two front ends with one opinion about what a script
/// means — the alternative already cost us a surface that was orange in one
/// and grey in the other.
/// The loaded members as a `StructureSet`, so cross-structure phrases work.
///
/// `residues of the mutant` must select NOTHING of wild type, and
/// `structureScope` has always said so — but only when it can tell a peer's
/// name from an unknown word, which needs this.
func peerSet(_ members: [String: Structure],
             alignments: [String: Alignment] = [:]) -> StructureSet {
    var set = StructureSet()
    for (name, s) in members { set.add(s, as: name) }
    // THE ALIGNMENTS TOO.
    //
    // §9.1: cross-structure comparison goes through a FROZEN alignment,
    // never through numbering — and `StructureSet` refuses to answer a
    // comparison without one, with a message naming the `align` line to run.
    //
    // §12.2 runs that line. The alignment was computed, frozen into the
    // script, and never handed to the set — so `residues of the mutant that
    // moved more than 2 Å from wild type` refused, correctly, about an
    // alignment that existed three statements earlier.
    for (mobile, a) in alignments {
        set.record(a, mobile: mobile, reference: a.referenceID)
    }
    return set
}

/// What a frozen statement is "about", for matching a `re-resolve`.
///
/// An annotation is about the NAME it gave — `annotate the ligand as the
/// pocket` is re-resolved by `re-resolve the pocket`, not by `re-resolve the
/// ligand`. A measurement is about its own subject.
func frozenSubject(_ s: Statement) -> String {
    if s.verb == .annotate,
       let name = s.modifiers.first(where: { $0.kind == .asName })?
           .operands.first {
        return name.lowercased()
    }
    return (s.object?.text ?? "").lowercased()
}

/// Looks a member up by the name a script used for it.
///
/// Tolerant of the article and of case, because `wild type`, `the mutant` and
/// `1UBQ` are all how a user refers to the same things in one script — and a
/// name that works in `load … as X` must work in `align … to X`.
func member(_ name: String, in members: [String: Structure]) -> Structure? {
    let n = name.lowercased()
    if let m = members[n] { return m }
    if n.hasPrefix("the "), let m = members[String(n.dropFirst(4))] {
        return m
    }
    if let m = members["the " + n] { return m }
    return nil
}

@MainActor
func executeScript(_ script: Script, to outPath: String,
                   plan: ExportPlan, preset: JournalPreset,
                   figure: FigureAppearance,
                   stamp: ScriptStamp) throws {
    var scene = SceneState()
    var loaded: Structure?
    var frozenBindings = 0
    var annotations: [AssertedAnnotation] = []
    var loadedIdentifier: String?

    /// Names a `re-resolve` statement asks to recompute.
    ///
    /// §6 makes `re-resolve` the ONLY way to update a frozen binding, and it
    /// did nothing — so the remedy the refusal names was itself a no-op, and
    /// a frozen script could never be updated at all.
    ///
    /// Collected in a PRE-PASS, because a script is read as a whole: the
    /// `re-resolve` line comes after the statement it refers to, and
    /// recomputing only from that point would leave the earlier line's
    /// stale binding in the figure.
    let reResolved: Set<String> = Set(
        script.statements
            .filter { $0.verb == .reResolve }
            .compactMap { $0.object?.text.lowercased() })
    /// Every structure the script loaded, by the name it was given.
    var members: [String: Structure] = [:]
    var memberOrder: [String] = []
    /// Frozen alignments, mobile name → the superposition onto its reference.
    var alignments: [String: Alignment] = [:]
    /// Maps the script loaded, by the name it gave them.
    var mapsLoaded: [String: URL] = [:]

    for statement in script.statements {
        // `load` is the only verb that reaches outside the scene, and it
        // resolves against the committed fixtures only — anything remote
        // belongs to the audited Fetcher path with its ledger.
        if statement.verb == .load {
            let name = statement.object?.text ?? ""
            guard let url = locateStructure(name) else {
                print("load      \(name) NOT FOUND", to: &stdErr)
                continue
            }
            // A MAP IS NOT A COORDINATE FILE.
            //
            // This read every path with `MMCIFReader`, so
            // SYMMETRY_MAPS.md §2.1's own backticked example —
            // `load refine_001.mtz as the map` — failed with
            // *"value with no preceding tag at line 1"*: the CIF tokeniser
            // choking on binary, naming nothing a user could act on.
            //
            // The readers worked the whole time. `gawp-cli mtz` reads the
            // committed fixture and CI checks its column detection. They
            // were reachable from a subcommand and **from no script**, which
            // is the same "a type is not a feature" shape as the colour
            // ramps: built, tested, and wired to nothing a user types.
            let ext = url.pathExtension.lowercased()
            if ["mtz", "ccp4", "map", "mrc"].contains(ext) {
                do {
                    let line = try describeMap(at: url, ext: ext)
                    print("load      \(name) · \(line)")
                    mapsLoaded[name] = url
                } catch {
                    // LOUD, and about the map rather than about CIF syntax.
                    print("load      \(name) is a map GAWP could not read: "
                          + "\(error)", to: &stdErr)
                }
                continue
            }
            // BY FORMAT, so a `.bcif` is read by the binary reader rather
            // than handed to the text parser and reported as corrupt.
            let read = try StructureFile.read(contentsOf: url)
            loaded = read
            // EVERY STRUCTURE THE SCRIPT LOADS, KEYED BY ITS NAME.
            //
            // The second `load` used to replace the first, so GRAMMAR.md
            // §12.2 — "Co-crystal comparison, the daily SBDD job", a full
            // worked example — loaded two structures and rendered one, with
            // nothing said. The whole script parses and round-trips exactly;
            // only the execution was single-structure.
            //
            // `as the mutant` names it. Without a name a structure is known
            // by its accession, which is what `align 1ubi to 1ubq` needs.
            let asName = statement.modifiers
                .first { $0.kind == .asName }?.operands.first
            members[asName ?? name.lowercased()] = read
            memberOrder.append(asName ?? name.lowercased())
            // A MULTI-MODEL FILE DRAWS EVERY MODEL, AND MUST SAY SO.
            //
            // `load 1d3z` reported "12310 atoms" and nothing else, then drew
            // ten overlaid copies of ubiquitin. A user expecting one
            // structure sees a fuzzy figure with no explanation, and §1's
            // whole premise is that nothing changes state without a script
            // line — here the FILE's multiplicity silently multiplied what
            // was drawn.
            //
            // The ensemble figure is the right default: that is what an NMR
            // ensemble is for, and `colour by RMSF` now measures it. But a
            // default is only honest when it is stated.
            let models = read.modelNumbers.count
            let modelNote = models > 1
                ? " · \(models) models, all drawn (one figure of the "
                  + "ensemble; `colour by RMSF` measures its spread)"
                : ""
            print("load      \(name) · \(read.atomCount) atoms"
                  + (asName.map { " as \($0)" } ?? "") + modelNote)
            // Kept so an annotation records WHAT it was asserted about. An
            // annotation that does not name its structure is not shareable:
            // the receiver cannot tell which file it belongs to.
            loadedIdentifier = name
            scene.apply(statement)

            // §5's DEFAULTS, written as script lines.
            //
            // `Defaults.appearance` has mapped chain count and
            // predicted-ness to an appearance since Phase 2 and nothing
            // called it, so loading an AlphaFold model showed a uniform
            // colour — which §5 names as "the field's current systemic
            // problem".
            //
            // Emitted as LINES, not applied behind the script's back: §1 is
            // absolute that nothing changes without one, and a later line in
            // the user's own script simply overrides them, which is exactly
            // how a default should behave.
            // §5's DEFAULTS ARE FOR A SCRIPT THAT SAYS NOTHING.
            //
            // They were emitted on every load, so a script saying `show both
            // as spheres` also carried `show the protein as cartoon` from the
            // loader — and the cartoon won, suppressing the atoms. The script
            // asked for spheres and got a cartoon, with both lines present
            // and no indication which had taken effect.
            //
            // ONLY THE STYLE YIELDS, not the whole default block.
            //
            // Skipping every default when a script stated a style also
            // skipped the default COLOUR — so a two-chain structure lost its
            // `colour the protein by chain` and the figure lost its chain
            // legend. The audit caught it immediately, which is what an
            // acceptance check that runs a command is for.
            //
            // Checked across the WHOLE script rather than the statements seen
            // so far, because `load` comes first and the style comes after.
            let scriptStatesAStyle = script.statements.contains { st in
                st.verb == .show
                    && st.modifiers.contains { $0.kind == .asStyle }
            }
            if let s = loaded {
                for line in Defaults.scriptLines(
                    chainCount: LoadDefaults.polymerChainCount(s),
                    isPredicted: LoadDefaults.looksPredicted(s),
                    subject: LoadDefaults.polymerSubject(s)) {
                    // The default STYLE is what an explicit style replaces.
                    if scriptStatesAStyle, line.hasPrefix("show ") { continue }
                    guard let parsed = try? Canon.parse(line) else { continue }
                    scene.apply(parsed)
                    print("default   \(line)")
                }
            }
            continue
        }
        // A `with` CLAUSE ON A `select` IS A FILTER, AND AN UNKNOWN ONE
        // MUST NOT BE DROPPED.
        //
        // `with X` falls through to a catch-all `.withDecoration` for any
        // unrecognised name, and `select` never read those. So:
        //
        //     select residues with poor Ramachandran  → 660 atoms
        //     select residues with clashes            → 660 atoms
        //     select residues with purple spots       → 660 atoms
        //
        // **Every residue in the protein, silently.** The user asked for a
        // subset, the filter was discarded, and the unfiltered noun
        // resolved. A figure captioned "residues with clashes" would show
        // all of ubiquitin, and 1UBQ has no Ramachandran outliers at all —
        // `gawp-cli rama` reports 67 favoured, 7 allowed, 0 outlier.
        //
        // That is R2's exact prohibition: never a plausible wrong answer. A
        // refusal costs the user a line; this cost them the figure.
        //
        // On `show` these words are decorations and are already reported as
        // "not applied in v1". On `select` there is no legitimate `with`
        // clause in the grammar — filters are `within`, `above`, `below`,
        // `of`, `in` — so an unknown one is refused outright.
        // THE SAME CLAUSE ON `show` DREW EVERY RESIDUE.
        //
        //     show residues with clashes as sticks
        //     → decoration with clashes: not applied in v1
        //     → sticks    residues → 660 atoms
        //
        // The note is true and useless: a user reads "not applied in v1" as
        // a skipped visual flourish, not as *your selection was ignored and
        // the figure now shows the whole protein*. The sticks went on all
        // 660 atoms as though every residue clashed.
        //
        // The decorations the renderer actually handles are a CLOSED SET —
        // they are enumerated by the switch that explains each one further
        // down this file. Anything outside it is a filter the user meant or
        // a typo, and both deserve a refusal rather than a figure.
        // The list lives in `Vocab.decorations`, because it is a fact about
        // the language rather than about this executor.
        func isKnownDecoration(_ m: Modifier) -> Bool {
            // THE LAST OPERAND, NOT THE FIRST. `with yellow carbons` parses
            // to operands ["yellow", "carbons"] — my first version checked
            // `.first` and REFUSED it, breaking the one decoration §12.1's
            // own migration example depends on. Caught by running all nine.
            if let noun = m.operands.last,
               GrammarVocabulary.decorations.contains(noun) { return true }
            // Parameterised forms whose noun is inside a longer phrase:
            // `with 2 Å carve around the ligand`, `with 1.4 Å probe`.
            let c = m.canonical
            if GrammarVocabulary.decorations.contains(where: {
                c.contains($0) }) { return true }
            return c.hasPrefix("with their ")
        }
        if [.show, .colour].contains(statement.verb),
           let bad = statement.modifiers.first(where: {
               $0.kind == .withDecoration && !isKnownDecoration($0) }) {
            let noun = statement.object?.text ?? "atom"
            let why = "`\(bad.canonical)` is neither a decoration GAWP draws "
                + "nor a filter it computes. Applied as written it would "
                + "style EVERY \(noun), which is what it did until now — a "
                + "figure of the whole protein captioned as a subset. "
                + "Decorations: `with outlines`, `with <colour> carbons`, "
                + "`with N Å carve around X`. Filters: `buried`, `exposed`, "
                + "`with SASA above N`, `within N Å of X`."
            print("\(statement.verb.canonical)      \(statement.render()) "
                  + "REFUSED: \(why)", to: &stdErr)
            continue
        }

        if statement.verb == .select,
           let bad = statement.modifiers.first(where: {
               $0.kind == .withDecoration }) {
            // Hoisted: a `??` with a string literal inside an
            // interpolation does not parse, and the error names the line
            // rather than the cause.
            let noun = statement.object?.text ?? "atom"
            let why = "`\(bad.canonical)` is not a filter GAWP knows. It "
                + "would otherwise have selected EVERY \(noun) — the whole "
                + "point of the clause discarded. Computed filters that do "
                + "work: `buried`, `exposed`, `with SASA above N`, `not well "
                + "supported by density`, `within N Å of X`."
            print("select    \(statement.render()) REFUSED: \(why)",
                  to: &stdErr)
            continue
        }

        // A MEASUREMENT IN A SCRIPT MUST ACTUALLY MEASURE.
        //
        // `measure hydrogen bonds between the ligand and the protein` parsed,
        // wrote its line, and computed **nothing** — the run reported "0
        // frozen binding(s)". `MeasurementFreezing` has existed since Phase 2
        // to attach a result to its own statement, and nothing called it.
        //
        // §3: a frozen binding is "visible, indented under their own line…
        // Provenance is never hidden." A measurement whose criteria are not
        // in the script is a number a reviewer cannot check — and the
        // criteria are the whole argument, because "4 hydrogen bonds" means
        // nothing without the cut-offs that produced it.
        // §12.2's `align the mutant to wild type by their CA atoms`.
        //
        // NON-DESTRUCTIVE, per task 1.11: the alignment records a transform
        // and never moves a coordinate. The renderer applies it at draw time,
        // so `unalign` is a deletion rather than an inverse transform — which
        // is what makes "align then unalign is bitwise identical" true by
        // construction rather than by careful arithmetic.
        if statement.verb == .align,
           let object = statement.object,
           let target = statement.modifiers
               .first(where: { $0.kind == .toTarget })?.operands.first {
            let mobileName = object.text
            let refName = target
            guard let mobile = member(mobileName, in: members),
                  let reference = member(refName, in: members) else {
                // LOUD: aligning to something the script never loaded is a
                // mistake worth stopping for, not a line to skip.
                print("align     \(mobileName) to \(refName): "
                      + "\(members[mobileName] == nil ? mobileName : refName)"
                      + " was never loaded", to: &stdErr)
                continue
            }
            do {
                let a = try Aligner.align(mobile: mobile, named: mobileName,
                                          to: reference, named: refName)
                alignments[mobileName] = a
                var frozen = statement
                let chains = a.chainPairs
                    .map { "\($0.mobile)→\($0.reference)" }
                    .joined(separator: " ")
                frozen.bindings.append(FreezeBinding(
                    subject: nil,
                    resolution: String(format: "RMSD %.2f Å over %d atoms",
                                       a.rmsd, a.residuePairs.count)
                             + (chains.isEmpty ? "" : ", chains \(chains)"),
                    stamp: AssertedAnnotation.stampToday()))
                print("align     \(frozen.render())")
                for b in frozen.bindings { print("align       " + b.render()) }
                scene.apply(frozen)
                frozenBindings += 1
            } catch {
                print("align     \(mobileName) to \(refName): \(error)",
                      to: &stdErr)
            }
            continue
        }

        // ANNOTATION.md §2 LAYER ④ — the user's own assertion, frozen.
        //
        // Frozen to AUTHOR chain and number, not internal indices: indices
        // would make the freeze worthless the moment the file is re-read,
        // which is the one thing an assertion has to survive.
        // A STATEMENT THAT ARRIVES FROZEN IS NOT RE-RESOLVED.
        //
        // §6: *"replay uses the frozen binding — identical figure,
        // forever"*, and task 1.7's acceptance is "replay uses frozen
        // binding, never re-resolves".
        //
        // It re-resolved and APPENDED: a script frozen in 2020 came back
        // carrying both its own record and today's. If the structure had
        // been renumbered the two would disagree, and the script would
        // assert both — which is worse than either, because a reader cannot
        // tell which the figure used.
        //
        // `re-resolve` is the verb §6 gives for updating one, and it is the
        // only way.
        if !statement.bindings.isEmpty,
           statement.verb == .annotate || statement.verb == .measure,
           !reResolved.contains(frozenSubject(statement)) {
            print("\(statement.verb.canonical)  \(statement.render())")
            for b in statement.bindings {
                print("\(statement.verb.canonical)    " + b.render()
                      + "  (frozen; `re-resolve` to update)")
            }
            scene.apply(statement)
            frozenBindings += statement.bindings.count
            continue
        }

        if statement.verb == .annotate, let s = loaded,
           let object = statement.object,
           let name = statement.modifiers
               .first(where: { $0.kind == .asName })?.operands.first {
            // THE EXISTING TYPE, not a new one.
            //
            // I wrote a second `AssertedAnnotation` before looking, and
            // `GAWPData` already had a better one: `AssertedResidue` carries
            // `expectedCompID` so renumbering is DETECTABLE,
            // `AssertionVersion` carries the version, author and date, and
            // `AnnotationSet` is Codable so the set survives save and load.
            // The model for task 4.8 was complete; only the verb and the
            // execution were missing. **Deleted — the sixth duplication of
            // this session, and I had written a comment warning against
            // exactly this two commits earlier.**
            let engine = SelectionEngine(structure: s)
            var residues: [AssertedResidue] = []
            var unnumbered = 0
            if let selection = try? engine.resolve(object) {
                var seen = Set<Int>()
                for atom in selection.atomIndices {
                    let r = Int(s.atoms.residueIndex[atom])
                    guard r >= 0, r < s.residues.count, seen.insert(r).inserted
                    else { continue }
                    let res = s.residues[r]
                    let chain = s.chains[Int(res.chainIndex)].authAsymID
                    // A residue with no author number cannot be frozen to
                    // one, and inventing a label-sequence number in its place
                    // would make the record look author-framed when it is
                    // not. Skipped and counted, never fabricated.
                    guard let number = res.authSeqID else {
                        unnumbered += 1
                        continue
                    }
                    residues.append(AssertedResidue(
                        chain: chain, number: number,
                        expectedCompID: res.compID))
                }
            }
            let note = AssertedAnnotation(
                structureID: loadedIdentifier ?? "?",
                text: name, residues: residues)
            annotations.append(note)
            // §3's worked form: the statement, then its frozen line indented.
            let record = residues.isEmpty
                // LOUD, per R2. An assertion over nothing is the one case
                // where silence is actively harmful: the user believes they
                // have recorded something and have not.
                ? "resolved to NO residues — nothing was recorded"
                : "v\(note.version) · \(residues.count) residue(s): "
                  + residues.prefix(5)
                      .map { "\($0.expectedCompID ?? "")\($0.number)/\($0.chain)" }
                      .joined(separator: ", ")
                  + (residues.count > 5 ? " … \(residues.count - 5) more" : "")
                  + (unnumbered > 0
                     ? "; \(unnumbered) residue(s) have no author number and "
                       + "were not recorded"
                     : "")
            var frozen = statement
            // REPLACED, not appended. §6 calls `re-resolve` the way to
            // UPDATE a binding, and appending left the stale 2020 record in
            // the script beside the new one — two answers to the same
            // question, which is the state this whole mechanism exists to
            // prevent.
            frozen.bindings = [FreezeBinding(
                subject: nil, resolution: record,
                stamp: AssertedAnnotation.stampToday())]
            print("annotate  \(frozen.render())")
            for b in frozen.bindings { print("annotate    " + b.render()) }
            scene.apply(frozen)
            frozenBindings += 1
            continue
        }
        // THE COMMENT IN `evaluate` CLAIMED "the line is still written".
        // It was not: the caller was an `if let` and a nil result fell
        // through to nothing at all. A measurement a script asks for and
        // does not get must say so — that is the whole subject of §6.
        if statement.verb == .measure, let s = loaded,
           LoadDefaults.evaluate(statement, in: s,
                                 antecedent: scene.lastSelection) == nil {
            let noun = statement.object?.text ?? "that"
            print("measure   \(statement.render()) NOT MEASURED: GAWP could "
                  + "not resolve two selections for `\(noun)`. "
                  + "`measure \(noun) between X and Y` names both; "
                  + "`measure \(noun) in X` measures within one, for "
                  + "clashes, contacts and hydrogen bonds.", to: &stdErr)
            scene.apply(statement)
            continue
        }
        if statement.verb == .measure, let s = loaded,
           let result = LoadDefaults.evaluate(
               statement, in: s, antecedent: scene.lastSelection) {
            var statement = statement
            // Likewise for a measurement: `re-resolve` replaces its record.
            statement.bindings = []
            let frozen = MeasurementFreezing.freeze(statement, with: result)
            scene.apply(frozen)
            frozenBindings += frozen.bindings.count
            for line in MeasurementFreezing.scriptLines(statement,
                                                        with: result) {
                print("measure   \(line)")
            }
            continue
        }
        scene.apply(statement)

        // EVERY VERB EITHER ACTS OR SAYS WHY NOT.
        //
        // Sweeping all seventeen verbs through a script found FIVE that
        // parsed, did nothing, and said nothing:
        //
        //     compare 1ubq to 1ubi             → silent
        //     compute the secondary structure  → silent
        //     sharpen the map by −50 Å²        → silent
        //     slice the map through ATP        → silent
        //     unalign the mutant               → silent
        //
        // Two of those — `sharpen` and `slice` — are SYMMETRY_MAPS.md
        // §2.3's own backticked examples, and `compare` has a working
        // subcommand. Six separate times today the finding has been "it
        // exists somewhere a script cannot reach"; this is the structural
        // version, so the seventh is caught by the code rather than by me
        // noticing.
        //
        // The report is the verb's own, naming what it would need. Silence
        // is the one thing a script line must never produce: INTERFACE.md §0
        // lists it as PyMOL tell 7.
        switch statement.verb {
        case .use:
            // STYLE.md §10: a named, versioned, shareable look, so every
            // figure in a paper matches and a lab gets a visual identity
            // without copy-pasting `.pml` fragments between students.
            //
            // THE SHEET'S STATEMENTS ARE PRINTED AS THEY ARE APPLIED.
            //
            // One script line stands for many, which is the whole point —
            // a reader sees `use the Elora style` and can look it up. But a
            // line that silently did several things would be exactly the
            // opacity §1 forbids, so the report names every statement the
            // sheet contributed. The script stays short; the record does not.
            guard let raw = statement.object?.text else { break }
            let wanted = StyleSheetStore.nameOf(raw)
            // The type is named rather than inferred so the sheet's shape is
            // visible at the one place it is applied — and so that
            // `every public type is reachable from outside its module`
            // can see it, which it could not while inference hid the name.
            let found: StyleSheet? = StyleSheetStore.find(wanted)
            guard let sheet = found else {
                print("use       \(raw) NOT FOUND — no style sheet called "
                      + "'\(wanted)' in styles/ or the bundle", to: &stdErr)
                break
            }
            do {
                try sheet.validate(verbOf: { line in
                    (try? Canon.parse(line))?.verb.rawValue
                })
            } catch {
                print("use       \(raw) REFUSED — \(error)", to: &stdErr)
                break
            }
            print("use       \(sheet.provenanceLine)")
            for line in sheet.statements {
                guard let parsed = try? Canon.parse(line) else { continue }
                _ = scene.apply(parsed)
                print("  ↳ \(line)")
            }

        case .compare:
            // §4's table gives `compare STRUCT to STRUCT [by PROPERTY]` as a
            // v1 verb form, and two-structure scripts are in scope — §12.2
            // is a whole worked example of one.
            //
            // IT REPORTS WITHOUT MOVING ANYTHING. That is what distinguishes
            // it from `align`: a comparison states how different two things
            // are, and a user who wanted them superposed has `align` for it.
            // Conflating the two would silently move coordinates on a verb
            // whose name promises only to look.
            //
            // GRAMMAR.md §12's own `compare` example is in a trajectory
            // context — frames, a pocket CNN — which is out of v1, so only
            // the structure-to-structure form runs.
            let names = (statement.object?.text ?? "",
                         statement.modifiers
                             .first { $0.kind == .toTarget }?
                             .operands.first ?? "")
            if let a = member(names.0, in: members),
               let b = member(names.1, in: members) {
                do {
                    let al = try Aligner.align(
                        mobile: a, named: names.0, to: b, named: names.1,
                        by: .caAtoms)
                    let rmsd = String(format: "%.2f", al.rmsd)
                    let pairs = al.chainPairs
                        .map { "\($0.mobile)→\($0.reference)" }
                        .joined(separator: ", ")
                    print("compare   \(statement.render())")
                    print("compare     -> RMSD \(rmsd) Å over "
                          + "\(al.atomPairCount) CA atoms · chains \(pairs) "
                          + "[\(Aligner.today())] · reported only, "
                          + "coordinates unmoved (`align` moves them)")
                    frozenBindings += 1
                } catch {
                    print("compare   \(statement.render()) NOT RUN — "
                          + "\(error)", to: &stdErr)
                }
            } else {
                let loadedNames = memberOrder.joined(separator: ", ")
                print("compare   \(statement.render()) NOT RUN — needs two "
                      + "structures this script loaded. Loaded: "
                      + "\(loadedNames.isEmpty ? "none" : loadedNames). "
                      + "`load 1ubi as the mutant` names one.", to: &stdErr)
            }
        case .compute:
            // §4's form is `compute KIND for NOUN [over FRAME-SCOPE]`, and I
            // had tested it WITHOUT the `for` clause and concluded there was
            // nothing for it to produce. The form the spec writes is a
            // perfectly good analysis statement, and every kind in
            // ANNOTATION.md §57's layer ① is already computed somewhere.
            //
            // The frame scope is out of v1 — that needs a trajectory — so
            // only the per-structure form runs.
            let kind = (statement.object?.text ?? "").lowercased()
            // `for the protein` PARSES AS A DURATION.
            //
            // The parser gives `for X` the kind `.forDuration`, the same one
            // `spin for 2 seconds` gets — so my first version read
            // `.forTarget`, found nothing, and reported "over everything"
            // while the user had named a scope. The NUMBER was right (SASA
            // 4873 Å² matches `gawp-cli sasa`) and the scope was silently
            // the whole structure.
            //
            // Both kinds are read here, and the mis-labelling is recorded in
            // GRAMMAR.md §14 rather than fixed in the parser: `for N
            // seconds` and `for <noun>` are distinguishable on whether the
            // operand is a quantity, but changing the kind moves the
            // automaton and is the author's call, not a silent repair.
            let forNoun = statement.modifiers
                .first { $0.kind == .forTarget || $0.kind == .forDuration }?
                .operands.first
            guard let s = loaded else { break }
            let engine = SelectionEngine(structure: s)
            let sel: Selection? = forNoun.flatMap { noun in
                (try? Canon.parse("select \(noun)"))
                    .flatMap(\.object)
                    .flatMap { try? engine.resolve($0) }
            }
            switch kind {
            case let k where k.contains("sasa")
                              || k.contains("accessib"):
                let area = ShrakeRupley.compute(s)
                let total = sel.map { picked in
                    (0..<s.atomCount).filter(picked.contains)
                        .reduce(Float(0)) { $0 + area.perAtom[$1] }
                } ?? area.total
                let text = String(format: "%.0f", total)
                print("compute   SASA \(text) Å² over "
                      + "\(forNoun ?? "everything") · Shrake–Rupley, "
                      + "1.4 Å probe (water)")
            case let k where k.contains("secondary"):
                // `codes` is the per-residue array; the TYPE is not a
                // collection, which is what my first version assumed.
                let codes = DSSP.assign(s).codes
                let h = codes.filter { $0 == .alphaHelix }.count
                let e = codes.filter { $0 == .betaStrand }.count
                print("compute   secondary structure over "
                      + "\(forNoun ?? "everything") · \(h) helix, "
                      + "\(e) strand, \(codes.count - h - e) other "
                      + "(DSSP, hydrogen-bond energy)")
            case let k where k.contains("ramachandran"):
                let r = Ramachandran.summarise(Ramachandran.analyse(s))
                print("compute   Ramachandran over "
                      + "\(forNoun ?? "everything") · \(r.favoured) "
                      + "favoured, \(r.allowed) allowed, \(r.outliers) "
                      + "outlier of \(r.total)")
            default:
                print("compute   \(statement.render()) NOT RUN — v1 computes "
                      + "SASA, secondary structure and Ramachandran from a "
                      + "`compute` statement; contacts, clashes and hydrogen "
                      + "bonds come from `measure`, which freezes its "
                      + "criteria into the script. `\(kind)` is none of "
                      + "those.", to: &stdErr)
            }
        case .sharpen:
            // APPLIED NOW, for an MTZ. The refusal that used to live here
            // explained the maths — exp(−B·s²/4) — which made it obvious
            // that the maths was one factor inside a loop that already ran.
            //
            // A CCP4 map is already a map: there are no amplitudes left to
            // scale, so sharpening one would mean transforming back, and
            // that is a different operation with its own losses.
            if mapsLoaded.values.contains(where: {
                $0.pathExtension.lowercased() == "mtz" }) {
                print("sharpen   the map by \(scene.mapSharpenB) Å² — applied "
                      + "to the amplitudes before the FFT "
                      + "(exp(−B·s²/4); negative sharpens)")
            } else if !mapsLoaded.isEmpty {
                print("sharpen   \(statement.render()) NOT APPLIED — a "
                      + ".ccp4/.mrc file is already a map, with no "
                      + "amplitudes left to scale. Sharpening needs the "
                      + "reflections: load the .mtz instead.", to: &stdErr)
            } else {
                print("sharpen   \(statement.render()) NOT APPLIED — no map "
                      + "is loaded. `load refine.mtz as the map` first "
                      + "(SYMMETRY_MAPS.md §2.1).", to: &stdErr)
            }
        case .slice:
            // DRAWN NOW, so only the no-map case refuses. The refusal that
            // stood here said a slice "is a different render path from the
            // isosurface", which was true and was not the same as
            // unreachable: `InterleavedMesh` already carries a PER-VERTEX
            // colour index, so a grid of quads coloured by the density at
            // each vertex is a slice, drawn by the mesh path that works.
            //
            // The refusal also printed BESIDE the working slice for one
            // build, because implementing a verb and retiring its refusal
            // are two edits and I made only the first.
            if mapsLoaded.isEmpty {
                print("slice     \(statement.render()) NOT DRAWN — no map is "
                      + "loaded. `load refine.mtz as the map` first "
                      + "(SYMMETRY_MAPS.md §2.1).", to: &stdErr)
            }
        case .unalign:
            // IT ACTUALLY UNDOES IT NOW.
            //
            // My first version printed "nothing in this script is aligned"
            // unconditionally — and said it in a script that had just
            // aligned two structures and reported doing so. A message that
            // is false in exactly the case it matters is worse than silence,
            // because silence does not mislead.
            //
            // Task 1.11's acceptance is that align and unalign are BITWISE
            // reversible, and `alignments` is right here: dropping the entry
            // restores the mobile structure's own coordinates, since the
            // superposition is applied at render time rather than baked in.
            let who = statement.object?.text ?? ""
            let key = alignments.keys.first {
                $0.caseInsensitiveCompare(who) == .orderedSame
            }
            if let key {
                alignments.removeValue(forKey: key)
                print("unalign   \(key) — superposition dropped, original "
                      + "coordinates restored (task 1.11: bitwise reversible)")
            } else if alignments.isEmpty {
                print("unalign   \(statement.render()) NOT APPLIED — nothing "
                      + "in this script is aligned, so there is nothing to "
                      + "undo. `align X to Y` first.", to: &stdErr)
            } else {
                let names = alignments.keys.sorted().joined(separator: ", ")
                print("unalign   \(statement.render()) NOT APPLIED — `\(who)` "
                      + "is not aligned. Aligned in this script: \(names)",
                      to: &stdErr)
            }
        default:
            break
        }
    }

    // THE PROVENANCE COUNT, AFTER EXECUTION.
    //
    // The export block reports it from the parsed script, before anything
    // runs — so a script that measures printed "0 frozen binding(s)" and then
    // froze one a line later. The count a reviewer needs is the one that
    // describes the figure they are holding.
    // Counted as they are made, not scraped from the rendered script: a
    // binding attaches to the STATEMENT and renders on its own indented
    // line, so the script text does not contain it. My first version
    // searched that text for "->" and found nothing, which looked exactly
    // like the bug it was meant to fix.
    if frozenBindings > 0 {
        print("provenance \(frozenBindings) frozen binding(s) after execution")
    }

    // THE FIRST MEMBER IS THE PRIMARY, and it must be the one whose name
    // the build is given.
    //
    // `loaded` holds the LAST structure read, so a two-structure script
    // rendered the second one under the first one's name: `colour wild type`
    // reported 683 atoms, which is 1UBI's count, not 1UBQ's 660. The figure
    // then composited the second structure again, so one was drawn twice and
    // the other not at all.
    //
    // Caught by printing how many atoms each colour touched — the statement
    // alone looked right.
    let primary = memberOrder.first.flatMap { members[$0] } ?? loaded
    guard let structure = primary else {
        // WHICH of the two it is. This said "the script never says `load`"
        // about a script whose first line is `load 1abc` — the load had
        // failed, and the message sent the reader looking for a missing
        // statement that was there all along.
        let said = script.statements.contains { $0.verb == .load }
        // A MAP IS LOADED, AND IS NOT A STRUCTURE.
        //
        // The moment `load … as the map` started working, this said *"every
        // `load` in this script failed"* about a map that had just been read
        // and reported. A figure still cannot be drawn — there are no atoms —
        // but the reason is different and the remedy is different, and a
        // message that blames the load sends the user to check the path.
        if !mapsLoaded.isEmpty {
            print("no atoms — "
                  + "\(mapsLoaded.keys.sorted().joined(separator: ", ")) "
                  + "loaded as a map, and a map has no atoms to draw. "
                  + "Load a model alongside it: `load 1crn` then "
                  + "`show the map as mesh`", to: &stdErr)
            exit(2)
        }
        print(said
              ? "nothing loaded — every `load` in this script failed; see the "
                + "NOT FOUND lines above"
              : "nothing loaded — the script never says `load`", to: &stdErr)
        exit(2)
    }
    // THE ERROR, NOT A GUESS AT IT.
    //
    // `try?` discarded whatever went wrong and printed "no Metal device",
    // which sent me looking at the GPU when the fault was a typo in a Metal
    // shader: `half` is a reserved type (16-bit float), and Metal compiles at
    // RUNTIME, so a shader that will not build reaches the user as absent
    // hardware.
    //
    // A diagnostic that names the wrong subsystem costs more than a vague
    // one. This machine has a GPU; being told it did not was the single most
    // misleading message I have produced today.
    let renderer: ImpostorRenderer
    do { renderer = try ImpostorRenderer() } catch {
        print("renderer unavailable: \(error)", to: &stdErr)
        print("  (a Metal SHADER that fails to compile arrives here too — "
              + "Metal builds them at runtime, so this is not necessarily "
              + "the hardware)", to: &stdErr)
        exit(1)
    }

    // MESHED, because this writes a file. §3 item 3: "Marching cubes runs
    // only on export, when geometry is needed for a vector figure" — a PDF
    // cannot contain a raymarch.
    // THE MAP REACHES THE RENDERER.
    //
    // It was read, reported and dropped: `mapsLoaded` held a URL and nothing
    // opened it again. Loading it here rather than at `load` keeps the
    // reporting where a user expects it and the volume where it is used.
    var volume: VolumeMap?
    if let url = mapsLoaded.values.sorted(by: { $0.path < $1.path }).first,
       !["mtz"].contains(url.pathExtension.lowercased()) {
        volume = try? MapReader().read(contentsOf: url)
    } else if let url = mapsLoaded.values.sorted(by: { $0.path < $1.path })
                  .first(where: { $0.pathExtension.lowercased() == "mtz" }) {
        // An MTZ holds REFLECTIONS, so a map needs the FFT — task 4.4's
        // other half, and every piece of it was already in `gawp-cli mtz`.
        do {
            let (m, note) = try mapFromMTZ(at: url,
                                           sharpenB: scene.mapSharpenB)
            volume = m
            print("transform \(note)")
        } catch {
            // LOUD, and about the transform. §2.1's whole subject is that a
            // map you cannot trust is worse than no map.
            print("transform \(url.lastPathComponent): \(error)",
                  to: &stdErr)
        }
    }
    let state = try SceneRenderer.build(scene: scene, structure: structure,
                                        device: renderer.device,
                                        surfaces: .mesh,
                                        selfName: memberOrder.first,
                                        map: volume,
                                        mapSigma: scene.mapSigma,
                                        peers: peerSet(members, alignments: alignments),
                                        notify: { print($0) })
    var camera = Camera(isOrthographic: true)
    // ORIENT BEFORE FRAMING. The extent a camera must cover does not depend
    // on the direction it looks from; reading it the other way round would be
    // a trap to leave for later.
    camera.orient(state.visiblePoints.map { SIMD3($0.x, $0.y, $0.z) })
    // Framed on the SCREEN extents, not on a bounding sphere: every figure
    // this tool exports is 4:3 (`height = width * 0.75` below), and fitting a
    // sphere to the height left the width mostly empty.
    camera.frame(points: state.visiblePoints, aspect: 4.0 / 3.0)

    // `look at ATP` — GRAMMAR.md §12.1's WORKED EXAMPLE, which did nothing.
    //
    // The verb parsed, the script recorded it, and the camera went on framing
    // the whole structure. Framing a figure on the ligand is the daily job
    // this tool exists for: a kinase drawn whole is a grey blob, and the
    // point of the figure is the 31 atoms in the site.
    //
    // Found by rendering a script with and without the line and comparing
    // PIXELS — comparing files no longer works, because the embedded
    // provenance makes any script change a file change even when the image
    // is identical. My first attempt at this check compared files and
    // reported that all four verbs worked.
    if let target = scene.script.compactMap({ line -> Statement? in
        guard let st = try? Canon.parse(line), st.verb == .lookAt else {
            return nil
        }
        return st
    }).last, let object = target.object, let s = loaded {
        let engine = SelectionEngine(structure: s)
        if let sel = try? engine.resolve(object), sel.count > 0 {
            // THROUGH THE SHARED FRAMING, so a script and the viewport
            // cannot disagree about where `look at the ligand` points. The
            // app had no `lookAt` handling at all until this was extracted —
            // the statement worked in a script and did nothing on screen.
            guard let (centre, radius) = camera.frame(
                on: Array(sel.atomIndices), in: s) else { return }
            // §4's OPTIONAL DIRECTION. `Modifier.Kind.fromDirection` existed
            // since Phase 1 with no clause producing it, so §4's own
            // example `look at ATP from the front` did not parse — an R1
            // violation. Parsing it without turning the camera would have
            // replaced one silent no-op with another.
            var facing = ""
            if let d = target.modifiers.first(where: { $0.kind == .fromDirection }),
               let name = d.operands.first {
                camera.look(from: name)
                facing = " from the \(name)"
            }
            // AND FRAMED THE WAY THE DEFAULT VIEW IS FRAMED. `frame(on:in:)`
            // fits a bounding sphere, so `look at the ligand` left its
            // subject small in a wide margin while the default view filled
            // the frame — two framings in one tool, and the worse one
            // reached by an explicit statement. The direction has to be
            // applied first: turning the camera changes which extents face
            // the screen.
            camera.frame(points: Camera.spheres(of: Array(sel.atomIndices),
                                                in: s),
                         aspect: 4.0 / 3.0)
            print("look at   \(object.text)\(facing) · "
                  + String(format: "centre %.1f %.1f %.1f, radius %.1f Å",
                           centre.x, centre.y, centre.z, radius))
        } else {
            // LOUD: a `look at` that resolves to nothing would otherwise
            // leave the camera where it was, and the script would claim a
            // framing the figure does not have.
            print("look at   \(object.text) selects nothing — "
                  + "the camera still frames everything", to: &stdErr)
        }
    }

    let height = Int(Double(plan.pixelWidth) * 0.75)
    // The FIGURE's ground, not the app's (STYLE.md §7). A figure exported on
    // the app's dark chrome would carry a background the journal never asked
    // for and the author never chose.
    let g = figure.background == "white" ? Float(1) : Float(0.05)
    // TIER B ON EXPORT. A still figure is the case that benefits most: it is
    // looked at for longer than any viewport frame, printed at 300 dpi, and
    // the aliasing on a ribbon edge survives into the PDF. Twenty samples cost
    // nothing a user notices, because they already pressed export.
    let samples = Int(flagValue("--samples") ?? "") ?? 20
    let t0 = Date()

    // TIER C FROM A SCRIPT. `gawp-cli pathtrace` could trace a figure and the
    // figure WORKFLOW could not reach it, so a publication render was a thing
    // the renderer could do and a user could not ask for — the gap this
    // project keeps finding, one layer up from the code.
    // `with shadows` IS THE REQUEST FOR TIER C, and a spec already said so.
    //
    // The release review recorded ray tracing as blocked — *"deciding how ray
    // tracing is requested in the grammar, and none of the twenty verbs
    // covers it… no spec names a syntax for it, so it is not a build task."*
    // That was wrong, and the evidence was in GAWP's own error message:
    // **`decoration with shadows: shadows need the tier C path; use
    // --trace`.** `STYLE.md` §11's grammar delta lists `shadows` among the
    // decorations, so the syntax was named a spec ago; what was missing was
    // the wire, and the answer the tool gave pointed at a COMMAND-LINE FLAG.
    //
    // That is the part that mattered. §7 stamps provenance so a reader can
    // regenerate a figure from its script — and a figure that needs a flag
    // the script does not record is one the script cannot regenerate. The
    // flag stays as a synonym for people who already type it.
    var decorationsAsked: Set<String> = []
    for (_, set) in scene.decorations { decorationsAsked.formUnion(set) }
    let shadowsAsked = decorationsAsked.contains("shadows")
    if rest.contains("--trace") || shadowsAsked {
        if shadowsAsked {
            print("tier C    `with shadows` — tracing, because shadows are "
                  + "what tier C is for")
        }
        guard let tracer = try? RayTracedTierC(device: renderer.device) else {
            // Reported, never worked around. Falling back to the raster path
            // would hand back a different image under the same flag.
            print("this device cannot ray trace", to: &stdErr)
            exit(1)
        }
        // THE TRACED FIGURE MUST MATCH THE SCRIPT.
        //
        // The first version built the tracer from `renderAttributes()` — every
        // atom in the file — so a script saying `hide water` and
        // `show the protein as cartoon` traced a space-filling model WITH the
        // waters in it. It looked like a fine figure and was not the one the
        // script described, which is the only failure this project cannot
        // tolerate. Caught by looking at the output, not by any test.
        //
        // `SceneGPUState` already carries what is visible, in the geometry
        // tier A would draw, so the tracer reads it from there.
        var spheres: [SIMD4<Float>] = []
        var indices: [UInt8] = []
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: state.geometry.atomCount * 4)
        let col = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: state.geometry.atomCount)
        // `isVisible`, not a byte read: visibility is BIT-PACKED. Reading it
        // as bytes compiled, ran, and traced 76 atoms of 602 — the first 76,
        // not the visible ones. The count happened to equal ubiquitin's
        // residue count, which is the kind of coincidence that sends you
        // looking for a selection bug that is not there.
        for i in 0..<state.geometry.atomCount
        where state.geometry.isVisible(i) {
            spheres.append(SIMD4(pr[i * 4], pr[i * 4 + 1], pr[i * 4 + 2],
                                 pr[i * 4 + 3]))
            indices.append(col[i])
        }
        // LOUD about what tier C cannot represent. It traces spheres; a
        // cartoon or a surface is a different geometry, and tracing the atoms
        // underneath one would hand back a space-filling model under the name
        // of a ribbon — the same substitution as `as surface` drawing spheres.
        let untraceable = scene.styles.filter {
            guard let st = Style(rawValue: $0.value) else { return false }
            return st.group == .polymer || st.group == .surface
        }
        // REFUSED, not warned.
        //
        // This printed the warning and then traced anyway, handing back a
        // space-filling model under the name of a ribbon — the same
        // substitution as `as surface` drawing spheres, which R2 forbids and
        // which this project removed everywhere else. A warning above a wrong
        // figure is still a wrong figure, and it is the one a reader keeps.
        //
        // It mattered more once `with shadows` reached here: a cartoon is the
        // commonest figure in the tool, so the commonest way to ask for
        // shadows would have been the one that silently changed what the
        // picture claims.
        if !untraceable.isEmpty {
            let names = Set(untraceable.values).sorted().joined(separator: ", ")
            print("tier C    \(names) NOT traced — tier C draws spheres, and "
                  + "tracing the atoms under a ribbon would hand back a "
                  + "space-filling model under the name of one. Export "
                  + "without shadows for those.", to: &stdErr)
            exit(1)
        }
        guard !spheres.isEmpty else {
            print("nothing visible to trace — the script hides everything, "
                  + "or asks only for a representation tier C cannot draw",
                  to: &stdErr)
            exit(1)
        }
        // Palette index 0 is the renderer's default grey; 1...n are
        // `Palette.all`, so index i is `Palette.all[i - 1]`.
        var rgb: [SIMD4<Float>] = [SIMD4(0.70, 0.71, 0.74, 1)]
        for entry in Palette.all.prefix(255) {
            let c = entry.colour
            rgb.append(SIMD4(c.r, c.g, c.b, 1))
        }
        try tracer.build(positionRadius: spheres, colourIndices: indices,
                         palette: rgb)
        // THE SAME VIEW THE RASTER PATH WOULD HAVE DRAWN.
        //
        // This built a fresh camera, so a traced figure was framed on a
        // bounding sphere and pointed down whichever axis the coordinates
        // were deposited in, while the raster figure from the SAME SCRIPT was
        // oriented and framed on its screen extents. Two images of one script
        // that do not even agree about where the camera is.
        //
        // The orientation carries over; only the projection changes, because
        // tier C is a perspective tracer.
        var traceCam = camera
        traceCam.isOrthographic = false
        traceCam.frame(points: state.visiblePoints, aspect: 4.0 / 3.0)
        let traced = try renderer.renderTraced(
            tracer, camera: traceCam, width: plan.pixelWidth, height: height,
            samples: Int(flagValue("--samples") ?? "") ?? 64,
            bounces: Int(flagValue("--bounces") ?? "") ?? 3,
            denoise: !rest.contains("--no-denoise"))
        print(String(format: "tier C    %d atoms traced in %.2fs",
                     spheres.count, Date().timeIntervalSince(t0)))
        try RasterExport.writePNG(traced, dpi: plan.dpi, to: outPath)
        print("wrote     \(outPath)  \(plan.pixelWidth)×\(height) "
              + "at \(plan.dpi) dpi · spec \(stamp.version) · path traced")
        return
    }
    // §6'S MATERIAL, FROM THE SCRIPT THAT ASKED FOR IT.
    //
    // All seven rendered byte-identically: the modifier parsed,
    // `SceneState.materials` recorded it, `TierAAppearance` mapped it, and
    // the impostor shader used a fixed Lambert. §6's own example is
    // `show the protein as cartoon in waxy deep blue`.
    //
    // ONE material per figure, which is what the shader can carry — a
    // per-selection material needs a per-draw uniform. Said out loud when a
    // script asks for two, rather than letting whichever comes first win.
    let materialsAsked = Set(scene.materials.values)
    let figureMaterial = scene.inOrder(scene.materials).last
        .flatMap { Material(rawValue: $0.value) } ?? .matte
    if materialsAsked.count > 1 {
        let names = materialsAsked.sorted().joined(separator: ", ")
        print("material  \(names) — one material per figure in v1, and the "
              + "LAST wins (\(figureMaterial.rawValue)). A per-selection "
              + "material needs a per-draw uniform.", to: &stdErr)
    } else if !materialsAsked.isEmpty {
        let a = TierAAppearance(approximating: figureMaterial)
        let spec = String(format: "%.2f", a.specularStrength)
        print("material  \(figureMaterial.rawValue) — specular \(spec), "
              + "exponent \(Int(a.specularExponent))"
              + (a.posterise ? ", posterised" : ""))
    }

    // §6'S LIGHT RIG ON THE FIGURE PATH.
    //
    // STYLE.md's decision log says the five presets are "reached through
    // `--lighting`" — true of `gawp-cli raymarch` and false here, where every
    // figure is made. §14 also records that the SENTENCE form is
    // unspecified, so the flag is the only way to say it and the default is
    // §6's own `three point`.
    let lightingName = flagValue("--lighting") ?? "three point"
    guard let figureLighting = Lighting(rawValue: lightingName) else {
        let names = Lighting.allCases.map(\.rawValue).joined(separator: ", ")
        print("unknown lighting '\(lightingName)'; §6 names: \(names)",
              to: &stdErr)
        exit(2)
    }
    if figureLighting != .threePoint {
        let i = figureLighting.intensities
        print("lighting  \(figureLighting.rawValue) — key \(i.key), "
              + "fill \(i.fill), rim \(i.rim), ambient "
              + "\(figureLighting.ambient)")
    }

    var frame = try renderer.render(
        geometry: state.geometry, bonds: state.bonds, ribbon: state.ribbon,
        instances: state.instances, camera: camera,
        width: plan.pixelWidth, height: height,
        clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
        samples: samples, material: figureMaterial,
        lighting: figureLighting)

    // THE MAP CONTOUR, COMPOSITED OVER THE MODEL.
    //
    // A density figure is a model AND a contour; they cannot share the one
    // ribbon slot, so the contour is rendered as its own layer and blended —
    // the mechanism the transparency layers below already use.
    //
    // Semi-transparent, because a solid contour hides the model it is there
    // to justify. 0.45 is close to the mesh weight a crystallographer
    // expects from Coot.
    if let mapMesh = state.mapMesh, mapMesh.vertexCount > 0,
       let mapRibbon = try? RibbonMesh(device: renderer.device),
       mapRibbon.upload(vertices: mapMesh.vertices, indices: mapMesh.indices) {
        let over = try renderer.render(
            geometry: state.geometry, bonds: state.bonds, ribbon: mapRibbon,
            instances: state.instances, camera: camera,
            width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
            samples: samples)
        let blend = ImpostorRenderer.Frame.blended(frame, with: over,
                                                   alpha: 0.45)
        frame = blend.frame
        print("mesh      the map composited over the model, "
              + "\(blend.pixels) pixels — 45% so the contour does not hide "
              + "the model it justifies")
    }

    // A SURFACE OVER THE MODEL, at the transparency the script asked for.
    //
    // Task 2.13: "50% surface over cartoon correct, not approximate". Before
    // this the surface EVICTED the cartoon — they shared one mesh slot — so a
    // 50% transparent surface blended over nothing and reported `0 pixels
    // blended`.
    //
    // The alpha comes from the script's own `N% transparent` on the surface's
    // selection, defaulting to opaque. A surface asked for at 50% that
    // rendered solid would be the §1 failure in miniature: the script says
    // one thing and the figure shows another.
    if let over = state.surfaceOverModel, over.vertexCount > 0,
       let surfRibbon = try? RibbonMesh(device: renderer.device),
       surfRibbon.upload(vertices: over.vertices, indices: over.indices) {
        let asked = scene.inOrder(scene.transparency)
            .first { Style(rawValue: scene.styles[$0.key] ?? "")?.group
                        == .surface }?.value
        let alpha = 1 - (asked ?? 0)
        let layer = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: surfRibbon, instances: state.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
            samples: samples, material: figureMaterial,
            lighting: figureLighting)
        let blend = ImpostorRenderer.Frame.blended(frame, with: layer,
                                                   alpha: alpha)
        frame = blend.frame
        let pct = Int(((asked ?? 0) * 100).rounded())
        print("surface   composited over the model at \(pct)% transparent, "
              + "\(blend.pixels) pixels — task 2.13")
    }

    // THE DENSITY SLICE, as its own layer.
    //
    // Opaque, unlike the contour: a slice IS the data being shown, so
    // blending it into the model would make both unreadable. The model is
    // drawn first and the slice sits in front of it where it overlaps,
    // which is how a slice is read.
    if let sliceMesh = state.sliceMesh, sliceMesh.vertexCount > 0,
       let sliceRibbon = try? RibbonMesh(device: renderer.device),
       sliceRibbon.upload(vertices: sliceMesh.vertices,
                          indices: sliceMesh.indices) {
        let over = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: sliceRibbon, instances: state.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
            samples: samples)
        let blend = ImpostorRenderer.Frame.blended(frame, with: over,
                                                   alpha: 0.85)
        frame = blend.frame
        print("slice     composited, \(blend.pixels) pixels — 85%, because a "
              + "slice is the data rather than a decoration over it")
    }

    // EVERY OTHER STRUCTURE THE SCRIPT LOADED, COMPOSITED BY DEPTH.
    //
    // GRAMMAR.md §12.2 — "Co-crystal comparison, the daily SBDD job" — is a
    // full worked example that loads two structures. The whole script parses
    // and round-trips exactly; the second `load` used to replace the first in
    // the scene, so two structures went in and one came out, with nothing
    // said.
    //
    // Each member is rendered on its own and the frames are merged by taking
    // the nearer fragment per pixel. That reuses the entire pipeline rather
    // than teaching it about multiple structures, and depth compositing is
    // exactly correct for opaque geometry — two independently rendered opaque
    // layers merge to the same image a single pass would produce.
    //
    // THE ALIGNMENT RIDES AS AN INSTANCE TRANSFORM, which is what task 1.11's
    // non-destructive alignment means in practice: `Aligner` records a
    // transform and never moves a coordinate, and the renderer already
    // applies per-instance transforms for assemblies. Nothing here mutates a
    // structure, so `unalign` remains a deletion rather than an inverse.
    for name in memberOrder.dropFirst() {
        guard let other = members[name] else { continue }
        let extra = try SceneRenderer.build(
            scene: scene, structure: other, device: renderer.device,
            surfaces: .mesh, selfName: name, peers: peerSet(members, alignments: alignments),
            notify: { print("  \(name): \($0)") })
        var instances = extra.instances
        if let a = alignments[name] {
            instances = try InstanceTransforms(
                device: renderer.device,
                instances: [AssemblyInstance(
                    transform: a.transform, asymIDs: [],
                    provenance: "alignment onto \(a.referenceID)")])
        }
        let layer = try renderer.render(
            geometry: extra.geometry, bonds: extra.bonds,
            ribbon: extra.ribbon, instances: instances, camera: camera,
            width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
            samples: samples)
        frame = ImpostorRenderer.Frame.composited(frame, over: layer,
                                                  ground: Float(g))
        print("compose   \(name) · \(other.atomCount) atoms"
              + (alignments[name] != nil ? " (aligned)" : ""))
    }
    if samples > 1 {
        print(String(format: "settle    %d samples in %.2fs", samples,
                     Date().timeIntervalSince(t0)))
    }

    // §12.1's `60% transparent`, applied.
    //
    // `STYLE.md` §10 lists transparency in **v1**. The modifier parsed,
    // round-tripped, and the figure was byte-identical with and without it.
    //
    // TWO LAYERS, BLENDED — not alpha in the shaders. The scene is already
    // rendered per member and composited, so a transparent selection is one
    // more layer: the rest of the figure without it, then it over the top at
    // its own opacity. No shader changes, and the opaque path that 34
    // acceptance checks depend on is untouched.
    //
    // It has to be two real layers rather than a mask over the finished
    // frame, because ribbons write no atom IDs — a transparent CARTOON
    // cannot be told from what is behind it by ID.
    //
    // Correct for ONE transparent selection over opaque geometry, which is
    // what §12.1 asks for. Two overlapping transparent selections need true
    // order-independent blending, which `TransparencyPass` implements and
    // this does not — said in the output rather than left for someone whose
    // figure has two.
    for (key, fraction) in scene.inOrder(scene.transparency)
    where fraction > 0 {
        guard let object = try? Canon.parse("show \(key)").object,
              let sel = try? SelectionEngine(structure: structure)
                  .resolve(object), sel.count > 0 else {
            print("transparent \(key): selects nothing", to: &stdErr)
            continue
        }
        guard let behind = try? SceneRenderer.build(
                scene: scene, structure: structure, device: renderer.device,
                surfaces: .mesh, selfName: memberOrder.first,
                peers: peerSet(members, alignments: alignments),
                excluding: sel, notify: { _ in }),
              let front = try? SceneRenderer.build(
                scene: scene, structure: structure, device: renderer.device,
                surfaces: .mesh, selfName: memberOrder.first,
                peers: peerSet(members, alignments: alignments),
                restrictTo: sel, notify: { _ in })
        else { continue }

        let clear = MTLClearColorMake(Double(g), Double(g), Double(g), 1)
        let base = try renderer.render(
            geometry: behind.geometry, bonds: behind.bonds,
            ribbon: behind.ribbon, instances: behind.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: clear, samples: samples)
        let over = try renderer.render(
            geometry: front.geometry, bonds: front.bonds,
            ribbon: front.ribbon, instances: front.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: clear, samples: samples)
        let blend = ImpostorRenderer.Frame.blended(base, with: over,
                                                   alpha: 1 - fraction)
        frame = blend.frame
        print(String(format: "transparent %@ at %.0f%% · %d pixels blended"
                     + " (overlapping transparent selections would need OIT)",
                     key, fraction * 100, blend.pixels))
    }

    // `spin` IN A STILL EXPORT. Correct to do nothing; wrong to say nothing.
    //
    // GRAMMAR.md §4 gives `spin [about AXIS] [for N seconds]` — an ANIMATION
    // verb, and `BUILD.md` §4 puts the Timeline workspace out of scope for
    // v1. So a still export genuinely cannot honour it.
    //
    // But a script saying `spin the protein for 5 seconds` and getting a
    // static PNG with no mention is the same silent agreement as the dropped
    // statements: the command accepted an instruction it did not carry out.
    // Stated, not refused — the rest of the figure is still exactly what the
    // script asks for, so failing the export would help nobody.
    for line in scene.script {
        guard let st = try? Canon.parse(line), st.verb == .spin else {
            continue
        }
        print("spin      not applied — a still figure cannot spin. The "
              + "Timeline workspace is post-v1 (BUILD.md §4); everything "
              + "else in this script was applied.", to: &stdErr)
        break
    }

    // `label the ligand` — WHICH DREW NOTHING.
    //
    // The verb has parsed since Phase 1, `ExportContent.label` declares
    // labels a vector layer, and §8's minimum-legible-type check runs on
    // every export *for labels*. A script could say `label the ligand`, pass
    // the 5 pt check, and produce a figure with no text on it.
    var placedLabels: [LabelRenderer.Placed] = []
    do {
        // THE PRIMARY, not whatever was read last.
        //
        // `loaded` holds the last structure, so §12.2's `label them` — where
        // "them" is `residues of the mutant that moved…` — was resolved
        // against wild type, correctly found nothing there, and drew no
        // label. The same mistake the colour path made, in a second place.
        let s = structure
        var engine = SelectionEngine(structure: s)
        engine.selfName = memberOrder.first ?? s.id
        engine.peers = peerSet(members, alignments: alignments)
        let aspect = Float(plan.pixelWidth) / Float(height)
        let vp = camera.viewProjection(aspect: aspect)
        // From the SCENE's resolved keys, not the raw script lines.
        //
        // Parsing the line gave `them` to the engine, which cannot resolve a
        // pronoun — so `label them with their names` was the one §12.2
        // statement still silent after the pronoun register landed.
        for key in scene.labelled {
            guard let parsed = try? Canon.parse("show \(key)"),
                  let object = parsed.object,
                  let sel = try? engine.resolve(object), sel.count > 0
            else { continue }
            var sum = SIMD3<Float>(repeating: 0)
            for i in sel.atomIndices {
                sum += SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            }
            let centroid = sum / Float(sel.count)
            // The label's TEXT is the residue it names where that is one
            // residue, and the phrase otherwise. "ATP355" tells a reader
            // more than "the ligand", and it is what the caption will say.
            let residues = Set(sel.atomIndices.map {
                Int(s.atoms.residueIndex[$0])
            })

            // `with their names`: one label per residue, at each residue's
            // own centroid. A single label on a six-residue selection names
            // none of them, which is why §12.2 asks for the names.
            if scene.labelEachResidue.contains(key) {
                var drawn = 0
                for r in residues.sorted() where r < s.residues.count {
                    let atoms = sel.atomIndices.filter {
                        Int(s.atoms.residueIndex[$0]) == r
                    }
                    guard !atoms.isEmpty else { continue }
                    var sum = SIMD3<Float>(repeating: 0)
                    for i in atoms {
                        sum += SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
                    }
                    let res = s.residues[r]
                    let text = "\(res.compID)"
                        + (res.authSeqID.map(String.init) ?? "")
                    if let placed = LabelRenderer.place(
                        text, at: sum / Float(atoms.count),
                        viewProjection: vp,
                        width: plan.pixelWidth, height: height) {
                        placedLabels.append(placed)
                        drawn += 1
                    }
                }
                print("label     \(drawn) of \(residues.count) residues "
                      + "named" + (drawn < residues.count
                                   ? " (the rest are outside the frame)" : ""))
                continue
            }
            let text: String
            if residues.count == 1, let r = residues.first,
               r >= 0, r < s.residues.count {
                let res = s.residues[r]
                text = "\(res.compID)\(res.authSeqID.map(String.init) ?? "")"
            } else {
                text = object.text
            }
            if let placed = LabelRenderer.place(
                text, at: centroid, viewProjection: vp,
                width: plan.pixelWidth, height: height) {
                placedLabels.append(placed)
                print("label     \(text) at "
                      + String(format: "%.0f,%.0f", placed.at.x, placed.at.y))
            } else {
                // LOUD: a label whose anchor is off-screen is dropped, and a
                // script that says `label X` while the figure shows no label
                // must say why.
                print("label     \(text) is outside the frame — not drawn",
                      to: &stdErr)
            }
        }
    }

    // §4 RULE ②: the legend. A property-coloured figure without a scale is
    // uninterpretable, and every one this project has produced went out
    // without one.
    var pixels = frame.colour

    // §3's DECORATIONS: applied, or said to be unapplied.
    //
    // Six of them were silent no-ops — the statement parsed, round-tripped,
    // and the figure came out pixel-identical. Some are legitimately nothing
    // in context (`with hydrogens` on a structure that has none, `with
    // arrows` on sticks), and that is worth SAYING rather than leaving a
    // reader to wonder which.
    // `shadows` is not among them: it routed to tier C above and returned.
    let decorationsSeen = decorationsAsked
    if decorationsSeen.contains("outlines") {
        let drawn = OutlinePass.apply(to: &pixels, depth: frame.depth,
                                      width: plan.pixelWidth, height: height)
        print("outlines  \(drawn) edge pixels (cel-shaded edges, STYLE.md §3)")
    }
    // HATCHING BEFORE OUTLINES WOULD BE WRONG, and the order is the only
    // thing to get right here: an outline is the subject's edge, and hatching
    // drawn over it would break the line into dashes. Outlines last is also
    // how the idiom works on paper — the pen goes round the shape, then fills
    // it.
    if decorationsSeen.contains("hatching") {
        let inked = HatchPass.apply(to: &pixels, depth: frame.depth,
                                    width: plan.pixelWidth, height: height,
                                    dpi: plan.dpi)
        print("hatching  \(inked) inked pixels at \(plan.dpi) dpi "
              + "(interior shading as line density, STYLE.md §3)")
    }
    for word in decorationsSeen.sorted() where word != "outlines"
        && word != "hatching" && !word.hasSuffix("carbons") {
        // Each of these has a reason it does nothing here, and the reason is
        // what a user needs — not silence.
        let why: String
        switch word {
        case "hydrogens":
            let h = (0..<structure.atomCount)
                .filter { structure.atoms.elementZ[$0] == 1 }.count
            why = h == 0
                ? "this structure models no hydrogens, so there are none to show"
                : "\(h) hydrogens are already shown"
        case "labels":
            why = "use `label <selection>`, which draws one"
        case "arrows":
            why = "strand arrows are drawn by the cartoon itself"
        case "sidechains":
            why = "use `show sidechains … as sticks`, which draws them"
        case "flat sheets":
            // TRUE, where "not applied in v1" was not. Sheets are smoothed
            // at 0.55 on every cartoon, which is PyMOL's own
            // `cartoon_flat_sheets` being on by default.
            why = "sheets are already flattened on every cartoon — smoothing "
                + "0.55, as PyMOL's `cartoon_flat_sheets` is on by default"
        case let w where Decoration(decorationWord: w) != nil:
            // THESE ONES ARE DRAWN, so the line that used to say "not
            // applied in v1" would now be the plausible wrong answer R2
            // forbids — a true-sounding note that the figure contradicts.
            // DOES IT APPLY TO THE STYLE THAT WAS ACTUALLY DRAWN?
            //
            // `Decoration.applies(to:)` and `inapplicableDecorations` have
            // existed since Phase 2, with a doc comment promising a mismatch
            // is "reported rather than dropped, so a statement that cannot
            // mean what it says is caught" — and **nothing in `Sources`
            // called either one**. Three tests asserted the answer and no
            // user ever saw it. `show the protein as spheres with filled
            // bases` is exactly a statement that cannot mean what it says.
            //
            // `state.ribbonStyle` is only meaningful when a ribbon was built:
            // it defaults to `.cartoon`, so reading it for a figure drawn as
            // spheres would report the style the figure does NOT have.
            let decoration = Decoration(decorationWord: w)
            if w.hasPrefix("without base") {
                why = "no bases drawn — PyMOL's two zeroes, ChimeraX's "
                    + "`nucleotides atoms`"
            } else if let geo = state.ribbonGeometry {
                let style = state.ribbonStyle
                if let decoration, !decoration.applies(to: style) {
                    why = "`\(decoration.describing)` applies to `as cartoon` "
                        + "and `as ribbon`; this figure is drawn `as "
                        + "\(style.rawValue)`, which draws no bases at all"
                } else if geo.baseCount == 0 {
                    why = "this structure has no nucleic acid, so there are "
                        + "no bases to draw"
                } else {
                    why = "applied — the `ladder` line above says which "
                        + "shape, how many bases, and the widest gap to the "
                        + "strand"
                }
            } else if w.contains("base") || w.contains("ring fill") {
                why = "this figure draws no cartoon, so it has no bases — a "
                    + "base option applies to `as cartoon` and `as ribbon`"
            } else {
                why = "applied to the cartoon"
            }
        case let w where w.hasSuffix("probe"):
            // NOT in §10's v1 list, and the reason matters: the probe radius
            // changes what the surface IS, not how it looks. 1.4 Å is water,
            // which is what "solvent-excluded" means — a figure made with
            // another probe is a different claim about the molecule, and
            // GAWP will not make it silently.
            why = "the probe radius is fixed at 1.4 Å — water — because that "
                + "is what a solvent-excluded surface means. Another probe "
                + "is a different claim about the molecule, and `with probe` "
                + "is not in STYLE.md §10's v1 list"
        default:
            why = "not applied in v1"
        }
        // `without arrows` IS the phrase; prefixing it with `with` printed
        // "decoration with without bases", which is not a thing anyone said.
        let phrase = word.hasPrefix("without ") ? word : "with \(word)"
        print("decoration \(phrase): \(why)", to: &stdErr)
    }

    if let legend = state.legend {
        // 7 pt, checked against §8 rather than assumed. The exporter already
        // refuses a label below the minimum; its own legend must not be the
        // one thing that bypasses the check.
        let legendPoints = 7.0
        LegendRenderer.draw(legend, into: &pixels,
                            width: plan.pixelWidth, height: height,
                            points: legendPoints, dpi: plan.dpi,
                            dark: figure.background != "white")
        // Labels AFTER the legend, so a label never lands under the chip —
        // the legend is placed in a corner by rule and a label lands wherever
        // its atoms are, so whichever is drawn second wins, and the label is
        // the one carrying information about the structure.
        LabelRenderer.draw(placedLabels, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           points: 7, dpi: plan.dpi,
                           dark: figure.background != "white")
        let legibility = TypeLegibility(
            labelPoints: legendPoints, preset: preset,
            composedWidthMillimetres: preset.widthMillimetres)
        print("legend    \(legend.title), \(legend.entries.count) entries, "
              + String(format: "%.1f pt", legibility.finalPoints)
              + (legibility.isLegible ? "" : " — BELOW THE MINIMUM"))
    }
    // The pixel overload, with the order stated: the frame is BGRA, which is
    // what the renderer produces and what the `Frame` overload assumes
    // internally. Saying it here rather than rebuilding a `Frame` keeps the
    // legend composite out of the renderer's own type.
    // §8's HYBRID EXPORT, when the script asks for a PDF.
    //
    // `ExportPlan` has reported `vector: cartoon, label · raster: surface` on
    // every export since Phase 2, and THERE WAS NO PDF WRITER AT ALL — a
    // layer split announced and never honoured, which is the
    // plausible-wrong-answer R2 forbids.
    // THE SCRIPT'S `as FORMAT`, NOT JUST THE OUTPUT PATH'S EXTENSION.
    //
    // The export chose PDF-or-PNG from `--out`'s suffix and ignored the
    // script's own clause entirely. So `export as svg` wrote a PNG,
    // `export as png` to an `.pdf` path wrote a PDF, and in both cases the
    // script said one thing and the file was another — §1 makes the script
    // the state, and here the filename was.
    //
    // §14 defines `FORMAT := png | pdf | svg | tiff`. TIFF is written now;
    // SVG is refused, because a raster named `.svg` sent to a journal that
    // asked for vector is the most expensive silent wrong answer this
    // exporter could produce.
    let askedFormat = script.statements
        .filter { $0.verb == .export }
        .compactMap { st -> String? in
            st.modifiers.first { $0.kind == .asName }?.operands.first
        }
        .last { ["png", "pdf", "svg", "tiff"].contains($0.lowercased()) }
    if let asked = askedFormat?.lowercased() {
        let onDisk = (outPath as NSString).pathExtension.lowercased()
        if asked == "svg" {
            print("export    `as svg` NOT WRITTEN — GAWP has a vector writer "
                  + "(it is what `.pdf` uses) and no SVG container for it. "
                  + "Until there is one, writing a PNG under an `.svg` name "
                  + "would be a raster sent to a journal that asked for "
                  + "vector. Use `export as pdf`, which is vector for "
                  + "cartoon and label layers.", to: &stdErr)
            exit(2)
        }
        if !onDisk.isEmpty, onDisk != asked {
            // THE PATH WINS, AND SAYS SO — my first version had the script
            // win, on §1 grounds, and that was the wrong reading.
            //
            // §1 governs SCENE state: what is shown, coloured, measured.
            // A destination is not scene state, and this codebase already
            // settled the analogous case — `--export nature-single-column`
            // overrides the script's `at 1200x900` and announces it,
            // "because it is what the journal requires".
            //
            // By that precedent `--out figure.pdf` means a PDF, and a user
            // who types it should get one. Two Phase 4 audit checks caught
            // the inversion within a minute: both pass scripts saying
            // `as png` to `--out *.pdf` and expect vector output.
            print("export    the script says `as \(asked)` and --out names "
                  + "`.\(onDisk)`; the PATH wins, writing \(onDisk) — the "
                  + "same way `--export` overrides `at WxH`", to: &stdErr)
        }
    }
    // The path decides, falling back to the script's clause when `--out`
    // carries no extension to decide with.
    let onDiskExt = (outPath as NSString).pathExtension.lowercased()
    let effectiveFormat = onDiskExt.isEmpty
        ? (askedFormat?.lowercased() ?? "png") : onDiskExt
    if effectiveFormat == "pdf" {
        let record = FigureProvenance(
            script: scene.script.joined(separator: "\n"),
            stamp: stamp, application: "GAWP", created: Date())
        let aspect = Float(plan.pixelWidth) / Float(height)
        var facets: [VectorExport.Facet] = []
        if let geo = state.ribbonGeometry, !geo.isEmpty {
            // THE SAME TABLE THE GPU SAMPLES, not a reconstruction of it.
            // `PaletteTexture.indices()` is what the shader reads through its
            // 1D texture, index 0 reserved for "the style's default colour" —
            // so the PDF's colours are the raster's colours by construction
            // rather than by coincidence.
            let palette = PaletteTexture.indices()
            let indices = state.ribbonResidueColours
            facets = VectorExport.facets(
                geo, viewProjection: camera.viewProjection(aspect: aspect),
                view: camera.viewMatrix,
                // THE STYLE THE SCENE ACTUALLY BUILT. Omitting this took the
                // `.cartoon` default, so a trace printed as a cartoon.
                style: state.ribbonStyle,
                // AND THE OPTIONS IT BUILT WITH, for the same reason. The
                // base shape is part of the drawing, not of the renderer.
                options: state.ribbonOptions,
                colourFor: { residue in
                    let r = Int(residue)
                    let slot = r >= 0 && r < indices.count ? indices[r] : 0
                    let c = palette[min(Int(slot), palette.count - 1)]
                    return SIMD3<Double>(Double(c.r), Double(c.g),
                                         Double(c.b))
                })
        }
        // TASK 4.2 — MARCHING CUBES, ON EXPORT ONLY.
        //
        // The interactive renderer raymarches the surface and never builds a
        // mesh, because it does not need one. A vector figure does: a
        // raymarched surface has no path to emit. So the mesh is built HERE,
        // at export, from the same `SparseSDF` the raymarcher used — which is
        // what stops the printed surface and the one on screen from being
        // two different surfaces.
        // The mesh the scene ALREADY built, not a second one.
        //
        // My first version called `MarchingCubes.mesh` again here. The scene
        // meshes the surface on the export path already — that IS task 4.2's
        // "on export only" — and it then threw the triangles away after
        // uploading them. Meshing twice would have been the seventh
        // duplication of this session, and the two could have disagreed.
        var surfaceFacets: [VectorExport.Facet] = []
        if let mesh = state.surfaceMesh, !mesh.indices.isEmpty {
            let palette = PaletteTexture.indices()
            let c = palette[min(Int(state.surfacePaletteIndex),
                                palette.count - 1)]
            surfaceFacets = VectorExport.facets(
                interleaved: mesh,
                viewProjection: camera.viewProjection(aspect: aspect),
                view: camera.viewMatrix,
                colour: SIMD3<Double>(Double(c.r), Double(c.g), Double(c.b)))
        }

        // THE RASTER LAYER CARRIES ONLY WHAT HAS NO PATH TO EMIT.
        //
        // The first version embedded the FULL rendered frame underneath the
        // vector cartoon — so the cartoon was in the file twice, once as
        // paths and once as pixels of itself. A PDF that claims a vector
        // cartoon while carrying a raster of the same cartoon is the claim
        // R2 forbids, just better hidden than the missing writer was.
        //
        // So the raster layer is re-rendered WITHOUT the ribbon. If nothing
        // else is visible, there is no raster layer at all and the figure is
        // pure vector.
        let visibleAtoms = state.geometry.visibleCount
        // A SURFACE IS NO LONGER A REASON TO RASTERISE. It was, until
        // marching cubes ran at export — which is the whole of task 4.2.
        let needsRaster = visibleAtoms > 0
            || (state.surfaceField != nil && state.surfaceMesh == nil)
        var rasterPixels: [UInt8] = []
        if needsRaster {
            let bare = try renderer.render(
                geometry: state.geometry, bonds: state.bonds, ribbon: nil,
                instances: state.instances, camera: camera,
                width: plan.pixelWidth, height: height,
                clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
                samples: samples)
            rasterPixels = bare.colour
        }
        try VectorExport.writePDF(
            raster: needsRaster ? rasterPixels : nil,
            rasterWidth: needsRaster ? plan.pixelWidth : 0,
            rasterHeight: needsRaster ? height : 0,
            facets: surfaceFacets + facets, legend: state.legend,
            widthMillimetres: Double(preset.widthMillimetres),
            heightMillimetres: Double(preset.widthMillimetres)
                * Double(height) / Double(plan.pixelWidth),
            provenance: record, to: outPath)
        print("layers    vector: \(facets.count) cartoon facets"
              + (surfaceFacets.isEmpty ? ""
                 : ", \(surfaceFacets.count) surface facets")
              + (state.legend != nil ? ", legend text" : "")
              + (needsRaster
                 ? " · raster: \(visibleAtoms) atoms"
                   + (state.surfaceField != nil ? " + surface" : "")
                 : " · raster: none — this figure is entirely vector"))
        print("wrote     \(outPath)  "
              + String(format: "%.1f×%.1f mm",
                       Double(preset.widthMillimetres),
                       Double(preset.widthMillimetres) * Double(height)
                           / Double(plan.pixelWidth))
              + " · spec \(stamp.version) · hybrid PDF")
        return
    }

    // A figure with labels and no legend still gets its labels: the draw
    // above sits inside the legend branch, which is where the pixel buffer
    // is already open.
    if state.legend == nil, !placedLabels.isEmpty {
        LabelRenderer.draw(placedLabels, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           points: 7, dpi: plan.dpi,
                           dark: figure.background != "white")
    }

    // THE SCRIPT TRAVELS WITH THE FIGURE. A PNG and its script can be
    // separated by one drag into a folder; embedded, they cannot.
    let record = FigureProvenance(
        script: scene.script.joined(separator: "\n"),
        stamp: stamp, application: "GAWP", created: Date())
    if !record.keysFit(.png) {
        // Reported, not truncated. A PNG keyword silently truncates past 79
        // characters, and a half-written provenance block is worse than none
        // because it looks complete.
        print("provenance keys do not fit a PNG — not embedded", to: &stdErr)
    }
    // TIFF when the script asked for it, PNG otherwise.
    let container: RasterExport.Container =
        effectiveFormat == "tiff" ? .tiff : .png
    // AS A COLOUR-BLIND READER SEES IT.
    //
    // `STYLE.md` §9: ~8% of men have red–green CVD, and the standard
    // red/green apo-holo figure is illegible to them. The author cannot tell
    // — the colours look fine to them — so the only way to find out is to
    // look through the other eye.
    //
    // THE SIMULATED FILE IS NOT THE FIGURE, and says so twice: in the message
    // here and in the embedded provenance, which records the simulation as
    // part of what produced the file. A checking artefact that could be
    // mistaken for the figure would be worse than no check, because it would
    // put colours in a paper that nobody chose.
    if let name = flagValue("--simulate") {
        guard let kind = ColourVision(rawValue: name.lowercased()) else {
            let known = ColourVision.allCases.map(\.rawValue)
                .joined(separator: ", ")
            print("error: --simulate \(name) is not one of \(known)",
                  to: &stdErr)
            exit(2)
        }
        for i in stride(from: 0, to: pixels.count, by: 4) {
            // BGRA, as the renderer writes it.
            let out = kind.simulate(r: Float(pixels[i + 2]) / 255,
                                    g: Float(pixels[i + 1]) / 255,
                                    b: Float(pixels[i]) / 255)
            pixels[i + 2] = UInt8(max(0, min(255, out.r * 255)).rounded())
            pixels[i + 1] = UInt8(max(0, min(255, out.g * 255)).rounded())
            pixels[i] = UInt8(max(0, min(255, out.b * 255)).rounded())
        }
        print("simulate  \(kind.displayLabel) — THIS FILE IS A CHECK, not "
              + "the figure. The colours in it are not the ones the script "
              + "asks for.")
    }

    if container == .tiff {
        print("export    tiff — no embedded script, so this figure is NOT "
              + "regenerable; `iTXt` is PNG's own structure. Export png or "
              + "pdf for a figure a reviewer can replay.", to: &stdErr)
    }
    try RasterExport.writePNG(rgba: pixels, width: plan.pixelWidth,
                              height: height, dpi: plan.dpi, order: .bgra,
                              provenance: record.keysFit(.png) ? record : nil,
                              container: container,
                              to: outPath)
    // THE CONTAINER, IN THE LINE THAT CLAIMS THE WRITE.
    //
    // It was computed and never passed, so `export as tiff` still produced
    // PNG bytes — and the first version of this fix reported success anyway,
    // which is the same defect I had just come here to repair. The export
    // line now names what was actually written.
    print("wrote     \(outPath)  \(plan.pixelWidth)×\(height) "
          + "at \(plan.dpi) dpi · \(container.rawValue) · "
          + "spec \(stamp.version)")
}



/// Resolves an accession against the committed fixtures.
@MainActor
func locateStructure(_ name: String) -> URL? {
    let fm = FileManager.default
    // A QUOTED PATH IS STILL A PATH.
    //
    // `load "fixtures/cif/1ubq.cif"` canonicalises correctly and then **never
    // loaded**: the quotes reached `FileManager`, which looked for a file
    // whose name begins with one. So the only way to open a file by path was
    // to write it unquoted, which the grammar does not accept for a path with
    // a space in it — and every GAWP script in the wild that names a file
    // reported NOT FOUND. Found while routing the app's new ⌘O through a
    // `load` statement, which is the first thing that ever wrote one.
    let lower = name.lowercased()
        .replacingOccurrences(of: "structure ", with: "")
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    // CASE IS PRESERVED FOR THE PATH. `lower` exists so an accession can be
    // written `1UBQ`; a filesystem path lowercased is a different path on any
    // case-sensitive volume, and silently so.
    let asTyped = name
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    let readable = StructureFile.readableExtensions
    if lower.contains("/") || readable.contains(where: {
        lower.hasSuffix(".\($0)")
    }) {
        for candidate in [asTyped, lower] {
            let u = URL(fileURLWithPath:
                            (candidate as NSString).expandingTildeInPath)
            if fm.fileExists(atPath: u.path) { return u }
        }
    }
    let root = URL(fileURLWithPath: fm.currentDirectoryPath)
    for sub in ["fixtures/cif", "fixtures/pdb", "fixtures"] {
        // EVERY READABLE EXTENSION, not just `.cif`. `1ubq.bcif` sat in
        // `fixtures/cif` unreachable by name because this only ever tried one.
        for ext in readable {
            let u = root.appendingPathComponent(sub)
                .appendingPathComponent("\(lower).\(ext)")
            if fm.fileExists(atPath: u.path) { return u }
        }
    }
    return nil
}

/// Runs a `.gawp` file to a figure through the same path `run` takes.
///
/// Exists so `regenerate` does not build a second export path. A regeneration
/// that took a DIFFERENT path to the original would prove nothing about the
/// original — and a second copy of this plumbing would be the sixth
/// duplication of the session.
@MainActor
func runScript(path: String, exportPreset: String,
               outPath: String) throws {
    let text = try String(contentsOfFile: path, encoding: .utf8)
    let script = try Script.parse(text)
    guard let preset = JournalPreset.allCases.first(where: {
        $0.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
            .hasPrefix(exportPreset.lowercased())
    }) else { throw ScriptRunFailure.unknownPreset(exportPreset) }

    var figure = FigureAppearance()
    figure.background = "white"
    let labels = script.statements.contains { $0.verb == .label } ? [7.0] : []
    let plan = try Exporter.plan(ExportRequest(
        preset: preset,
        composedWidthMillimetres: preset.widthMillimetres,
        labelPoints: labels,
        contents: [.cartoon, .label, .surface]))
    let stamp = ScriptStamp(locale: script.locale, authoredWith: nil)
    try executeScript(script, to: outPath, plan: plan, preset: preset,
                      figure: figure, stamp: stamp)
}

enum ScriptRunFailure: Error, CustomStringConvertible {
    case unknownPreset(String)
    var description: String {
        switch self {
        case .unknownPreset(let p): "unknown export preset: \(p)"
        }
    }
}

/// §2.1's own report line, for a map loaded by a script.
///
/// *"Auto-detect conventional PHENIX/REFMAC column names, state the choice,
/// freeze it."* The detector and the reader both existed and were exercised
/// by `gawp-cli mtz`; nothing connected them to `load`.
func describeMap(at url: URL, ext: String) throws -> String {
    if ext == "mtz" {
        let mtz = try MTZReader().read(contentsOf: url)
        // BOTH KINDS ARE REPORTED, because §2.1's trap is choosing the wrong
        // one silently: `FWT/PHWT` is 2mFo-DFc and `DELFWT/PHDELWT` is the
        // difference map, and a user looking at the wrong one has no
        // indication at all.
        var parts: [String] = []
        for kind in [MapKind.twoFoFc, .difference] {
            if let pairing = try? MTZColumnDetector.detect(in: mtz,
                                                           wanting: kind) {
                parts.append(pairing.describe(
                    resolution: mtz.resolutionRange.high, gridSpacing: nil))
            }
        }
        guard !parts.isEmpty else {
            return "\(mtz.reflectionCount) reflections, but NO usable "
                 + "amplitude/phase column pair — columns are "
                 + "\(mtz.columnLabels.joined(separator: " "))"
        }
        return parts.joined(separator: "  ·  ") + "   [frozen]"
    }
    let v = try MapReader().read(contentsOf: url)
    let cell = String(format: "%.1f×%.1f×%.1f Å",
                      v.cellLengths.a, v.cellLengths.b, v.cellLengths.c)
    let stats = String(format: "min %.3f, max %.3f, mean %.3f",
                       v.minValue, v.maxValue, v.meanValue)
    return "\(v.columns)×\(v.rows)×\(v.sections) grid over \(cell), "
         + "\(stats)   [frozen]"
}

/// An MTZ as a map: reflections, columns, FFT.
///
/// TASK 4.4'S OTHER HALF. The column detection reached `load` and said so,
/// and then I printed *"v1 does not run the FFT from a script"* — which was
/// true and need not have been. Every piece was already in
/// `gawp-cli mtz`: `MTZReader.reflections` reads the rows,
/// `StructureFactors.reflections` pairs them with the detected columns, and
/// `StructureFactors.transform` returns a `VolumeMap` outright.
///
/// It existed in a subcommand and nowhere a script could reach, which is the
/// third time today that exact sentence has been the finding.
///
/// `grid` is the sampling along *a*; the other two follow the cell so voxels
/// stay roughly cubic. 24 is enough to see a contour and cheap enough to run
/// in a figure script — `StructureFactors` refuses a transform whose term
/// count would take minutes rather than guessing a coarser grid.
func mapFromMTZ(at url: URL, kind: MapKind = .twoFoFc,
                grid: Int = 24,
                sharpenB: Float = 0) throws -> (map: VolumeMap, note: String) {
    let data = try Data(contentsOf: url)
    let mtz = try MTZReader().read(data)
    let pairing = try MTZColumnDetector.detect(in: mtz, wanting: kind)
    let rows = try MTZReader().reflections(
        data, columns: mtz.columns.count, count: mtz.reflectionCount)
    let reflections = StructureFactors.reflections(
        from: rows, columns: mtz.columns, pairing: pairing)
    let sampling = (x: grid,
                    y: max(4, Int(Float(grid) * mtz.cellLengths.b
                                  / mtz.cellLengths.a)),
                    z: max(4, Int(Float(grid) * mtz.cellLengths.c
                                  / mtz.cellLengths.a)))
    let map = try StructureFactors.transform(
        reflections: reflections, cell: mtz.cellLengths,
        sampling: sampling, spaceGroup: mtz.spaceGroupNumber,
        sharpenB: sharpenB)
    let note = "\(pairing.describe(resolution: mtz.resolutionRange.high, gridSpacing: nil))"
        + " · FFT \(sampling.x)×\(sampling.y)×\(sampling.z) from "
        + "\(reflections.count) reflections"
        + (sharpenB != 0 ? " · sharpened \(sharpenB) Å²" : "")
        + "   [frozen]"
    return (map, note)
}
