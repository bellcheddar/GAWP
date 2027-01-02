// Task 3.10 — the ambient command layer. `INTERFACE.md` §6.
//
// The acceptance criterion is "no state change without a script line
// (instrumented)", and `INTERFACE.md` §1 states it as the shell's one
// invariant: "Nothing may change state without writing a line into the
// canonical English script."
//
// An invariant enforced by discipline is a convention, not an invariant. So the
// scene state here has NO mutating API at all — `SceneState.apply` is the only
// way in, it takes a `Statement`, and it records the line it applied. A caller
// that wants to change the scene has to produce a parseable statement, which
// means the script and the scene cannot drift apart: the script IS the state,
// exactly as §3 claims ("PyMOL's log is write-only history of what you already
// did. Here the script is the live state").
//
// `JournalledScene` then makes the invariant observable rather than merely
// true — it counts mutations and script lines independently and exposes
// `invariantHolds`, so a test can catch a future direct-mutation path instead
// of trusting that nobody adds one.
//
// The other half of §6 is the ECHO: "Expands upward on ⌘K into: the utterance,
// the compiled canonical script echoed before anything runs, and a result
// card." Echo-before-run is why `compile` and `run` are separate calls and why
// `run` will only accept an `Echo` that `compile` produced. The LLM authors;
// it never executes.

import Foundation
import GAWPGrammar
import GAWPData
import simd

// MARK: - the scene

/// What a statement did, for the result card and the journal.
public struct SceneEffect: Sendable, Equatable {
    public let verb: Verb
    /// The canonical line that caused it. Never reconstructed from the effect —
    /// it is the line that was applied.
    public let line: String
    public let atomsAffected: Int?

    /// **WHAT THE STATEMENT FROZE, CARRIED BACK TO THE CALLER.**
    ///
    /// The journal's copy of a statement gets its binding here; the CARDS get
    /// a statement re-parsed from this `line`, and text carries no bindings.
    /// So a figure made in the app wrote no `-> …` line into its saved
    /// script, the workspace header always read "0 frozen", the amber rows
    /// never appeared, and opening a `.gawp` with frozen records and saving
    /// it STRIPPED them. §6's whole argument is that the reader of a figure
    /// can tell what a word meant on the day it was drawn, and the app is
    /// where figures are made. Found in fable's end-to-end review,
    /// 2026-11-29.
    ///
    /// On the effect rather than resolved a second time by the app: two
    /// calls to the freezer are two answers that can differ, which is the
    /// divergence this file keeps being repaired for.
    public var bindings: [FreezeBinding] = []

    public init(verb: Verb, line: String, atomsAffected: Int? = nil,
                bindings: [FreezeBinding] = []) {
        self.verb = verb
        self.line = line
        self.atomsAffected = atomsAffected
        self.bindings = bindings
    }
}

/// Scene state with no mutating surface except `apply`.
public struct SceneState: Sendable {

    /// **HOW MANY TIMES THIS SCENE HAS CHANGED**, for a view that needs to
    /// know THAT it changed rather than how.
    ///
    /// The canvas used to re-apply on `script.count`, which is a count and
    /// not a revision: a change that removes one line and adds another nets
    /// to zero and never reached the GPU. Clicking an open residue to close
    /// it does exactly that — the `show residue … as sticks` card is
    /// deleted and `select nothing` is submitted — so the sticks and the
    /// halo stayed on screen until some unrelated statement happened to
    /// change the count. Found in fable's end-to-end review, 2026-11-29.
    ///
    /// Monotonic within one scene and reset by a rebuild, which is fine:
    /// `onChange` fires on any difference, in either direction.
    public private(set) var revision = 0
    /// Statement lines in application order. This is the script.
    public private(set) var script: [String] = []

    /// **The figure's ground, if the script said it.**
    ///
    /// nil means the script never said, and the caller keeps its own default
    /// — white, because that is what journals want.
    ///
    /// Here rather than read back out of the script by each caller: the app
    /// and the CLI reading the same lines with two parsers is how this
    /// project produces figures that disagree with their own provenance.
    /// `colour the background in …` is the only statement that writes it, so
    /// the LAST one wins exactly as it does for every other property.
    public private(set) var ground: String?

    /// **THE CRYSTAL COPIES THE SCRIPT ASKED FOR** — `SYMMETRY_MAPS.md`
    /// §1.3, and nil when it never asked.
    ///
    /// A scene property rather than a selection, because §1.2 makes an
    /// instance a transform plus a label and never atoms. `show the symmetry
    /// mates` writes it, `hide the symmetry mates` clears it, and the last
    /// one wins exactly as it does for the ground.
    ///
    /// The RADIUS is here and the operators are not: which operators come
    /// within it is a property of the structure, resolved where the atoms
    /// are and frozen into the script per §1.3 — *"`symmetry mates within 5
    /// Å` resolves to a specific operator-and-translation set, and that
    /// freezes"*. Keeping the resolved set in the scene would be the second
    /// source of truth this project keeps finding.
    public private(set) var symmetryMateRadius: Double?

    /// **THE FROZEN RECORDS THE SCRIPT CARRIES**, by the phrase they are
    /// about, lower-cased.
    ///
    /// §6's replay promise needs the record where the figure is DRAWN, and
    /// the renderer resolves a phrase by its text with no statement in
    /// reach. The bindings already travel on the statement into `apply`, so
    /// this is the one place that sees both; it is a map rather than a
    /// second parse of the script, because two readers of one record is how
    /// this project's figures come to disagree with their own provenance.
    ///
    /// Consulted ONLY when the ordinary resolution throws — see
    /// `SelectionEngine.resolve(_:honouringRecord:)`.
    public private(set) var frozen: [String: String] = [:]

    /// Statements only — the script WITHOUT its frozen binding lines.
    ///
    /// `script` gained those lines so the record travels with a figure, and
    /// every caller counting `script.count` silently started counting them
    /// too. A script of three statements and two frozen bindings reported
    /// five, which is the app's own status line.
    ///
    /// A binding is indented, which is how §3 writes it and how
    /// `Script.parse` reads it back.
    public var statementCount: Int {
        script.filter { !$0.hasPrefix("  ") }.count
    }
    /// WHEN EACH SUBJECT WAS FIRST SPOKEN ABOUT.
    ///
    /// The render loops iterated `colourSchemes`, `colours` and `styles` in
    /// DICTIONARY order, and a later entry overwrites an earlier one. Swift
    /// seeds its hasher per process, so with two overlapping subjects the
    /// winner changed between runs:
    ///
    ///     colour everything by charge   → 3 runs charge, 3 runs chain
    ///
    /// Identical script, different pixels, three and three. §1 makes the
    /// script the state and §6 promises replay gives an identical figure; a
    /// coin flip between two colourings voids both.
    ///
    /// Alphabetical order would be deterministic but WRONG: in a script the
    /// LAST statement wins, so the order has to be the order the user wrote.
    /// Whether a script asked to see a map, and at what contour.
    ///
    /// §2.2 decision 3: σ is the unit a crystallographer thinks in, so that
    /// is what a script says; the absolute value it resolves to is reported.
    public private(set) var mapShown = false
    /// **Whether the unit cell box is drawn.**
    ///
    /// `show the unit cell` / `hide the unit cell`. A decoration, like the
    /// map and the Ramachandran overlay: the cell is not made of atoms, so
    /// it cannot be a selection, which is why asking for it used to land in
    /// the symmetry branch and be refused for a reason that was about
    /// placing MATES. Mates are placed — `show the symmetry mates` returns
    /// 8 of them for 1ATP — so that refusal had outlived the limitation it
    /// described, and the thing actually missing was a box.
    public private(set) var unitCellShown = false
    /// **Whether the Ramachandran overlay is on.**
    ///
    /// `show the ramachandran` / `hide the ramachandran`. State lives here
    /// rather than in the view because §1 makes the SCRIPT the state: an
    /// overlay toggled by a click with no line behind it would be state the
    /// script cannot reproduce, and the figure would not regenerate.
    public private(set) var ramachandranShown = false

    /// **WHICH MAP, because they are not interchangeable.**
    ///
    /// Marc, 2026-12-12, with the conventions written out: 1.0 σ for
    /// 2mFo-DFc, ±3.0 σ for mFo-DFc, blue for the first and green/red for
    /// the second. Before this the scene knew only that "a map" was
    /// wanted, which is why `show the difference map` could be answered
    /// with the 2mFo-DFc map and nobody noticed.
    ///
    /// **`GAWPData.MapKind`, NOT A SECOND ENUM.** I wrote one here first.
    /// It already exists in `MTZ.swift`, where `MTZColumnDetector` uses it
    /// to decide which columns to pair — so a copy would have meant the
    /// scene and the file reader holding separate ideas of what a
    /// difference map is, which is this repository's commonest defect
    /// wearing a new hat. `defaultSigma` went onto that enum for the same
    /// reason.
    public private(set) var mapKind: MapKind = .twoFoFc

    /// **THE DEFAULT WAS 1.5 σ, WHICH IS NOBODY'S CONVENTION.** Marc's
    /// table gives 1.0 σ for 2mFo-DFc (common range 0.8–1.5) and ±3.0 σ for
    /// mFo-DFc (2.5–3.5). 1.5 sat at the top of the first range and
    /// nowhere near the second, so a difference map drawn at it showed
    /// noise as though it were signal.
    ///
    /// It now follows the KIND unless the script names a level, which is
    /// what `mapSigmaChosen` is for: a script that says `at 2 sigma` keeps
    /// 2 when the kind changes under it, and one that never said anything
    /// moves to the new kind's convention.
    public private(set) var mapSigma: Float = MapKind.twoFoFc.defaultSigma
    private var mapSigmaChosen = false
    /// **THE COLOUR THE CONTOUR IS DRAWN IN, when a script says one.**
    ///
    /// `colour the map in blue` and `show the map as mesh in red` both
    /// parsed, and both were journalled into `colours` under the key `the
    /// map` — which the colour loop then tried to resolve as atoms, said
    /// *'the map' is not an atom selection*, and left the mesh the blue
    /// it always is (2026-12-30: three renders, 0.00000 between them).
    /// The contour's colour is the figure's, not a selection's, so it is
    /// a field here, read by the mesh and by the legend's swatch. Nil is
    /// the convention: `MapContourColour`.
    public private(set) var mapColour: String?

    /// **THE COLOUR LABELS ARE WRITTEN IN, when a script says one.**
    ///
    /// `colour the labels in red` — PyMOL's `set label_color` — parsed,
    /// looked for atoms called `the labels`, and found none. A label's
    /// ink is the figure's, like its size: nil is the near-black (or
    /// near-white, on a dark ground) every label has had.
    public private(set) var labelColour: String?

    /// Whether a statement's object is the map rather than atoms.
    public static func namesTheMap(_ key: String) -> Bool {
        let k = key.lowercased().trimmingCharacters(in: .whitespaces)
        return ["the map", "map", "the density", "the density map",
                "the electron density", "the difference map", "the mesh",
                "the density mesh", "the contour"].contains(k)
    }
    /// B-factor sharpening in Å², from `sharpen the map by −50 Å²`.
    ///
    /// SYMMETRY_MAPS.md §2.3's own example. The verb parsed and the
    /// statement was discarded, so the figure was the unsharpened map with
    /// nothing said. NEGATIVE sharpens, which is the convention every
    /// crystallographer uses and the one the spec's example assumes.
    public private(set) var mapSharpenB: Float = 0
    /// What `slice the map through X` names, from §2.3's own example.
    public private(set) var mapSliceThrough: String?

    /// The property a superlative ranks by, per subject.
    ///
    /// `the top 5 residues by B-factor` resolved to a refusal — *"'the top 5'
    /// is a vague term"* — while naming the property right there in the
    /// statement. `SelectionEngine.rankingProperty` exists and
    /// `gawp-cli select` sets it, so the SUBCOMMAND answered correctly (5
    /// residues, 18 atoms on 1UBQ) and a script could not.
    ///
    /// Recorded per subject because the renderer resolves a key at a time
    /// and has no statement in hand by then.
    public private(set) var rankingBy: [String: String] = [:]

    /// **WHICH OF THE SCENE'S DICTIONARIES A STAMP BELONGS TO.**
    ///
    /// One clock across all of them would be enough to order any single
    /// dictionary, but naming the field is what stops a caller pairing
    /// `scene.colours` with another field's order by mistake — and keeps
    /// `surfaceKeys`, which the renderer builds locally out of `styles`,
    /// honestly ordered by the stamps that actually decided it.
    public enum SceneField: String, Sendable, CaseIterable {
        case colours, colourSchemes, carbonColour, styles
        case materials, transparency, carve
    }

    /// **THE STATEMENT THAT LAST WROTE EACH ENTRY**, per dictionary.
    ///
    /// Not a subject's first mention. The difference is the whole of the
    /// 2026-12-18 defect: `show the protein as cartoon` claimed `the
    /// protein`'s number before either colour statement ran, so
    /// `colour the protein in blue` painted BEFORE an earlier
    /// `colour atoms in red` and the figure came out red. What decides
    /// where a colour paints is the last statement that SET THAT COLOUR,
    /// so the clock is read at the write and nowhere else.
    ///
    /// Ordering by a subject's LAST mention by any verb is the obvious
    /// repair and is also wrong — a trailing `show atoms as spheres` would
    /// bring the red back. `RenderOrderTests` pins both directions.
    public private(set) var writeOrder: [SceneField: [String: Int]] = [:]
    private var writeClock = 0

    /// Records that `key` was just written in `field`. Called at every
    /// mutation of a dictionary that `inOrder` walks; a write that forgets
    /// to stamp sorts last and silently wins.
    private mutating func stamp(_ field: SceneField, _ key: String) {
        writeOrder[field, default: [:]][key] = writeClock
        writeClock += 1
    }

    /// A dictionary's pairs in the order the statements that set them were
    /// written. `field` says which dictionary `d` is, because the order
    /// lives with the field and not with the values.
    public func inOrder<V>(_ d: [String: V],
                           _ field: SceneField) -> [(key: String, value: V)] {
        let o = writeOrder[field] ?? [:]
        // An entry with no stamp cannot arise from `apply`, which stamps
        // every write. Sorting it last rather than first keeps a dictionary
        // assembled some other way behaving as it did before.
        return d.sorted { (o[$0.key] ?? .max) < (o[$1.key] ?? .max) }
            .map { (key: $0.key, value: $0.value) }
    }

    public private(set) var effects: [SceneEffect] = []
    /// Styles currently asserted, keyed by the canonical object text.
    public private(set) var styles: [String: String] = [:]
    public private(set) var colours: [String: String] = [:]
    /// `call that the site` — GRAMMAR.md §1.4's reference register.
    ///
    /// **The name was never recorded, so every later reference to it did
    /// nothing.** A script could `select residues within 5 Å of the ligand`,
    /// `call that the site`, then `show the site as sticks` and `colour the
    /// site in deep red`, and all four statements would pass in silence — the
    /// figure showing none of it.
    ///
    /// Stored as the SELECTION PHRASE rather than a resolved atom set,
    /// because the scene is a description and the engine is what resolves
    /// one. A frozen atom set here would also be wrong the moment the script
    /// is replayed against a renumbered file, which is the whole reason §6
    /// freezes vague terms explicitly rather than everything implicitly.
    public private(set) var names: [String: String] = [:]
    /// The most recent selection phrase, which `call that …` names and a
    /// pronoun refers back to.
    ///
    /// **THIS IS AN ANTECEDENT, NOT A SELECTION.** `show`, `colour` and
    /// `hide` all set it, because `colour it blue` has to know what "it"
    /// meant. Using it to drive a HIGHLIGHT means the whole protein lights up
    /// the moment anyone types `show the protein as cartoon`, which is what
    /// the atom halo did until 2026-11-22 and what the cartoon highlight
    /// would have done on its first day. Use `selected` for that.
    public private(set) var lastSelection: String?

