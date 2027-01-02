// Running a .gawp script to produce the figure it describes.
//
// `run` validated a script and printed "ok — 4 statements". `render` took a
// single statement. So THE WORKFLOW THE WHOLE TOOL EXISTS FOR — a .gawp script
// in, a figure out — did not exist. INTERFACE.md §3 calls the script "the
// artifact handed to a reviewer"; a reviewer had no way to hand it back.

import GAWPMigrate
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
///
/// **THAT SENTENCE WAS TRUE OF THIS BINARY ONLY.** `StructureSet` did an
/// exact match, so the app answered "both must be loaded first" about two
/// structures it had just loaded, while the CLI resolved them here and
/// carried on. The rule now lives on `StructureSet`, which both binaries
/// share; this stays because the CLI holds its members in a plain
/// dictionary rather than a `StructureSet`, and it applies the SAME three
/// cases in the same order.
func member(_ name: String, in members: [String: Structure]) -> Structure? {
    let n = name.lowercased()
    if let m = members[n] { return m }
    if n.hasPrefix("the "), let m = members[String(n.dropFirst(4))] {
        return m
    }
    if let m = members["the " + n] { return m }
    return memberKey(name, in: members).flatMap { members[$0] }
}

/// `load ~/data/1atp.cif` is keyed by what was typed, which is a path;
/// `align 1ubq to 1atp` then said *1atp was never loaded* about a
/// structure the report had just counted the atoms of. A file answers to
/// its own name — when exactly one loaded file has it.
private func stemKey(_ n: String, in members: [String: Structure]) -> String? {
    let hits = members.keys.filter {
        $0.contains("/") || $0.contains(".")
    }.filter {
        (($0 as NSString).lastPathComponent as NSString)
            .deletingPathExtension.lowercased() == n
    }
    return hits.count == 1 ? hits[0] : nil
}

/// The KEY `member(_:in:)` matched, for callers that must write back.
///
/// `StructureSet.canonicalName` is the same rule for the app's store, and
/// says why it exists there: `align`, `record` and `unalign` all key on it
/// and would otherwise re-derive the rule and get it subtly different. The
/// first caller here is the per-residue RMSD annotation, which has to put
/// the result back on the member it came from — and `members[mobileName]`
/// is nil whenever the script wrote `align the mutant to wild type`.
func memberKey(_ name: String, in members: [String: Structure]) -> String? {
    let n = name.lowercased()
    if members[n] != nil { return n }
    if n.hasPrefix("the "), members[String(n.dropFirst(4))] != nil {
        return String(n.dropFirst(4))
    }
    if members["the " + n] != nil { return "the " + n }
    return stemKey(n.hasPrefix("the ") ? String(n.dropFirst(4)) : n,
                   in: members)
}

/// Where the `matte` run of `executeScript` leaves its frame.
final class MatteBox {
    var pixels: [UInt8] = []
}

/// Where a movie's frame is left, finished — furniture, legend and all —
/// by a run that writes no file. See `writeSpinMovie`.
final class MovieFrameBox {
    var pixels: [UInt8] = []
    var width = 0
    var height = 0
}

/// How far a movie's frame has turned from the figure the script leaves.
struct SpinTurn {
    let axis: SIMD3<Float>
    let degrees: Double
}

/// Runs something with nothing printed: the second render of a transparent
/// figure reports everything the first already has.
enum Quietly {
    static func run(_ body: () throws -> Void) rethrows {
        fflush(stdout); fflush(stderr)
        let out = dup(1), err = dup(2)
        let null = open("/dev/null", O_WRONLY)
        dup2(null, 1); dup2(null, 2); close(null)
        defer {
            fflush(stdout); fflush(stderr)
            dup2(out, 1); dup2(err, 2); close(out); close(err)
        }
        try body()
    }
}