    /// **What the user actually selected**, or nil.
    ///
    /// Set only by the `select` verb, which is §5's way of saying "this is my
    /// selection", and cleared by `select nothing`. Everything that draws a
    /// highlight reads this: the atom halo, the cartoon's rim, the sequence
    /// row's band, and the one line that names what was picked.
    ///
    /// Separate from `lastSelection` because the two answer different
    /// questions and happened to agree only while nothing drew a highlight
    /// from either.
    public private(set) var selected: String?

    /// Selections the script asked to label, in order, already resolved.
    ///
    /// Recorded here rather than re-read from the script, so `label them`
    /// carries the selection the pronoun meant. The executor used to parse
    /// the raw line and hand `them` to the engine, which cannot resolve it —
    /// the one §12.2 statement still doing nothing after the pronoun
    /// register landed.
    public private(set) var labelled: [String] = []
    /// What the script said about the scale bar, or nil if it said
    /// nothing — and then each surface keeps its own default: the app's
    /// export draws none (Marc, 2026-12-17) and `gawp-cli` draws one, as it
    /// always has. See `Furniture`.
    public var scaleBar: Furniture.ScaleBar? { furniture.scaleBar }
    /// What the script said about the legend; nil is nothing said.
    public var legendShown: Bool? { furniture.legend }
    /// The key the script states, if it states one.
    public var statedKey: [Furniture.KeyStop]? { furniture.key }
    /// The title the script gave the figure, or nil for none.
    public var title: Furniture.Title? { furniture.title }
    /// The three above, as `Furniture` keeps them.
    public private(set) var furniture = Furniture.State()

    /// The title's words, for a figure of the structure with this name.
    ///
    /// `label the figure as …` carries its own; `label the figure` is given
    /// the name the structure was loaded under. One function, because the
    /// CLI's two writers, the app's two writers and the app's canvas all
    /// draw the title and five readings of "which words" is four too many.
    public func titleWords(structure name: String?) -> String? {
        switch title {
        case .text(let words)?: return words
        case .structureName?: return name?.uppercased()
        case nil: return nil
        }
    }
    /// `with yellow carbons` — the hue a selection's CARBONS take.
    ///
    /// `STYLE.md` §10 lists `with carbons` in **v1**, and §12.1 uses it twice
    /// as the idiom that replaces PyMOL's `and elem C`. The decoration
    /// parsed, round-tripped, and the scene never recorded it: the figure was
    /// pixel-identical with and without.
    ///
    /// I had reported it working earlier today, from a comparison of whole
    /// FILES — which differ because the embedded provenance carries the
    /// script. Comparing pixels showed it did nothing.
    public private(set) var carbonColour: [String: String] = [:]

    /// Decorations the script asked for, by key — `with outlines` and the
    /// rest of §3's closed set.
    ///
    /// Recorded so a decoration GAWP does not act on can SAY so. Six of them
    /// were silent no-ops: the statement parsed, round-tripped, and the
    /// figure was pixel-identical.
    public private(set) var decorations: [String: Set<String>] = [:]

    /// The passes that are drawn over the whole figure whichever subject
    /// asked for them, and so are taken off the whole figure by `without`.
    public static let figurePasses: Set<String> = [
        "shadows", "outlines", "ambient occlusion", "hatching", "halftone",
        "flat colour", "wash",
    ]

    /// **A STATEMENT ABOUT THE FIGURE, NOT ABOUT ATOMS.**
    ///
    /// `add outlines` is written `show atoms with outlines` — Marc's ruling
    /// of 2026-12-16: with no object named, default to everything and say
    /// so. The object is a default, and the renderer took it literally:
    /// `show atoms …` made every atom visible, so switching a pass on or
    /// off brought back 103 waters the opening presentation had hidden.
    /// Measured on 1ATP, 2026-12-30: `show atoms without outlines`, which
    /// by its own words changes nothing on a figure with no outlines,
    /// changed 19.75% of the picture. The coverage harness had been
    /// counting that as the sentence working.
    ///
    /// So: everything as the object, no style, and nothing but figure-wide
    /// passes and lighting after it, is a statement about the figure.
    /// `show atoms` alone still shows everything, and `show the water with
    /// shadows` still shows the water.
    public static func isFigureStatement(_ s: Statement) -> Bool {
        guard s.verb == .show,
              let object = s.object?.text.lowercased(),
              ["atoms", "everything"].contains(object),
              !s.modifiers.isEmpty else { return false }
        return s.modifiers.allSatisfy { m in
            guard m.kind == .withDecoration else { return false }
            var word = m.canonical
            for lead in ["without ", "with "] where word.hasPrefix(lead) {
                word = String(word.dropFirst(lead.count))
                break
            }
            return figurePasses.contains(word) || word.hasSuffix(" lighting")
                || FigureSize.read(m) != nil
        }
    }

    /// `show atoms with stick radius 0.3` — the radius every stick in the
    /// figure is drawn at, in Å; nil is the style's own. Read by
    /// `SceneRenderer` at the two places a stick gets its size: the
    /// cylinder and the sphere that joins two of them.
    public private(set) var stickRadius: Float?
    /// `show atoms with sphere scale 0.5` — the fraction of its van der
    /// Waals radius every sphere in the figure is drawn at; nil is the
    /// style's own (1 for spheres, 0.28 for a ball and stick).
    public private(set) var sphereScale: Float?
    /// `show atoms with label size 9` — the size every label and arrow in
    /// the figure is set at, in points on the page; nil is the usual 7.
    public private(set) var labelSize: Float?
    /// `show atoms with mesh width 0.5` — the weight of the map's lines
    /// and the cell's, in points on the page; nil is one pixel, as it
    /// was before there was anything to say.
    public private(set) var meshWidth: Float?
    /// `show atoms with label height 1.5` — every label as tall as that
    /// many ångströms of the scene. Said instead of a size in points, and
    /// whichever was said last is the one the figure has.
    public private(set) var labelHeight: Float?
    /// The most a label of a stated height is drawn at: past two inches
    /// it is not a label.
    public static let tallestLabelPoints = 144.0
    /// The size labels are drawn at on a page where one ångström is
    /// `perÅngström` points, and what had to be said about it.
    public func labelPoints(perÅngström: Double)
        -> (points: Double, said: String?) {
        guard let h = labelHeight else { return (labelPoints, nil) }
        guard perÅngström > 0 else {
            return (labelPoints, "labels    \(h) Å tall NOT APPLIED — "
                + "the view has no scale to size them by")
        }
        let exact = Double(h) * perÅngström
        let least = FigureSize.labelSize.least
        let was = String(format: "%.1f", exact)
        if exact < least {
            return (least, "labels    \(h) Å tall is \(was) pt on this "
                + "page, under the \(Int(least)) pt a figure may carry "
                + "(§8): drawn at \(Int(least)) pt — zoom in, or say a "
                + "size: `show atoms with label size 7`")
        }
        if exact > Self.tallestLabelPoints {
            return (Self.tallestLabelPoints, "labels    \(h) Å tall is "
                + "\(was) pt on this page: drawn at "
                + "\(Int(Self.tallestLabelPoints)) pt, the most")
        }
        return (exact, "labels    \(h) Å tall, which is \(was) pt on "
            + "this page — every label in the figure")
    }
    /// The size labels are drawn at.
    public var labelPoints: Double {
        Double(labelSize ?? Float(FigureSize.labelSize.usual))
    }

    /// Passes the script took OFF by name and has not put back. Read by
    /// the run report, which has to say the pass was taken off — a line
    /// that switches something off and is answered with silence looks
    /// exactly like a line that was ignored.
    public private(set) var withheld: Set<String> = []

    /// `with 2 Å carve around the ligand` — the radius and what to carve to.
    ///
    /// §3: *"surface clipped to a selection's neighbourhood — the most common
    /// surface idiom in med-chem figures"*. The decoration parsed with its
    /// target and the scene never recorded either.
    public private(set) var carve: [String: (radius: Float, around: String)] = [:]

    /// Transparency per selection, 0 (opaque) to 1 (invisible).
    ///
    /// `STYLE.md` §10 lists transparency in **v1** and §12.1 opens with
    /// `60% transparent`. The modifier parsed, round-tripped, and the scene
    /// never recorded it — so nothing downstream could act on it even in
    /// principle.
    public private(set) var transparency: [String: Float] = [:]

    /// Keys whose label is per-residue rather than one for the selection.
    public private(set) var labelEachResidue: Set<String> = []
    /// What each labelled key's label says. Read by the CLI's label loop
    /// and the app's overlay, through `LabelContent.notes`.
    public private(set) var labelContent: [String: LabelContent] = [:]

    /// §5.3's pronouns, matching the grammar's own set.
    public static let pronouns: Set<String> = ["it", "that", "them", "those",
                                               "these"]

    /// **WHAT AN OBJECT MEANS ONCE ITS REFERENT IS PUT BACK.**
    ///
    /// `the selection` is what `select` set and a pronoun is the
    /// antecedent — the last thing shown, coloured, hidden or selected.
    /// Unbound, the word is left in place on purpose: it travels to the
    /// engine, which refuses it in its own words, and substituting
    /// anything here is how a refusal becomes a wrong answer.
    ///
    /// **AND AT THE END OF A LONGER PHRASE — 2026-12-30.** Only an object
    /// that WAS the referent used to be resolved, so `hide atoms not in
    /// the selection` and `select atoms not in it` — which is what `invert
    /// the selection` is rewritten to — reached the renderer with the
    /// word still in them, and a renderer replaying a script has no
    /// selection to read. In a script run every one of them did nothing.
    /// A `select` reads the selection for its pronoun, because inverting
    /// or growing a selection is about the selection.
    ///
    /// Static and pure, because TWO places need the same answer: `apply`,
    /// and `SceneRenderer`'s replay of the script's hides and shows.
    public static func resolvingReferent(_ raw: String, selected: String?,
                                         antecedent: String?,
                                         selecting: Bool = false) -> String {
        let low = raw.lowercased()
        if low == selectionNoun { return selected ?? raw }
        if pronouns.contains(low) { return antecedent ?? raw }
        var endings: [(String, String?)] = [
            (" the " + selectionNoun, selected),
            (" " + selectionNoun, selected),
        ]
        let said = selecting ? (selected ?? antecedent) : antecedent
        for p in pronouns.sorted() { endings.append((" " + p, said)) }
        for (ending, bound) in endings where low.hasSuffix(ending) {
            guard let bound else { return raw }
            return String(raw.dropLast(ending.count)) + " " + bound
        }
        return raw
    }

    /// What a statement leaves bound, for the next one. `key` is its
    /// object with the referent already put back.
    public static func bindReferents(after s: Statement, key: String,
                                     selected: inout String?,
                                     antecedent: inout String?) {
        // A STYLED SELECTION IS ALSO AN ANTECEDENT: §12.2 says `show
        // residues … as sticks` and then `label them`, with no `select`
        // between.
        if let object = s.object,
           [.show, .colour, .hide, .select].contains(s.verb),
           !referents.contains(object.text.lowercased()) {
            // The resolved phrase, or `atoms not in it` would become its
            // own antecedent.
            antecedent = key == object.text ? object.text : key
        }
        // THE EXPLICIT SELECTION, which only `select` sets. `select
        // nothing` clears it — the statement a click on the background
        // produces.
        if s.verb == .select {
            let text = s.object?.text.lowercased()
            if text == nil || text == "nothing" || text == "none" {
                selected = nil
            } else if let object = s.object,
                      referents.contains(object.text.lowercased()) {
                selected = object.text
            } else {
                selected = key
            }
        }
    }

    /// What `the selection` collapses to. Kept apart from the pronouns
    /// above because the two read DIFFERENT state — see the swap below, and
    /// `SelectionEngine.selectionNoun`, which `referentsAgree` pins to this.
    public static let selectionNoun = "selection"

    /// Every word that refers back. Used where the question is "is this a
    /// word that points at something else", which is most places; where the
    /// question is "point it at WHAT", the two are not interchangeable.
    public static var referents: Set<String> { pronouns.union([selectionNoun]) }

    /// The `call` phrase that binds the user's selection rather than the
    /// antecedent. `GAWPStyle` cannot reach the parser's own constant, so
    /// this is the fourth place the word is spelled and `referentsAgree`
    /// pins it to the others.
    public static var callTheSelectionPhrase: String { "call the \(selectionNoun)" }

    /// Named materials, keyed the same way: `in waxy deep blue`.
    ///
    /// §6 gives seven — matte, glossy, metallic, glass, waxy, clay, toon —
    /// *"named, not sliders"*, and the grammar gained the prefix form in §14
    /// on 2026-11-17 because `STYLE.md` was written after the grammar. The
    /// scene recorded the colour and **dropped the material**, so every
    /// figure rendered matte whatever it asked for.
    public private(set) var materials: [String: String] = [:]

    /// An explicit, frozen ramp range: `by B-factor from 10 to 40`.
    ///
    /// **`STYLE.md` §4 rule ③.** The default is per-structure min/max, and
    /// the spec is emphatic about why that is not enough: *"two structures
    /// each auto-scaled to their own range are not comparable — and they get
    /// compared constantly, including in print."*
    ///
    /// The `from … to …` tail parsed and was **thrown away**: the scheme name
    /// was taken as everything before " from ", and the range went nowhere.
    /// A script could state a range, a reader could see it in the script, and
    /// the figure auto-scaled anyway — which is worse than not supporting it,
    /// because the script says one thing and the image does another.
    public private(set) var colourRanges: [String: ClosedRange<Float>] = [:]

    /// The colours the script named for a continuous scale, low to high:
    /// `colour the protein by B-factor from blue to white to red`. Read by
    /// `SceneRenderer`, where the figure's one scale is chosen, and by
    /// nothing else — the legend and the palette are drawn from that scale.
    public private(set) var colourRampHues: [String: [String]] = [:]

    /// `colour NOUN by PROPERTY`, keyed the same way.
    ///
    /// The scene tracked only `in COLOUR`, so `colour the protein by chain`
    /// wrote its line, reported an effect, and left **nothing for a renderer
    /// to read**. The figure came out one flat colour while the script said
    /// otherwise — and the script is the thing anyone checks.
    ///
    /// Kept separate from `colours` rather than overloaded into it: a flat
    /// colour and a scheme are different claims, and a renderer that had to
    /// guess which a string meant would eventually guess wrong.
    public private(set) var colourSchemes: [String: String] = [:]
    public private(set) var hidden: Set<String> = []

    public init() {}

    /// Separates a named material from the colour it prefixes.
    ///
    /// `Material` is a closed set of seven, so a leading word that names one
    /// is a material and anything else is part of the colour. That ordering
    /// is what makes the prefix form unambiguous: no colour in the palette
    /// begins with "waxy".
    public static func splitMaterial(_ operands: [String])
        -> (material: String?, colour: String?) {
        guard var words = operands.first?
            .split(separator: " ").map(String.init), !words.isEmpty else {
            return (nil, operands.first)
        }
        var material: String?
        if let first = words.first, Material(rawValue: first) != nil {
            material = first
            words.removeFirst()
        }
        let colour = words.isEmpty ? nil : words.joined(separator: " ")
        return (material, colour)
    }

    /// Whether a noun phrase names the figure's ground.
    ///
    /// One predicate, because the pre-run report in `gawp-cli` has to say
    /// the same thing `apply` will do, and two spellings of "is this the
    /// background" is how the report and the figure come to disagree.
    /// **THE STYLE A HIDE NAMES**, or nil when the object is a selection.
    ///
    /// `the surface`, `surface`, `the surfaces`, `the cartoon` — the
    /// representation rather than a thing that has one. Matched against
    /// `Style`'s own cases, so a style added to the grammar is hideable the
    /// same day and a word that is not a style stays a selection.
    public static func namesAStyle(_ key: String) -> String? {
        var k = key.lowercased().trimmingCharacters(in: .whitespaces)
        for prefix in ["the ", "all the ", "every "] where k.hasPrefix(prefix) {
            k = String(k.dropFirst(prefix.count))
            break
        }
        if k.hasSuffix("s"), Style(rawValue: String(k.dropLast())) != nil {
            k = String(k.dropLast())
        }
        return Style(rawValue: k)?.rawValue
    }

    /// `the labels`, `labels`, `all the labels` — the decoration itself
    /// rather than a thing that has one.
    /// `the sticks of ATP` → (`sticks`, `ATP`): a style named WITH the
    /// selection it is to come off.
    ///
    /// **FOUND 2026-12-31 BY READING TWO LINES OF ONE REPORT.** `hide the
    /// sticks of ATP` printed *not applied — 'the sticks' is not an atom
    /// selection* and, four lines on, *hide the sticks of ATP → 31 atoms*:
    /// the scene hid the key, the engine resolved the key to the `of`
    /// clause alone, and the ligand left the figure under a sentence that
    /// asked for its sticks to. The style comes off the selection it was
    /// put on, or nothing happens and the report says so; the atoms are
    /// never hidden.
    public static func styleOfSelection(_ key: String)
        -> (style: String, of: String)? {
        let words = key.split(separator: " ").map(String.init)
        guard let at = words.firstIndex(where: {
            ["of", "on", "from"].contains($0.lowercased())
        }), at >= 1, at + 1 < words.count,
              let style = namesAStyle(words[..<at].joined(separator: " "))
        else { return nil }
        return (style, words[(at + 1)...].joined(separator: " "))
    }

    /// A selection phrase as a style key is compared: case and a leading
    /// article do not make two selections.
    public static func bareKey(_ key: String) -> String {
        let k = key.lowercased().trimmingCharacters(in: .whitespaces)
        return k.hasPrefix("the ") ? String(k.dropFirst(4)) : k
    }

    public static func namesTheLabels(_ key: String) -> Bool {
        let k = key.lowercased().trimmingCharacters(in: .whitespaces)
        return ["the labels", "labels", "all the labels", "all labels",
                "the label", "every label"].contains(k)
    }

    public static func namesTheBackground(_ key: String) -> Bool {
        let k = key.lowercased()
        return k == "the background" || k == "background"
    }

    /// Whether a statement's object is the crystal copies.
    ///
    /// On the ENTITY, not the text: `Entity.symmetryMates` is what the
    /// vocabulary maps every spelling to — `the symmetry mates`, the
    /// singular, and `the crystal contacts` — so matching the entity catches
    /// all of them and a future spelling for free. Matching text would have
    /// been the fifth place in this repository where one fact is spelled
    /// twice.
    public static func namesSymmetryMates(_ s: Statement) -> Bool {
        guard case .noun(let n)? = s.object else { return false }
        return n.entity == .symmetryMates
    }

    /// The radius a `within N Å` asked for, when the statement says one.
    ///
    /// §1.3 writes `show the symmetry mates within 5 Å`; the bare radius has
    /// no modifier kind of its own yet, so this reads the `withinOf` form —
    /// `within 5 Å of …` — and the default stands for the bare one.
    public static func symmetryRadius(_ s: Statement) -> Double? {
        // **THE BARE RADIUS FIRST** — `show the symmetry mates within 5 Å`,
        // §1.3's own spelling, which the grammar gained on 2026-11-28. It
        // arrives as a noun-phrase FILTER, not a statement modifier, which
        // is why both are read here.
        if case .noun(let n)? = s.object {
            for f in n.filters where f.kind == .withinRadius {
                if let raw = f.operands.first,
                   let v = Double(raw.filter({ $0.isNumber || $0 == "." })),
                   v > 0 {
                    return v
                }
            }
        }
        for m in s.modifiers where m.kind == .withinOf {
            for operand in m.operands {
                if let v = Double(operand.filter({ $0.isNumber || $0 == "." })),
                   v > 0 {
                    return v
                }
            }
        }
        return nil
    }

    /// The ground a statement declares, or nil if it declares none.
    ///
    /// Static so the CLI can ask a script what ground it will end up with
    /// BEFORE applying it — the export report prints the ground above the
    /// run, and it printed the default `white` while the script said
    /// otherwise, which is a report contradicting the figure two lines
    /// below it.
    public static func declaredGround(_ s: Statement) -> String? {
        guard s.verb == .colour, let key = s.object?.text,
              namesTheBackground(key),
              let m = s.modifiers.first(where: { $0.kind == .inColour })
        else { return nil }
        return m.operands.first
    }

    /// **THE ONE STATEMENT THAT MAY REPLACE ITS PREDECESSOR.**
    ///
    /// `apply` is deliberately append-only — "THE ONLY WAY IN", and there is
    /// no `setStyle(_:for:)` for exactly that reason. A camera drag is the
    /// single case where appending is wrong: one gesture produces one
    /// orientation, and journalling every frame of it would leave hundreds
    /// of `turn` lines describing a path nobody wants recorded. Marc ruled
    /// on 2026-11-25 for one sentence, replaced as the drag continues.
    ///
    /// Narrow on purpose, in three ways: it takes only a `turn`, it replaces
    /// only a trailing `turn`, and it appends otherwise. So it cannot be
    /// reached for any other verb and cannot rewrite history — the worst it
    /// can do is restate the camera, which is the whole job.
    @discardableResult
    public mutating func replaceTrailingTurn(_ s: Statement) -> SceneEffect {
        replaceTrailingCamera(s)
    }

    /// **ONE LINE PER CAMERA VERB AT THE END OF THE SCRIPT.**
    ///
    /// Since 2026-11-26 there are three: `turn the view …`, `pan the view to
    /// …` and `zoom the view to …`. A gesture revises ITS OWN line wherever
    /// it sits in the trailing run of camera statements, so turning, then
    /// panning, then turning again leaves two lines and not three — and a
    /// script does not grow one line per mouse movement.
    ///
    /// Still narrow in the ways that matter: only a camera verb, only
    /// within the trailing run of camera verbs, and an append otherwise. It
    /// cannot rewrite anything that is not already the camera talking about
    /// itself.
    @discardableResult
    public mutating func replaceTrailingCamera(_ s: Statement) -> SceneEffect {
        func isCamera(_ v: Verb) -> Bool {
            v == .turn || v == .pan || v == .zoom
        }
        guard isCamera(s.verb) else {
            return SceneEffect(verb: s.verb, line: s.render())
        }
        revision &+= 1
        var index = script.count - 1
        var replacing: Int?
        while index >= 0, let st = try? Canon.parse(script[index]),
              isCamera(st.verb) {
            if st.verb == s.verb { replacing = index; break }
            index -= 1
        }
        if let at = replacing {
            script.remove(at: at)
            // **AND ITS EFFECT.** `JournalledScene.invariantHolds` asserts
            // `script.count == mutations && effects.count == mutations`, so
            // dropping a line and leaving its effect behind would break
            // §1's observable invariant — which is the one assertion in this
            // file that exists to catch a scene changing without a script
            // line, and it would have started failing on the first drag.
            if at < effects.count { effects.remove(at: at) }
        }
        return apply(s)
    }

    /// Removes a trailing `turn`, for a drag that returned to where it
    /// started.
    ///
    /// A script should not carry `turn the view 0 degrees about y`: it reads
    /// as a deliberate statement about the camera and says nothing. Same
    /// narrowness as above — a trailing `turn` and nothing else.
    public mutating func dropTrailingTurn() {
        guard let last = script.last, let st = try? Canon.parse(last),
              st.verb == .turn else { return }
        revision &+= 1
        script.removeLast()
        if !effects.isEmpty { effects.removeLast() }
    }

    /// THE ONLY WAY IN. Takes a parsed statement, appends its canonical line,
    /// and applies its effect. There is deliberately no `setStyle(_:for:)` or
    /// similar — a direct setter is precisely the hole the invariant forbids.
    /// `use #3366CC as sky`: the colours this script has named, by name.
    /// Kept through `use the opening look`, which takes back what was
    /// done to the figure and not what the script calls things.
    public private(set) var namedColours: [String: String] = [:]

    /// The statement as it is applied: each colour this script named,
    /// written out where its name stands (`NamedColour.resolve`).
    public func resolvingNamedColours(_ s: Statement) -> Statement {
        NamedColour.resolve(s, with: namedColours)
    }