@MainActor
func executeScript(_ script: Script, to outPath: String,
                   plan: ExportPlan, preset: JournalPreset,
                   figure figureIn: FigureAppearance,
                   stamp: ScriptStamp,
                   reportParity: Bool = false,
                   // **`--annotate` FETCHES WHAT THE READER CANNOT COMPUTE.**
                   //
                   // Off by default, and that is not timidity: `ci.sh`
                   // renders figures through this function, and `BUILD.md`
                   // R7 is *"No network in tests. Fixtures are committed."*
                   // Default-on would have put a KLIFS request in the
                   // middle of the gate. See `FamilyAnnotations`.
                   annotate: Bool = false,
                   // **`--bare` LEAVES THE FURNITURE TO WHOEVER SHOWS IT.**
                   //
                   // The scale bar below is inked for the preset's ground,
                   // which is white. Composited into the app's dark canvas
                   // for a store screenshot it came out near-black on
                   // black, magnified by the fit, and sitting under the
                   // sequence panel — beside the app's own bar, which is
                   // drawn for that canvas and in the right place. Two
                   // bars, one of them unreadable.
                   bare: Bool = false,
                   // **A REGENERATED SCRIPT IS A TRANSCRIPT, NOT AN
                   // AUTHOR.** The embedded script carries the opening
                   // default's `with shadows` already grafted onto the
                   // author's own line, so read back it is indis-
                   // tinguishable from someone typing it — and a figure
                   // that exported by rastering would refuse to
                   // regenerate itself. See `authorAskedShadows` below.
                   //
                   // The deeper fix is for the card to record the script
                   // as WRITTEN and let replay re-apply the defaults, so
                   // the two runs agree by construction rather than by a
                   // flag. That is a provenance change and is noted in
                   // `RENDERER.md` rather than made here.
                   regenerated: Bool = false,
                   // The frame this many seconds into a `spin`. See
                   // `CameraSpin.swift`; nil renders the still it always did.
                   atSeconds: Double? = nil,
                   // **THE SIZE THE SCRIPT NAMES, when it names no journal
                   // page.** See `PixelPage`. Nil is every figure before
                   // 2026-12-31: the preset's width, at 4:3.
                   //
                   // NOT CALLED `pixels`: this function has a local of
                   // that name, the frame's bytes, declared two thousand
                   // lines down. For an hour the parameter was, and
                   // `pixels == nil` after that line compared an array
                   // with nil — always false — so every figure recorded
                   // no preset. It compiled.
                   pixelPage: PixelPage.Size? = nil,
                   // **THE SECOND RENDER A TRANSPARENT GROUND NEEDS.** See
                   // `TransparentGround`. Given a box, this run draws the
                   // same figure on BLACK, hands back the frame before any
                   // ink pass or furniture touches it, and writes nothing.
                   matte: MatteBox? = nil,
                   // **A SCRIPT THAT WRITES ATOMS AND NO PICTURE.** The
                   // statements run — loads, mutations, fits, selections —
                   // the coordinate exports are written, and nothing is
                   // rendered. See `CoordinateExport`.
                   atomsOnly: Bool = false,
                   // **ONE FRAME OF A MOVIE.** `turn` is how far this
                   // frame has turned; `movieFrame` takes the finished
                   // frame, and with it nothing is written.
                   turn: SpinTurn? = nil,
                   movieFrame: MovieFrameBox? = nil) throws {
    // A figure with no ground is a PNG's to carry: a PDF or an SVG has a
    // page, and a TIFF written here has no alpha.
    let transparentGround = matte == nil
        && TransparentGround.asked(in: script.statements)
        && outPath.lowercased().hasSuffix(".png")
    if matte == nil, TransparentGround.asked(in: script.statements),
       !transparentGround {
        print("ground    a transparent ground NOT WRITTEN — it is written "
              + "in a png, and this is "
              + "\((outPath as NSString).pathExtension.lowercased()). The "
              + "figure keeps its ground.", to: &stdErr)
    }
    // 4:3 unless the script says otherwise. Three things below assumed
    // it — the first framing, the view statements, and the height — and
    // a fourth inside `TracedFigure.render`, which now reads its own
    // width and height.
    let figureAspect = Float(pixelPage?.aspect ?? (4.0 / 3.0))
    // The page's width as printed: the preset's, or the script's pixels at
    // the plan's resolution.
    let pageMillimetres = pixelPage.map {
        PixelPage.millimetres(pixels: $0.width, dpi: plan.dpi)
    } ?? Double(preset.widthMillimetres)
    // **THE SCRIPT SAYS THE GROUND NOW**, which closes GRAMMAR.md's open
    // item of 2026-11-24 from the executing end. `--ground` was refused
    // there and is still refused, for the reason the refusal gives: a flag
    // that changes the figure without changing the script makes the figure
    // irreproducible from the provenance embedded in it. A SENTENCE does not
    // have that problem, because it travels in the script.
    //
    // Read before the walk rather than during it: the ground is a property
    // of the whole figure and the last statement wins, like every other
    // property, so there is nothing to interleave.
    var figure = figureIn
    // **A BARE FIGURE IS GOING ONTO THE APP'S DARK CANVAS.**
    //
    // The preset's ground is white, because journals want white. The
    // path-traced route leaves the ground transparent and composited
    // cleanly; the RASTER route fills it, so `05-surface` — which tier C
    // declines to trace, being an assembly — arrived as a white slab in a
    // dark-mode screenshot. Two routes, two grounds, and only one of them
    // showed up in a picture.
    //
    // `#0a0a0b` is the exact colour the composite puts behind the figure,
    // so the letterbox and the figure's own ground are one continuous
    // black rather than two blacks a few counts apart.
    if bare { figure.background = "#0a0a0b" }
    var scene = SceneState()
    var loaded: Structure?
    var frozenBindings = 0
    // The opening look's own statements, as applied. A statement that
    // asks what is on show has to be answered from them too: the script
    // never says `hide the water`, and the figure has none.
    var openingLook: [Statement] = []
    /// The defaults a `use the opening look` put back, by the index of
    /// the statement that asked. Anything that replays "the script so
    /// far" has to see them where they were applied — see `history`.
    var reapplied: [Int: [Statement]] = [:]
    /// Everything applied before statement `index`, in the order it was
    /// applied: the opening look, then each statement followed by
    /// whatever defaults it put back.
    func history(before index: Int) -> [Statement] {
        var out = openingLook
        for i in 0..<index {
            out.append(script.statements[i])
            out += reapplied[i] ?? []
        }
        return out
    }
    /// Every measurement this script made, in order, so the figure can
    /// draw them. See the note where they are appended.
    var measured: [MeasureResult] = []
    /// Applies what an interaction measurement implies: the residues it is
    /// to, as sticks. Declared once because there are TWO measure paths in
    /// this function — a frozen script's and an ordinary one's — and a
    /// default that reaches one of them is not a default. Wiring only the
    /// first printed nothing and changed no pixel.
    func showPartners(of statement: Statement) {
        for line in LoadDefaults.impliedLines(
            for: statement, notOverwriting: script.statements) {
            guard let implied = try? Canon.parse(line) else { continue }
            scene.apply(implied)
            print("default   \(line)")
        }
    }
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
    /// **WHAT HAS CHANGED THE COORDINATES, AND WHAT THEY WERE.** A
    /// mutation and an alignment within the structure both replace atoms;
    /// `unalign chain I` is exact because the statements are replayed
    /// from these without the alignment, not because anything is undone.
    var coordinatePristine: Structure?
    /// What each `rename` and `renumber` did when the structure arrived,
    /// for the line to say where it stands.
    var renamingSaid: [(line: String, applied: [String],
                        refusals: [String])] = []
    var coordinateStatements: [Statement] = []
    /// The grid's directions while the figure is tiled. See the camera.
    var tiledFace: (across: SIMD3<Float>, up: SIMD3<Float>)?
    /// Maps the script loaded, by the name it gave them.
    var mapsLoaded: [String: URL] = [:]

    /// Decorations the opening default was carrying when the author's own
    /// line replaced it, keyed by `verb object`. See `OpeningLook.graft`.
    var grafts: [String: [String]] = [:]

    /// **RSCC, THE MOMENT BOTH HALVES ARE PRESENT.**
    ///
    /// `colour the protein by RSCC` needs the correlation already on the
    /// structure when that statement runs, and a script may load the map
    /// before the coordinates or after. So this is called from BOTH loads
    /// and is idempotent: a member already scored against this map is left
    /// alone.
    ///
    /// **AN MTZ IS NOT SKIPPED.** It would be the easy omission — reflections
    /// are not a map until the FFT runs — and `load refine.mtz as the map`
    /// is `SYMMETRY_MAPS.md` §2.1's own example. The transform is the one
    /// `mapFromMTZ` already does for the exporter.
    // Read ONCE and kept. This is called from both loads, so a script with
    // three structures and a map would otherwise re-read the file three
    // times — and for an MTZ, re-run the FFT three times.
    var densityVolume: (name: String, map: VolumeMap)?
    func annotateDensity() {
        guard !mapsLoaded.isEmpty, !members.isEmpty else { return }
        guard let (mapName, url) = mapsLoaded
            .sorted(by: { $0.value.path < $1.value.path }).first else { return }
        if densityVolume?.name != mapName {
            let v: VolumeMap?
            if url.pathExtension.lowercased() == "mtz" {
                v = try? mapFromMTZ(at: url, sharpenB: scene.mapSharpenB).0
            } else {
                v = try? MapReader().read(contentsOf: url)
            }
            densityVolume = v.map { (mapName, $0) }
        }
        guard let volume = densityVolume?.map else { return }
        for key in members.keys {
            guard members[key]?.rsccByResidue == nil else { continue }
            // **EVERY MEMBER, because a map belongs to an entry and this
            // executor does not know which.** Rather than guess which
            // structure the author meant, offer the correlation to each and
            // let the geometry answer: a structure OUTSIDE the map's box
            // samples nil everywhere, scores no reliable residue, and is
            // annotated with nothing.
            //
            // **A STRUCTURE INSIDE THE WRONG MAP'S BOX IS A DIFFERENT CASE,
            // and the first version of this comment got it wrong.** It
            // claimed a map over another entry "correlates with nothing",
            // and 1UBQ against 1CRN's calculated map disproves it —
            // measured today, their coordinate boxes overlap by about ten
            // ångströms in every axis, so residues ARE scored. They score
            // LOW, which is the true answer to the question asked: this
            // model is not supported by THIS map. The line below names the
            // map it correlated against for exactly that reason, and the
            // key's threshold marker shows that nothing cleared it.
            let scored = members[key]?.annotateRSCC(from: volume,
                                                    named: mapName) ?? 0
            if scored > 0 {
                print("density   \(key): RSCC over \(scored) residues "
                      + "against \(mapName)")
            }
        }
    }

    var statementIndex = -1
    // `show the view matrix` is answered once the camera has been placed,
    // which is after this loop: the count of times it was asked waits here.
    var viewMatrixAsked = 0
    for statement in script.statements {
        statementIndex += 1
        var statement = statement
        // `align model 2 to model 1`, `align the two structures`: by the
        // order this script loaded them. See `LoadedByNumber`.
        let byNumber = LoadedByNumber.resolve(statement, order: memberOrder)
        if let said = byNumber.said {
            statement = byNumber.statement
            print("\(statement.verb.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(said)")
        }
        // **THE PARITY KEY IS WHAT THE SCRIPT SAYS, not what it means.**
        //
        // The graft below rewrites this statement to carry a decoration the
        // opening default was holding, and the report used to echo the
        // rewritten form. The app does not graft before it reports: it
        // prints `Canon.parse(line).render()`, the line as written. So one
        // binary filed `show the protein as cartoon with shadows` and the
        // other `show the protein as cartoon`, the comparison is keyed on
        // that string, and a statement both binaries APPLIED identically
        // came out as two divergences — each "not reported at all" by the
        // other.
        //
        // The written line is the one thing both binaries certainly share,
        // because they read the same file. What the graft added is already
        // reported, on its own `default` line, immediately below.
        let written = statement.render()
        // **THE DEFAULT'S DECORATION, ONTO THE LINE THAT REPLACED IT.**
        //
        // Suppression is by verb and object, so `show the protein as
        // surface` replaced `show the protein as cartoon with shadows`
        // whole — and took the tracing with it, against Marc's *"all
        // structures should be raytraced as default on load"*. The figure
        // came out flat and untraced, which is why a surface looked
        // nothing like ChimeraX: the same surface with `with shadows`
        // traces and has the depth in it.
        if let key = statement.object.map({
            "\(statement.verb.rawValue) \($0.text.lowercased())"
        }), let add = grafts[key] {
            for name in add {
                guard let parsed = try? Canon.parse(
                    "\(statement.render()) \(name)"),
                    parsed.modifiers.count > statement.modifiers.count
                else { continue }
                statement = parsed
                print("default   \(name) — kept from the opening line that "
                      + "`\(statement.verb.rawValue) "
                      + "\(statement.object?.text ?? "")` replaced")
            }
            grafts[key] = nil
        }
        // **THE PARITY REPORT, emitted from the CLI's REAL pipeline.**
        //
        // `scripts/parity.sh` runs one script through both binaries and
        // fails when they disagree about what a statement did. That is the
        // instrument which found `with shadows` drawing nothing, `align`
        // never applying its transform, `compute` answered with "Not
        // understood", a measurement vanishing, and `load "x.cif" as the
        // mutant` loading nothing -- every one by hand, by reading two
        // outputs side by side.
        //
        // It reports from INSIDE this loop rather than from a parallel
        // code path, because a comparison of two paths neither binary uses
        // would prove nothing. `defer` because the loop body returns through
        // a dozen `continue`s and a report that missed those would score
        // exactly the statements most likely to diverge.
        // `script.count` rather than `mutations`: the CLI's scene is a
        // `SceneState`, which journals every applied line and has no
        // mutation counter of its own.
        let linesBefore = scene.script.count

        // **DID THIS STATEMENT SPEAK?**
        //
        // The report had two outcomes, `applied` and `silent`, for a format
        // that defines four. So a statement the CLI REFUSED OUT LOUD was
        // scored by whether the scene happened to change, and the parity
        // harness -- the instrument whose whole job is comparing the two
        // binaries -- misreported its own:
        //
        //     align the mutant to wild type   silent,  having said
        //                                     "the mutant was never loaded"
        //     compare the mutant to wild type applied, having said
        //                                     "NOT RUN — needs two structures"
        //
        // Both were right in what they PRINTED; the app said the same
        // things and scored them `said`. The divergence was the label, and
        // a mislabelling instrument is worse than a missing one: it raises
        // divergences that are not there, and can hide the ones that are.
        // Set ONLY on a path that refused the statement out loud. The
        // statement may already have been journalled into the scene by the
        // catch-all `scene.apply` further down -- it runs before the switch
        // that discovers a compare cannot run -- so `applied` is the
        // JOURNAL'S view and this is what actually happened. The refusal
        // wins, which is why it is tested below before `applied`.
        var refusedAloud = false
        // **A COUNT IS A QUESTION, AND ANSWERING ONE CHANGES NOTHING.**
        // The app has always reported `said` for it — it is not journalled
        // there, by `CountIsAQuestionTests` — and this reported `applied`,
        // because a script line is in the script whatever it is. No parity
        // corpus had a `count` in it until 2026-12-30, so the two verdicts
        // had never been put side by side.
        var answeredAloud = false
        defer {
            if reportParity {
                let applied = scene.script.count > linesBefore
                let atoms = loaded.flatMap { st -> Int? in
                    guard let object = statement.object else { return nil }
                    switch statement.verb {
                    case .compute, .measure, .use, .load, .align, .unalign,
                         .compare, .export, .spin, .reResolve:
                        return nil
                    default:
                        return (try? scene.answeringVisibility(
                            SelectionEngine(structure: st),
                            for: object.text).resolve(object))?.count
                    }
                }
                print(ScriptReport.Line(
                    outcome: refusedAloud || answeredAloud ? .said
                        : (applied ? .applied : .silent),
                    statement: written,
                    atoms: atoms).rendered)
            }
        }
        // **`re-resolve X`, WHERE NOTHING IS FROZEN UNDER X, SAID NOTHING.**
        // The pre-pass above reads the name and the frozen statements
        // consult it; a name no frozen statement answers to is consulted
        // by nobody, so the line ran, changed nothing and printed nothing.
        // The app has said "Nothing in this script holds a frozen record
        // for …" since the day its own version was written. Found
        // 2026-12-29 by running what the system model SUGGESTS through the
        // verb checks: `reinitialize` came back as `re-resolve the model`.
        // **A COLOUR THE SCRIPT NAMES**, and its name where a colour
        // goes. Before anything asks what the statement's object is: `in
        // sky` parses as a place until the scene says it is a colour.
        if let named = NamedColour.definition(statement) {
            if let why = NamedColour.refusal(named) {
                print("use       `\(written)` NOT APPLIED — \(why)",
                      to: &stdErr)
                refusedAloud = true
            } else {
                scene.apply(statement)
                print("use       `\(named.name)` is \(named.colour) from "
                      + "here on: `colour the ligand in \(named.name)`")
            }
            continue
        }
        let unnamed = scene.resolvingNamedColours(statement)
        if unnamed != statement {
            print("colour    `\(written)` is `\(unnamed.render())`: the "
                  + "script named that colour")
            statement = unnamed
        }
        if statement.verb == .reResolve {
            let subject = statement.object?.text ?? ""
            let held = FrozenRecords.held(by: statement,
                                          in: script.statements)
            if held.isEmpty {
                print("re-resolve \(subject) RELEASED NOTHING — nothing in "
                      + "this script holds a frozen record for \(subject), "
                      + "so there is nothing to re-resolve. A record is "
                      + "the `->` line under the statement that made it, "
                      + "and an annotation's is named by what it was "
                      + "annotated `as`.")
                // **THE VERDICT STAYS WHAT THE APP'S IS.** The app notes
                // "Nothing in this script holds a frozen record for …" and
                // scores the line `applied`, because the name was released
                // and from here on nothing under it is frozen. Setting
                // `refusedAloud` here made the CLI score it `said`, and
                // `parity.sh` caught the two binaries disagreeing about
                // `re-resolve the core` and `re-resolve the pocket`. The
                // line above is what was missing; the verdict was not.
            } else {
                print("re-resolve \(subject) → \(held.count) frozen "
                      + "statement(s) recomputed against the structure as "
                      + "it is now")
            }
        }
        // `load` is the only verb that reaches outside the scene, and it
        // resolves against the committed fixtures only — anything remote
        // belongs to the audited Fetcher path with its ledger.
        if statement.verb == .load {
            // **THE CLI TAKES A TYPED MOLECULE TOO.**
            //
            // The app's `loadSMILES` is one path; this is the other, and
            // this project's commonest defect is a feature reachable down
            // one and not the rest. A script with `load smiles …` in it has
            // to run here, or every acceptance check, every exported figure
            // and every headless render refuses a molecule the app accepts.
            if case .smiles(let text)? = statement.object {
                do {
                    let built = try SMILES.structure(text)
                    let asName = statement.modifiers
                        .first { $0.kind == .asName }?.operands.first
                    let key = asName ?? text
                    members[key] = built
                    memberOrder.append(key)
                    loadedIdentifier = key
                } catch let refusal as SMILES.Refusal {
                    print("load      \(refusal.smiles): \(refusal.reason)",
                          to: &stdErr)
                    refusedAloud = true
                }
                continue
            }
            let name = statement.object?.text ?? ""
            guard let url = locateStructure(name) else {
                // A script that was named and not found is still here:
                // `ScriptInclusion` leaves the line where it stands.
                let script = ScriptInclusion.scriptNamed(by: statement) != nil
                    ? " — a script is run from beside the script that "
                        + "names it, the working directory, or fixtures/"
                    : ""
                print("load      \(name) NOT FOUND\(script)", to: &stdErr)
                refusedAloud = true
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
                    annotateDensity()
                } catch {
                    // LOUD, and about the map rather than about CIF syntax.
                    print("load      \(name) is a map GAWP could not read: "
                          + "\(error)", to: &stdErr)
                }
                continue
            }
            // BY FORMAT, so a `.bcif` is read by the binary reader rather
            // than handed to the text parser and reported as corrupt.
            // **A FILE THAT IS NOT A STRUCTURE IS SAID SO, NOT TOKENISED
            // AT.**
            //
            // `try` here let the reader's own complaint out: dropping a text
            // file on GAWP, or naming one in a script, answered
            //
            //     error: value with no preceding tag at line 1
            //
            // which is the CIF tokeniser describing where it gave up. The
            // note above records the identical symptom being fixed for MAPS
            // — the fix routed maps away from the CIF reader and left every
            // OTHER wrong file reaching it. A user who drops a `.txt` is
            // told about a tag they did not write, in a file format they did
            // not choose.
            var read: Structure
            do {
                read = try StructureFile.read(contentsOf: url)
            } catch {
                let ext = url.pathExtension.lowercased()
                let readable = StructureFile.readableExtensions
                    .map { "." + $0 }.joined(separator: ", ")
                print("load      \(name) is not a structure GAWP can read"
                      + (ext.isEmpty ? "" : " (.\(ext))")
                      + ". It reads \(readable), and maps as .ccp4, .mrc "
                      + "and .mtz. The reader said: \(error)", to: &stdErr)
                refusedAloud = true
                continue
            }
            // **THE MOTIFS A KINASE KEEPS AT KLIFS.**
            //
            // `MMCIFReader` has already assigned motifs for every family
            // GAWP reads out of the sequence; a kinase's live at a web
            // service, so without this `colour the protein by motif` drew
            // a grey cartoon here and nineteen coloured motifs in the app.
            // One sentence, two surfaces, different pictures — found on
            // 2026-12-29 making the store screenshots offscreen.
            //
            // Silent when it finds nothing: most structures are not
            // kinases, and `klifsMotifs` returns nil rather than throwing
            // for exactly that reason.
            if let note = AnnotationSource.annotate(&read, at: url,
                                                    asked: annotate) {
                print(note)
            }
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
            // **`load X with Y.dcd` — THE CLAUSE §12.4 OPENS WITH, read by
            // nothing until 2026-12-22.**
            //
            // `Modifier.Kind.withFile` was the third kind in the grammar
            // whose only mention outside the enum was the line that creates
            // it. `DCDReader` and `TrajectoryAttachment` have worked and been
            // tested the whole time — `AdvertisedFormatsTests` reads this
            // very fixture — with ONE caller, `GAWPApp.openTrajectory`,
            // reached by a double-click and a drop. So a trajectory could be
            // attached by dropping a file and NOT by the sentence that §12.4
            // is made of, which breaks §1's premise outright: the script was
            // not the figure, because the figure had frames the script could
            // not describe.
            //
            // `load 1ubq with 1ubq-3frames.dcd` reported "660 atoms" and one
            // model, exactly as `load 1ubq` does, with no NOT FOUND and no
            // notice. The same shape as `by their ATOMS` and `over <frames>`,
            // found by the same sweep and fixed in the same way: read the
            // clause, or say out loud that it was not read.
            if let m = statement.modifiers.first(where: { $0.kind == .withFile }),
               let file = m.operands.last {
                if let url = locateTrajectory(file), DCDReader.canRead(url) {
                    do {
                        let data = try Data(contentsOf: url)
                        let t = try DCDReader.read(data,
                                                   expecting: read.atomCount)
                        read = try TrajectoryAttachment.apply(t, to: read)
                        print("load      \(file) · \(t.frames.count) frames of "
                              + "\(t.atomCount) atoms applied to \(name), "
                              + "read as models")
                    } catch {
                        // NAMED, with the reader's own sentence. Every
                        // structural assumption in `DCDReader` throws with
                        // one precisely so a file it misunderstands is
                        // refused rather than drawn — and a trajectory
                        // silently not applied is a figure of one frame
                        // captioned as a simulation.
                        print("load      \(file): \(error)", to: &stdErr)
                        refusedAloud = true
                    }
                } else {
                    // **AND A FORMAT v1 CANNOT READ IS REFUSED BY NAME**, not
                    // dropped. `.xtc` is GRAMMAR.md §12.4's own spelling and
                    // v1 has no reader for it, which `colour by RMSF` already
                    // says in as many words; saying it here too means the
                    // sentence that asked is the sentence that answers.
                    if locateTrajectory(file) == nil {
                        print("load      \(file) NOT FOUND, so it was not "
                              + "applied. A trajectory is looked for as a "
                              + "path and in fixtures/traj", to: &stdErr)
                    } else {
                        print("load      \(file) was not applied: v1 reads a "
                              + "trajectory as .dcd and has no .xtc or "
                              + ".netcdf reader. A multi-model FILE works — "
                              + "an NMR ensemble is read as models.",
                              to: &stdErr)
                    }
                    refusedAloud = true
                }
            }
            // **`loaded` IS ASSIGNED AFTER THE TRAJECTORY, NOT BEFORE.**
            //
            // It was set the moment the file was read, which is one line too
            // early: the clause above REPLACES `read` with the combined
            // structure whose models are the frames, so `loaded` kept the
            // single-model original. The symptom was two lines of one run
            // contradicting each other —
            //
            //     load   1ubq · 1980 atoms · 3 models, all drawn
            //     colour by RMSF NOT DRAWN in v1 — needs at least two models
            //            to fluctuate between, and this file has one
            //
            // — because the load line reads `members` and the colour check
            // reads `loaded`. The same two-paths shape the clause above was
            // written to fix, inside the fix.
            // **THE NAMES THE SCRIPT GIVES IT, NOW.** A renaming holds for
            // the whole script (`MutationDispatch.effective`), so the
            // first structure is renamed as it arrives and each `rename`
            // line says, where it stands, what was done here.
            if memberOrder.isEmpty {
                let pristine = read
                for st in MutationDispatch.renamings(in: script.statements) {
                    let o = MutationDispatch.apply([st], to: read)
                    renamingSaid.append((st.render(), o.applied, o.refusals))
                    if o.changed {
                        read = o.structure
                        coordinatePristine = pristine
                        coordinateStatements.append(st)
                    }
                }
            }
            loaded = read
            members[asName ?? name.lowercased()] = read
            memberOrder.append(asName ?? name.lowercased())
            annotateDensity()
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
            //
            // **THROUGH `Defaults.scriptLines(notOverwriting:)` NOW**, which
            // is the same matcher the app's three callers use. This rule was
            // right and the app's load path had none, so the app overwrote
            // the author's statements and the CLI did not — two rules where
            // one belongs, agreeing by coincidence until one of them was
            // wrong.
            //
            // The shared matcher keys on verb AND subject, so a script that
            // styles `the ligand` no longer suppresses the protein's own
            // style default. The old check suppressed it for any
            // show-with-style anywhere in the script.
            //
            // **THE WHOLE SCRIPT IS STILL THE HORIZON HERE**, and that is a
            // real difference from the app rather than an oversight: a batch
            // run can look ahead and an interactive session cannot, because
            // in a session the later statements do not exist yet. The app
            // emits the default and the later line replaces it; the figure
            // is the same and the records differ by that one default line.
            if let s = loaded {
                let look = Defaults.scriptLines(
                    chainCount: LoadDefaults.polymerChainCount(s),
                    isPredicted: LoadDefaults.looksPredicted(s),
                    subject: LoadDefaults.polymerSubject(s),
                    hasSmallMolecules: LoadDefaults.hasSmallMolecules(s),
                    hasMetals: LoadDefaults.hasMetals(s),
                    hasWater: LoadDefaults.hasWater(s),
                    hasBasePairs: LoadDefaults.hasBasePairs(s),
                    // As far as the first `use the opening look`: what
                    // follows one is that reset's to weigh, not the
                    // load's. See `OpeningLookStatement`.
                    notOverwriting: OpeningLookStatement
                        .horizonAtLoad(in: script.statements))
                for line in look.emit {
                    guard let parsed = try? Canon.parse(line) else { continue }
                    scene.apply(parsed)
                    openingLook.append(parsed)
                    print("default   \(line)")
                }
                for (key, add) in look.graft { grafts[key] = add }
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
        // THE RULE IS SHARED, in `UnknownClause`. It used to live here as
        // a nested function inside this loop, reachable by nothing else --
        // so the app had no equivalent and applied every `with <unknown>`,
        // styling the whole structure where a subset was asked for.
        if let why = UnknownClause.refusal(for: statement) {
            print("\(statement.verb.canonical)      \(statement.render()) "
                  + "REFUSED: \(why)", to: &stdErr)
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
        // **AND ONE WITH NO SECOND SIDE SAYS SO.** `superimpose the two
        // structures` is `align the two structures`: it parsed, matched
        // nothing below, and the run printed no line about it at all.
        if statement.verb == .align,
           statement.modifiers.first(where: { $0.kind == .toTarget }) == nil {
            print("align     \(statement.render()) NOT RUN — an alignment is "
                  + "of one structure TO another, by the names they were "
                  + "loaded under: `align 1ubi to 1ubq`. Loaded: "
                  + (memberOrder.isEmpty ? "nothing"
                     : memberOrder.joined(separator: ", ")), to: &stdErr)
            refusedAloud = true
            continue
        }
        if statement.verb == .align,
           let object = statement.object,
           let target = statement.modifiers
               .first(where: { $0.kind == .toTarget })?.operands.first {
            let mobileName = object.text
            let refName = target
            // **BOTH SIDES IN ONE STRUCTURE**, 2026-12-31: `align chain I
            // to chain E`. Neither is a name anything was loaded under and
            // both select atoms, so the atoms of the first are moved onto
            // the second. See `MutationDispatch.within`.
            if let s = loaded,
               MutationDispatch.within(statement, in: s,
                                       loaded: memberOrder) != nil {
                let memberKey = memberOrder.first
                let before = memberKey.flatMap { members[$0] } ?? s
                if coordinatePristine == nil { coordinatePristine = before }
                let outcome = MutationDispatch.apply(
                    [statement], to: before, loaded: memberOrder)
                for reason in outcome.refusals {
                    print("align     \(reason)", to: &stdErr)
                    refusedAloud = true
                }
                if let fit = outcome.fits.first {
                    coordinateStatements.append(statement)
                    if let memberKey { members[memberKey] = outcome.structure }
                    if loaded?.id == before.id { loaded = outcome.structure }
                    var frozen = statement
                    frozen.bindings.append(FreezeBinding(
                        subject: nil, resolution: fit.resolution,
                        stamp: AssertedAnnotation.stampToday()))
                    print("align     \(frozen.render())")
                    for b in frozen.bindings {
                        print("align       " + b.render())
                    }
                    scene.apply(frozen)
                    frozenBindings += 1
                }
                continue
            }
            guard let mobile = member(mobileName, in: members),
                  let reference = member(refName, in: members) else {
                // LOUD: aligning to something the script never loaded is a
                // mistake worth stopping for, not a line to skip.
                print("align     \(mobileName) to \(refName): "
                      + "\(members[mobileName] == nil ? mobileName : refName)"
                      + " was never loaded", to: &stdErr)
                refusedAloud = true
                continue
            }
            // **WHICH ATOMS, 2026-12-22 — `by their ATOMS` was read by
            // nothing.** The comment twenty lines above cites §12.2's `align
            // the mutant to wild type by their CA atoms` and the call below
            // it took the `.caAtoms` DEFAULT, so CA, backbone and side chain
            // all reported the same RMSD over the same atom count. A nil
            // here is a clause whose words name no subset; `UnknownClause`
            // has already refused the statement by this point, so reaching
            // the fallback would be a bug in that check rather than a case
            // to guess at.
            let subset = AtomSelector.forAlignment(statement) ?? (.caAtoms, false)
            do {
                let a = try Aligner.align(mobile: mobile, named: mobileName,
                                          to: reference, named: refName,
                                          by: subset.selector)
                alignments[mobileName] = a
                // **AND THE PER-RESIDUE DEVIATION ONTO THE MEMBER**, so
                // `colour the mutant by RMSD` draws from the CLI as well as
                // from the app. The app gets it through
                // `StructureSet.record`; this executor keeps its own
                // `members` dictionary, which is exactly the two-paths shape
                // that leaves a feature working in one binary — so the
                // calculation is shared (`annotateRMSD`) and only the
                // storage differs.
                if let key = memberKey(mobileName, in: members) {
                    members[key]?.annotateRMSD(from: a, against: reference,
                                               named: refName)
                }
                var frozen = statement
                let chains = a.chainPairs
                    .map { "\($0.mobile)→\($0.reference)" }
                    .joined(separator: " ")
                frozen.bindings.append(FreezeBinding(
                    subject: nil,
                    // **THE ECHO NAMES THE ATOMS, 2026-12-22.** §9's echo
                    // is where a caption gets its number, so it is where the
                    // number's basis belongs: "over 46 atoms" is the same
                    // sentence whether those are CA, backbone or all, and
                    // three different superpositions reading identically is
                    // how `by their ATOMS` went a month unread. Printing the
                    // subset is also what makes the supplied default honest
                    // without a second note — the user who typed no clause
                    // is told CA was used, in the line they are reading
                    // anyway.
                    resolution: String(format: "RMSD %.2f Å over ", a.rmsd)
                             + a.countedAtoms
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
            // **A FROZEN MEASUREMENT IS STILL DRAWN, and it was not.**
            //
            // "Not re-resolved" was implemented as "not executed", so this
            // branch printed the record and `continue`d past the
            // evaluation that produces the LINES. The effect is precisely
            // the one task 4.17 exists to prevent: `gawp-cli regenerate
            // figure.png` ran the script embedded in the figure and wrote
            // a figure WITHOUT its fifteen measurement lines, because the
            // regenerated script carries the binding the first run froze.
            // A reviewer regenerating Figure 3 got a different Figure 3,
            // and both runs reported success.
            //
            // Found on 2026-12-05 while writing the SVG container, by
            // comparing the regenerated file with its original rather
            // than by reading either log. It is NOT an SVG defect: PNG
            // loses the lines the same way.
            //
            // **THE RECORD IS CHECKED, NOT REPLACED**, which is the rule
            // the pocket and cofactor branch below already follows: the
            // geometry is resolved from the structure, the frozen record
            // is what is printed, and a disagreement between the two is
            // said out loud rather than drawn in silence.
            if statement.verb == .measure, let s = loaded,
               let result = scene.answering(statement, in: s, {
                   LoadDefaults.evaluate(
                       statement, in: s, antecedent: scene.lastSelection)
               }) {
                measured.append(result)
                // **AND THE RESIDUES IT IS TO.** Marc, 2026-12-13. A
                // dashed line to a ribbon has nothing nameable at its far
                // end; the partner sidechain is what makes it a reading.
                showPartners(of: statement)
                let recorded = statement.bindings.first.flatMap {
                    Int($0.resolution.prefix { $0.isNumber })
                }
                if let recorded, recorded != result.count {
                    print("\(statement.verb.canonical)    FROZEN AND NOW "
                          + "DIFFER: the record is \(recorded) and this "
                          + "structure gives \(result.count). The figure "
                          + "is drawn from the structure; `re-resolve` "
                          + "updates the record.", to: &stdErr)
                }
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
            // THE FREEZING RULES ARE IN `GAWPData`, SHARED WITH THE APP.
            //
            // They lived here and nowhere else, which is why `annotate …`
            // parsed, canonicalised, wrote a card and was invisible in the
            // app: author numbering, the skipped-and-counted unnumbered
            // residue, and `expectedCompID` on every entry so a renumbering
            // is detectable rather than silent. One copy, both callers.
            let engine = SelectionEngine(structure: s)
            let selection = (try? engine.resolve(object))
                ?? Selection(universe: s.atomCount, atoms: [])
            let frozenNote = AssertedAnnotation.freeze(
                selection: selection, text: name, in: s,
                structureID: loadedIdentifier ?? "?")
            let note = frozenNote.annotation
            let unnumbered = frozenNote.unnumbered
            annotations.append(note)
            // §3's worked form: the statement, then its frozen line indented.
            // **THE RECORD IS BUILT IN `GAWPData`**, shared with the app,
            // which wrote no annotation record at all while this one was
            // written here. See `AssertedAnnotation.frozenRecord`.
            let record = AssertedAnnotation.frozenRecord(
                of: note, unnumbered: unnumbered)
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
        // **A QUESTION ABOUT THE PROGRAM OR THE FILE** — `show the
        // version`, `show the views`. Answered by `ReportDispatch`, which
        // the app's card calls too; never applied, as a count is not.
        if let report = Report.kind(of: statement) {
            answeredAloud = true
            if report == .viewMatrix {
                viewMatrixAsked += 1
                continue
            }
            let version = Bundle.main
                .infoDictionary?["CFBundleShortVersionString"] as? String
            if let r = ReportDispatch.evaluate(
                statement, in: loaded,
                savedViews: ViewStatements.savedNames(
                    Array(script.statements[..<statementIndex])),
                viewMatrix: nil,
                program: "gawp-cli" + (version.map { " " + $0 } ?? "")) {
                for line in r.lines { print("report    \(line)") }
            }
            continue
        }
        if statement.verb == .measure, let s = loaded,
           scene.answering(statement, in: s, {
               LoadDefaults.evaluate(statement, in: s,
                                     antecedent: scene.lastSelection)
           }) == nil {
            // SHARED WITH THE APP, which said nothing at all here. One
            // sentence, one place, so the two binaries cannot explain the
            // same failure differently -- the rule this project already
            // applies to the numbers themselves.
            print("measure   " + LoadDefaults.refusal(for: statement),
                  to: &stdErr)
            scene.apply(statement)
            continue
        }
        if statement.verb == .measure, let s = loaded,
           let result = scene.answering(statement, in: s, {
               LoadDefaults.evaluate(
                   statement, in: s, antecedent: scene.lastSelection)
           }) {
            var statement = statement
            // Likewise for a measurement: `re-resolve` replaces its record.
            statement.bindings = []
            let frozen = MeasurementFreezing.freeze(statement, with: result)
            scene.apply(frozen)
            frozenBindings += frozen.bindings.count
            // **KEPT, SO THE FIGURE CAN CARRY THEM.** They were computed,
            // frozen into the script and thrown away, which is why no
            // exported figure has ever shown a measurement: there was
            // nothing left to draw by the time the pixels existed.
            measured.append(result)
            showPartners(of: statement)
            for line in MeasurementFreezing.scriptLines(statement,
                                                        with: result) {
                print("measure   \(line)")
            }
            continue
        }

        // **`the cofactor` RESOLVES ONCE AND FREEZES**, which §6 requires of
        // every vague term and which is the whole reason the word became a
        // resolver rather than staying a synonym for `the ligand` on
        // 2026-11-26.
        //
        // Without this the script keeps the WORD, and the word is a
        // question: re-run the same figure against a structure with a
        // second cofactor in it and the line refuses instead of drawing
        // what it drew before. The binding records what it meant here, the
        // way `align` records its RMSD and `annotate` its residue list.
        // **AND THE POCKET FREEZES THE SAME WAY**, for the same reason:
        // `show the active site` against a structure with a different
        // ligand lines a different pocket, and the word says nothing about
        // which. `frozenPocket` records the shell and the component.
        // **A BINDING THE SCRIPT ALREADY CARRIES IS CHECKED, NOT REPLACED.**
        //
        // §6: *"replay uses the frozen binding — identical figure,
        // forever"*, and `re-resolve` is the only way to update one. So a
        // statement that arrives WITH a binding is not re-frozen; what
        // happens instead is that the record is read back and compared with
        // what the word means in this structure now, and any difference is
        // said out loud. A reader of the figure can then tell whether the
        // word still means what it meant, which is the whole purpose §6
        // gives for writing it down.
        //
        // **WHAT IS DRAWN IS STILL RESOLVED FROM THE STRUCTURE**, and that
        // is a deliberate stop rather than the finish: making the renderer
        // draw the frozen atoms instead means threading the binding through
        // every selection path, and a half-wired version of that silently
        // changes figures. Recorded in `V1_4.md` §4.
        if let st = loaded, !statement.bindings.isEmpty,
           let binding = statement.bindings.first,
           statement.object?.text.lowercased().contains("pocket") == true
            || statement.object?.text.lowercased().contains("cofactor") == true {
            let engine = SelectionEngine(structure: st)
            let (frozen, missing) = engine.fromFrozenRanges(binding.resolution)
            let tag = statement.verb.rawValue
                .padding(toLength: 10, withPad: " ", startingAt: 0)
            print("\(tag)\(statement.render())")
            for b in statement.bindings { print("\(tag)  " + b.render()) }
            if frozen.count > 0 {
                let now = (try? engine.resolve(statement.object!))?.count ?? 0
                if now != frozen.count {
                    print("\(tag)  FROZEN AND NOW DIFFER: the record is "
                          + "\(frozen.count) atoms and `"
                          + "\(statement.object?.text ?? "")` is \(now) here. "
                          + "The figure is drawn from the structure; "
                          + "`re-resolve` updates the record.")
                } else {
                    print("\(tag)  the frozen record still matches this "
                          + "structure (\(frozen.count) atoms)")
                }
            }
            if !missing.isEmpty {
                print("\(tag)  NOT IN THIS STRUCTURE: "
                      + missing.joined(separator: ", ")
                      + " — the binding was frozen against different "
                      + "numbering")
            }
            scene.apply(statement)
            frozenBindings += statement.bindings.count
            continue
        }
        // **THE CRYSTAL COPIES FREEZE** — §1.3, and in BOTH binaries: a
        // figure's provenance must not depend on which one drew it, which is
        // the lesson the pocket freeze above is already a record of.
        if let st = loaded, SceneState.namesSymmetryMates(statement),
           let record = SymmetryExpander.frozenRecord(
            of: st, within: SceneState.symmetryRadius(statement) ?? 5.0) {
            var frozen = statement
            frozen.bindings = [FreezeBinding(
                subject: statement.object?.text, resolution: record,
                stamp: AssertedAnnotation.stampToday())]
            let tag = statement.verb.rawValue
                .padding(toLength: 10, withPad: " ", startingAt: 0)
            print("\(tag)\(frozen.render())")
            for b in frozen.bindings { print("\(tag)  " + b.render()) }
            scene.apply(frozen)
            frozenBindings += 1
            continue
        }
        if let st = loaded,
           let resolved = SelectionEngine(structure: st)
               .frozenPocket(of: statement), !resolved.isEmpty {
            var frozen = statement
            frozen.bindings = [FreezeBinding(
                subject: statement.object?.text, resolution: resolved,
                stamp: SelectionEngine.pocketStamp(
                    SelectionEngine(structure: st)))]
            let tag = statement.verb.rawValue
                .padding(toLength: 10, withPad: " ", startingAt: 0)
            print("\(tag)\(frozen.render())")
            for b in frozen.bindings { print("\(tag)  " + b.render()) }
            scene.apply(frozen)
            frozenBindings += 1
            continue
        }
        if let st = loaded,
           let cavities = SelectionEngine(structure: st)
               .frozenCavities(of: statement) {
            var frozen = statement
            frozen.bindings = [FreezeBinding(
                subject: statement.object?.text,
                resolution: cavities.residues, stamp: cavities.stamp)]
            let tag = statement.verb.rawValue
                .padding(toLength: 10, withPad: " ", startingAt: 0)
            print("\(tag)\(frozen.render())")
            for b in frozen.bindings { print("\(tag)  " + b.render()) }
            scene.apply(frozen)
            frozenBindings += 1
            continue
        }
        if let st = loaded, statement.object?.text.contains("cofactor") == true,
           let resolved = SelectionEngine(structure: st)
               .frozenCofactor(of: statement) {
            var frozen = statement
            frozen.bindings = [FreezeBinding(
                subject: "the cofactor", resolution: resolved,
                stamp: AssertedAnnotation.stampToday())]
            let tag = statement.verb.rawValue
                .padding(toLength: 10, withPad: " ", startingAt: 0)
            print("\(tag)\(frozen.render())")
            // **THE BINDING IS PRINTED, as `align` and `annotate` print
            // theirs.** A freeze nobody can see is a freeze nobody will
            // check, and the point of §6 is that the reader of a figure can
            // tell what a word meant on the day it was drawn.
            for b in frozen.bindings { print("\(tag)  " + b.render()) }
            scene.apply(frozen)
            frozenBindings += 1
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
            // **`use the opening look` — THE FOURTH NOUN.** The scene
            // has already forgotten its look (`scene.apply` above); what
            // is left is to give it the one the structure opened in,
            // less whatever the script goes on to say for itself.
            if OpeningLookStatement.names(statement) {
                guard let s = loaded else {
                    print("use       \(raw) NOT APPLIED — nothing is "
                          + "loaded, so there is no look to go back to",
                          to: &stdErr)
                    refusedAloud = true
                    break
                }
                let look = Defaults.scriptLines(
                    chainCount: LoadDefaults.polymerChainCount(s),
                    isPredicted: LoadDefaults.looksPredicted(s),
                    subject: LoadDefaults.polymerSubject(s),
                    hasSmallMolecules: LoadDefaults.hasSmallMolecules(s),
                    hasMetals: LoadDefaults.hasMetals(s),
                    hasWater: LoadDefaults.hasWater(s),
                    hasBasePairs: LoadDefaults.hasBasePairs(s),
                    notOverwriting: OpeningLookStatement.horizon(
                        after: statementIndex, in: script.statements))
                print("use       the opening look — every style, colour, "
                      + "label and hide before this line is taken back, "
                      + "and \(look.emit.count) default(s) applied")
                for line in look.emit {
                    guard let parsed = try? Canon.parse(line) else { continue }
                    scene.apply(parsed)
                    reapplied[statementIndex, default: []].append(parsed)
                    print("  ↳ \(line)")
                }
                for line in look.kept {
                    print("  ↳ kept `\(line)` out: the script says it "
                          + "after this line")
                }
                grafts = [:]
                for (key, add) in look.graft { grafts[key] = add }
                break
            }
            // **`use the closed view` IS NOT A STYLE SHEET.**
            //
            // `use` names a thing the author made, and since 2026-11-25 that
            // is either a style sheet or a saved view. Both are the same verb
            // with the same literal object, told apart by the noun the phrase
            // ends in — which is how a reader tells them apart too.
            //
            // Caught by running it: the camera walk restored the view
            // correctly and this branch ALSO printed *no style sheet called
            // 'home view'*, so the figure was right and the run said it was
            // wrong. The view is applied by `ViewStatements.apply`, which is
            // the only place the camera is touched.
            if ViewStatements.viewName(of: statement) != nil { break }
            // **`use deuteranopia vision` — THE THIRD NOUN `use` TAKES.**
            //
            // Told apart by the word it ends in, exactly as the saved view
            // above is. Marc, 2026-12-18, asked for the lens to be sayable
            // in the language because it is an accessibility feature and a
            // check nobody can write down is a check nobody repeats.
            if VisionStatements.namesAVision(statement) {
                guard let lens = VisionStatements.lens(of: statement) else {
                    // R2: a lens GAWP cannot read is named as one. Falling
                    // through would have reported a MISSING STYLE SHEET —
                    // a true sentence about the wrong thing.
                    print("use       \(raw) NOT A LENS — vision is one of "
                          + VisionStatements.allNames.joined(separator: ", "),
                          to: &stdErr)
                    refusedAloud = true
                    break
                }
                print("use       \(lens.map(\.displayLabel) ?? "normal vision")")
                break
            }
            let wanted = StyleSheetStore.nameOf(raw)
            // The type is named rather than inferred so the sheet's shape is
            // visible at the one place it is applied — and so that
            // `every public type is reachable from outside its module`
            // can see it, which it could not while inference hid the name.
            let found: StyleSheet? = StyleSheetStore.find(wanted)
            guard let sheet = found else {
                print("use       \(raw) NOT FOUND — no style sheet called "
                      + "'\(wanted)' in styles/ or the bundle", to: &stdErr)
                refusedAloud = true
                break
            }
            do {
                try sheet.validate(verbOf: { line in
                    (try? Canon.parse(line))?.verb.rawValue
                })
            } catch {
                print("use       \(raw) REFUSED — \(error)", to: &stdErr)
                refusedAloud = true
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
                    // **`compare … by their ATOMS` TOO, 2026-12-22.** It
                    // was `by: .caAtoms` written out, which is the same
                    // silence as `align`'s default with the spelling made
                    // explicit — and the echo below hardcoded the words "CA
                    // atoms" to match, so the line was right for the wrong
                    // reason and would have stayed right-looking after any
                    // change here.
                    let subset = AtomSelector.forAlignment(statement)
                              ?? (.caAtoms, false)
                    let al = try Aligner.align(
                        mobile: a, named: names.0, to: b, named: names.1,
                        by: subset.selector)
                    let rmsd = String(format: "%.2f", al.rmsd)
                    let pairs = al.chainPairs
                        .map { "\($0.mobile)→\($0.reference)" }
                        .joined(separator: ", ")
                    print("compare   \(statement.render())")
                    print("compare     -> RMSD \(rmsd) Å over "
                          + "\(al.countedAtoms) · chains \(pairs) "
                          + "[\(Aligner.today())] · reported only, "
                          + "coordinates unmoved (`align` moves them) · "
                          + al.asLoadedClause)
                    frozenBindings += 1
                } catch {
                    print("compare   \(statement.render()) NOT RUN — "
                          + "\(error)", to: &stdErr)
                    refusedAloud = true
                }
            } else {
                let loadedNames = memberOrder.joined(separator: ", ")
                print("compare   \(statement.render()) NOT RUN — needs two "
                      + "structures this script loaded. Loaded: "
                      + "\(loadedNames.isEmpty ? "none" : loadedNames). "
                      + "`load 1ubi as the mutant` names one.", to: &stdErr)
                refusedAloud = true
            }
        case .save where (statement.object?.text ?? "")
                            .lowercased().contains("session"):
            // **THE SESSION IS THE SCRIPT, and the script had nowhere to
            // put it.** GRAMMAR.md §14, 2026-11-27: "the statements ARE the
            // session", the file is a `.gawp` both binaries already read,
            // and the app writes one through a save panel. A script has no
            // panel, so until today `save the session` ran, wrote nothing,
            // said nothing and exited 0.
            //
            // The name comes from the figure's own output path, which is
            // the only destination a script has given. Marc's ruling of
            // 2026-12-18: a default with a note beats a refusal.
            //
            // **ITS OWN LINE IS LEFT OUT, which the spec asks for in those
            // words**: a saved session that contains `save the session`
            // reaches it on reopening and raises a save panel at the person
            // who just opened it.
            let base = (outPath as NSString).deletingPathExtension
            let named = statement.modifiers
                .first { $0.kind == .asName }?.operands.first
            let target = named.map { n -> String in
                (base as NSString).deletingLastPathComponent.isEmpty
                    ? n + ".gawp"
                    : (base as NSString).deletingLastPathComponent
                        + "/" + n + ".gawp"
            } ?? base + ".gawp"
            let body = script.statements
                .filter { st in
                    !(st.verb == .save
                      && (st.object?.text ?? "").lowercased()
                          .contains("session"))
                }
                .map { $0.render() }
                .joined(separator: "\n") + "\n"
            do {
                try body.write(toFile: target, atomically: true,
                               encoding: .utf8)
                print("session   \(target)  "
                      + "\(script.statements.count - 1) statement(s)"
                      + (named == nil
                         ? " · no name was given, so the figure's own path "
                           + "named it" : ""))
            } catch {
                print("session   could not write \(target): \(error)",
                      to: &stdErr)
                refusedAloud = true
            }
        case .export where CoordinateExport.ask(statement) != nil:
            // **ATOMS, AND NOT A PICTURE.** `export the structure as pdb`
            // was the only form of this a script could run: the branch
            // tested for the word “structure”, and `export chain I as pdb`
            // fell past it to the figure, which was written and reported
            // as written. See `CoordinateExport`.
            //
            // The object is resolved where the statement stands — the
            // selection, a name, what is on show — by the engine `count`
            // uses. The path is the one the statement names, beside the
            // figure, or else the figure's own name with the format's
            // extension. `CoordinateWriter.Refusal` is printed rather than
            // swallowed: PDB's fixed columns cannot hold every structure
            // and saying so is the point of it.
            guard let s = loaded, let ask = CoordinateExport.ask(statement)
            else { break }
            if let why = CoordinateExport.refusal(for: statement) {
                print("structure \(why)", to: &stdErr)
                refusedAloud = true
                break
            }
            let current = memberOrder.first.flatMap { members[$0] } ?? s
            let ext = ask.format.rawValue
            let folder = (outPath as NSString).deletingLastPathComponent
            let target: String
            if let named = ask.path {
                target = (named as NSString).isAbsolutePath || folder.isEmpty
                    ? named
                    : (folder as NSString).appendingPathComponent(named)
            } else {
                target = (outPath as NSString).deletingPathExtension + "." + ext
            }
            do {
                let which = try CoordinateExport.atoms(
                    ask, after: history(before: statementIndex),
                    in: current)
                guard which.count > 0 else {
                    print("structure `\(statement.render())` NOT WRITTEN — "
                          + "`\(ask.object ?? "")` selects no atoms, and an "
                          + "empty file is not a file anybody wants.",
                          to: &stdErr)
                    refusedAloud = true
                    break
                }
                let text = try CoordinateWriter.text(
                    current, selection: which, as: ask.format,
                    title: current.id)
                try text.write(toFile: target, atomically: true,
                               encoding: .utf8)
                let held = ask.format == .fasta
                    ? "\(CoordinateWriter.sequenceLength(current, selection: which) ?? 0) residue(s)"
                    : "\(which.count) atom(s)"
                print("structure \(target)  \(held)"
                      + (ask.object.map { " of `\($0)`" } ?? "")
                      + ", \(ext)"
                      + (ask.path == nil
                         ? " · no path was given, so the figure's own named it"
                         : ""))
            } catch let r as CoordinateWriter.Refusal {
                print("structure REFUSED — \(r.reason)", to: &stdErr)
                refusedAloud = true
            } catch {
                print("structure `\(statement.render())` NOT WRITTEN — "
                      + "\(error)", to: &stdErr)
                refusedAloud = true
            }
        case .rename, .renumber:
            let tag = statement.verb.canonical
                .padding(toLength: 9, withPad: " ", startingAt: 0)
            guard let at = renamingSaid.firstIndex(where: {
                $0.line == statement.render()
            }) else {
                print("\(tag) `\(statement.render())` NOT APPLIED — "
                      + "nothing is loaded.", to: &stdErr)
                refusedAloud = true
                break
            }
            let done = renamingSaid.remove(at: at)
            for reason in done.refusals {
                print("\(tag) \(reason)", to: &stdErr)
                refusedAloud = true
            }
            for said in done.applied { print("\(tag) \(said)") }
        case .mutate:
            // **THE FIGURE CLAIMED A MUTANT AND SHOWED WILD TYPE.**
            //
            // `.mutate` was in `GAWPApp.swift` three times, `runnableVerbs`
            // included, and in this file not once — so the statement was
            // recorded into the script, the script was embedded in the
            // figure for `regenerate`, and the coordinates never moved.
            // Measured: wild type rendered twice came to 433,903 bytes
            // both times, the "mutant" to 433,932, which is +29 — exactly
            // the length of `mutate residue 45 to alanine\n` and nothing
            // else. `tryptophan` gave +32 for a 32-byte statement, though
            // arginine→tryptophan would add atoms to any figure applying
            // it. Found by the behavioural coverage check on the day it
            // was written.
            //
            // **THE MEMBER, NOT JUST `loaded`.** The renderer reads
            // `memberOrder.first` out of `members` and only falls back to
            // `loaded` (see `primary` below), so mutating `loaded` alone
            // would have printed a success over an unchanged figure — the
            // same defect wearing the repair's clothes.
            guard let s = loaded else { break }
            let memberKey = memberOrder.first
            let before = memberKey.flatMap { members[$0] } ?? s
            if coordinatePristine == nil { coordinatePristine = before }
            let outcome = MutationDispatch.apply([statement], to: before)
            // The verb's own word: `rename` and `renumber` come this way
            // too, since 2027-01-01.
            let tag = statement.verb.canonical
                .padding(toLength: 9, withPad: " ", startingAt: 0)
            for reason in outcome.refusals {
                print("\(tag) \(reason)", to: &stdErr)
                refusedAloud = true
            }
            for said in outcome.applied { print("\(tag) \(said)") }
            if outcome.changed {
                coordinateStatements.append(statement)
                if let memberKey { members[memberKey] = outcome.structure }
                if loaded?.id == before.id { loaded = outcome.structure }
            }
        case .split, .tile, .combine:
            // **OBJECTS**, Marc's decision of 2027-01-01. See `Objects`.
            // The whole list of coordinate statements is replayed from the
            // file with this one on the end, which is what makes
            // `combine` exact and a mutation in between survive it.
            guard let s = loaded else {
                print("\(statement.verb.canonical.padding(toLength: 9, withPad: " ", startingAt: 0)) "
                      + "`\(statement.render())` NOT APPLIED — nothing is "
                      + "loaded.", to: &stdErr)
                refusedAloud = true
                break
            }
            let memberKey = memberOrder.first
            let before = memberKey.flatMap { members[$0] } ?? s
            if coordinatePristine == nil { coordinatePristine = before }
            guard let pristine = coordinatePristine else { break }
            let tag = statement.verb.canonical
                .padding(toLength: 9, withPad: " ", startingAt: 0)
            let step = MutationDispatch.step(
                statement, after: coordinateStatements, from: pristine,
                loaded: memberOrder)
            for reason in step.refused {
                print("\(tag) \(reason)", to: &stdErr)
                refusedAloud = true
            }
            for said in step.said { print("\(tag) \(said)") }
            if !step.said.isEmpty {
                tiledFace = step.face
                coordinateStatements.append(statement)
                if let memberKey { members[memberKey] = step.structure }
                if loaded?.id == before.id { loaded = step.structure }
            }
        case .count:
            // **THE THIRD PATH, wired 2026-12-18.** The app answered a
            // `count` on its card and `gawp-cli count` answered one from
            // the shell, and this switch had no case at all — so the same
            // sentence inside a SCRIPT printed nothing, reported nothing,
            // and was counted "understood" by the coverage harness for
            // having parsed. `CountDispatch` holds the answer once; see
            // its note for why it is a move and not a third copy.
            guard let s = loaded else { break }
            if let r = CountDispatch.evaluate(
                statement, in: s,
                after: history(before: statementIndex)) {
                print("count     \(r.sentence)")
                answeredAloud = true
            } else {
                // **NIL WAS SILENCE.** A count that could not be answered
                // printed nothing here, and the only word about it was the
                // notice reporter's — which runs in another function and
                // only for the failures it recognises. See `ScriptContext`.
                print("count     NOT COUNTED — `\(statement.render())` "
                      + "names nothing GAWP can count at this point in the "
                      + "script", to: &stdErr)
                refusedAloud = true
            }
        case .compute:
            // THE DISPATCH IS IN `ComputeDispatch`, SHARED WITH THE APP.
            //
            // It lived here, inside an executable no other target can
            // import, so `compute` worked in the CLI and the app could not
            // compute anything — the same shape as `measure` before
            // `LoadDefaults.evaluate` moved, and as the MTZ transform before
            // `MapFile.read` moved. Extracting it and leaving a copy here
            // would be the duplicate FFT I created and deleted on the same
            // afternoon, so this delegates rather than duplicates.
            guard let s = loaded else { break }
            if let r = scene.answering(statement, in: s, {
                ComputeDispatch.evaluate(statement, in: s)
            }) {
                print("compute   \(r.line)")
            } else {
                let kind = (statement.object?.text ?? "").lowercased()
                print("compute   "
                      + ComputeDispatch.unsupported(statement.render(),
                                                    kind: kind),
                      to: &stdErr)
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
                refusedAloud = true
            } else {
                print("sharpen   \(statement.render()) NOT APPLIED — no map "
                      + "is loaded. `load refine.mtz as the map` first "
                      + "(SYMMETRY_MAPS.md §2.1).", to: &stdErr)
                refusedAloud = true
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
            // **A PART OF THE STRUCTURE, PUT BACK.** The statements that
            // changed the coordinates are replayed from the file without
            // the alignment, so what comes back is the file's numbers and
            // any mutation made since is still there.
            let replay = MutationDispatch.effective(
                coordinateStatements + [statement], loaded: memberOrder)
            if key == nil, !replay.released.isEmpty,
               let pristine = coordinatePristine {
                let outcome = MutationDispatch.apply(
                    replay.kept, to: pristine, loaded: memberOrder)
                coordinateStatements = replay.kept
                if let memberKey = memberOrder.first {
                    members[memberKey] = outcome.structure
                }
                if loaded?.id == pristine.id { loaded = outcome.structure }
                print("unalign   \(who) — put back where the file has it")
                continue
            }
            if let key {
                alignments.removeValue(forKey: key)
                // **AND THE PER-RESIDUE DEVIATION GOES WITH IT**, 2026-12-18.
                // It was measured against a superposition that no longer
                // exists, so `colour the mutant by RMSD` after `unalign`
                // would paint distances to a structure this one is no longer
                // on top of — a stale number that still looks measured.
                // `PlacedStructure.unalign` does the same for the app.
                if let mk = memberKey(key, in: members) {
                    members[mk]?.rmsdByResidue = nil
                    members[mk]?.rmsdSource = nil
                }
                print("unalign   \(key) — superposition dropped, original "
                      + "coordinates restored (task 1.11: bitwise reversible)")
            } else if alignments.isEmpty {
                print("unalign   \(statement.render()) NOT APPLIED — nothing "
                      + "in this script is aligned, so there is nothing to "
                      + "undo. `align X to Y` first.", to: &stdErr)
                refusedAloud = true
            } else {
                let names = alignments.keys.sorted().joined(separator: ", ")
                print("unalign   \(statement.render()) NOT APPLIED — `\(who)` "
                      + "is not aligned. Aligned in this script: \(names)",
                      to: &stdErr)
                refusedAloud = true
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
    if atomsOnly { return }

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
    // **THE GEOMETRY THE OTHER BINARY MUST AGREE WITH**, reported where the
    // scene is BUILT rather than where it is drawn.
    //
    // The first version sat beside the raster `render` call and emitted
    // nothing for a two-structure script, because the composed path renders
    // elsewhere -- so parity reported "only one binary reported its
    // geometry" and the check measured nothing. Every figure comes through
    // this build, whatever is drawn afterwards.
    //
    // A PIXEL comparison was tried first and measures the wrong thing: the
    // CLI's export adds a legend and a scale bar and frames for a journal
    // column while the app renders a viewport, so two figures of the same
    // molecule in the same colour differed by 18% -- verified by rendering
    // both and looking at them.
    // **AN OVERLAY IS NOT IN THE FIGURE, AND THE REPORT SAYS SO.** `show
    // the ramachandran` opens a panel in the app's window. Here it changed
    // no pixel and printed no line: a statement accepted and answered with
    // nothing, which the coverage check scored as silent — correctly.
    if scene.ramachandranShown {
        let numbers = (try? Canon.parse("compute the ramachandran"))
            .flatMap { ComputeDispatch.evaluate($0, in: structure)?.summary }
        print("overlay   the Ramachandran plot is a panel in the app's "
              + "window, so a figure does not carry it"
              + (numbers.map { " — \($0)" } ?? ""), to: &stdErr)
    }
    let state = try SceneRenderer.build(scene: scene, structure: structure,
                                        device: renderer.device,
                                        surfaces: .mesh,
                                        // A figure being written to a file
                                        // has time to be measured.
                                        measureSurfaces: true,
                                        selfName: memberOrder.first,
                                        map: volume,
                                        mapSigma: scene.mapSigma,
                                        peers: peerSet(members, alignments: alignments),
                                        notify: { print($0) })
    // The weight of the map's lines, in this page's pixels. Set on the
    // renderer and not undone: every frame of this figure is this page.
    renderer.lineWidthPixels = state.linePixels(dpi: Float(plan.dpi))
    if let asked = state.meshWidthPoints {
        let px = renderer.lineWidthPixels
        let drawn = MeshStroke.passes(widthPixels: px)
        print("mesh      lines \(asked) pt wide: "
              + String(format: "%.2f", px) + " pixels at \(plan.dpi) dpi, "
              + (drawn.count == 1
                 ? "drawn once at \(Int((drawn[0].alpha * 100).rounded()))% "
                   + "of their colour"
                 : "drawn \(drawn.count) times over")
              + (state.mapMesh == nil && !scene.unitCellShown
                 ? " — and nothing in this figure is drawn in lines: "
                   + "`show the map as mesh` is what has them" : ""))
    }
    var camera = Camera(isOrthographic: true)
    if reportParity {
        let n = state.geometry.atomCount
        var visible = 0
        var seen = Set<UInt8>()
        var ribbonTotal = (state.ribbon?.indexCount ?? 0) / 3
        let col = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: max(n, 1))
        for i in 0..<n where state.geometry.isVisible(i) {
            visible += 1
            seen.insert(col[i])
        }
        // THE PEERS TOO. `memberOrder.dropFirst()` is exactly what the
        // compose loop below iterates, so this counts the atoms that loop
        // will draw -- the figure's total, which is comparable between the
        // binaries even though they disagree about which member is primary.
        // EVERY NUMBER IS A TOTAL, for the reason given in the app's copy:
        // the two binaries disagree about which member is primary, so a
        // per-primary count compares different structures.
        var composed = 0
        for name in memberOrder.dropFirst() {
            guard let other = members[name],
                  let built = try? SceneRenderer.build(
                    scene: scene, structure: other, device: renderer.device,
                    surfaces: .mesh, selfName: name, notify: { _ in })
            else { continue }
            let pn = built.geometry.atomCount
            composed += pn
            ribbonTotal += (built.ribbon?.indexCount ?? 0) / 3
            let pc = built.geometry.colourIndex.contents()
                .bindMemory(to: UInt8.self, capacity: max(pn, 1))
            for i in 0..<pn where built.geometry.isVisible(i) {
                visible += 1
                seen.insert(pc[i])
            }
        }
        print(ScriptReport.Geometry(
            atoms: n, visible: visible,
            ribbonTriangles: ribbonTotal,
            colours: seen.count, composedAtoms: composed).rendered)
    }
    // ORIENT BEFORE FRAMING. The extent a camera must cover does not depend
    // on the direction it looks from; reading it the other way round would be
    // a trap to leave for later.
    // **AND THE BIOLOGY SAYS WHICH WAY IS UP.**
    //
    // The app orients with `LoadOrientation.upDirection` — Marc,
    // 2026-12-23: *"The built-in 1bna structure should be vertically
    // aligned with the DNA helical axis"* — and this called the overload
    // WITHOUT the hint, so the tool framed by shape alone. 1BNA came out
    // of `gawp-cli` lying across the diagonal while the same structure
    // stood upright in the window: one structure, two binaries,
    // different figures, and the store screenshot was rendered by this
    // one. The same divergence as the motifs, found the same way.
    let up = loaded.flatMap { LoadOrientation.upDirection($0) }
    camera.orient(state.visiblePoints.map { SIMD3($0.x, $0.y, $0.z) },
                  up: up)
    // **A TILED FIGURE IS SHOWN SQUARE TO ITS GRID.** The line above
    // chooses from the atoms where they now are, and a grid of objects
    // is not a molecule: two by two it is as wide as it is tall, and
    // the four chains of 1BL8 came out in columns, read from the bottom
    // (2027-01-01, seen in the picture). The grid is laid out across
    // the objects' broadest face, so that face is what is shown, with
    // the first object top left.
    if let face = tiledFace {
        camera.orientation = simd_quatf(
            Objects.view(across: face.across, up: face.up))
    }
    // Framed on the SCREEN extents, not on a bounding sphere: every figure
    // this tool exports is 4:3 (`height = width * 0.75` below), and fitting a
    // sphere to the height left the width mostly empty.
    // **THE EXTENT, NOT THE ATOMS.** `framingPoints` is `visiblePoints`
    // plus whatever else has to be inside the frame — today the cell box,
    // which came out correct and ran off all four edges of the real window
    // while every camera went on framing the protein.
    camera.frame(points: state.framingPoints, aspect: figureAspect)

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
    // **EVERY CAMERA STATEMENT, IN SCRIPT ORDER, THROUGH THE SHARED WALK.**
    //
    // This was a bespoke block that took the LAST `look at` and ignored
    // everything else, with a second copy of the same logic in the app. Both
    // handled §4's optional direction and neither could handle the four
    // statements that arrived on 2026-11-25 — `turn the view …`, `look along
    // …`, `save the view as …` and `use the … view`. `ViewStatements.apply`
    // is that walk, called from both, so a script and the viewport cannot
    // disagree about where the author was standing.
    //
    // Taking the last `look at` was also wrong once a `turn` can follow one:
    // `look at the ligand` then `turn the view 90 degrees about y` means
    // frame the ligand and then turn.
    // **AND WHETHER THE SCRIPT PLACED THE CAMERA ITSELF**, which the
    // traced pass has to know: it re-frames by default, and re-framing
    // after `look at the ligand` throws the sentence away. See
    // `TracedFigure.render(reframe:)`.
    var cameraWasPlaced = false
    if let s = loaded {
        // **`the selection` IS A BOUND NAME**, so the resolver has to
        // watch the script's own `select` statements go past rather than
        // answer from a fresh engine. See `SelectionBinding`.
        let binding = SelectionBinding(s)
        let said = ViewStatements.apply(
            scene.script, to: &camera, aspect: figureAspect,
            spheres: { binding.spheres($0) }, observe: binding.observe)
        for line in said { print("camera    \(line)") }
        cameraWasPlaced = !said.isEmpty
    }
    // **THE VIEW MATRIX, now that there is a view.** The camera the figure
    // is drawn from: every camera statement in the script has been applied.
    if viewMatrixAsked > 0, let st = try? Canon.parse("show the view matrix"),
       let r = ReportDispatch.evaluate(
           st, in: loaded, savedViews: [],
           viewMatrix: loaded == nil ? nil
               : ViewStatements.rows(of: camera.viewMatrix),
           program: "gawp-cli") {
        for line in r.lines { print("report    \(line)") }
    }
    // **ONE FRAME OF A SPIN.** The last `spin` statement decides, as it
    // does in the app, where `spin nothing` after `spin` leaves the
    // viewport still: `Spin.axis` is nil for it and nothing turns.
    if let turn {
        camera.spin(about: turn.axis,
                    forSeconds: turn.degrees / Spin.degreesPerSecond)
        cameraWasPlaced = true
    }
    if let asked = atSeconds {
        let last = script.statements.last { $0.verb == .spin }
        // **A SPIN THAT SAYS HOW LONG STOPS THEN.** `for 4 seconds` was
        // parsed and read by nothing until 2027-01-01: the frame ten
        // seconds into a four-second spin had turned for ten.
        let seconds = min(asked, last.flatMap(SpinMovie.seconds) ?? asked)
        if let axis = last.flatMap({ Spin.axis(of: $0) }) {
            camera.spin(about: axis, forSeconds: seconds)
            cameraWasPlaced = true
            print("spin      "
                  + String(format: "%.1f° about %@ — the frame %.1f s into "
                           + "the turn, at %.0f° a second",
                           Spin.degreesPerSecond * seconds,
                           Spin.name(of: axis), seconds,
                           Spin.degreesPerSecond))
        } else if last != nil {
            print("spin      stopped — `spin nothing` was the last word, so "
                  + "the frame \(seconds) s in is the frame at rest")
        } else {
            print("spin      --at-seconds was given and the script does not "
                  + "spin, so this is the still it would have been",
                  to: &stdErr)
        }
    }

    let height = pixelPage?.height
        ?? Int(Double(plan.pixelWidth) * 0.75)
    // The FIGURE's ground, not the app's (STYLE.md §7). A figure exported on
    // the app's dark chrome would carry a background the journal never asked
    // for and the author never chose.
    // **THE GROUND'S ACTUAL COLOUR**, not a luminance guess. This was
    // `background == "white" ? 1 : 0.05`, which was fine while the only two
    // answers were white and the app's dark grey and became a silent wrong
    // answer the moment the language could say `colour the background in
    // light grey`. See `FigureAppearance.groundColour`.
    // Taken from the APPLIED SCENE rather than re-read from the script:
    // `SceneState` journals it when `colour the background in …` is applied,
    // so there is one reader and the app cannot disagree with the CLI about
    // a figure's ground.
    if let phrase = scene.ground {
        figure.background = phrase
        print("ground    \(phrase) · \(figure.groundColour.hex)")
    }
    // Rendered on white, and again on black by the `matte` run below; the
    // difference between the two is the ground's share of each pixel. A
    // ground the script also states is not written, and that is said.
    if matte != nil {
        figure.background = "black"
    } else if transparentGround {
        if let stated = scene.ground {
            print("ground    \(stated) is not written: the script asks "
                  + "for a transparent ground, so the figure has none. "
                  + "It is taken as what the figure will be laid on, and "
                  + "the labels, scale bar and legend are inked to be "
                  + "read against it.")
        }
        figure.background = "white"
    }
    let ground = figure.groundColour
    let g = ground.r
    // TIER B ON EXPORT. A still figure is the case that benefits most: it is
    // looked at for longer than any viewport frame, printed at 300 dpi, and
    // the aliasing on a ribbon edge survives into the PDF. Twenty samples cost
    // nothing a user notices, because they already pressed export.
    let samples = Int(flagValue("--samples") ?? "") ?? ExportSampling.settle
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
    // **THE AUTHOR'S OWN `with shadows`, read from the script AS TYPED.**
    //
    // `scene` cannot answer this. The opening default's decoration is
    // GRAFTED onto the line that replaced it — `show the protein as
    // cartoon in light grey, 60% transparent` becomes `... with shadows`
    // — so by the time the scene is built, a decoration nobody typed sits
    // on a statement the author did type, and the two are indis-
    // tinguishable. The same merge put one statement in the parity report
    // under two names; see `INTERFACE.md`, 2026-12-14.
    //
    // `script.statements` is the file. If `with shadows` is in there, the
    // author asked for it.
    let authorAskedShadows = !regenerated && script.statements.contains { st in
        st.modifiers.contains {
            $0.kind == .withDecoration && $0.canonical.contains("shadows")
                && !$0.canonical.hasPrefix("without ")
        }
    }
    // **`with ambient occlusion` IS A LIGHTING, AND IT NEEDS THE TRACER.**
    //
    // Occlusion is what a path tracer computes; there is no occlusion in a
    // rastered frame to switch to. So the decoration asks for tier C the
    // same way `with shadows` does, and then chooses `ambient only`:
    // shape read by occlusion alone, with no key light. That mode has
    // worked since §6 and could be reached only through a command-line
    // flag — so the app, which has no flags, could never ask for it.
    let occlusionAsked = decorationsAsked.contains("ambient occlusion")
    let shadowsAsked = decorationsAsked.contains("shadows") || occlusionAsked
    /// The traced frame, when the script asked for shadows. Nil means
    /// the raster render below produces the figure.
    var tracedFrame: ImpostorRenderer.Frame?

    // **A LATER STATEMENT BEATS AN EARLIER `with shadows`.** See
    // `TracedFigure.verdict`: the loader's default asks for shadows on
    // every structure, and a style sheet or statement after it that asks
    // for something tier C cannot draw must get its figure, rastered, and
    // not an exit code. The Ink sheet's toon cartoon was the first to be
    // refused for shadows nobody typed.
    var yieldedToRaster = false
    if shadowsAsked, !rest.contains("--trace"),
       case .raster(let why) = TracedFigure.verdict(scene, state: state) {
        yieldedToRaster = true
        print("tier C    NOT TRACED — this figure has "
              + why.joined(separator: ", and ")
              + ", asked for after `with shadows` was, and tier C does not "
              + "draw it. The figure is rastered. Say `with shadows` on the "
              + "statement itself to insist, and be told why it cannot be "
              + "had.")
    }
    if !yieldedToRaster, rest.contains("--trace") || shadowsAsked {
        if shadowsAsked {
            let asked = occlusionAsked
                && !decorationsAsked.contains("shadows")
                ? "`with ambient occlusion` — tracing, because occlusion is "
                  + "what a path tracer computes and a rastered frame has none"
                : "`with shadows` — tracing, because shadows are what tier C "
                  + "is for"
            print("tier C    \(asked)")
        }
        // THE TRACE IS IN `TracedFigure`, SHARED WITH THE APP.
        //
        // It lived here and nowhere else, so `with shadows` worked in the CLI
        // and was accepted and dropped in the app, silently. Every rule it
        // carries was paid for — the scene's own visible geometry rather than
        // the whole file, bit-packed visibility, and a cartoon refused rather
        // than traced — and they are now in one place for both callers.
        // `--lighting` REACHES THE TRACE. It is resolved for the raster
        // figure further down, after this branch has already drawn, so a
        // traced figure asked for `--lighting flat` came out three point.
        // The flag still wins, so a figure can be re-lit without editing
        // the script — but the SENTENCE is what the app has.
        let tracedLightingName = flagValue("--lighting")
            ?? TracedFigure.lighting(scene).rawValue
        guard let tracedLighting = Lighting(rawValue: tracedLightingName) else {
            let names = Lighting.allCases.map(\.rawValue).joined(separator: ", ")
            print("unknown lighting '\(tracedLightingName)'; §6 names: \(names)",
                  to: &stdErr)
            exit(2)
        }
        // Optional, because a trace refusal now rasters instead of
        // ending the run: see the `catch` below.
        let traced: ImpostorRenderer.Frame?
        do {
            let out = try TracedFigure.render(
                scene: scene, state: state, renderer: renderer,
                camera: camera, reframe: !cameraWasPlaced,
                width: plan.pixelWidth, height: height,
                samples: Int(flagValue("--samples") ?? "") ?? ExportSampling.traced,
                bounces: Int(flagValue("--bounces") ?? "") ?? 3,
                denoise: !rest.contains("--no-denoise"),
                lighting: tracedLighting,
                background: SIMD3(ground.r, ground.g, ground.b))
            traced = out.frame
            // BOTH COUNTS, because a cartoon traces zero atoms and a
            // space-filling figure traces zero triangles, and each of those
            // zeroes is also what a failed trace reports.
            var what = "\(out.atoms) atoms"
            if out.triangles > 0 {
                what = out.atoms > 0
                    ? "\(out.atoms) atoms and \(out.triangles) ribbon triangles"
                    : "\(out.triangles) ribbon triangles"
            }
            // AND THE BONDS, which a traced figure did not have until
            // 2026-12-01 while the line above it said "sticks 33 bonds".
            if out.bonds > 0 { what += " and \(out.bonds) bonds" }
            print(String(format: "tier C    %@ traced in %.2fs",
                         what, Date().timeIntervalSince(t0)))
        } catch let refusal as TracedFigure.Refusal {
            // **A REFUSAL HERE RASTERS; IT DOES NOT END THE RUN.**
            //
            // `verdict` above already yields to raster when it can SEE the
            // conflict coming. This is the same conflict, found later by
            // the one piece of code with the whole figure in front of it.
            //
            // Exiting meant `fixtures/figure3.gawp` — a spec demo figure,
            // with a transparent selection in it — exported NOTHING: exit
            // 1 and no file, under a `with shadows` nobody typed. Five
            // Phase 4 checks and one Phase 1-3 check had been failing on
            // exactly that, and README cited all six as passing.
            //
            // The refusal's rule is in this file's header and it is right:
            // *"a warning above a wrong figure is still a wrong figure"* —
            // tracing the atoms under a ribbon hands back a space-filling
            // model under the name of a ribbon. A RASTERED figure is not
            // that. It honours every statement in the script and has no
            // shadows. The choice here is not between a right figure and a
            // wrong one; it is between a right figure without shadows and
            // no figure at all, and the script is told what it lost.
            //
            // `--trace` is how to insist and be told why it cannot be had.
            // It is never a default, so a run that names it means it.
            // **INSISTING IS SAYING IT ON THE STATEMENT, not passing a
            // flag.** The yield above already tells the author how to
            // insist — *"Say `with shadows` on the statement itself"* —
            // and `ci.sh` checks that `show the protein as surface, 50%
            // transparent with shadows` still fails. It must: the author
            // named the transparency and the shadows together, so the
            // contradiction is theirs and a figure without one of them is
            // not what they asked for. figure3 names neither; it inherits
            // `with shadows` from the opening default, and rasters.
            if rest.contains("--trace")
                || (authorAskedShadows
                    && TracedFigure.insistedOnShadows(scene)) {
                print("tier C    \(refusal.description)", to: &stdErr)
                exit(1)
            }
            // The refusal's own advice is "export without shadows for
            // this figure", which is now what this does — so it is cut
            // rather than printed beside the thing it asks for.
            let why = refusal.description
                .replacingOccurrences(
                    of: " Export without shadows for this figure.", with: "")
                .replacingOccurrences(
                    of: " Export without shadows for those.", with: "")
            print("tier C    NOT TRACED — \(why) The figure is rastered "
                  + "instead, with every statement in it drawn and no "
                  + "shadows. Pass `--trace` to insist and be told why it "
                  + "cannot be had.")
            yieldedToRaster = true
            traced = nil
        }
        // **AND IT GOES THROUGH THE SAME COMPOSITION AS THE RASTER ONE.**
        //
        // This wrote the PNG here and RETURNED, six hundred lines before the
        // legend and the scale bar are drawn — so `show the protein as
        // cartoon with shadows` produced a figure with no legend, no scale
        // bar and no provenance. A ramp-coloured traced figure had a colour
        // scale nobody could read, which is §4 rule ② broken in the file.
        //
        // The frame carries on as `tracedFrame` instead, and the raster
        // render below is skipped rather than the whole pipeline after it.
        tracedFrame = traced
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
    let figureMaterial = scene.inOrder(scene.materials, .materials).last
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

    // A traced frame replaces the raster render and nothing else: every
    // composition step below — legend, scale bar, colour-vision check,
    // provenance — runs on whichever one this is.
    // **WHAT THE SURFACE MESH OWES AS A CLOSED SURFACE.**
    //
    // A closed surface has two triangles on every edge. Where it has more,
    // sheets meet along an edge — and those extra sheets are invisible
    // under an opaque surface and read as small dark patches through a
    // transparent one, which is the "blotchy" in Marc's note of
    // 2026-12-12. Reported because it is a property of the figure being
    // written, and because a number that is never printed is a number
    // nobody checks. Export only: see `InterleavedMesh.manifoldness`.
    if let mesh = state.surfaceOverModel ?? state.surfaceMesh,
       mesh.vertexCount > 0 {
        if let m: Manifoldness = mesh.manifoldness, !m.isClosedManifold {
            let pct = Double(m.seam) / Double(max(m.edges, 1)) * 100
            print("mesh      \(m.seam) of \(m.edges) surface edges carry "
                  + "more than two triangles "
                  + "(\(String(format: "%.1f", pct))%), "
                  + "\(m.boundary) carry one, \(m.components) component(s) "
                  + "— a closed surface has none of the first two")
        }
    }

    var frame = try tracedFrame ?? renderer.render(
        geometry: state.geometry, bonds: state.bonds, ribbon: state.ribbon,
        instances: state.instances, camera: camera,
        width: plan.pixelWidth, height: height,
        clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                 Double(ground.b), 1),
        samples: samples, material: figureMaterial,
        lighting: figureLighting,
        // **AND THE TRANSPARENT SURFACE, ON THE OIT PASS.**
        //
        // Task 2.13 asks for "50% surface over cartoon correct, not
        // approximate", and the word the spec's own note dwells on is
        // ORDER: a surface is a closed shell whose front and back cover
        // the same pixel, so no draw order composites it correctly
        // against itself. `TransparencyPass` was written for exactly
        // that and had never been constructed outside its own tests.
        transparent: state.transparentSurface.map {
            ($0, state.surfaceAlpha)
        })

    // **WHAT THE TRANSPARENT SURFACE ACTUALLY DID TO THE FIGURE.**
    //
    // Not "the pass ran" — a line that prints whenever a transparent
    // surface exists says nothing, and the check that reads it can only
    // pass. The same figure is rendered once WITHOUT the surface and the
    // two are compared pixel for pixel, so the number is the surface's
    // effect and nothing else. One extra render, on the export path, for
    // a figure being written to a file.
    //
    // The old composite's line stood here and said `N pixels blended`,
    // which was the same idea measured on a mechanism that no longer
    // draws this figure.
    if let clear = state.transparentSurface, tracedFrame == nil {
        let pct = Int(((1 - state.surfaceAlpha) * 100).rounded())
        let bare = try? renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: state.ribbon, instances: state.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
            samples: 1, material: figureMaterial, lighting: figureLighting)
        let with = try? renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: state.ribbon, instances: state.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
            samples: 1, material: figureMaterial, lighting: figureLighting,
            transparent: (clear, state.surfaceAlpha))
        if let bare, let with {
            var differ = 0
            for i in stride(from: 0, to: min(bare.colour.count,
                                             with.colour.count), by: 4)
            where bare.colour[i] != with.colour[i]
               || bare.colour[i + 1] != with.colour[i + 1]
               || bare.colour[i + 2] != with.colour[i + 2] {
                differ += 1
            }
            let total = bare.colour.count / 4
            let share = Double(differ) / Double(max(total, 1)) * 100
            print("transparent at \(pct)% transparent, order-independent "
                  + "— \(differ) of \(total) pixels "
                  + "(\(String(format: "%.1f", share))%) differ from the "
                  + "same figure without the surface · task 2.13")
        }
    }

    // THE MAP CONTOUR, COMPOSITED OVER THE MODEL.
    //
    // A density figure is a model AND a contour; they cannot share the one
    // ribbon slot, so the contour is rendered as its own layer and blended —
    // the mechanism the transparency layers below already use.
    //
    // Semi-transparent, because a solid contour hides the model it is there
    // to justify. 0.45 is close to the mesh weight a crystallographer
    // expects from Coot.
    // **A MESH OVER THE MODEL, NOT A SURFACE OVER THE MESH.**
    //
    // Marc, 2026-12-13: *"The electron density should be a fine mesh, not
    // a surface, use pymol like defaults."* `SceneRenderer` was taught to
    // draw a wireframe and the figure path was not, so this composite went
    // on uploading the isosurface's TRIANGLES and blending them over a
    // frame that already had the mesh in it — 568,576 pixels of
    // translucent surface veiling the cartoon the density is there to
    // justify. Both pictures side by side are in the 2026-12-13 log.
    //
    // It blends 0 pixels as a wireframe, because the base frame already
    // carries the same lines: a map is an obstacle to tracing
    // (`TracedFigure.obstacles`), so a density figure falls back to the
    // raster render, where `SceneRenderer` drew those lines. It stays here
    // because it is reached when the base is traced and the mesh is not
    // already in it, and because a layer that adds nothing is the right
    // thing for a layer that would otherwise add a surface.
    if let mapMesh = state.mapMesh, mapMesh.vertexCount > 0,
       let mapRibbon = try? RibbonMesh(device: renderer.device),
       mapRibbon.appendLines(
           vertices: mapMesh.vertices,
           lines: MapIsosurface.wireIndices(mapMesh.indices)) {
        let over = try renderer.render(
            geometry: state.geometry, bonds: state.bonds, ribbon: mapRibbon,
            instances: state.instances, camera: camera,
            width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
            samples: samples)
        let blend = ImpostorRenderer.Frame.blended(frame, with: over,
                                                   alpha: 0.45)
        frame = blend.frame
        print("mesh      the map composited over the model as a "
              + "wireframe, \(blend.pixels) pixels — 45%, and mostly holes, "
              + "so the chain shows through and the fit can be judged")
    }

    // **THE CELL BOX REACHES A TRACED FIGURE THE SAME WAY.**
    //
    // Twelve edges are lines, and the tracer traces triangles, so the box
    // the rasteriser draws is absent from every exported figure unless it
    // is composited. Found by measuring: the export was identical to the
    // byte, 0 of 1,687,500 pixels, while the geometry reached the GPU and
    // the draw call was issued — all of it into a frame that was then
    // thrown away for the traced one.
    //
    // Full alpha, unlike the map: a cell box is a dozen lines and there
    // is nothing behind them to hide.
    if scene.unitCellShown, let cell = loaded?.cell,
       let cellRibbon = try? RibbonMesh(device: renderer.device) {
        var verts: [Float] = []
        let slot = Float(PaletteTexture.greySlot(percent: 55) ?? 0)
        for p in cell.corners {
            verts.append(contentsOf: [p.x, p.y, p.z, slot, 0, 0, 1, 0])
        }
        var idx: [UInt32] = []
        for (a, b) in UnitCell.edges {
            idx.append(UInt32(a)); idx.append(UInt32(b))
        }
        if cellRibbon.appendLines(vertices: verts, lines: idx) {
            let over = try renderer.render(
                geometry: state.geometry, bonds: state.bonds,
                ribbon: cellRibbon, instances: state.instances,
                camera: camera, width: plan.pixelWidth, height: height,
                clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                         Double(ground.b), 1),
                samples: samples)
            let blend = ImpostorRenderer.Frame.blended(frame, with: over,
                                                       alpha: 1.0)
            frame = blend.frame
            print("cell      the unit cell composited, \(blend.pixels) "
                  + "pixels — \(cell.described)")
        }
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
    // **UNLESS THE OIT PASS ALREADY DREW IT.** `state.transparentSurface`
    // is set exactly when the surface was kept out of the opaque mesh and
    // accumulated instead, so the base frame already carries it, correctly
    // and order-independently. Blending it again here would draw the
    // surface twice and make a 50% figure read as 75%.
    if state.transparentSurface == nil,
       let over = state.surfaceOverModel, over.vertexCount > 0,
       let surfRibbon = try? RibbonMesh(device: renderer.device),
       surfRibbon.upload(vertices: over.vertices, indices: over.indices) {
        let asked = scene.inOrder(scene.transparency, .transparency)
            .first { Style(rawValue: scene.styles[$0.key] ?? "")?.group
                        == .surface }?.value
        let alpha = 1 - (asked ?? 0)
        // **ONLY THIS DRAW READS `normal.w` AS A SEAM.** The cartoon packs
        // its pick ID into that channel, so the band is switched on around
        // the surface layer and off again straight after. See
        // `CameraUniforms.seam`.
        renderer.seamBand = InterleavedMesh.seamBand
        defer { renderer.seamBand = 0 }
        let layer = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: surfRibbon, instances: state.instances,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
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
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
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
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1),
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
    // THE COMPOSITION IS IN `TransparentFigure`, SHARED WITH THE APP.
    //
    // It lived here, in this loop, and nowhere else — so `60% transparent`,
    // which is the first example in the App Store description, worked in the
    // CLI and produced a byte-identical figure in the app. One copy now, and
    // only the REPORTING differs: the CLI prints, the app shows cards.
    // **AND THE SELECTION SPLIT STANDS DOWN when the OIT pass drew it.**
    //
    // Three mechanisms were trying to render one transparent surface: the
    // accumulation pass in the base frame, the `surfaceOverModel`
    // composite above, and this split. The split works by SELECTION, and
    // a cartoon with a transparent surface over it is one selection in
    // two styles, so its "front" layer is the whole molecule and its
    // "behind" layer is empty — which is why, with the surface no longer
    // baked into the opaque mesh, it drew the atoms as spheres over the
    // correct figure. Photographed; that is the only way it showed up.
    let composed = state.transparentSurface != nil
        ? (frame: frame, layers: [TransparentFigure.Layer]())
        : TransparentFigure.compose(
        frame, scene: scene, structure: structure,
        device: renderer.device, renderer: renderer, camera: camera,
        width: plan.pixelWidth, height: height,
        clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                 Double(ground.b), 1),
        samples: samples, material: figureMaterial, lighting: figureLighting,
        surfaces: .mesh, selfName: memberOrder.first,
        peers: peerSet(members, alignments: alignments))
    frame = composed.frame
    for layer in composed.layers {
        switch layer.outcome {
        case .selectsNothing:
            print(String(format: "transparent %@ at %.0f%%: selects nothing",
                         layer.selection, layer.fraction * 100), to: &stdErr)
        case .couldNotRender:
            print(String(format: "transparent %@ at %.0f%%: the layers could "
                         + "not be rendered, so the figure is OPAQUE there",
                         layer.selection, layer.fraction * 100), to: &stdErr)
        case .blended:
            print(String(format: "transparent %@ at %.0f%% · %d pixels blended",
                         layer.selection, layer.fraction * 100,
                         layer.blendedPixels)
                  + (layer.needsOIT
                     ? " (overlapping transparent selections would need OIT)"
                     : ""))
        }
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
    // THE NOTICE IS PRINTED BY THE CALLER, once per run, in `main.swift`
    // right after the "ok — N statements" line. It used to be here, which
    // meant it appeared only when a figure was written: a bare
    // `gawp-cli run spin.gawp` never mentioned the spin it had not applied.
    // `render-script`, the other entry to this function, goes through the
    // same `run` case.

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
        // `label the visible residues`: what the finished script has
        // left in the figure. See `SceneState.onShow`.
        engine.onShow = scene.onShow(in: s, engine: engine)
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
            // **WHAT THE LABEL SAYS**, from the one reader the app uses.
            // A per-atom content, a chain, or the author's own words is
            // drawn from `LabelContent.notes`; the residue label below is
            // what it always was.
            switch LabelContent.notes(
                scene.labelContent[key] ?? .residue(each: false),
                atoms: Array(sel.atomIndices), in: s) {
            case .tooMany(let n):
                print("label     NOT DRAWN — `\(key)` is \(n) atoms, and "
                      + "\(LabelContent.limit) labels is the most a figure "
                      + "can carry and still be read. Name fewer.",
                      to: &stdErr)
                continue
            case .notes(let notes):
                var drawn = 0
                for note in notes {
                    if let placed = LabelRenderer.place(
                        note.text, at: note.position, viewProjection: vp,
                        width: plan.pixelWidth, height: height,
                        arrow: note.arrow, marker: note.marker) {
                        placedLabels.append(placed)
                        drawn += 1
                    }
                }
                // An arrow says what it points at, since it has no words
                // of its own to print.
                if notes.allSatisfy(\.marker), !notes.isEmpty {
                    print("label     a marker, at the centre of `\(key)`"
                          + (drawn < notes.count
                             ? " — NOT DRAWN: it is outside the frame" : ""))
                    continue
                }
                if notes.allSatisfy(\.arrow), !notes.isEmpty {
                    print("label     an arrow, pointing at `\(key)`"
                          + (drawn < notes.count
                             ? " — NOT DRAWN: it is outside the frame" : ""))
                    continue
                }
                let shown = notes.prefix(6).map(\.text)
                    .joined(separator: ", ")
                print("label     \(drawn) of \(notes.count) written: "
                      + shown + (notes.count > 6 ? ", …" : "")
                      + (drawn < notes.count
                         ? " (the rest are outside the frame)" : ""))
                continue
            case .residueLabels:
                break
            }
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
    // §14 defines `FORMAT := png | pdf | svg | tiff`, and since task 4b.6
    // all four are written. SVG was refused for the right reason — a raster
    // named `.svg` sent to a journal that asked for vector is the most
    // expensive silent wrong answer this exporter could produce — and the
    // refusal is replaced by a container rather than by a looser check:
    // `FigureFormat.isVector` is what both branches below ask.
    let askedFormat = script.statements
        .filter { $0.verb == .export }
        .compactMap { st -> String? in
            st.modifiers.first { $0.kind == .asName }?.operands.first
        }
        .last { ["png", "pdf", "svg", "tiff"].contains($0.lowercased()) }
    // The path decides, falling back to the script's clause when `--out`
    // carries no extension to decide with.
    let onDiskExt = (outPath as NSString).pathExtension.lowercased()
    let effectiveFormat = onDiskExt.isEmpty
        ? (askedFormat?.lowercased() ?? "png") : onDiskExt

    // **RESOLVED HERE, ABOVE THE PEN PASSES, and that is the whole point of
    // moving it.**
    //
    // The passes below ink `pixels`; a `.pdf` target throws `pixels` away
    // and rebuilds the figure out of vector facets. So `--out figure.pdf`
    // with `with hatching` printed *"28,549 inked pixels"* and wrote a file
    // with none of them — a report that is positively wrong about the file
    // beside it, which is worse than the silence this block was written to
    // end. Measured on `use the Press style`: 78,633 screened and 9,820
    // outlined pixels announced, and a plain shaded ribbon in the PDF.
    // **ASKED OF THE TYPE, not of the string.** This was
    // `effectiveFormat != "pdf"` and the SVG container would have had to be
    // remembered here, in the writer branch below and in the app — three
    // edits for one format, which is how a format gets written and reached
    // from one path only.
    let targetIsRaster = !FigureFormat.isVector(effectiveFormat)

    // **THE FIGURE'S FURNITURE, PLACED BEFORE THE FORMAT BRANCHES.**
    //
    // Both of these were computed below the `.pdf` early return, so the
    // vector exporter -- the format §8's "labels and measurement lines
    // export as true vectors" is actually about -- carried neither. A PNG
    // of a measured figure stated the distance; the PDF of the same script
    // stated nothing, and said nothing about stating nothing.
    let placedMeasurements: [MeasurementLines.Placed] = {
        guard !measured.isEmpty, let s = loaded else { return [] }
        return MeasurementLines.place(
            measured, in: s, camera: camera,
            aspect: Float(plan.pixelWidth) / Float(height))
    }()
    let pointsPerAngstrom: Double = {
        let halfHeight = Double(camera.distance)
            * tan(Double(camera.fieldOfView) * .pi / 360)
        guard halfHeight > 0 else { return 0 }
        return Double(height) / (2 * halfHeight) * 72 / Double(plan.dpi)
    }()
    // Labels as tall as something in the scene are sized here, where the
    // scene's scale on this page is known.
    let labelSized = scene.labelPoints(perÅngström: pointsPerAngstrom)
    let labelPts = labelSized.points
    if let said = labelSized.said, !scene.labelled.isEmpty { print(said) }

    if let matte {
        matte.pixels = frame.colour
        return
    }
    var onBlack: [UInt8]?
    if transparentGround {
        let box = MatteBox()
        try Quietly.run {
            try executeScript(script, to: outPath, plan: plan, preset: preset,
                              figure: figureIn, stamp: stamp,
                              annotate: annotate, bare: bare,
                              regenerated: regenerated, atSeconds: atSeconds,
                              pixelPage: pixelPage, matte: box, turn: turn)
        }
        if box.pixels.count == frame.colour.count {
            onBlack = box.pixels
        } else {
            print("ground    a transparent ground NOT WRITTEN — the second "
                  + "render came back a different size "
                  + "(\(box.pixels.count / 4) pixels against "
                  + "\(frame.colour.count / 4)). The figure is on white.",
                  to: &stdErr)
        }
    }
    var pixels = frame.colour

    // **THE TITLE'S WORDS.** `label the figure as …` carries its own;
    // `label the figure` is given the name the structure was loaded under,
    // and told so below. Resolved here because both writers need the same
    // words and only this function knows which structure is the figure's.
    let figureTitle = scene.titleWords(structure: loaded?.id)

    // §3's DECORATIONS: applied, or said to be unapplied.
    //
    // Six of them were silent no-ops — the statement parsed, round-tripped,
    // and the figure came out pixel-identical. Some are legitimately nothing
    // in context (`with hydrogens` on a structure that has none, `with
    // arrows` on sticks), and that is worth SAYING rather than leaving a
    // reader to wonder which.
    // `shadows` is not among them: it routed to tier C above and returned.
    let decorationsSeen = decorationsAsked
    // HATCHING FIRST, THEN OUTLINES, and **this file had it the other way
    // round for as long as both passes have existed.**
    //
    // The comment that stood here said hatching-before-outlines would be
    // wrong, and the code below it ran outlines first — so the paragraph
    // described the right rule and the lines under it broke it. `GAWPApp`
    // ran them the right way round, citing *"the CLI's"* order as its
    // authority, and the test that guarded the order read `GAWPApp.swift`
    // alone. Three statements of the rule, one of them executable, and the
    // executable one disagreed.
    //
    // An outline is the subject's edge, drawn at a flat ink value. Hatching
    // afterwards sees that ink as deep interior shade, so it re-inks the
    // line it has just been given and darkens it in bands:
    // `HatchPassTests.theEdgeSurvivesTheHatching` measures exactly which
    // edge pixels stop being the outline's own ink. Outlines last is also
    // how the idiom works on paper — the pen goes round the shape, then
    // fills it.
    //
    // THE TWO INTERIOR PASSES BOTH RE-EXPRESS THE SHADING THE RENDERER
    // COMPUTED, which is why `shading` is taken before either of them runs.
    // Screening the tone out of a buffer hatching has already drawn into
    // would halftone the hatch lines as though they were shade: the defect
    // this comment's first paragraph is about, in its other costume.
    // THE SHADING THE RENDERER COMPUTED, taken once, for whichever
    // interior passes run. Every one of them re-expresses that tone and
    // none re-expresses another's ink.
    // **THE ARTICLE IS PART OF THE OPERAND.** `with a wash` arrives as
    // `a wash`, the way `with a base ladder` arrives as `a base ladder`, so
    // an equality test against `wash` is false and the pass silently did
    // nothing while the statement parsed and round-tripped — this file's
    // signature defect, found by rendering rather than by reading. Matched
    // the way `probe` and `carbons` already are, so the next decoration
    // with an article in front of it cannot repeat it.
    func asked(_ word: String) -> Bool {
        decorationsSeen.contains { $0 == word || $0.hasSuffix(" \(word)") }
    }
    let interior = ["hatching", "halftone", "flat colour", "wash"]
        .filter { asked($0) }
    let shading = interior.count > 1 ? pixels : nil
    if !targetIsRaster {
        // SAID, NOT SILENT, in the idiom the rest of this block already
        // uses for a decoration that is legitimately nothing in context.
        // A screen-space pass has no vector layer to live in: it re-expresses
        // the tone of RENDERED PIXELS, and a hybrid PDF's cartoon is paths.
        for word in ["hatching", "halftone", "flat colour", "wash",
                     "outlines"] where asked(word) {
            print("\(word.padding(toLength: 8, withPad: " ", startingAt: 0))"
                  + "  not applied: a .\(effectiveFormat) carries vector "
                  + "paths and a screen-space pass has none — export to .png "
                  + "for it")
        }
    }
    if targetIsRaster, asked("hatching") {
        let inked = HatchPass.apply(to: &pixels, depth: frame.depth,
                                    width: plan.pixelWidth, height: height,
                                    dpi: plan.dpi)
        print("hatching  \(inked) inked pixels at \(plan.dpi) dpi "
              + "(interior shading as line density, STYLE.md §3)")
    }
    if targetIsRaster, asked("halftone") {
        let inked = HalftonePass.apply(to: &pixels, depth: frame.depth,
                                       width: plan.pixelWidth, height: height,
                                       dpi: plan.dpi, source: shading)
        print("halftone  \(inked) inked pixels at \(plan.dpi) dpi "
              + "(interior shading as dot area, STYLE.md §3)")
    }
    if targetIsRaster, asked("flat colour") {
        let moved = FlatColourPass.apply(to: &pixels, depth: frame.depth,
                                         width: plan.pixelWidth,
                                         height: height, source: shading)
        print("flat      \(moved) pixels moved to "
              + "\(FlatColourPass.defaultLevels) bands "
              + "(the figure as flat areas of colour, STYLE.md §3)")
    }
    if targetIsRaster, asked("wash") {
        let moved = WashPass.apply(to: &pixels, depth: frame.depth,
                                   width: plan.pixelWidth, height: height,
                                   dpi: plan.dpi, source: shading)
        print("wash      \(moved) pixels softened at \(plan.dpi) dpi "
              + "(the modelling as a wash, STYLE.md §3)")
    }
    if targetIsRaster, asked("outlines") {
        let drawn = OutlinePass.apply(to: &pixels, depth: frame.depth,
                                      width: plan.pixelWidth, height: height)
        print("outlines  \(drawn) edge pixels (cel-shaded edges, STYLE.md §3)")
    }
    // **THE FIGURE BECOMES A LAYER, and the furniture gets one of its
    // own.** Everything above is the figure — the render and its ink
    // passes — and everything below is drawn over it by CoreGraphics. From
    // here `pixels` starts clear, so a label's edge carries its own
    // coverage instead of a fringe of the white it was drawn on.
    var figureLayer: [UInt8]?
    if let onBlack {
        let layer = TransparentGround.layer(onWhite: pixels, onBlack: onBlack)
        let share = TransparentGround.coverage(of: layer)
        print(String(format: "ground    none — written transparent. "
                     + "%.1f%% of the frame is clear and %.1f%% opaque; "
                     + "the rest is edge. Rendered twice, on white and on "
                     + "black, to tell figure from ground.",
                     share.clear * 100, share.opaque * 100))
        figureLayer = layer
        pixels = [UInt8](repeating: 0, count: pixels.count)
        // **WHAT THE FURNITURE IS INKED FOR.** It was drawn in the dark
        // ink a white ground wants, and a figure with no ground is most
        // often wanted for a DARK slide: the first one looked at on
        // indigo had a scale bar nobody could see. A script that states
        // a ground and asks for none has said what the figure will sit
        // on, so that is what the ink is chosen against.
        if let stated = scene.ground {
            figure.background = stated
        } else {
            print("ground    its labels, scale bar and legend are inked "
                  + "for a light ground. For a dark one, state it: "
                  + "`colour the background in black` before the export "
                  + "inks them to be read on black, and is still not "
                  + "written.")
        }
    }
    // **A PASS TAKEN OFF IS SAID TO BE OFF.** `show atoms without
    // shadows` used to print *not applied in v1* and leave the figure
    // identical to the pixel; it now takes the pass out of the scene, and
    // the report says which and what the figure is instead.
    for word in scene.withheld.sorted() {
        let what: String
        switch word {
        case "shadows", "ambient occlusion":
            what = tracedFrame == nil
                ? "taken off — the figure is rastered, with no traced pass"
                : "taken off, and the figure is still traced because "
                  + "another statement asks for it"
        default:
            what = "taken off — the pass is not run"
        }
        print("decoration without \(word): \(what)")
    }
    for word in decorationsSeen.sorted()
        where !["hatching", "halftone", "flat colour", "wash", "outlines"]
            .contains(where: { word == $0 || word.hasSuffix(" \($0)") })
        && !word.hasSuffix("carbons") {
        // The three pen passes are reported above, applied or not.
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
        case "shadows":
            // **IT IS APPLIED, AND ON EVERY FIGURE.** `with shadows` reached
            // the `default:` arm below and was reported as "not applied in
            // v1" — which became false on 2026-11-29, when Marc asked for
            // every structure to open traced and the loader started emitting
            // this very decoration into the script. The exporter honours it;
            // the reporter said it did not.
            //
            // The gate caught it by name ("a decoration the exporter
            // supports was reported as unsupported"), which is the check
            // that exists because a tool saying it cannot do the thing it
            // has just done is worse than one that stays quiet.
            //
            // The condition is the hardware's, not the version's: see
            // `prepareTracer`, which says so once when a GPU cannot trace.
            why = "applied on the settled frame — the figure traces when the "
                + "camera stops, and stays raster while it moves so an "
                + "interactive frame keeps its 8.3 ms budget"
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
            // **ARROWS ARE NOT BASES.**
            //
            // Everything below this point reasons about nucleotide bases,
            // so `without arrows` — which is `Decoration.withoutArrows`,
            // the strand arrowhead switch — was answered with "this
            // structure has no nucleic acid, so there are no bases to
            // draw". It had been applied. The note described a different
            // decoration entirely, on a protein that has no bases and was
            // never asking about them.
            if w.contains("arrow") {
                if w.hasPrefix("without ") {
                    // **AND IT SAID "OFF" FOR A FIGURE THAT STILL HAD THEM,
                    // 2026-12-20 — the third wrong note on this one line.**
                    //
                    // A decoration rides on the STYLE statement: SceneRenderer
                    // takes its cartoon options from the last `show … as
                    // <polymer style>` that resolves, so `show the protein
                    // without arrows` standing alone carries no style, is
                    // skipped by that loop, and never reaches the ribbon.
                    // The figure keeps its arrowheads — measured, 0 px against
                    // the one that has them, where the inline spelling moves
                    // 46,990 — and this line said they were off.
                    //
                    // So it reads what was DRAWN rather than what was asked.
                    // `state.ribbonOptions` is the options the ribbon was
                    // built with, kept beside the geometry for exactly this
                    // sort of question; its own doc comment warns against
                    // re-deriving them.
                    why = state.ribbonOptions.arrows
                        ? "NOT APPLIED — this figure still has its "
                          + "arrowheads. A decoration travels with the style "
                          + "statement, so put it there: `show <selection> "
                          + "as cartoon without arrows`"
                        : "strand arrowheads off — the strand keeps its "
                          + "width to the end, as PyMOL's "
                          + "`cartoon_flat_sheets` figures do"
                } else {
                    why = "strand arrows are drawn by the cartoon itself, so "
                        + "this asks for what is already in force; "
                        + "`without arrows` is the one that changes anything"
                }
            } else if w.hasPrefix("without base") {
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
        case "ambient occlusion":
            why = "the figure is lit by occlusion alone — `ambient only`, "
                + "STYLE.md §6 — and traced, because a rastered frame has "
                + "no occlusion to read"
        case let d where d.hasSuffix(" lighting"):
            // **THE NOTE HAS TO BE TRUE.** `not applied in v1` is what
            // the default said while the preset was changing the figure
            // by a quarter of its tonal range — a line in the record
            // flatly contradicting the picture beside it.
            let name = String(d.dropLast(" lighting".count))
            why = Lighting(rawValue: name) != nil
                ? "the rig is `\(name)` — STYLE.md §6 — key, fill and rim "
                  + "sharing one budget, so the figure changes character "
                  + "and not its brightness"
                : "not a rig STYLE.md §6 names"
        case let w where w.contains(" carve"):
            // **THE NOTE HAS TO BE TRUE, AGAIN.** `show the map with 2 Å
            // carve around the ligand` cut 22,488 triangles to 1,171 and
            // this line said "not applied in v1" beside the `mesh` line
            // that counted them.
            why = state.mapMesh != nil
                ? "applied to the map — the `mesh` line counts the "
                  + "triangles the carve left"
                : "passed to the renderer, which reports what it cut on "
                  + "its own `carve` line — and says so when there is "
                  + "nothing here to carve"
        default:
            why = "not applied in v1"
        }
        // `without arrows` IS the phrase; prefixing it with `with` printed
        // "decoration with without bases", which is not a thing anyone said.
        let phrase = word.hasPrefix("without ") ? word : "with \(word)"
        print("decoration \(phrase): \(why)", to: &stdErr)
    }

    // **`--bare` DROPS THE LEGEND TOO.** It is drawn as a filled box inked
    // for the preset's white ground; composited into the dark canvas for a
    // store screenshot it came through as a white slab over the figure,
    // magnified by the fit and overhanging the sequence panel, beside the
    // app's own legend saying the same three things. See `bare`.
    // **AND NOT WHEN THE SCRIPT HID IT.** `hide the legend` parsed, went
    // into the script and into the PNG's provenance, and the key was drawn
    // regardless. The labels below were drawn only inside this branch, so
    // they are drawn on their own when there is no key to draw first.
    // **`show atoms with label size 9`, SAID EITHER WAY.** The three draws
    // below take the size from the scene; this is the line that says so,
    // or says there was nothing to size — the same shape as a sphere scale
    // asked of a figure with no spheres.
    if let asked = scene.labelSize {
        let size = String(format: "%g pt", Double(asked))
        if placedLabels.isEmpty {
            print("labels    size \(size) NOT APPLIED — nothing in the "
                  + "figure is labelled: `label <selection>` adds one, and "
                  + "this is the size it will be", to: &stdErr)
        } else {
            print("labels    \(size), as the script asks — every label in "
                  + "the figure")
        }
    }
    // **`colour the labels in red`, SAID EITHER WAY**, for the same
    // reason: the ink is read from the scene by the three draws below.
    var labelInk: (r: Float, g: Float, b: Float)?
    if let asked = scene.labelColour {
        if let c = try? ColourParser.parse(asked) {
            if placedLabels.isEmpty {
                print("labels    in \(asked) NOT APPLIED — nothing in the "
                      + "figure is labelled: `label <selection>` adds one, "
                      + "and this is the colour it will be", to: &stdErr)
            } else {
                labelInk = (c.r, c.g, c.b)
                print("labels    in \(asked), as the script asks — every "
                      + "label in the figure")
            }
        } else {
            print("labels    in \(asked) NOT APPLIED — '\(asked)' is not "
                  + "a colour I know", to: &stdErr)
        }
    }
    let legendAsked = scene.legendShown ?? true
    if state.legend != nil, !legendAsked, !bare {
        print("legend    hidden, as the script asks")
        LabelRenderer.draw(placedLabels, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           points: labelPts, dpi: plan.dpi,
                           dark: FigureInk.isDark(figure.groundColour),
                           colour: labelInk)
    }
    if let legend = state.legend, !bare, legendAsked {
        // 7 pt, checked against §8 rather than assumed. The exporter already
        // refuses a label below the minimum; its own legend must not be the
        // one thing that bypasses the check.
        let legendPoints = 7.0
        LegendRenderer.draw(legend, into: &pixels,
                            width: plan.pixelWidth, height: height,
                            points: legendPoints, dpi: plan.dpi,
                            dark: FigureInk.isDark(figure.groundColour))
        // Labels AFTER the legend, so a label never lands under the chip —
        // the legend is placed in a corner by rule and a label lands wherever
        // its atoms are, so whichever is drawn second wins, and the label is
        // the one carrying information about the structure.
        LabelRenderer.draw(placedLabels, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           points: labelPts, dpi: plan.dpi,
                           dark: FigureInk.isDark(figure.groundColour),
                           colour: labelInk)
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
    if let asked = askedFormat?.lowercased() {
        let onDisk = (outPath as NSString).pathExtension.lowercased()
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
    // **REFUSED HERE, WHERE THE FORMAT IS SETTLED, not at one of the two
    // places it can be asked for.**
    //
    // The `as svg` clause was guarded a few lines above and `--out fig.svg`
    // was not, so the command-line spelling -- the likelier one -- wrote a
    // PNG under an `.svg` name: a raster that Illustrator will not open and
    // that a journal asking for vector would reject after acceptance. Both
    // spellings resolve into `effectiveFormat`, so checking it covers every
    // way of asking, including any added later.
    if let why = FigureFormat.refusal(for: effectiveFormat) {
        print("export    \(why)", to: &stdErr)
        exit(2)
    }
    if let vectorContainer = FigureContainer(rawValue: effectiveFormat),
       FigureFormat.isVector(effectiveFormat) {
        let record = FigureProvenance(
            script: scene.script.joined(separator: "\n"),
            stamp: stamp, application: "GAWP", created: Date(),
            canvas: .init(pixelWidth: plan.pixelWidth, pixelHeight: height,
                          dpi: plan.dpi,
                          preset: pixelPage == nil ? preset.exportID : nil))
        // THE BUILD ITSELF IS IN `VectorFigure`, SHARED WITH THE APP.
        //
        // Task 4b.5: it lived here and nowhere else, which is why the app
        // could not write a PDF and why the store description claimed one it
        // could not produce. Copying it into the app would have been that
        // same defect a second time, so there is one copy and both callers
        // reach it. Only the REPORTING differs: the CLI prints a line, the
        // app shows a card, and the shared code returns the counts rather
        // than deciding which.
        let layers = try VectorFigure.write(
            state: state, camera: camera, renderer: renderer,
            pixelWidth: plan.pixelWidth, pixelHeight: height,
            widthMillimetres: pageMillimetres,
            ground: ground, samples: samples,
            provenance: record, measurements: placedMeasurements,
            // **THE CLI'S ANSWER IS THE OLD BEHAVIOUR, UNLESS THE SCRIPT
            // SAYS OTHERWISE.** It has no panel to ask on, and a script is
            // the only thing it has to go by. `show the scale bar` and
            // `hide the legend` are sentences since 2026-12-30 and are
            // obeyed here; a script that says nothing gets what every
            // figure `gawp-cli` has ever written carried, which is both.
            legend: scene.legendShown ?? true,
            scaleBar: scene.scaleBar ?? Furniture.ScaleBar(shown: true),
            title: figureTitle,
            container: vectorContainer, to: outPath)
        print("layers    vector: \(layers.cartoonFacets) cartoon facets"
              + (layers.surfaceFacets == 0 ? ""
                 : ", \(layers.surfaceFacets) surface facets")
              + (layers.legendText ? ", legend text" : "")
              + (layers.rasterAtoms.map {
                    " · raster: \($0) atoms"
                    + (layers.rasterIncludesSurface ? " + surface" : "")
                 } ?? " · raster: none — this figure is entirely vector"))
        // **THE TITLE AND THE BAR, SAID HERE AS THE RASTER BRANCH SAYS
        // THEM.** The first vector figure with a title wrote it and printed
        // nothing; the PNG of the same script printed a line.
        if let figureTitle, let layout = layers.title {
            let line = "title     " + layout.sentence(figureTitle, unit: "pt")
            if layout.isDrawn { print(line) } else { print(line, to: &stdErr) }
        }
        if scene.scaleBar?.shown == false {
            print("scale bar hidden, as the script asks")
        } else if scene.scaleBar != nil, let layout = layers.scaleBar {
            let line = "scale bar " + layout.sentence(
                asked: scene.scaleBar?.ångströms != nil, unit: "pt")
            if layout.isDrawn { print(line) } else { print(line, to: &stdErr) }
        }
        // THE FURNITURE, SAID HERE TOO. The raster branch has announced its
        // measurement lines since they were written; this branch drew none
        // and said nothing, which is the pair of silences that let it go
        // unnoticed.
        if !placedMeasurements.isEmpty {
            print("measure   \(placedMeasurements.count) line(s) drawn on "
                  + "the figure, as vectors")
        }
        // **THE FORMAT NAMED IN THE LINE THAT REPORTS IT.** This read
        // "hybrid PDF" unconditionally, which was true of the only vector
        // container there was and is a wrong sentence about an SVG — the
        // class of defect §8 of `V1_4.md` is about, a status written from
        // the wrong variable.
        let millimetres = String(
            format: "%.1f×%.1f mm", pageMillimetres,
            pageMillimetres * Double(height) / Double(plan.pixelWidth))
        print("wrote     \(outPath)  " + millimetres
              + " · spec \(stamp.version) · hybrid "
              + vectorContainer.rawValue.uppercased())
        return
    }

    // A figure with labels and no legend still gets its labels: the draw
    // above sits inside the legend branch, which is where the pixel buffer
    // is already open.
    if state.legend == nil, !placedLabels.isEmpty {
        LabelRenderer.draw(placedLabels, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           points: labelPts, dpi: plan.dpi,
                           dark: FigureInk.isDark(figure.groundColour),
                           colour: labelInk)
    }

    // **THE MEASUREMENTS, IN THE FILE.**
    //
    // `STYLE.md` §8 says "labels and measurement lines export as true
    // vectors". The labels did. The lines were drawn by SwiftUI over the
    // Metal view and by nothing at all here, so a figure exported from a
    // session that had measured something carried the molecule and not the
    // measurement — and I closed INTERFACE.md's open item 8 that morning
    // with "measurements are drawn on the figure", having drawn them in the
    // VIEWPORT. Found by Fable's audit and confirmed by reading: the type
    // appeared in the app and in its own tests, and nowhere on the way out.
    //
    // Through `MeasurementLines.place`, the same projection the app uses,
    // so the file and the screen agree about where a measurement is.
    if !placedMeasurements.isEmpty {
        MeasurementRenderer.draw(placedMeasurements, into: &pixels,
                                 width: plan.pixelWidth, height: height,
                                 points: 7, dpi: plan.dpi,
                                 ground: figure.groundColour)
        print("measure   \(placedMeasurements.count) line(s) drawn on the "
              + "figure")
    }

    // **AND THE SCALE BAR**, which no exported figure has ever carried.
    //
    // §2 asks for one and the app has drawn one since the fixed `10 Å` was
    // removed. The exporter never did, so every published figure GAWP has
    // made states no dimension at all — the failure the fixed bar was
    // criticised for, in a stronger form: not a wrong scale, no scale.
    //
    // From the same camera the figure was rendered with, so the bar
    // measures the figure rather than an assumption about it.
    //
    // **AND AS THE SCRIPT SAYS, since 2026-12-30.** Hidden when it hides
    // it; the length it states when it states one; and a line either way,
    // because a bar that silently is not the length asked for would be the
    // wrong-distance bar with a number somebody chose on it.
    if let figureTitle, !bare {
        let scale = CGFloat(plan.dpi) / 72
        let layout = TitleRenderer.layout(
            figureTitle, width: CGFloat(plan.pixelWidth),
            height: CGFloat(height), scale: scale)
        TitleRenderer.draw(figureTitle, into: &pixels,
                           width: plan.pixelWidth, height: height,
                           dpi: plan.dpi, ground: figure.groundColour)
        var line = "title     " + layout.sentence(figureTitle, unit: "px")
        if scene.title == .structureName, layout.isDrawn {
            line += " — the name the structure was loaded under, because "
                + "no words were said; `label the figure as …` says them"
        }
        if layout.isDrawn { print(line) } else { print(line, to: &stdErr) }
    }
    let barAsked = scene.scaleBar
    if loaded != nil, !bare, barAsked?.shown == false {
        print("scale bar hidden, as the script asks")
    } else if loaded != nil, pointsPerAngstrom > 0, !bare {
        ScaleBarRenderer.draw(
            into: &pixels, width: plan.pixelWidth, height: height,
            pointsPerAngstrom: pointsPerAngstrom,
            points: 7, dpi: plan.dpi, asked: barAsked?.ångströms,
            ground: figure.groundColour)
        if barAsked != nil {
            let layout = ScaleBarRenderer.layout(
                width: CGFloat(plan.pixelWidth),
                scale: CGFloat(plan.dpi) / 72,
                pointsPerAngstrom: pointsPerAngstrom, points: 7,
                asked: barAsked?.ångströms)
            let line = "scale bar " + layout.sentence(
                asked: barAsked?.ångströms != nil, unit: "px")
            if layout.isDrawn { print(line) } else { print(line, to: &stdErr) }
        }
    }

    // THE SCRIPT TRAVELS WITH THE FIGURE. A PNG and its script can be
    // separated by one drag into a folder; embedded, they cannot.
    let record = FigureProvenance(
        script: scene.script.joined(separator: "\n"),
        stamp: stamp, application: "GAWP", created: Date(),
        // THE SHAPE TRAVELS TOO. See `FigureProvenance.canvas`: without it
        // `regenerate` had to pick a preset, and picked a literal.
        canvas: .init(pixelWidth: plan.pixelWidth, pixelHeight: height,
                      dpi: plan.dpi,
                          preset: pixelPage == nil ? preset.exportID : nil))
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
    // **THE LENS COMES FROM THE SCRIPT, OR FROM THE FLAG.** Marc's ruling
    // of 2026-12-18 made `use deuteranopia vision` a statement, so the
    // commonest way to ask for one is now a line in the figure rather than
    // an argument on the command line. The script wins where both are
    // given, because §1 makes the script the state.
    //
    // **WALKED BACKWARDS, not accumulated.** `use normal vision` has to be
    // able to turn the lens off, and the last statement about a thing is
    // what the figure shows — the same rule `polymerStyle` is chosen by.
    // Keeping a running variable instead would have made a later `normal`
    // indistinguishable from never having asked.
    let scriptLens: ColourVision?? = scene.script.reversed()
        .lazy
        .compactMap { line -> ColourVision?? in
            guard let st = try? Canon.parse(line) else { return nil }
            return VisionStatements.lens(of: st)
        }
        .first { _ in true }
    // The ruling also removed the caveat this block used to print. Every
    // figure GAWP writes is a simulation of a molecule; one seen through a
    // reader's cones is not a lesser figure, so it is recorded and not
    // disclaimed.
    // The furniture, over the figure. Both layers carry their coverage.
    if let figureLayer {
        pixels = TransparentGround.over(pixels, figureLayer)
    }
    if let name = flagValue("--simulate")
        ?? scriptLens.flatMap({ $0 })?.rawValue {
        guard let kind = ColourVision(rawValue: name.lowercased()) else {
            let known = ColourVision.allCases.map(\.rawValue)
                .joined(separator: ", ")
            print("error: --simulate \(name) is not one of \(known)",
                  to: &stdErr)
            exit(2)
        }
        for i in stride(from: 0, to: pixels.count, by: 4) {
            // BGRA, as the renderer writes it — and, on a transparent
            // ground, multiplied by its coverage. The lens is a function
            // of a COLOUR, so an edge pixel is divided out first and
            // multiplied back; a clear pixel has no colour to change.
            let cover = figureLayer == nil ? Float(255) : Float(pixels[i + 3])
            guard cover > 0 else { continue }
            let out = kind.simulate(r: Float(pixels[i + 2]) / cover,
                                    g: Float(pixels[i + 1]) / cover,
                                    b: Float(pixels[i]) / cover)
            pixels[i + 2] = UInt8(max(0, min(cover, out.r * cover)).rounded())
            pixels[i + 1] = UInt8(max(0, min(cover, out.g * cover)).rounded())
            pixels[i] = UInt8(max(0, min(cover, out.b * cover)).rounded())
        }
        // **NO CAVEAT.** Marc, 2026-12-18: *"remove the simulated rules,
        // all of these figures are simulated, so the figure is what it
        // is."* This used to add "THIS FILE IS A CHECK, not the figure",
        // which treated a lens as something less than the picture. Every
        // figure GAWP writes is a simulation of a molecule; a figure seen
        // through one reader's cones is not a lesser one. The line still
        // SAYS which lens was applied, because that is provenance and the
        // ruling was about the caveat, not about the record.
        print("simulate  \(kind.displayLabel)")
    }

    if container == .tiff {
        print("export    tiff — no embedded script, so this figure is NOT "
              + "regenerable; `iTXt` is PNG's own structure. Export png or "
              + "pdf for a figure a reviewer can replay.", to: &stdErr)
    }
    if let movieFrame {
        movieFrame.pixels = pixels
        movieFrame.width = plan.pixelWidth
        movieFrame.height = height
        return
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
    // **AND HOW IT WAS DRAWN, which the traced branch used to say for
    // itself.** Routing the traced frame through this write took its "path
    // traced" with it, and the gate caught that in one run: a reader of a
    // figure's provenance has to be able to tell a path-traced image from a
    // rasterised one, and the two differ in what the picture is evidence of.
    print("wrote     \(outPath)  \(plan.pixelWidth)×\(height) "
          + "at \(plan.dpi) dpi · \(container.rawValue) · "
          + "spec \(stamp.version)"
          + (tracedFrame != nil ? " · path traced" : ""))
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

    // **A BARE FILENAME THAT ALREADY CARRIES ITS EXTENSION.**
    //
    // `load 1ubq.pdb` took the path branch above, found no such file in the
    // working directory, and fell through to the loop below -- which appends
    // an extension, so it looked for `fixtures/cif/1ubq.pdb.cif` and
    // `fixtures/pdb/1ubq.pdb.pdb` and found neither. The APP resolves the
    // same name from its bundle, so the two binaries disagreed about a
    // script line that names a shipped fixture.
    //
    // Tried before the extension loop, because a name that already says what
    // it is should not have a second extension guessed onto it.
    if readable.contains(where: { lower.hasSuffix(".\($0)") }) {
        for sub in ["fixtures/cif", "fixtures/pdb", "fixtures", "fixtures/maps"] {
            let u = root.appendingPathComponent(sub)
                .appendingPathComponent(lower)
            if fm.fileExists(atPath: u.path) { return u }
        }
    }

    for sub in ["fixtures/cif", "fixtures/pdb", "fixtures"] {
        // EVERY READABLE EXTENSION, not just `.cif`. `1ubq.bcif` sat in
        // `fixtures/cif` unreachable by name because this only ever tried one.
        for ext in readable {
            let u = root.appendingPathComponent(sub)
                .appendingPathComponent("\(lower).\(ext)")
            if fm.fileExists(atPath: u.path) { return u }
        }
    }
    // **`GAWP_EXTRA_CIF` — A STRUCTURE THAT IS NOT A SAMPLE.**
    //
    // `fixtures/cif` is not merely where files live: it IS the advertised
    // samples list, counted in the App Store description and shown in the
    // app, so putting a structure there to make one picture adds a sample
    // nobody asked for. The website's GLP-1R figures need 7LCJ, which is
    // not a sample and should not become one, and `gawp-cli` does not
    // fetch — it reads what is on disk, which is what keeps the gate
    // offline (R7).
    //
    // So: one extra root, named by the environment, searched LAST, so it
    // can never shadow a shipped fixture. Empty or unset and nothing
    // changes, which is every run but the website's.
    if let extra = ProcessInfo.processInfo.environment["GAWP_EXTRA_CIF"],
       !extra.isEmpty {
        let dir = URL(fileURLWithPath: extra)
        for ext in readable {
            let u = dir.appendingPathComponent("\(lower).\(ext)")
            if fm.fileExists(atPath: u.path) { return u }
        }
    }
    return nil
}

/// **WHERE A TRAJECTORY NAMED IN A SENTENCE LIVES.**
///
/// `locateStructure` cannot find one: it filters by
/// `StructureFile.readableExtensions`, which a `.dcd` is not in, and it
/// searches `fixtures/cif`, `fixtures/pdb` and `fixtures` — never
/// `fixtures/traj`, where the only committed trajectory sits. So this is a
/// sibling rather than a flag on that function, and it searches the one
/// directory trajectories are kept in.
func locateTrajectory(_ name: String) -> URL? {
    let fm = FileManager.default
    let typed = name.trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    for candidate in [typed, typed.lowercased()] {
        let u = URL(fileURLWithPath:
                        (candidate as NSString).expandingTildeInPath)
        if fm.fileExists(atPath: u.path) { return u }
    }
    let root = URL(fileURLWithPath: fm.currentDirectoryPath)
    for sub in ["fixtures/traj", "fixtures"] {
        for candidate in [typed, typed.lowercased()] {
            let u = root.appendingPathComponent(sub)
                .appendingPathComponent(candidate)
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
/// A script file's text with the scripts it names in their place, and a
/// line said for each. Both `run` and `regenerate` read a script through
/// here, which is the point: `run` parsed the file itself, so the first
/// version of this expanded a script for one command and not the other.
func expandedScriptText(path: String) throws -> String {
    let included = try ScriptInclusion.expand(
        try String(contentsOfFile: path, encoding: .utf8),
        key: URL(fileURLWithPath: path).standardizedFileURL.path,
        read: ScriptInclusion.reader(roots: [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)]))
    for file in included.included {
        print("load      \(file.describing)")
        for line in file.skipped {
            print("load        not translated: \(line)")
        }
    }
    return included.text
}

@MainActor
func runScript(path: String, exportPreset: String,
               outPath: String,
               // A figure whose script named its own size in pixels and no
               // journal page is regenerated at that size. See `PixelPage`.
               obeyScriptPixels: Bool = false) throws {
    // **A LINE THAT NAMES A SCRIPT IS THAT SCRIPT**, before anything is
    // parsed: see `ScriptInclusion`, which the app's replay calls too.
    // `text` is the expanded script from here on, so what the figure
    // records is what ran.
    let text = try expandedScriptText(path: path)
    let script = try Script.parse(text)
    // The same prefix rule, now shared with what a figure RECORDS: see
    // `JournalPreset.exportID`.
    guard let preset = JournalPreset.matching(exportPreset)
    else { throw ScriptRunFailure.unknownPreset(exportPreset) }

    var figure = FigureAppearance()
    figure.background = "white"
    let labels = script.statements.contains { $0.verb == .label } ? [7.0] : []
    // **`--dpi` WAS ACCEPTED AND DISCARDED, AND THE REFUSAL IT SHOULD REACH
    // COULD NEVER FIRE.**
    //
    // `--dpi` is in `knownFlags` and `valueFlags`, so the argument and its
    // value were stripped and nothing read them: `gawp-cli run … --dpi 72`
    // wrote 300 dpi and said so, having been asked for 72. An UNKNOWN flag
    // is refused by the usage check; being on the list is what made this one
    // silent.
    //
    // The other end of the same defect: `ExportRequest.dpi` was nil at every
    // call site, so `Exporter.plan`'s `guard dpi >= preset.minimumDPI` was
    // always true and `ExportError.dpiBelowPreset` — the case, its message
    // and its test — was unreachable from any shipping path. Wiring the flag
    // is what makes that guard able to fail, which is the only thing that
    // makes it a guard.
    //
    // A dpi ABOVE the floor is the real use: §8 asks for 600 for line art.
    let requestedDPI = Int(flagValue("--dpi") ?? "")
    let pixels = obeyScriptPixels
        ? PixelPage.asked(in: script.statements) : nil
    let planned = try Exporter.plan(ExportRequest(
        preset: preset,
        composedWidthMillimetres: preset.widthMillimetres,
        labelPoints: labels,
        dpi: pixels == nil ? requestedDPI : nil,
        contents: [.cartoon, .label, .surface]))
    let plan = pixels.map {
        planned.sized(pixelWidth: $0.width,
                      dpi: PixelPage.dpi(in: script.statements)
                        ?? requestedDPI)
    } ?? planned
    let stamp = ScriptStamp(locale: script.locale, authoredWith: nil)
    // `runScript` has one caller, `regenerate`, so the script it is
    // handed always came out of a figure.
    try executeScript(script, to: outPath, plan: plan, preset: preset,
                      figure: figure, stamp: stamp, regenerated: true,
                      pixelPage: pixels)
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
/// **The MTZ transform moved to `MapFile.read` in `GAWPData`.**
///
/// It lived here as `mapFromMTZ`, and when the app learned to open maps the
/// transform was extracted — leaving this copy behind, unnoticed, for the few
/// hours between. Two implementations of an FFT whose grid choice and column
/// pairing a figure's provenance depends on is exactly the duplication this
/// project keeps paying for.
func mapFromMTZ(at url: URL, kind: MapKind = .twoFoFc,
                grid: Int = 24,
                sharpenB: Float = 0) throws -> (map: VolumeMap, note: String) {
    try MapFile.read(contentsOf: url, kind: kind, grid: grid,
                     sharpenB: sharpenB)
}

/// **`export a spin movie`, WRITTEN.** 2027-01-01.
///
/// Every frame is the whole script run again with the camera turned a
/// little further, through the same `executeScript` a still goes
/// through, so a frame has the figure's own legend, labels, scale bar
/// and lighting and frame 0 is the still. The first run reports what
/// every run of this script reports; the rest are silent.
///
/// A fifth of a second a frame for 1ATP at 720p, so the whole turn is
/// under half a minute. Running the script again for each is the slow
/// way to do it and the one that cannot draw a frame differently from
/// the figure.
@MainActor
func writeSpinMovie(_ asked: SpinMovie.Outcome, script: Script,
                    besideFigure figurePath: String, plan: ExportPlan,
                    preset: JournalPreset, figure: FigureAppearance,
                    stamp: ScriptStamp, reportParity: Bool, annotate: Bool,
                    bare: Bool, pixelPage: PixelPage.Size?) throws {
    guard case .movie(let movie) = asked else {
        if case .refused(let why) = asked {
            print("export    a movie NOT WRITTEN — \(why).", to: &stdErr)
        }
        exit(2)
    }
    let out = SpinMovie.path(beside: figurePath)
    // A raster frame whatever the figure would have been: a PDF has no
    // frame to hand back.
    let still = (figurePath as NSString).deletingPathExtension + ".png"
    var writer: MovieWriter?
    var size = (width: 0, height: 0)
    for k in 0..<movie.frames {
        let box = MovieFrameBox()
        let turn = SpinTurn(axis: movie.axis,
                            degrees: movie.degrees(atFrame: k))
        func frame(report: Bool) throws {
            try executeScript(script, to: still, plan: plan, preset: preset,
                              figure: figure, stamp: stamp,
                              reportParity: report, annotate: annotate,
                              bare: bare, pixelPage: pixelPage,
                              turn: turn, movieFrame: box)
        }
        if k == 0 {
            try frame(report: reportParity)
            print("movie     \(movie.said); rendering")
        } else {
            try Quietly.run { try frame(report: false) }
        }
        guard box.width >= 16, box.height >= 16,
              box.pixels.count == box.width * box.height * 4 else {
            print("export    a movie NOT WRITTEN — frame \(k) did not "
                  + "come back as a picture.", to: &stdErr)
            exit(1)
        }
        // H.264 frames are even each way. A page that is not — a slide
        // is 1500 by 1125 — loses its last row, and the line below says
        // what was written.
        let width = box.width & ~1, height = box.height & ~1
        var pixels = box.pixels
        if width != box.width || height != box.height {
            var cut = [UInt8](repeating: 0, count: width * height * 4)
            for row in 0..<height {
                let from = row * box.width * 4
                cut.replaceSubrange(
                    (row * width * 4)..<((row + 1) * width * 4),
                    with: pixels[from..<(from + width * 4)])
            }
            pixels = cut
        }
        if writer == nil {
            size = (width, height)
            writer = try MovieWriter(
                to: URL(fileURLWithPath: out), width: width, height: height,
                framesPerSecond: SpinMovie.framesPerSecond,
                script: script.statements.map { $0.render() }
                    .joined(separator: "\n"))
        }
        try writer?.append(bgra: pixels)
    }
    try writer?.finish()
    print("wrote     \(out)  \(size.width)×\(size.height) · mp4 · "
          + "\(movie.said) · spec \(stamp.version)")
}