    @discardableResult
    public mutating func apply(_ written: Statement,
                              locale: ScriptLocale = .enGB,
                              atomsAffected: Int? = nil) -> SceneEffect {
        // Every path into the scene comes through here, so this is the
        // one place a named colour cannot be missed.
        let s = resolvingNamedColours(written)
        if let named = NamedColour.definition(s),
           NamedColour.refusal(named) == nil {
            namedColours[named.name] = named.colour
        }
        let line = s.render(locale: locale)
        revision &+= 1
        script.append(line)
        // THE FROZEN BINDINGS TRAVEL WITH THE STATEMENT.
        //
        // `script` held rendered statement lines and dropped their bindings,
        // so the script embedded in an exported figure carried
        // `measure hydrogen bonds …` with no `-> 22 bonds …` under it. A
        // figure regenerated from its own provenance therefore RECOMPUTED
        // the measurement — breaking §6's guarantee for exactly the case it
        // exists for: the figure somebody published.
        //
        // Indented, which is the form §3 specifies and the form
        // `Script.parse` reads back.
        for b in s.bindings { script.append("  " + b.render()) }
        // **AND THE RECORD IS KEPT, not only written.** A record the script
        // carries and nothing can read back is half a record — the sentence
        // `fromFrozenRanges` was written for.
        if let subject = s.bindings.first?.subject ?? s.object?.text,
           let record = s.bindings.first?.resolution, !record.isEmpty {
            frozen[subject.lowercased()] = record
        }

        // A PRONOUN RESOLVES TO THE LAST SELECTION.
        //
        // §1.4's reference register covers `it`, `that`, `them`, `those`,
        // `these`, and §12.2 ends with `label them with their names`. The
        // pronoun parsed and then failed at resolution with "nothing in this
        // structure is called 'them'" — which is true of every structure and
        // tells the user nothing.
        //
        // Keyed by what the pronoun MEANS rather than by the word, so the
        // scene records the selection while the script keeps the pronoun.
        // The script is still the state; `them` is simply not a thing a
        // renderer can resolve on its own.
        let rawKey = s.object?.text ?? "the scene"
        let lowKey = rawKey.lowercased()
        // **TWO REFERENTS, TWO SOURCES — MARC'S RULING OF 2026-12-24.**
        //
        // A pronoun reads `lastSelection`, the ANTECEDENT, because `colour
        // it blue` after `show the protein as cartoon` means the protein.
        // `the selection` reads `selected`, which only `select` sets,
        // because it names what the user selected and nothing else.
        //
        // While both read `lastSelection` the difference was invisible in
        // the common case — `select X` then `colour the selection in red`
        // sets both to X — and wrong in the case that matters: with nothing
        // selected the phrase followed the opening script and coloured the
        // whole protein.
        //
        // **UNBOUND, THE RAW WORD IS LEFT IN PLACE ON PURPOSE.** It travels
        // to the engine, which refuses it in its own words. Substituting
        // anything here is how a refusal becomes a wrong answer.
        _ = lowKey
        let key = Self.resolvingReferent(
            rawKey, selected: selected, antecedent: lastSelection,
            selecting: s.verb == .select)
        // A STYLED SELECTION IS ALSO AN ANTECEDENT.
        //
        // §12.2 says `show residues … as sticks` and then `label them`, with
        // no `select` between — "them" is the residues just shown.
        //
        // Set HERE rather than inside the cases, because my first attempt
        // added `case .show, .colour, .hide:` with a `fallthrough` and
        // Swift's fallthrough goes to the NEXT case in source order, which
        // was `.call`. Every show, colour and hide was therefore treated as a
        // `call`, and the real cases below became unreachable. It compiled.
        defer {
            Self.bindReferents(after: s, key: key, selected: &selected,
                               antecedent: &lastSelection)
        }

        // Any statement may carry `by <property>`, and the engine consults
        // it ONLY when the noun phrase has a count — so recording it
        // unconditionally is safe and `colour X by chain` is unaffected.
        if let m = s.modifiers.first(where: { $0.kind == .byProperty }),
           let prop = m.operands.first {
            rankingBy[key] = prop
        }

        // **THE FURNITURE, before anything tries to select it.** A scale
        // bar and a legend are not atoms; `show` would have given the
        // phrase a style and `hide` would have put it in a set of
        // selection keys nothing draws from.
        if Furniture.apply(s, to: &furniture) {
            return SceneEffect(verb: s.verb, line: line)
        }
        // **AND A QUESTION IS NOT A STYLE.** `show the version` reaching
        // the `show` below would give a phrase nothing is called a style
        // of its own. `ReportDispatch` answers it; the scene only has to
        // not act on it.
        if Report.kind(of: s) != nil {
            return SceneEffect(verb: s.verb, line: line)
        }

        switch s.verb {
        case .slice:
            if key.lowercased().contains("map"),
               let m = s.modifiers.first(where: { $0.kind == .throughPoint }) {
                mapSliceThrough = m.operands.first
                    ?? m.canonical.replacingOccurrences(of: "through ",
                                                        with: "")
            }

        case .sharpen:
            if key.lowercased().contains("map"),
               let m = s.modifiers.first(where: { $0.kind == .byProperty }) {
                let digits = (m.operands.first ?? m.canonical)
                    .replacingOccurrences(of: "by ", with: "")
                    .replacingOccurrences(of: " Å²", with: "")
                    .replacingOccurrences(of: "Å²", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if let v = Float(digits) { mapSharpenB = v }
            }

        // §1.4's reference register. `select` remembers the phrase; `call
        // that X` binds it to a name; later statements use the name.
        case .select:
            break
        case .label:
            labelled.append(key)
            // `with their names` — ONE LABEL PER RESIDUE, which is what
            // §12.2's own output shows: "6 residues · A/Phe146 Leu18 Val25
            // Thr183 Lys72 Asp86". A single label on a six-residue selection
            // names none of them.
            //
            // **WHAT THE LABEL SAYS, READ ONCE, HERE — 2026-12-30.** This
            // asked whether the clause contained the substring `names`
            // and nothing else, so every other content drew the default
            // label. See `LabelContent`; a clause it cannot read is
            // refused before this is reached.
            let content = LabelContent.read(s) ?? .residue(each: false)
            labelContent[key] = content
            if case .residue(each: true) = content {
                labelEachResidue.insert(key)
            } else {
                labelEachResidue.remove(key)
            }
        case .call:
            // **WHICH REFERENT THE NAME BINDS IS IN THE PHRASE.**
            //
            // `call that the site` binds the antecedent, which is what makes
            // `show the ligand as sticks` then `call that the site` work.
            // `call the selection the site` binds what `select` set — Marc's
            // ruling of 2026-12-24, and the reason `name the selection site`
            // is no longer rewritten into `call that`: it was naming
            // whatever had last been mentioned, which on a fresh structure
            // is the opening script's own line.
            let source = s.verbPhrase == Self.callTheSelectionPhrase
                ? selected : lastSelection
            if let object = s.object, let phrase = source {
                // The name as written, so `show the site` finds what `call
                // that the site` bound — the scene keys everything by the
                // object's canonical text and this must match.
                names[object.text] = phrase
            }
        case .show:
            // **THE CRYSTAL COPIES, before anything tries to select them.**
            //
            // `SYMMETRY_MAPS.md` §1.2: an instance is a transform plus a
            // label and never atoms, so this cannot go through the selection
            // path — and the engine's own refusal for the noun says "`show
            // the symmetry mates` draws them", which was a message telling
            // the user to run the statement it had just refused. A sentence
            // that contradicts itself is worse than either half.
            //
            // The radius defaults to 5 Å, which is §1.3's own example and
            // the distance a crystallographer means by a contact. Returning
            // here is what keeps the renderer from seeing the phrase as a
            // selection at all, exactly as the ground does below.
            if Self.namesSymmetryMates(s) {
                symmetryMateRadius = Self.symmetryRadius(s) ?? 5.0
                return SceneEffect(verb: s.verb, line: line)
            }
            // `show the map at 3 sigma` — SYMMETRY_MAPS.md §2.2's own
            // example. `atSigma` parsed into the AST and the scene threw it
            // away, so the statement drew nothing at all: another modifier
            // that parses and does nothing.
            //
            // Showing a map IS asking for its contour, so no `as mesh` is
            // needed — the style is implied by the noun, the way `show the
            // protein` implies a polymer style.
            if key.lowercased().contains("ramachandran") {
                ramachandranShown = true
            }
            if key.lowercased().contains("unit cell") {
                unitCellShown = true
            }
            if key.lowercased().contains("map") {
                mapShown = true
                // The noun says which map. `key` is the canonical entity,
                // so this reads the sentence rather than guessing.
                mapKind = key.lowercased().contains("difference")
                    ? .difference : .twoFoFc
                if let m = s.modifiers.first(where: { $0.kind == .atSigma }) {
                    let digits = m.canonical
                        .replacingOccurrences(of: "at ", with: "")
                        .replacingOccurrences(of: " sigma", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if let v = Float(digits) {
                        mapSigma = v
                        mapSigmaChosen = true
                    }
                }
                // **A LEVEL NOBODY CHOSE FOLLOWS THE MAP.** Switching from
                // 2mFo-DFc to a difference map and keeping 1.0 σ would
                // draw a difference map at a third of its conventional
                // contour, which is a screen full of noise that looks like
                // density everywhere.
                if !mapSigmaChosen { mapSigma = mapKind.defaultSigma }
            }
            for m in s.modifiers where m.kind == .withDecoration {
                // **`without shadows` TAKES SHADOWS OFF, 2026-12-30.**
                //
                // Marc's ruling: build `without <decoration>` for real.
                // It parsed already — `STYLE.md` §3 lists `without
                // arrows` — and then did the opposite of nothing: the
                // word stored was "without shadows", and every reader
                // asks `hasSuffix(" shadows")`, so in the pen passes a
                // sentence switching a thing off was a sentence asking
                // for it. A decoration is figure-wide however it was
                // asked for (`decorationsAsked` is the union over every
                // subject), so taking it off takes it off every subject.
                //
                // ONLY THE FIGURE-WIDE PASSES. `without arrows` and
                // `without bases` are cartoon options that are STORED
                // under that spelling and read by `RibbonOptions`; taking
                // them out of the set would switch the arrows back on.
                if m.canonical.hasPrefix("without "),
                   Self.figurePasses.contains(
                       String(m.canonical.dropFirst(8))) {
                    let gone = String(m.canonical.dropFirst(8))
                    withheld.insert(gone)
                    for k in decorations.keys {
                        decorations[k] = decorations[k]?.filter {
                            $0 != gone && !$0.hasSuffix(" \(gone)")
                        }
                    }
                    continue
                }
                // A SIZE IS NOT A DECORATION OF THE ATOMS IT IS WRITTEN
                // ON. Stored where the renderer reads it, and nowhere a
                // decoration is looked for.
                if let (size, value) = FigureSize.read(m) {
                    if size == .stickRadius { stickRadius = value }
                    if size == .sphereScale { sphereScale = value }
                    if size == .labelSize {
                        labelSize = value
                        labelHeight = nil
                    }
                    if size == .labelHeight {
                        labelHeight = value
                        labelSize = nil
                    }
                    if size == .meshWidth { meshWidth = value }
                    continue
                }
                let word = m.canonical
                    .replacingOccurrences(of: "with ", with: "")
                withheld.remove(word)
                // **A FIGURE HAS ONE LIGHTING RIG, AND IT IS THE LAST ONE
                // SAID — 2026-12-30.** The rigs were kept side by side in
                // a `Set`, and `TracedFigure.lighting` took the first it
                // met: with two in a script the winner was Swift's hash
                // order, which is seeded per process. `show atoms with
                // flat lighting` then `… with three point lighting` drew
                // flat on three runs in six and three point on the other
                // three (12.58% of the figure apart), from one script.
                // Found by the coverage harness the day it first asked a
                // figure statement for a figure.
                if word.hasSuffix(" lighting") {
                    for k in decorations.keys {
                        decorations[k] = decorations[k]?.filter {
                            !$0.hasSuffix(" lighting")
                        }
                    }
                }
                decorations[key, default: []].insert(word)
                // `2 Å carve around the ligand` → radius 2, around the ligand.
                if word.contains("carve") {
                    let parts = word.components(separatedBy: " carve")
                    let radius = Float(parts[0]
                        .replacingOccurrences(of: " Å", with: "")
                        .trimmingCharacters(in: .whitespaces)) ?? 0
                    var around = parts.count > 1
                        ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                    if around.hasPrefix("around ") {
                        around = String(around.dropFirst(7))
                    }
                    if radius > 0 { carve[key] = (radius, around); stamp(.carve, key) }
                }
            }
            if let m = s.modifiers.first(where: { $0.kind == .withDecoration }),
               m.canonical.hasSuffix(" carbons") {
                let words = m.canonical
                    .replacingOccurrences(of: "with ", with: "")
                    .replacingOccurrences(of: " carbons", with: "")
                if !words.isEmpty { carbonColour[key] = words
                                       stamp(.carbonColour, key) }
            }
            if let m = s.modifiers.first(where: { $0.kind == .transparency }),
               let pc = m.operands.first?
                   .replacingOccurrences(of: "%", with: ""),
               let v = Float(pc) {
                transparency[key] = min(max(v / 100, 0), 1)
                stamp(.transparency, key)
            }
            hidden.remove(key)
            if let style = s.modifiers.first(where: { $0.kind == .asStyle })?
                .operands.first {
                styles[key] = style
                stamp(.styles, key)
            }
            if let m = s.modifiers.first(where: { $0.kind == .inColour }) {
                // The material prefixes the colour: "waxy deep blue" is the
                // waxy material and the colour "deep blue". Split rather than
                // stored whole, so a renderer asking for either gets one
                // answer and not a string to re-parse.
                let (material, colour) = Self.splitMaterial(m.operands)
                if Self.namesTheMap(key) {
                    // The contour's colour, not a selection's. `mapColour`.
                    if let colour { mapColour = colour }
                } else {
                    if let colour {
                        colours[key] = colour; stamp(.colours, key)
                    }
                    if let material {
                        materials[key] = material; stamp(.materials, key)
                    }
                }
            }
            // `show … by <property>` with no count is a colouring; with
            // one it is a ranking — `show the top 5 residues by B-factor` —
            // which `rankingBy` above has already taken.
            if !Self.isCounted(s.object), !Self.namesTheMap(key),
               let m = s.modifiers.first(where: { $0.kind == .byProperty }),
               let prop = m.operands.first,
               ColourProperty.names.contains(where: {
                   $0.lowercased() == prop.lowercased()
               }) {
                applyScheme(m, key: key)
                colours.removeValue(forKey: key)
            }
        case .hide:
            // The other half: `hide the symmetry mates` clears the request,
            // and does NOT go through `hidden`, which is a set of selection
            // keys. A copy is not a selection.
            if Self.namesSymmetryMates(s) {
                symmetryMateRadius = nil
                return SceneEffect(verb: s.verb, line: line)
            }
            // `hide the ramachandran` turns the overlay off. It is not an
            // atom selection, so adding it to `hidden` alone would hide
            // nothing and leave the plot on screen.
            if key.lowercased().contains("ramachandran") {
                ramachandranShown = false
            }
            // Same reason: the cell is a box, not atoms, so `hidden` would
            // take nothing off and leave it drawn.
            if key.lowercased().contains("unit cell") {
                unitCellShown = false
            }
            // **`hide the map` TAKES THE DENSITY OFF — 2026-12-28.**
            //
            // The fourth time this exact gap has been found, and it was the
            // one still open: `show` sets `mapShown` and nothing cleared
            // it, so `hide the map` fell through to `hidden.insert("the
            // map")` — a set of SELECTION keys that `SceneRenderer`'s map
            // branch never consults (it gates on `mapShown` alone). The
            // sentence went into the script, the card reported success and
            // the contour stayed on screen.
            //
            // Found by `MapLegendTests.noKeyWithoutAMap`, writing the key
            // Marc asked for on 2026-12-28: its eye writes `hide the map`,
            // and a control whose sentence does nothing is the dead
            // control this project keeps paying for. `hide the surface`,
            // `hide the labels`, the ramachandran and the unit cell are
            // the same defect found four times before this one.
            //
            // `contains("map")` is the SHOW branch's own test, so the two
            // halves agree about what a map is by construction — and
            // `the difference map` is turned off by it for the same
            // reason it is turned on by it.
            if key.lowercased().contains("map") {
                mapShown = false
            }
            // **`hide the labels` TAKES THE LABELS OFF**, for exactly the
            // reason above and found the same way: a label is a decoration
            // rather than atoms, so `hidden.insert("the labels")` hid
            // nothing and left every label on screen while the card
            // reported success. Two of fable's 323 are this sentence
            // (`hide the labels`, `remove the labels`), and labelling
            // something and then wanting it gone is the ordinary case.
            //
            // Clears every label rather than one: `the labels` names them
            // all, and a label on a named selection is still removed by
            // `hide <that selection>` through the atom path.
            if Self.namesTheLabels(key) {
                labelled.removeAll()
                labelEachResidue.removeAll()
                return SceneEffect(verb: s.verb, line: line)
            }
            // **`hide the surface` TAKES THE SURFACE OFF, 2026-11-28.**
            //
            // The gap `V1_3.md` §3 recorded — *"`hide the surface` hides the
            // atoms, not the surface… a style is not a thing the hide verb
            // can name yet"* — and three of fable's 323 (`hide the surface`,
            // `turn off the surface`, `hide the cartoon`).
            //
            // `rewriteStyleFirst` already refuses to rewrite these, and its
            // comment says exactly why: `hide the surface` became `hide
            // atoms as surface`, which GAWP applied as *hide → 660 atoms*,
            // the style ignored and the whole figure dark. That refusal
            // asked for this: the hide has to name the STYLE, which is a
            // thing the SCENE knows about and the engine does not, because
            // a style is not made of atoms.
            //
            // **ONE STYLE PER KEY is what makes it well defined.** A figure
            // carries a surface over a cartoon as two keys (`show the
            // protein as cartoon`, `show atoms as surface`) — the §2.13
            // acceptance case — so dropping every key whose style is the
            // named one leaves the cartoon exactly as it was. When the
            // surface is the only thing asserted, the selection is left
            // with no style, which IS what "hide the surface" means then.
            //
            // **AND THE KEY IS *NOT* ADDED TO `hidden`.** The first version
            // did both — dropped the style and hid the key — and the
            // rendered figure came out nearly EMPTY while the scene
            // dictionary looked perfect: `styles["the protein"] ==
            // "cartoon"` with the surface gone. `show atoms as surface` is
            // keyed on `atoms`, so `hidden.insert("atoms")` hides every atom
            // in the structure, cartoon included.
            //
            // That is the same failure the old `hide atoms as surface`
            // rewrite had, arrived at from the other direction, and my test
            // for it passed because it asserted the DICTIONARY rather than
            // the picture. The surface is drawn because `styles[key]` says
            // surface; removing that entry is the whole of taking it off.
            if let named = Self.namesAStyle(key) {
                for k in styles.filter({ $0.value == named }).map(\.key) {
                    styles.removeValue(forKey: k)
                }
                // **NO ATOM COUNT**, because no atoms were hidden. The
                // caller's `atomsAffected` is what the OBJECT resolved to,
                // and for `the surface` that is a number about a style —
                // reported on the card as "hide → N atoms" for a statement
                // that hid none of them.
                return SceneEffect(verb: s.verb, line: line)
            }
            if let part = Self.styleOfSelection(key) {
                let want = Self.bareKey(part.of)
                let exact = styles.filter({
                    $0.value == part.style && Self.bareKey($0.key) == want
                }).map(\.key)
                for k in exact { styles.removeValue(forKey: k) }
                // **AND OFF A PART OF WHAT IT WAS PUT ON**, 2027-01-01.
                // The opening look shows the small molecules as sticks, so
                // PyMOL's “hide sticks, resn ATP” named a selection no
                // `show` had named and did nothing: “a style comes off the
                // selection it was put on” was the rule, and it made the
                // commonest way to ask a no-op. The scene has no atoms to
                // ask whether ATP is among the small molecules, so it does
                // not ask: every selection wearing that style wears it
                // from here on `not in` the one named, which is the same
                // atoms where the two never met. The report, which can
                // count, says whether anything came off.
                //
                // Atom styles only. A ribbon's style is also read from the
                // script by the renderer, and a re-keyed entry here would
                // disagree with it.
                if exact.isEmpty,
                   Style(rawValue: part.style)?.group == .atomic {
                    for k in styles.filter({ $0.value == part.style })
                        .map(\.key) {
                        restyle(k, as: Self.excluding(part.of, from: k))
                    }
                }
                return SceneEffect(verb: s.verb, line: line)
            }
            hidden.insert(key)
        case .colour:
            // **`colour the background in white` IS THE FIGURE'S GROUND, NOT
            // A SELECTION'S COLOUR.**
            //
            // Caught by running it: the ground changed correctly and the
            // renderer ALSO printed `colour the background: 'the background'
            // is not an atom selection`, because the phrase had been
            // journalled into `colours` like any other and the colour loop
            // then tried to resolve it. A figure that is right beside a
            // refusal that says it is wrong is worse than either.
            //
            // Recorded here rather than re-read from the script by each
            // caller, so the app and the CLI cannot disagree about a
            // figure's ground — and `return`ing before `colours` is touched
            // is what keeps the renderer from seeing it at all.
            if let phrase = Self.declaredGround(s) {
                ground = phrase
                return SceneEffect(verb: s.verb, line: line)
            }
            if Self.namesTheBackground(key) {
                // `colour the background by chain` and the like: the noun is
                // the ground and the clause is not a colour, so there is
                // nothing to set and nothing to resolve either. Said out
                // loud rather than journalled as a selection colour.
                return SceneEffect(verb: s.verb, line: line)
            }
            // `colour the labels in red`: the ink. See `labelColour`.
            if Self.namesTheLabels(key),
               let m = s.modifiers.first(where: { $0.kind == .inColour }),
               let colour = Self.splitMaterial(m.operands).1 {
                labelColour = colour
                return SceneEffect(verb: s.verb, line: line)
            }
            // `colour the map in blue`: the contour's colour. See
            // `mapColour` — returned before `colours` is touched, for the
            // reason the background is.
            if Self.namesTheMap(key),
               let m = s.modifiers.first(where: { $0.kind == .inColour }),
               let colour = Self.splitMaterial(m.operands).1 {
                mapColour = colour
                return SceneEffect(verb: s.verb, line: line)
            }
            // **`colour ATP with cyan carbons`** — the carbons in that
            // colour and the rest by element. The clause was read on a
            // `show` and nowhere else, so on the verb it is most
            // naturally said with it parsed, ran, reported nothing and
            // changed 0.0000% of the figure (2026-12-30).
            if let m = s.modifiers.first(where: { $0.kind == .withDecoration }),
               m.canonical.hasSuffix(" carbons") {
                let words = m.canonical
                    .replacingOccurrences(of: "with ", with: "")
                    .replacingOccurrences(of: " carbons", with: "")
                if !words.isEmpty {
                    carbonColour[key] = words
                    stamp(.carbonColour, key)
                }
            }
            if let m = s.modifiers.first(where: { $0.kind == .inColour }) {
                let (material, colour) = Self.splitMaterial(m.operands)
                if let colour { colours[key] = colour; stamp(.colours, key) }
                if let material {
                    materials[key] = material; stamp(.materials, key)
                }
                // The two forms are mutually exclusive: colouring a selection
                // flat replaces whatever scheme was on it, or the renderer
                // would have to choose and the script would not say which.
                colourSchemes.removeValue(forKey: key)
            }
            if let m = s.modifiers.first(where: { $0.kind == .byProperty }) {
                applyScheme(m, key: key)
            }
        case .use where OpeningLookStatement.names(s):
            resetLook()
        default:
            // Every other verb still writes its line; the scene model here
            // simply does not track its effect yet. Writing the line matters
            // more than modelling the effect: an unmodelled effect is a
            // missing feature, an unwritten line is a broken invariant.
            break
        }

        let e = SceneEffect(verb: s.verb, line: line, atomsAffected: atomsAffected)
        effects.append(e)
        return e
    }

    /// Whether a phrase asks for a number of things — `the 5 residues`,
    /// `the top 3 predictions` — which is what makes a `by` clause on it
    /// a ranking rather than a colouring.
    static func isCounted(_ object: ObjectPhrase?) -> Bool {
        guard let object else { return false }
        return object.parts.contains {
            if case .noun(let n) = $0 { return n.count != nil }
            return false
        }
    }

    /// **ONE WAY TO PUT A SCHEME ON A SELECTION**, called by `colour … by
    /// <property>` and by `show … by <property>`.
    ///
    /// `show the protein as cartoon by B-factor` parsed, canonicalised,
    /// and coloured nothing — and took the opening look's colouring away
    /// as well, because `Defaults` saw a sentence that colours the protein
    /// and stood down. The figure was a grey cartoon. The grammar had
    /// read the clause as a colouring since 2026-12-20 and the legend
    /// walk since 2026-12-31; this was the one reader that had not. Found
    /// by looking at a surface that should have been red and blue.
    mutating func applyScheme(_ m: Modifier, key: String) {
        let word = m.canonical.hasPrefix("by ")
            ? String(m.canonical.dropFirst(3)) : m.canonical
        let parts = word.components(separatedBy: " from ")
        colourSchemes[key] = parts[0]
        stamp(.colourSchemes, key)
        colours.removeValue(forKey: key)
        // The range, which used to be discarded with the rest of the
        // string after " from ".
        if parts.count > 1 {
            let bounds = parts[1].components(separatedBy: " to ")
                .compactMap { Float($0.trimmingCharacters(
                    in: .whitespaces)) }
            if bounds.count == 2, bounds[0] < bounds[1] {
                colourRanges[key] = bounds[0]...bounds[1]
            }
        } else {
            colourRanges.removeValue(forKey: key)
        }
        // The scale's own colours ride on the same clause, as
        // operands after the property. A number is a bound, which
        // the lines above have taken.
        let named = Array(m.operands.dropFirst())
        if named.count >= 2,
           named.allSatisfy({ Float($0) == nil }) {
            colourRampHues[key] = named
            colourRanges.removeValue(forKey: key)
        } else {
            colourRampHues.removeValue(forKey: key)
        }
    }

    /// The key for `key` without `part`: a selection phrase the engine
    /// resolves, so every reader of `styles` draws the remainder without
    /// knowing one was taken.
    public static func excluding(_ part: String, from key: String) -> String {
        "\(key) not in \(part)"
    }

    /// Whether a style key is `base`, or `base` with parts taken off it.
    /// The renderer knows the opening look's metals by their key, and a
    /// `hide the spheres of …` must not make them strangers to it.
    public static func key(_ key: String, isOrExcludesFrom base: String)
        -> Bool {
        key == base || key.hasPrefix(base + " not in ")
    }

    /// Moves a style from one key to another, keeping its place in the
    /// order it was written in, and takes what was said WITH the style —
    /// its carbons, its transparency, its carve — along as copies. A
    /// colour is not moved: `show X as sticks in red` painted X, and X is
    /// still red wherever it is still drawn.
    private mutating func restyle(_ old: String, as new: String) {
        guard let style = styles.removeValue(forKey: old) else { return }
        styles[new] = style
        if let at = writeOrder[.styles]?.removeValue(forKey: old) {
            writeOrder[.styles, default: [:]][new] = at
        }
        if let c = carbonColour[old] {
            carbonColour[new] = c
            writeOrder[.carbonColour, default: [:]][new]
                = writeOrder[.carbonColour]?[old]
        }
        if let t = transparency[old] {
            transparency[new] = t
            writeOrder[.transparency, default: [:]][new]
                = writeOrder[.transparency]?[old]
        }
        if let c = carve[old] {
            carve[new] = c
            writeOrder[.carve, default: [:]][new]
                = writeOrder[.carve]?[old]
        }
    }

    /// **THE SCRIPT FROM WHERE THE CURRENT LOOK BEGINS**: the last `use
    /// the opening look` onwards, or all of it.
    ///
    /// `resetLook` clears the fields, and seven readers in the renderer
    /// do not read the fields — they walk the script again to find out
    /// whether a polymer style was ever asked for, which colour painted
    /// last, what the ribbon's clauses were. Found by the first picture
    /// of a reset followed by `show the protein as surface`: the surface
    /// came out laid over a cartoon, because a line ABOVE the reset had
    /// once asked for one. A reader that derives the LOOK from the
    /// script reads this; one that wants the record, the names or the
    /// selection reads `script`.
    ///
    /// Computed, not stored, so undoing the line moves it back without
    /// anyone remembering to.
    public var lookScript: ArraySlice<String> {
        let from = script.lastIndex(of: OpeningLookStatement.canonical) ?? 0
        return script[from...]
    }

    /// **WHAT THE FIGURE LOOKS LIKE, FORGOTTEN.** See
    /// `OpeningLookStatement`: the caller applies the defaults next.
    ///
    /// Everything a `show`, `hide`, `colour` or `label` wrote, and the
    /// clauses that ride on them. NOT the script or its effects (the
    /// record), the names and the selection (what the author called
    /// things), the frozen bindings (provenance), the ground, the map,
    /// the unit cell, the symmetry mates or the furniture — none of
    /// which a structure "opened in", and none of which either viewer's
    /// own reset touches.
    ///
    /// Written as a list of what goes rather than a fresh state with a
    /// list of what stays, so a field added tomorrow is KEPT until
    /// somebody decides it is a look. The other way round it would be
    /// dropped without anyone having decided anything.
    mutating func resetLook() {
        styles = [:]
        colours = [:]
        carbonColour = [:]
        colourSchemes = [:]
        colourRanges = [:]
        colourRampHues = [:]
        decorations = [:]
        materials = [:]
        transparency = [:]
        carve = [:]
        withheld = []
        hidden = []
        stickRadius = nil
        sphereScale = nil
        labelled = []
        labelContent = [:]
        labelEachResidue = []
        labelColour = nil
        labelSize = nil
        labelHeight = nil
        meshWidth = nil
        rankingBy = [:]
        writeOrder = [:]
    }

    /// The script as a `.gawp` file, stamped per `LLM.md` §7.
    public func scriptText(authoredWith model: String? = nil,
                           locale: ScriptLocale = .enGB) -> String {
        let stamp = ScriptStamp(locale: locale, authoredWith: model)
        return ([stamp.render()] + script).joined(separator: "\n")
    }
}

/// Wraps a scene and counts, independently, how many times it was mutated and
/// how many script lines exist. Makes §1's invariant observable.
public struct JournalledScene: Sendable {
    public private(set) var scene = SceneState()
    /// Incremented by this wrapper on every mutation it performs.
    public private(set) var mutations = 0

    public init() {}

    @discardableResult
    public mutating func apply(_ s: Statement,
                              locale: ScriptLocale = .enGB,
                              atomsAffected: Int? = nil) -> SceneEffect {
        mutations += 1
        return scene.apply(s, locale: locale, atomsAffected: atomsAffected)
    }

    /// **A DRAG'S SENTENCE, REPLACING THE LAST ONE.**
    ///
    /// `mutations` moves with the LINE COUNT and not with the call, because
    /// a replacement revises the last statement rather than adding one — and
    /// `invariantHolds` asserts the two are equal. Counting a replacement as
    /// a mutation would have made §1's observable invariant false on the
    /// first camera drag, which is the opposite of what that counter is for.
    @discardableResult
    public mutating func replaceTrailingTurn(_ s: Statement) -> SceneEffect {
        replaceTrailingCamera(s)
    }

    /// The same, for all three camera verbs. See
    /// `JournalledScene.replaceTrailingCamera`.
    @discardableResult
    public mutating func replaceTrailingCamera(_ s: Statement) -> SceneEffect {
        let before = scene.script.count
        let e = scene.replaceTrailingCamera(s)
        mutations += scene.script.count - before
        return e
    }

    /// And taking it back out, for a drag that returned to its baseline.
    public mutating func dropTrailingTurn() {
        let before = scene.script.count
        scene.dropTrailingTurn()
        mutations -= before - scene.script.count
    }

    /// One script line per mutation, always. If this is ever false, something
    /// changed the scene without writing a line, which is the one thing
    /// `INTERFACE.md` §1 forbids.
    public var invariantHolds: Bool {
        scene.script.count == mutations && scene.effects.count == mutations
    }
}

// MARK: - the command layer

public enum CommandLayer {

    /// §6: "collapsed to a thin pill reading the workspace-appropriate prompt".
    /// The layer itself never moves; only the placeholder changes.
    public static func placeholder(for workspace: Workspace) -> String {
        switch workspace {
        case .canvas:   return "Ask or command…"
        case .script:   return "Add a statement…"
        case .timeline: return "Command, or jump to a frame…"
        case .sheet:    return "Filter the set…"
        }
    }

    /// §6: "Docked bottom-centre… Expands upward on ⌘K". Decided against a
    /// centred Spotlight panel: it photographs better but covers the structure
    /// while working, and this is a tool people sit in for hours.
    public enum Presentation: Sendable, Equatable {
        case pill
        case expanded
    }

    /// A provenance chip. §6: "Every factual claim carries a provenance chip."
    public struct Chip: Sendable, Equatable {
        public enum Source: String, Sendable {
            /// Computed here from the loaded coordinates.
            case computed
            /// Read from the file as deposited.
            case file
            /// Named by the user.
            case user
            /// Authored by the model and NOT yet executed.
            case authored
        }
        public let source: Source
        public let detail: String
        public init(source: Source, detail: String) {
            self.source = source
            self.detail = detail
        }
    }

    /// The compiled echo. §6: "the compiled canonical script echoed BEFORE
    /// anything runs".
    ///
    /// `run` accepts only this type, so there is no path from an utterance
    /// straight to execution. That is the structural form of `LLM.md`'s rule
    /// that the model is a compiler, not an oracle: it authors, and a human
    /// sees canonical English before any state changes.
    public struct Echo: Sendable, Equatable {
        public let utterance: String
        /// Canonical lines, ready to run. Empty when compilation failed.
        public let lines: [String]
        /// Set when the utterance could not be compiled.
        public let problem: Problem?
        /// Which model authored this, if any — nil when the canonical parser
        /// handled it with no model, which is the common case (`GRAMMAR.md`
        /// §1: canonical English parses with no model at all).
        public let authoredWith: String?
        /// **WHAT THE PARSER SUPPLIED THAT THE USER DID NOT SAY.**
        ///
        /// Marc's `default-not-refusal` ruling of 2026-12-18 has three
        /// parts, and the third is that the user is TOLD. For a day it was
        /// a field on `Statement` that only `SuppliedDefaultsTests` read:
        /// six defaults were being supplied on every path and no user could
        /// see one. The CLI prints them now, and this carries them to the
        /// app — the third consumer, which `Canon`'s own comment warns is
        /// the one that gets missed.
        ///
        /// NOT DEFAULTED, deliberately. A consumer that forgets it cannot
        /// compile, which is the discipline the `literal-filters` ruling
        /// used this morning when a filter list went onto a name: twelve
        /// construction sites were each made to say what they carry.
        public let notes: [String]

        public enum Problem: Sendable, Equatable {
            case notUnderstood(String)
            /// The model asked a question instead of compiling. Not a failure.
            case question(String)
            /// Out of scope.
            case refused(String)
            /// **`help` — AN ANSWER, AND THE ONE CASE HERE THAT IS NOT A
            /// PROBLEM AT ALL.**
            ///
            /// It rides on this enum because `problem != nil` is what stops
            /// a line being applied, and help must not be applied: it
            /// changes nothing and writes no statement. The first version
            /// used `.question`, which made the card say "Needs a
            /// criterion" above a list of example sentences — a label that
            /// is wrong in a way the reader would believe.
            case answered(String)
        }

        public var isRunnable: Bool { problem == nil && !lines.isEmpty }
    }

    /// Compiles an utterance WITHOUT running it.
    ///
    /// Canonical English is parsed with no model. Anything else is the
    /// translator's job, and the translator's output is marked `ask:` or
    /// `refuse:` when it declines — those are answers, not errors, and
    /// presenting a refusal as a failure would train users out of the one
    /// behaviour that keeps them safe.
    /// - Parameter known: names that currently resolve — loaded structures and
    ///   selections created by `call that`. Needed because PARSING IS NOT
    ///   EXECUTABILITY: `colour the important bits` parses, since `colour
    ///   <name>` is valid grammar for a previously-named selection and
    ///   `consumeName` is greedy. Accepting it as Tier 1 would compile a vague
    ///   request into a statement referring to nothing, which at run time is an
    ///   empty selection — exactly the PyMOL failure `INTERFACE.md` §0 lists as
    ///   tell 7, "errors surface as empty selections, not messages". So an
    ///   unknown bare name is NOT a Tier 1 success; it goes to the translator,
    ///   which asks what was meant.
    public static func compile(_ utterance: String,
                               known: Set<String> = [],
                               translate: ((String) -> String?)? = nil,
                               model: String? = nil,
                               /// Where the camera is now, in angstroms from
                               /// its target, when there is a camera. It is
                               /// what `zoom in` is relative TO: see
                               /// `relativeZoom`. Nil leaves the words
                               /// refused, which is right for a file.
                               cameraDistance: Double? = nil) -> Echo {
        let trimmed = utterance.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return Echo(utterance: utterance, lines: [],
                        problem: .notUnderstood("say something"),
                        authoredWith: nil, notes: [])
        }
        // **`show only X` IS TWO STATEMENTS, which is why it is here and
        // not in the parser.**
        //
        // Fable's E.4 #17, and it called this "a real language decision".
        // It is: `show only the ligand` means hide everything else AND show
        // the ligand, and no single GAWP statement says both. `Canon.parse`
        // returns ONE statement, so the parser could never express it —
        // while `Echo.lines` has always been an array.
        //
        // Before today the sentence parsed as a thing called "only the
        // ligand" and answered *nothing in this structure is called 'only
        // the ligand'*, which is at least honest, and useless.
        //
        // The order matters: hide first, then show, so the thing asked for
        // is visible at the end whatever state it was in before. Both lines
        // are canonical GAWP and go into the script as themselves, so the
        // figure is reproducible and a reader can see exactly what "only"
        // meant.
        // **`help` IS ANSWERED BEFORE THE PARSER SEES IT.** See `Help`:
        // it changes nothing, writes no line and is not a statement about a
        // molecule, so it is not a verb. A card, and nothing applied.
        if let help = Help.lines(for: trimmed) {
            return Echo(utterance: utterance, lines: [],
                        problem: .answered(help.joined(separator: "\n")),
                        authoredWith: nil, notes: [])
        }
        // **`zoom in` IS RESOLVED BEFORE IT IS PARSED.** See
        // `relativeZoom`: the parser refuses the words by name, because a
        // statement cannot say "a bit closer", and this is the one place
        // that knows where the camera is.
        // **A LINE OF PyMOL OR ChimeraX IS READ, NOT GUESSED AT.**
        //
        // Before the English parser and before the model. What comes
        // back is GAWP's own sentences, so the echo shows what the line
        // was taken to mean and the script records that; a command with
        // no GAWP sentence behind it is refused in words that name the
        // dialect and the command, and is NOT handed to the model — a
        // model asked to paraphrase `iterate resn ATP, print(name)`
        // answers with something that parses.
        do {
            if let reading = try ForeignCommand.read(trimmed) {
                if reading.sentences.isEmpty {
                    return Echo(utterance: utterance, lines: [],
                                // Naming the dialect tells someone
                                // their PyMOL was recognised. Telling
                                // them their English is English does
                                // not (2027-01-02).
                                problem: .answered(
                                    (reading.dialect == "English" ? ""
                                        : "That is \(reading.dialect). ")
                                    + reading.notes.joined(separator: " ")),
                                authoredWith: nil, notes: [])
                }
                let lines = try reading.sentences.map {
                    try Canon.parse($0).render()
                }
                return Echo(utterance: utterance, lines: lines,
                            problem: nil, authoredWith: nil,
                            notes: [reading.dialect == "English"
                                ? "That is \(lines.count) statements in GAWP."
                                : "Read as \(reading.dialect)."]
                                + reading.notes)
            }
        } catch let refused as ForeignLineRefused {
            return Echo(utterance: utterance, lines: [],
                        problem: .refused(refused.description),
                        authoredWith: nil, notes: [])
        } catch {
            return Echo(utterance: utterance, lines: [],
                        problem: .refused("\(error)"),
                        authoredWith: nil, notes: [])
        }
        if let absolute = Self.relativeZoom(trimmed, from: cameraDistance),
           let st = try? Canon.parse(absolute) {
            return Echo(utterance: utterance, lines: [st.render()],
                        problem: nil, authoredWith: nil, notes: [])
        }
        if let expanded = Self.pairedColouring(trimmed) {
            let allResolve = expanded.allSatisfy { line in
                guard let st = try? Canon.parse(line) else { return false }
                return resolves(st, known: known)
            }
            if allResolve {
                return Echo(utterance: utterance, lines: expanded,
                            problem: nil, authoredWith: nil, notes: [])
            }
        }
        if let expanded = Self.showOnly(trimmed), !expanded.isEmpty {
            let allResolve = expanded.allSatisfy { line in
                guard let st = try? Canon.parse(line) else { return false }
                return resolves(st, known: known)
            }
            if allResolve {
                return Echo(utterance: utterance,
                            lines: expanded.compactMap {
                                (try? Canon.parse($0))?.render()
                            },
                            problem: nil, authoredWith: nil, notes: [])
            }
        }
        // Tier 1: canonical English, no model — but only when every name in it
        // actually resolves.
        let parsed = try? Canon.parse(trimmed)
        if let s = parsed, resolves(s, known: known) {
            return Echo(utterance: utterance, lines: [s.render()],
                        problem: nil, authoredWith: nil, notes: s.supplied)
        }
        // **A CANONICAL STATEMENT WITH NO TIER 2 TO CONSULT RUNS ANYWAY.**
        //
        // `resolves` is not typo protection here: it decides whether to hand
        // the line to the TRANSLATOR, on the reasoning that a line naming
        // something the session does not know might be freeform English the
        // model can make sense of. With no translator wired there is nothing
        // to hand it to, and the line was answered "not understood".
        //
        // That made the app refuse `hide the catalytic triad` -- which
        // `phase123-audit.sh` check 1.4 requires to be APPLIED and reported
        // as "HID NOTHING", a Phase 1-3 acceptance criterion only ever
        // checked against `gawp-cli`. The app violated it for as long as it
        // has existed, because the criterion could not see the app.
        //
        // So a statement that PARSES runs, and the engine says what it
        // resolved to: `'the catalytic triad' is a vague term (GRAMMAR.md
        // §6) …` or `nothing in this structure is called 'CDR-H3'`. That is
        // the documented rule in GRAMMAR.md's own log -- "a part that
        // resolves to NO ATOMS contributes none … selects nothing and is
        // reported as such" -- and it is what the CLI has always done.
        //
        // Found by the parity sweep: 19 of 29 divergences were this.
        if let s = parsed, translate == nil {
            return Echo(utterance: utterance, lines: [s.render()],
                        problem: nil, authoredWith: nil, notes: s.supplied)
        }
        // **A REFUSAL THAT CARRIES ITS OWN REASON IS THE ANSWER, NOT A GAP
        // FOR THE MODEL TO FILL.**
        //
        // `extend the selection to whole residues` and `split the chains`
        // are refused by the grammar WITH the reason and the shape that
        // works. Without this branch the message was built and never seen:
        // `Canon.parse` threw it, `try?` discarded it, and the user got
        // *Not understood* — the whole point of the unit lost between the
        // parser and the card. Surfaced as `.refused`, which renders as
        // "Out of scope" and carries the text.
        //
        // Before Tier 2, because no model is needed to answer a question the
        // grammar already answered.
        do {
            _ = try Canon.parse(trimmed)
        } catch let e as GrammarError {
            // **THE PARSER SAID "THIS IS TWO STATEMENTS" AND NAMED THEM.**
            // To a script that is an error with its own correction; to
            // someone typing it is simply what they meant. `showOnly` and
            // `pairedColouring` above each re-derive one such pair from
            // the words; this takes any pair the parser has already
            // worked out — `name residues 50 to 55 the glycine loop` is a
            // selection and a name for it.
            if case .meansTwoStatements(_, let first, let second) = e,
               let a = try? Canon.parse(first), let b = try? Canon.parse(second) {
                return Echo(utterance: utterance,
                            lines: [a.render(), b.render()],
                            problem: nil, authoredWith: nil,
                            notes: a.supplied + b.supplied)
            }
            if case .refusedWithAdvice = e {
                return Echo(utterance: utterance, lines: [],
                            problem: .refused("\(e)"),
                            authoredWith: nil, notes: [])
            }
        } catch {
        }
        // Tier 2: the translator.
        // **TWO SENTENCES JOINED BY `and`.** `hide the atoms and show the
        // ribbon`, `set the background to white and turn on outlines`,
        // `select the ligand and colour it red`. Tried only after the
        // whole line has failed, and only at an `and` whose right side
        // OPENS WITH A VERB — so `the distance between A and B` and
        // `chain A and chain B` are never candidates — and only when both
        // halves compile on their own, with no model.
        if let pair = Self.joinedByAnd(trimmed, known: known,
                                       cameraDistance: cameraDistance) {
            return Echo(utterance: utterance, lines: pair.lines,
                        problem: nil, authoredWith: nil, notes: pair.notes)
        }
        guard let translate, let out = translate(trimmed) else {
            return Echo(utterance: utterance, lines: [],
                        problem: .notUnderstood(trimmed), authoredWith: nil, notes: [])
        }
        if out.hasPrefix("ask:") {
            let q = String(out.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            return Echo(utterance: utterance, lines: [], problem: .question(q),
                        authoredWith: model, notes: [])
        }
        if out.hasPrefix("refuse:") {
            let r = String(out.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            return Echo(utterance: utterance, lines: [], problem: .refused(r),
                        authoredWith: model, notes: [])
        }
        // A translation must itself be canonical, or it is not runnable. The
        // model does not get to emit something the parser merely tolerates.
        var lines: [String] = []
        // A MODEL TRANSLATION CAN CARRY A DEFAULT TOO. The check below is
        // `s.render() == t`, so a line the model emitted that needed a
        // default would have been REFUSED here rather than noted — the
        // canonical form differs from what was emitted. Collecting them
        // anyway, because that equality is about the model's output and
        // this is about what the user is told.
        var notes: [String] = []
        for line in out.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { continue }
            guard let s = try? Canon.parse(t), s.render() == t else {
                return Echo(utterance: utterance, lines: [],
                            problem: .notUnderstood(t), authoredWith: model,
                            notes: [])
            }
            lines.append(t)
            notes.append(contentsOf: s.supplied)
        }
        // **AND IT MUST STILL BE ABOUT WHAT WAS ASKED.** See
        // `SuggestionGuard`: a translation that dropped the residue number
        // or turned a restore into a save is canonical, runnable, and not
        // the request.
        if let why = SuggestionGuard.objection(
            request: trimmed,
            suggestion: lines.compactMap { try? Canon.parse($0) }) {
            return Echo(utterance: utterance, lines: [],
                        problem: .notUnderstood(trimmed), authoredWith: model,
                        notes: ["The model offered `"
                            + lines.joined(separator: "; ")
                            + "`, which is not shown: \(why)."])
        }
        return Echo(utterance: utterance, lines: lines, problem: nil,
                    authoredWith: model, notes: notes)
    }

    /// Whether every bare name in a statement refers to something that exists.
    ///
    /// Only `.literal` objects are checked: a noun phrase (`the protein`,
    /// `chain A`, `residues within 5 Å of ATP`) is defined by the grammar and
    /// always resolves, and a pronoun is resolved by the parser's register
    /// rather than here.
    public static func resolves(_ s: Statement, known: Set<String>) -> Bool {
        guard case .literal(let name, _)? = s.object else { return true }
        // `load` introduces a name rather than referring to one, and the
        // argument is a path or accession, not a selection.
        if s.verb == .load { return true }
        // `call that X` and `re-resolve X` likewise name rather than refer.
        if s.verbPhrase != nil || s.verb == .reResolve { return true }
        // **`compute` NAMES A KIND, NOT A THING.** Its object is "the
        // solvent accessible surface" or "the secondary structure" — what to
        // compute, not something already in the session to refer to. Without
        // this the app answered `compute the solvent accessible surface`
        // with "Not understood" while `gawp-cli` ran the same line and
        // printed the number, because only the app consults this check.
        //
        // Found by running one script through both binaries and diffing what
        // each said, which is the third defect that instrument has found
        // today.
        if s.verb == .compute { return true }
        // **`measure` NAMES A KIND TOO** — "the distance", "the angle",
        // "the contacts" — and it has been refused here since this check was
        // written. That is also why the Sheet workspace never appeared:
        // `INTERFACE.md` §8 gates that tab on having measurements, and no
        // typed measurement ever reached the dispatch to make one.
        if s.verb == .measure { return true }
        // **`use` NAMES A STYLE SHEET**, which is a lab's name for its own
        // look and is deliberately not something the grammar owns
        // (`STYLE.md` §11). It cannot resolve against a selection register.
        if s.verb == .use { return true }
        // `align`, `unalign` and `compare` name STRUCTURES, which are
        // introduced by `load` rather than by a selection, so they are the
        // same case as `load` itself.
        if s.verb == .align || s.verb == .unalign || s.verb == .compare {
            return true
        }
        // **`nothing` IS A KEYWORD, NOT A NAME.**
        //
        // `select nothing` clears the selection and `spin nothing` stops the
        // spin -- and neither worked in the app, because "nothing" is a
        // literal object, is not in `known`, and fell through to "I do not
        // know what that refers to". The statement was refused silently:
        // no scene change, no card, nothing said.
        //
        // The app's OWN message pointed at the dead command -- `spin about
        // y` replies "Spinning about y. `spin nothing` stops it." -- so a
        // user was told to type something that does nothing, and the only
        // way to stop a spin was to quit.
        //
        // `gawp-cli` never hit it: nothing in the CLI consults `resolves`.
        // Found by running the spec's own verb shapes through the APP's
        // command path, which no instrument did until today.
        if name.lowercased() == "nothing" { return true }
        if known.contains(name) { return true }
        // An accession-shaped token is a structure the user can name directly.
        let bare = name.hasPrefix("the ") ? String(name.dropFirst(4)) : name
        if bare.count == 4, bare.first?.isNumber == true,
           bare.allSatisfy({ $0.isLetter || $0.isNumber }) {
            return true
        }
        // A ligand-style code: three or four characters, upper case.
        if bare.count >= 2, bare.count <= 4, bare == bare.uppercased(),
           bare.allSatisfy({ $0.isLetter || $0.isNumber }) {
            return true
        }
        // A filename.
        if bare.contains(".") { return true }
        return false
    }

    /// A result card. §6: "Results are inspectable cards — a PAE matrix,
    /// residue chips, metrics — NEVER chat prose."
    public struct Card: Sendable, Equatable {
        public enum Body: Sendable, Equatable {
            case effects([SceneEffect])
            case question(String)
            case refusal(String)
            case error(String)
            /// Something the RENDERER said while drawing: a carve that named
            /// nothing, a surface drawn in one colour when the legend offers
            /// three. Not a refusal — the statement was applied — and not an
            /// error. The app discarded all of these until 2026-11-21, when
            /// `SceneRenderer.build` was finally given a `notify`.
            case note(String)
        }
        public let title: String
        public let body: Body
        public let chips: [Chip]

        public init(title: String, body: Body, chips: [Chip]) {
            self.title = title
            self.body = body
            self.chips = chips
        }
    }

    public enum RunError: Error, Equatable {
        /// The echo was never runnable, so there was nothing to run. Calling
        /// `run` on a question or a refusal is a programming error, not a user
        /// error, and it fails loudly rather than silently doing nothing.
        case notRunnable
    }

    /// Runs an echo against a scene. Takes an `Echo`, never a raw string: the
    /// only way to reach this function is through `compile`, so the user has
    /// seen canonical English first.
    /// - `atomsIn`: how many atoms a statement touched, when the caller can
    ///   say. **`SceneEffect.atomsAffected` was declared, threaded through
    ///   three signatures and RENDERED IN THE APP'S SCRIPT WORKSPACE --
    ///   `Text("\(atoms) atoms")` beside every line -- and nothing ever set
    ///   it, so that text has never appeared.** Every call site took the
    ///   `nil` default.
    ///
    ///   It is a closure for the reason `translate:` is: `run` has no
    ///   structure and cannot resolve a selection. The app and the CLI both
    ///   do, and a count is what makes a line auditable -- `colour the
    ///   protein by chain` over 602 atoms is a different claim from the same
    ///   line over 0.
    public static func run(_ echo: Echo, on scene: inout JournalledScene,
                           locale: ScriptLocale = .enGB,
                           atomsIn: ((Statement) -> Int?)? = nil,
                           /// **THE ANSWER TO A `count`**, from whoever holds
                           /// the structure. See `Verb.count`: a count is a
                           /// question about the figure, so it is answered and
                           /// NOT applied — nothing about the figure changes
                           /// and nothing goes into its script.
                           ///
                           /// Nil means there is nothing loaded to count, and
                           /// the card says so rather than answering zero.
                           /// Zero is a real answer to "how many waters" and
                           /// must not also mean "no structure".
                           tallyOf: ((Statement) -> String?)? = nil,
                           /// **WHAT A VAGUE TERM MEANT HERE** (§6), from
                           /// whoever holds the structure: the engine's
                           /// `frozenCofactor` / `frozenPocket`, or nil when
                           /// the statement names no such term.
                           ///
                           /// **THE APP DID NOT FREEZE ANYTHING.** §6 says a
                           /// vague term resolves ONCE and the script records
                           /// what it meant, and the only production caller
                           /// of `frozenCofactor` was `gawp-cli run --out`.
                           /// So the same `show the cofactor` carried a
                           /// binding when a script was exported from the
                           /// command line and carried the bare WORD when a
                           /// figure was made in the app — in the binary
                           /// where figures are actually made. A word is a
                           /// question: the same line against a structure
                           /// with a different ligand lines a different
                           /// pocket and says nothing about it.
                           frozenBinding: ((Statement) -> FreezeBinding?)? = nil)
        throws -> Card {
        if let p = echo.problem {
            switch p {
            case .question(let q):
                return Card(title: "Needs a criterion",
                            body: .question(q),
                            chips: echo.authoredWith.map {
                                [Chip(source: .authored, detail: $0)]
                            } ?? [])
            case .refused(let r):
                return Card(title: "Out of scope", body: .refusal(r),
                            chips: echo.authoredWith.map {
                                [Chip(source: .authored, detail: $0)]
                            } ?? [])
            case .notUnderstood(let s):
                return Card(title: "Not understood", body: .error(s), chips: [])
            case .answered(let text):
                // `help`. A note, because nothing went wrong and nothing
                // was applied — see `Echo.Problem.answered`.
                return Card(title: "What you can say", body: .note(text),
                            chips: [Chip(source: .computed, detail: "help")])
            }
        }
        guard echo.isRunnable else { throw RunError.notRunnable }

        // **A COUNT IS ANSWERED, NOT APPLIED.** It must come before the
        // loop below, which would write it into the script.
        if echo.lines.count == 1,
           let s = try? Canon.parse(echo.lines[0]),
           Report.kind(of: s) != nil {
            // **A REPORT IS ANSWERED THE SAME WAY, BY THE SAME CALLER.**
            // `show the version` asks and changes nothing, so it goes
            // where a count goes: to whoever holds the structure and the
            // camera, and not into the script.
            let answer = tallyOf?(s)
                ?? "there is nobody here to answer \"\(echo.lines[0])\""
            return Card(title: "Report", body: .note(answer),
                        chips: [Chip(source: .computed, detail: "report")])
        }
        if echo.lines.count == 1,
           let s = try? Canon.parse(echo.lines[0]), s.verb == .count {
            guard let answer = tallyOf?(s) else {
                return Card(title: "Nothing to count",
                            body: .note("there is no structure loaded, so "
                                + "\"\(echo.lines[0])\" has nothing to "
                                + "count. Zero would be an answer, and it is "
                                + "not this one."),
                            chips: [Chip(source: .computed, detail: "count")])
            }
            // **THE ANSWER IS THE BODY, NOT THE TITLE.** Every other card
            // here is titled with a LABEL — "Applied", "Out of scope",
            // "Not understood" — and the content is the body. A card
            // titled "103 waters (103 atoms)" reads correctly on screen
            // and breaks the one convention every reader of these has.
            return Card(title: "Count", body: .note(answer),
                        chips: [Chip(source: .computed, detail: "count")])
        }

        var applied: [SceneEffect] = []
        /// Styles the grammar accepts and the v1 renderer cannot draw.
        ///
        /// R2: "a missing feature must be LOUD." `as surface` was applying
        /// cleanly and leaving the spheres on screen, so the script said one
        /// thing and the figure showed another with nothing to mark the gap.
        var unrenderable: [String] = []
        for line in echo.lines {
            // Re-parsed here rather than carried as an AST: the echo the user
            // approved was TEXT, so the text is what runs. Carrying a parsed
            // statement would let the two diverge.
            guard let s = try? Canon.parse(line) else {
                return Card(title: "Not understood", body: .error(line), chips: [])
            }
            for m in s.modifiers where m.kind == .asStyle {
                // `canonical` renders the whole modifier — "as surface", not
                // "surface" — so the keyword is stripped before the lookup.
                // The CLI's own style check used `contains` and so never
                // noticed; an exact lookup does, which is the argument for
                // exact lookups.
                let word = m.canonical.hasPrefix("as ")
                    ? String(m.canonical.dropFirst(3)) : m.canonical
                if let st = Style(rawValue: word), !st.isRenderable {
                    unrenderable.append(st.rawValue)
                }
            }
            // **FROZEN BEFORE IT IS APPLIED**, so the binding is part of
            // the statement the script keeps rather than a note beside it.
            //
            // **NO `bindings.isEmpty` CHECK, because it cannot fail here.**
            // The first version had one, to avoid re-freezing a statement
            // that already carried a binding — and the mutation test for it
            // PASSED with the check deleted, which is how a guard that
            // cannot fail announces itself. Every statement on this path is
            // re-parsed from the echo's TEXT a few lines above, and text
            // carries no bindings: the only statements that arrive with one
            // come from `Script.parse` when a file is opened, and those go
            // to `scene.apply` directly without passing here.
            // **THE WHOLE RECORD COMES FROM THE CALLER.** This built the
            // binding here from a resolution string and
            // `AssertedAnnotation.stampToday()`, so the app's stamp was a
            // bare date while `gawp-cli`'s carried the criterion as well
            // ("frozen 2026-11-28, protein within 5 Å of ATP"). One
            // sentence, two binaries, two records — the divergence this
            // whole evening was about, reintroduced by the fix for it.
            var statement = s
            if let binding = frozenBinding?(s) {
                statement.bindings = [binding]
            }
            var effect = scene.apply(statement, locale: locale,
                                     atomsAffected: atomsIn?(s) ?? nil)
            // See `SceneEffect.bindings`: the cards are built from the
            // effect's line, and a line is text.
            effect.bindings = statement.bindings
            applied.append(effect)
        }
        var chips = [Chip(source: .computed, detail: "\(applied.count) statement(s)")]
        if let m = echo.authoredWith {
            chips.append(Chip(source: .authored, detail: m))
        }
        if !unrenderable.isEmpty {
            // The statement IS applied — the script is a true record of what
            // was asked for, and will draw correctly when the renderer gains
            // the style. What is loud is that the FIGURE does not show it yet.
            let names = Set(unrenderable).sorted().joined(separator: ", ")
            chips.append(Chip(source: .computed,
                              detail: "not drawn in v1: \(names)"))
            return Card(title: "Applied — \(names) not drawn in v1",
                        body: .effects(applied), chips: chips)
        }
        // **"Recorded" WHEN THE STATEMENT TOUCHED NO ATOMS**, the same
        // distinction the script report makes — the card is the app's own
        // verdict and saying `Applied` over an empty window was the case
        // that prompted it.
        let touched = applied.contains { ($0.atomsAffected ?? 0) > 0 }
        return Card(title: touched ? "Applied" : "Recorded",
                    body: .effects(applied), chips: chips)
    }
}

extension CommandLayer {

    /// `show only X` → `hide atoms not in X`, then `show X`.
    ///
    /// Returns nil when the sentence is not of that shape, so the ordinary
    /// path runs. The words accepted are the ones people use: `show only`,
    /// `show just`, `display only`, `only show`.
    static func showOnly(_ text: String) -> [String]? {
        let words = text.split(separator: " ").map(String.init)
        guard words.count >= 3 else { return nil }
        let verbs: Set<String> = ["show", "display", "draw", "render"]
        let onlys: Set<String> = ["only", "just", "solely"]
        var rest: [String]
        if verbs.contains(words[0].lowercased()),
           onlys.contains(words[1].lowercased()) {
            rest = Array(words.dropFirst(2))
        } else if onlys.contains(words[0].lowercased()),
                  verbs.contains(words[1].lowercased()) {
            rest = Array(words.dropFirst(2))
        } else if verbs.contains(words[0].lowercased()),
                  let last = words.last, onlys.contains(last.lowercased()) {
            // `show the helices only` — the documentation corpus says it
            // this way round as often as the other.
            rest = Array(words.dropFirst().dropLast())
        } else {
            return nil
        }
        guard !rest.isEmpty else { return nil }
        let object = rest.joined(separator: " ")
        // **A STYLE IN THE SENTENCE BELONGS TO THE SHOW, NOT THE HIDE.**
        // `show only the ligand as sticks` hides everything else and draws
        // the ligand as sticks; hiding "the ligand as sticks" would be
        // meaningless. The split is at `as`.
        let hideTarget: String
        if let asAt = rest.firstIndex(where: { $0.lowercased() == "as" }) {
            hideTarget = rest[rest.startIndex..<asAt].joined(separator: " ")
        } else {
            hideTarget = object
        }
        guard !hideTarget.isEmpty else { return nil }
        return ["hide atoms not in \(hideTarget)", "show \(object)"]
    }

    /// **`colour the helices red and the sheets yellow` — TWO STATEMENTS,
    /// EXPANDED THE WAY `show only` ALREADY IS.**
    ///
    /// A statement cannot be two statements (see the note beside the
    /// `meansTwoStatements` throw in `Parser`), and this sentence is two: a
    /// secondary-structure palette is how almost every cartoon figure gets
    /// made, and people write it on one line. `Echo.lines` is an array, so
    /// the command layer is where it belongs.
    ///
    /// **THE DISCRIMINATOR IS NOT A COLOUR TABLE.** `colour the helices and
    /// the sheets red` is ONE statement — two objects, one colour — and it
    /// already parses. Splitting on `and` cannot tell the two apart by
    /// shape, because `colour the helices` is itself a valid statement. So
    /// each half is handed to `Canon` and the question asked of the RESULT:
    /// a colour was given when the rendered statement says ` in `. That
    /// reads the answer out of the grammar rather than copying its colour
    /// table into this file, which is the defect this project has twice had
    /// to fix elsewhere.
    static func joinedByAnd(_ text: String, known: Set<String>,
                            cameraDistance: Double?)
        -> (lines: [String], notes: [String])? {
        let words = text.split(separator: " ").map(String.init)
        for (n, w) in words.enumerated()
        where w.lowercased() == "and" && n > 0 && n + 1 < words.count {
            let right = words[(n + 1)...].joined(separator: " ")
            guard GrammarVocabulary.beginsWithAVerb(right) else { continue }
            let left = words[..<n].joined(separator: " ")
            let a = compile(left, known: known, cameraDistance: cameraDistance)
            guard a.problem == nil, !a.lines.isEmpty else { continue }
            let b = compile(right, known: known, cameraDistance: cameraDistance)
            guard b.problem == nil, !b.lines.isEmpty else { continue }
            return (a.lines + b.lines, a.notes + b.notes)
        }
        return nil
    }

    static func pairedColouring(_ text: String) -> [String]? {
        let words = text.split(separator: " ").map(String.init)
        guard let verb = words.first?.lowercased(),
              ["colour", "color"].contains(verb), words.count >= 5
        else { return nil }
        let rest = Array(words.dropFirst())
        // Every `and` is a candidate split; the first one that gives two
        // coloured halves wins.
        for (n, w) in rest.enumerated() where w.lowercased() == "and" {
            let left = rest[rest.startIndex..<n].joined(separator: " ")
            let right = rest[(n + 1)...].joined(separator: " ")
            guard !left.isEmpty, !right.isEmpty else { continue }
            let lines = ["\(verb) \(left)", "\(verb) \(right)"]
            let rendered = lines.compactMap { (try? Canon.parse($0))?.render() }
            guard rendered.count == 2,
                  rendered.allSatisfy({ $0.contains(" in ") })
            else { continue }
            return rendered
        }
        return nil
    }

    /// **`zoom in` MEANS A FIFTH CLOSER, and the script still says where.**
    ///
    /// Marc's ruling of 2026-11-27, asked because the words were refused by
    /// name and the refusal was the honest half of a gap: GAWP's camera
    /// sentences are absolute so that a script reproduces its figure, and
    /// `zoom in` has no size until somebody chooses one.
    ///
    /// So the word is resolved HERE, against the camera as it is now, into
    /// the absolute sentence. `zoom in` at 40 Å writes `zoom the view to 32
    /// angstroms` — the script carries the number, the figure reproduces,
    /// and nothing relative is ever written to a file. It is the same
    /// arrangement the scroll wheel has had since the wheel existed: a
    /// relative gesture, an absolute line.
    ///
    /// **OUT IS THE EXACT INVERSE OF IN, NOT 20% THE OTHER WAY.** Marc
    /// chose "a fifth closer, a fifth further". Taken literally, out would
    /// be ×1.2, and in-then-out would leave you at 0.96 of where you
    /// started: a figure that drifts every time somebody changes their mind.
    /// ×1.25 is the inverse of ×0.8, so in and out cancel exactly. The
    /// difference between 1.2 and 1.25 is invisible; a camera that does not
    /// return is not.
    ///
    /// Returns nil when the sentence is not a relative zoom, so the ordinary
    /// path runs — and nil when there is no camera to measure from, which is
    /// what keeps a `.gawp` FILE containing `zoom in` refused. A file has no
    /// "where the camera was".
    /// Forwards to `Vocab.zoomStep`, which is where the number and its
    /// rationale now live — the parser needs it too, and one constant in
    /// two modules is how two spellings of a figure get made.
    static var zoomStep: Double { ZoomSteps.zoomStep }

    static func relativeZoom(_ text: String, from distance: Double?)
        -> String? {
        guard let distance, distance > 0 else { return nil }
        let words = text.lowercased().split(separator: " ").map(String.init)
        // **`zoom 2`, `zoom by a factor of 2`, `zoom in 3 times`.**
        // ChimeraX's `zoom` takes a factor and so does a person who has
        // used it: 2 is twice as large, 0.5 is half. Twice as large is
        // half as far, so the factor divides the distance. A factor of
        // zero, a negative one and anything that is not a number are left
        // to be refused — there is no view a zoom by zero describes.
        if words.first == "zoom", words.count >= 2 {
            var tail = Array(words.dropFirst())
            var outward = false
            if let f = tail.first, ["in", "out"].contains(f) {
                outward = f == "out"
                tail.removeFirst()
            }
            let numeric: String?
            if tail.count == 1 {
                numeric = tail[0].hasSuffix("x")
                    ? String(tail[0].dropLast()) : tail[0]
            } else if tail.count == 2, ["times", "fold"].contains(tail[1]) {
                numeric = tail[0]
            } else if tail.count == 5,
                      Array(tail.prefix(4)) == ["by", "a", "factor", "of"] {
                numeric = tail[4]
            } else {
                numeric = nil
            }
            if let numeric, let factor = Double(numeric), factor > 0,
               factor.isFinite {
                let scaled = outward ? distance * factor : distance / factor
                return "zoom the view to \(Self.angstroms(scaled)) angstroms"
            }
        }
        guard words.count == 2 else { return nil }
        // `zoom`, and the verbs that mean the same thing with these words
        // after them. `move in` is not here: `move` is a pan verb, and
        // `pan left` has no agreed step — that question is still open.
        guard ["zoom", "move", "get"].contains(words[0]) else { return nil }
        let closer: Set<String> = ["in", "closer", "nearer"]
        let further: Set<String> = ["out", "further", "farther", "back", "away"]
        let factor: Double
        if closer.contains(words[1]) {
            factor = Self.zoomStep
        } else if further.contains(words[1]) {
            factor = 1 / Self.zoomStep
        } else {
            return nil
        }
        // `move in`/`get in` are not English for a zoom on their own; only
        // `zoom` takes the bare direction words.
        if words[0] != "zoom", !["closer", "nearer", "further", "farther",
                                 "away", "back"].contains(words[1]) {
            return nil
        }
        return "zoom the view to \(Self.angstroms(distance * factor)) angstroms"
    }

    /// **THE WORDS THE COMMAND BAR RESOLVES ITSELF, IN ONE PLACE.**
    ///
    /// `undo`, `redo` and a relative pan are not statements: the first two
    /// change the SCRIPT rather than the molecule, and the third has no size
    /// until a camera gives it one. All three are handled before the parser,
    /// which means two places need to agree about which words they are —
    /// the app's `submit`, which acts on them, and the `--script` harness,
    /// which diagnoses a line by compiling it.
    ///
    /// **THEY DID NOT AGREE, AND THE HARNESS LIED.** Measured 2026-11-28 by
    /// running the real app on a script: `pan left` and `undo` both worked,
    /// and the harness printed *"not understood: pan left"* and *"not
    /// understood: undo"* beside its own "applied" for the same two lines.
    /// That harness is the instrument the gate compares the app with the
    /// CLI through, so a false refusal in it is the shape this project keeps
    /// repairing — an instrument that reports a defect that is not there.
    public enum TypedAction: Equatable, Sendable {
        case undo
        case redo
        /// The direction word, for `relativePan` to resolve against a
        /// camera the library cannot see.
        case pan(String)
        /// `show the sequence` / `hide the sequence`. CHROME, so it writes
        /// no statement — fable's rule 3, enforced by `ChromeToggleTests`:
        /// the exported figure does not differ, and a chrome line in a
        /// published figure's provenance is a claim about the science that
        /// is not one.
        case sequence(Bool)
        /// `start over`: the File menu's Reset, said. See `resetWords`.
        case reset
    }

    /// **`start over` IS THE RESET ITEM, AND IT WAS REFUSED.**
    ///
    /// One of fable's 323 and one of the six still refused on 2026-12-29;
    /// the documentation corpus adds `reinitialize` — PyMOL's own word for
    /// it — and `start from fresh`. GAWP has had the action since the
    /// File menu got a Reset item; what it lacked was the sentence.
    ///
    /// An action and not a statement, for `undo`'s reason: it is about the
    /// session rather than the molecule, and a script that contained it
    /// would be a script that deletes itself.
    ///
    /// **Bare `reset` is NOT here.** It is a spelling of `look at atoms` —
    /// PyMOL's `reset` re-frames the view and leaves the scene alone — and
    /// a word that already means "show me everything" must not start
    /// meaning "throw everything away". Every phrase below names the
    /// session or says "start".
    public static let resetWords: Set<String> = [
        "start over", "start again", "start afresh", "start fresh",
        "start from fresh", "start from scratch", "start from the beginning",
        "reset everything", "reset the session", "reset the scene",
        "reinitialize", "reinitialise", "reinitialize everything",
        "new session", "start a new session",
        // What PyMOL's own documentation says `reinitialize` does.
        "reset pymol to its initial state", "reset to the initial state",
        "reset gawp to its initial state", "restore the initial state",
        "reset chimerax to its initial state",
        // PyMOL's `delete all` and ChimeraX's `close`: the model goes,
        // and in GAWP the model is the session.
        "close the structure", "close the model", "close the session",
        "close the file", "close all models",
        // Bare `close` was `hide` with nothing to hide: it parsed, ran,
        // changed no pixel and printed no line.
        "close", "close session",
    ]

    /// What the command bar does with a line before the parser sees it, or
    /// nil for an ordinary statement.
    public static func typedAction(_ text: String) -> TypedAction? {
        let word = text.trimmingCharacters(in: .whitespaces).lowercased()
        if ["undo", "undo that", "undo the last line", "undo the last action",
            "undo the last command", "undo the last step",
            "undo the last statement"].contains(word) {
            return .undo
        }
        if ["redo", "redo that"].contains(word) { return .redo }
        if resetWords.contains(word) { return .reset }
        if ["show the sequence", "show sequence",
            "open the sequence"].contains(word) { return .sequence(true) }
        if ["hide the sequence", "hide sequence",
            "close the sequence"].contains(word) { return .sequence(false) }
        let parts = word.split(separator: " ").map(String.init)
        guard parts.count == 2, panVerbs.contains(parts[0]),
              panDirections.contains(parts[1]) else { return nil }
        return .pan(parts[1])
    }

    static let panVerbs: Set<String> = ["pan", "move", "shift", "scroll"]
    static let panDirections: Set<String> = ["left", "right", "up", "down"]

    /// **`pan left` — A FIFTH OF THE VIEW, 2026-11-28.**
    ///
    /// `relativeZoom`'s own comment records why this was not here: *"`move
    /// in` is not here: `move` is a pan verb, and `pan left` has no agreed
    /// step — that question is still open."* Marc's *"complete the list"*
    /// closes it, and the answer follows his own ruling for `zoom in`: a
    /// fifth. A fifth of the VISIBLE HEIGHT, which makes a left pan and an
    /// up pan move the figure the same number of ångströms — the property
    /// that makes repeated presses predictable. Using the width for the
    /// horizontal pair would make them differ by the aspect ratio of
    /// whatever window happens to be open.
    ///
    /// **THE SENTENCE IS ABSOLUTE**, like the one a drag writes: `pan the
    /// view to X Y Z`. A relative statement in a script would mean a figure
    /// that depends on where the camera was when the line was replayed,
    /// which is the thing §1 exists to prevent.
    ///
    /// The arithmetic is here rather than in the app so it can be tested
    /// without a camera: the app passes the basis the renderer is holding.
    /// `halfHeight` is `distance · tan(fov/2)`, which is what
    /// `Camera.pan(dx:dy:)` scales a drag by — so a typed pan and a dragged
    /// pan are the same motion in the same units.
    public static func relativePan(_ text: String,
                            target: SIMD3<Float>,
                            right: SIMD3<Float>,
                            up: SIMD3<Float>,
                            halfHeight: Float) -> String? {
        guard halfHeight > 0 else { return nil }
        let words = text.lowercased().split(separator: " ").map(String.init)
        // `pan left`, and `move left` / `shift left`, which mean the same.
        // Two words only: `pan the view to 1 2 3` is a statement and must
        // not be touched.
        guard words.count == 2, Self.panVerbs.contains(words[0])
        else { return nil }
        let step = Self.panStep * 2 * halfHeight
        let delta: SIMD3<Float>
        switch words[1] {
        // **THE VIEW MOVES, WHICH MOVES THE TARGET THE SAME WAY.** `pan
        // left` shows what is to the left, so the target goes left and the
        // molecule appears to go right — the same direction a drag to the
        // right sends it, which is what `Camera.pan` does with a positive
        // `dx`.
        case "left": delta = -right * step
        case "right": delta = right * step
        case "up": delta = up * step
        case "down": delta = -up * step
        default: return nil
        }
        let t = target + delta
        return "pan the view to \(coordinate(t.x)) \(coordinate(t.y)) "
            + "\(coordinate(t.z))"
    }

    /// A fifth, the same fraction `zoomStep` uses, because they are the same
    /// ruling: Marc, 2026-11-27, *"zoom in means a fifth closer"*.
    static let panStep: Float = 0.2

    /// **ONE DECIMAL, BECAUSE `pan the view to` PARSES ONE.** Marc's ruling
    /// of 2026-12-18, `round-the-drag`.
    ///
    /// This wrote two decimals, so the card said `pan the view to 12.5 3
    /// -4.25` and the camera sat at `-4.3`. At most 0.05 Å — invisible in
    /// the viewport, and a figure nobody would call wrong — but **§1 makes
    /// the script the state**, and here it was not.
    ///
    /// The comments were the tell, and they asserted the opposite of the
    /// truth: this one called two decimals *"the same two-decimal form the
    /// drag's own sentence uses"*, while `angstroms` three lines below is
    /// one decimal and is documented as *"the same shape the camera's own
    /// sentences use"*. Both claimed to match the camera. One of them
    /// disagreed with the parser.
    ///
    /// **The cost was a tenth of what the decision card estimated.** That
    /// card warned about frozen records pinning newly generated drag lines.
    /// `GAWPApp` carries its OWN one-decimal `coordinate`, and that is what
    /// writes the app's dragged pan, its zoom distance and its slab
    /// thickness — all three already round-tripped. The only caller of the
    /// two-decimal form was the pan-step sentence below it. Nothing stored
    /// changes and no record moves.
    /// **THE THREE AXES OF THE CANVAS, not of the depositors' file.**
    ///
    /// Marc, 2026-12-24: *"the translation sliders y and z need adding, and
    /// some of the sliders produce diagonal movement which doesn't make
    /// sense, the xyz needs to be relative to the screen and canvas"*. All
    /// three complaints are one defect. `NavigationPanel.controls` wrote
    /// `pan the view to %@ 0 0`, so the slider set a WORLD x and ZEROED the
    /// other two components of the target.
    ///
    /// The zeroing is the diagonal. A camera frames the molecule, so its
    /// target sits at the molecule's centre, and a centre is only at the
    /// world origin by coincidence. Measured over the six structures
    /// featured then: 1ATP 10.6 Å from the origin, 7RPZ 12.7, 1IGT 19.3,
    /// 1BNA 27.1, 1BL8 79.5, and 6XOX **208.9**. So touching the pan slider on
    /// the GPCR — at its RESTING value, before any drag, because the resting
    /// value emits `pan the view to 0 0 0` — threw the molecule 209 Å out of
    /// frame. On the others it jumped the view sideways and downwards at
    /// once, which is what a user sees as diagonal.
    ///
    /// **THE 209 Å CASE IS NO LONGER ON THE SPLASH SCREEN.** The numbers
    /// above are kept rather than restated, because they are what this fix
    /// was measured against — but 6XOX and 1IGT were replaced on 2026-12-29
    /// by 4AMJ (26.7 Å) and 5DK3 (42.2 Å), so the worst a featured
    /// structure now does is 1BL8 at 79.5 Å. That still reproduces this,
    /// as any non-zero distance does; nobody should read the list above
    /// and go looking for a 209 Å button to test with.
    ///
    /// And `x` meant the file's x. After any orbit the depositors' x is not
    /// across the screen, so the slider labelled across the canvas moved the
    /// figure along whatever direction the crystallographer's cell happened
    /// to put there.
    ///
    /// This takes the axis from the CAMERA'S OWN BASIS and adds an offset to
    /// the target the camera already has, so the other two components are
    /// carried through untouched rather than set to zero. `relativePan`
    /// above does exactly this for `pan left`, which is why that gesture
    /// never had the bug; the slider is the same motion with a number on it.
    ///
    /// Pure, and takes the basis as arguments for the reason `relativePan`
    /// does: `GAWPStyle` cannot see a camera, so the app feeds it one and
    /// the library stays testable.
    public enum ViewAxis: String, Sendable, CaseIterable {
        /// Rightwards across the canvas.
        case across
        /// Up the canvas.
        case up
        /// Away from the viewer, into the screen.
        case towards
    }

    /// **ALL THREE OFFSETS AT ONCE, FROM AN ANCHOR THE SLIDERS SHARE.**
    ///
    /// Written one axis at a time first, and that was wrong twice over, for
    /// one reason: `CommandLayer.replaceTrailingCamera` REPLACES a trailing
    /// `pan` with the next one rather than appending, so a row's three
    /// sliders write into a single line.
    ///
    /// Computing each from the camera's CURRENT target made every drag a
    /// nudge wearing an absolute readout. Drag `across` to 10 and the
    /// target moves 10; drag the same slider on to 20 and it computes from
    /// the target it just moved, so the figure goes 30 Å while the slider
    /// says 20 — and dragging back to 0 would move nothing at all rather
    /// than returning.
    ///
    /// So the sentence is built from an ANCHOR — where the camera was when
    /// the row opened — plus all three of the row's values. Each slider is
    /// then absolute against the anchor, dragging one leaves the other two
    /// standing, and zero means zero.
    public static func canvasPan(from anchor: SIMD3<Float>,
                                 right: SIMD3<Float>, up: SIMD3<Float>,
                                 forward: SIMD3<Float>,
                                 across: Double, upward: Double,
                                 towards: Double) -> String? {
        func unit(_ v: SIMD3<Float>) -> SIMD3<Float>? {
            let l = simd_length(v)
            guard l > 1e-6, v.x.isFinite, v.y.isFinite, v.z.isFinite
            else { return nil }
            return v / l
        }
        guard let r = unit(right), let u = unit(up), let f = unit(forward),
              anchor.x.isFinite, anchor.y.isFinite, anchor.z.isFinite,
              across.isFinite, upward.isFinite, towards.isFinite
        else { return nil }
        let t = anchor + r * Float(across) + u * Float(upward)
            + f * Float(towards)
        return "pan the view to \(coordinate(t.x)) \(coordinate(t.y)) "
            + "\(coordinate(t.z))"
    }

    public static func axisPan(_ axis: ViewAxis, angstroms: Double,
                               from target: SIMD3<Float>,
                               right: SIMD3<Float>, up: SIMD3<Float>,
                               forward: SIMD3<Float>) -> String? {
        let direction: SIMD3<Float>
        switch axis {
        case .across: direction = right
        case .up: direction = up
        case .towards: direction = forward
        }
        // A zero or non-finite basis vector would put NaN in the sentence
        // and NaN in the camera, which renders a blank frame and logs
        // nothing -- the failure `Camera.turn` guards against by the same
        // argument. No sentence is a better answer than a poisoned one.
        let length = simd_length(direction)
        guard length > 1e-6, direction.x.isFinite,
              target.x.isFinite, target.y.isFinite, target.z.isFinite,
              angstroms.isFinite else { return nil }
        let t = target + (direction / length) * Float(angstroms)
        return "pan the view to \(coordinate(t.x)) \(coordinate(t.y)) "
            + "\(coordinate(t.z))"
    }

    /// **A ROLL IS ABOUT THE AXIS YOU ARE LOOKING ALONG.**
    ///
    /// The panel's two roll sliders wrote `turn the view %@ degrees about
    /// z`, and `Camera.axis` resolves `z` to the FILE's +Z. `Camera.turn`'s
    /// own comment is explicit that this coincides with the screen only at
    /// the start: *"for a freshly oriented molecule world +Y is the screen
    /// vertical"*. After any orbit, a slider labelled `roll about z` tips
    /// the figure about an axis pointing somewhere into the screen, which
    /// is a tumble and not a roll.
    ///
    /// **AND THE AXIS PHRASE IS NOT SPELLED HERE.** The first version of
    /// this wrote `about 0.3 0.5 0.8` from `Camera.axis`, which accepts
    /// three operands — and the PARSER does not: the spelling is `about the
    /// axis 0.31 0.52 0.79`, and `Canon.parse` refused every sentence this
    /// produced. Reading the consumer and not the producer is how that got
    /// written; the test caught it on its first run.
    ///
    /// `Camera.axisPhrase` already builds the phrase, snapping to `about z`
    /// when the numbers would say the same thing — so a camera still
    /// looking down the file's z rolls with the short sentence and an
    /// orbited one names its axis. `GAWPStyle` cannot see `GAWPRender`, so
    /// the app passes the phrase in rather than this file growing a second
    /// copy of a function that already has tests.
    public static func viewRoll(degrees: Double,
                                about axisPhrase: String) -> String? {
        guard degrees.isFinite, !axisPhrase.isEmpty else { return nil }
        let n = degrees == degrees.rounded()
            ? String(Int(degrees)) : String(degrees)
        return "turn the view \(n) degrees \(axisPhrase)"
    }

    static func coordinate(_ v: Float) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    /// One decimal place, and no trailing `.0` — the same shape the camera's
    /// own sentences use, so a wheel notch and a typed `zoom in` write
    /// numbers that look alike.
    static func angstroms(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}
