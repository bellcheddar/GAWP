// The fourteen styles, materials and decorations (`STYLE.md` §2, §3, §6).
//
// A closed set, deliberately. PyMOL's representations accumulated over decades
// and overlap confusingly (`ribbon` vs `cartoon` vs `tube`, `nb_spheres`), so
// the set here is fixed, each member has one job, and the renderer has a
// finite number of pipelines to implement rather than an open-ended list.
//
// H-bonds, distances and labels are NOT styles. A hydrogen bond is the visual
// form of a `measure` result, so it belongs to that verb — putting it here
// would let a figure show bonds nobody measured.

import Foundation
// `Defaults.scriptLines(notOverwriting:)` reads statements, so the
// grammar comes in here as it does in `CommandLayer`.
import GAWPGrammar

public enum Style: String, Sendable, Equatable, CaseIterable {
    // Atomic
    case lines, sticks
    case ballAndStick = "ball and stick"
    case spheres, dots
    // Polymer
    case cartoon, ribbon, tube, worm, trace
    // Surface
    case surface, mesh
    // Volume
    case volume, slice

    public enum Group: String, Sendable { case atomic, polymer, surface, volume }

    /// Whether the v1 renderer can actually draw this style.
    ///
    /// **`BUILD.md` R2: "never return a plausible wrong answer. A missing
    /// feature must be LOUD."** `as surface` was silently leaving the spheres
    /// in place: the script said `surface`, the viewport showed van der Waals
    /// spheres, and nothing anywhere said the surface had not been drawn.
    ///
    /// A script line over an image is ambiguous, not loud — and the two are
    /// different claims about the molecule. A solvent-excluded surface says
    /// where water can reach; spheres say where atoms are. Believing the
    /// second is the first is exactly the plausible wrong answer R2 forbids,
    /// and it is the kind a reviewer would never catch from the figure.
    ///
    /// The volume path is still v1.1 work, and until then it says so.
    public var isRenderable: Bool {
        switch self {
        case .spheres, .sticks: true
        case .cartoon, .ribbon, .tube, .worm, .trace: true
        // DRAWN AS OF 2026-11-19. All three were fully specified —
        // `sphereRadiusScale` gives ball-and-stick 0.28 and dots 0.06,
        // `bondRadius` gives ball-and-stick 0.12 and lines 0.02 — and
        // nothing read either, so all three fell back to plain spheres and
        // said "NOT DRAWN in v1". §10's v1 list is "all fourteen styles".
        case .lines, .ballAndStick, .dots: true
        // Drawable as of the surface-nets work: a solvent-EXCLUDED surface,
        // which is what "show the surface" means to everyone who says it.
        case .surface, .mesh: true
        case .volume, .slice: false
        }
    }

    public var group: Group {
        switch self {
        case .lines, .sticks, .ballAndStick, .spheres, .dots: .atomic
        case .cartoon, .ribbon, .tube, .worm, .trace: .polymer
        case .surface, .mesh: .surface
        case .volume, .slice: .volume
        }
    }

    /// Fraction of the van der Waals radius this style draws spheres at.
    ///
    /// One scalar covers the three sphere-based styles, which is why
    /// `RenderAttributes` takes a `radiusScale`: changing style need not rebuild
    /// the position buffer.
    public var sphereRadiusScale: Float? {
        switch self {
        case .spheres: 1.0
        case .ballAndStick: 0.28
        case .dots: 0.06
        default: nil
        }
    }

    /// Bond cylinder radius in Å, for the styles that draw bonds.
    public var bondRadius: Float? {
        switch self {
        case .sticks: 0.18
        case .ballAndStick: 0.12
        case .lines: 0.02          // a line is a very thin cylinder, not a GL_LINE
        default: nil
        }
    }

    /// Whether the style needs a backbone trace rather than atoms.
    public var needsBackboneSpline: Bool { group == .polymer }

    /// Whether the ribbon width varies with a property. `worm` is PyMOL's
    /// `putty` renamed; `putty` and `sausage` are accepted on input.
    public var widthFollowsProperty: Bool { self == .worm }

    /// Whether secondary structure changes the drawn shape. A cartoon draws
    /// helices as coils and strands as arrows; a tube does not.
    public var usesSecondaryStructure: Bool { self == .cartoon }

    /// Whether the style needs a map rather than coordinates.
    public var needsVolume: Bool { group == .volume }

    /// Legacy and alternate names accepted on input (`STYLE.md` §2). Legacy
    /// jargon is accepted and canonicalised to plain English — a migration
    /// feature, and how the vocabulary stays teachable.
    public static let synonyms: [String: Style] = [
        "putty": .worm, "sausage": .worm,
        "stick": .sticks, "line": .lines, "sphere": .spheres,
        "cpk": .spheres, "vdw": .spheres, "balls": .spheres,
        "ball-and-stick": .ballAndStick, "ballandstick": .ballAndStick,
        "nb_spheres": .spheres, "nonbonded": .dots, "dot": .dots,
        "cartoons": .cartoon, "ribbons": .ribbon, "tubes": .tube,
        "backbone": .trace, "ca trace": .trace,
        "surf": .surface, "molecular surface": .surface,
        "wire": .mesh, "wireframe": .mesh, "isomesh": .mesh,
        "isosurface": .surface, "map": .volume,
    ]

    public static func named(_ s: String) -> Style? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        return Style(rawValue: t) ?? synonyms[t]
    }
}

/// Named materials (`STYLE.md` §6). Named rather than sliders, because a
/// slider has no reproducible value and nobody can tell you what they set.
public enum Material: String, Sendable, Equatable, CaseIterable {
    case matte, glossy, metallic, glass, waxy, clay, toon
    /// **`frosted` — the eighth, from v1.1 scope item 5.**
    ///
    /// molart ships `glass` and `frosted` as separate looks and GAWP had only
    /// the first, so a figure could be transparent-and-sharp and not
    /// transparent-and-soft. It sits between `waxy` and `matte` on roughness
    /// and keeps most of glass's transmission: light passes through, nothing
    /// refracts sharply, and the shape behind reads as a suggestion. It is
    /// what a reader expects of frosted glass and is not reachable by any
    /// combination of the other seven.
    case frosted

    public static let `default` = Material.matte

    /// Specular intensity and roughness, for the renderer's BRDF.
    public var specular: Float {
        switch self {
        case .matte: 0.05
        case .glossy: 0.60
        case .metallic: 0.90
        case .glass: 0.70
        case .waxy: 0.25
        case .clay: 0.0            // AO only, no specular
        case .toon: 0.0
        case .frosted: 0.15        // a sheen, not a highlight
        }
    }
    public var roughness: Float {
        switch self {
        case .matte: 0.85
        case .glossy: 0.25
        case .metallic: 0.20
        case .glass: 0.05
        case .waxy: 0.55
        case .clay: 1.0
        case .toon: 1.0
        case .frosted: 0.70
        }
    }
    public var transmission: Float {
        switch self {
        case .glass: 0.75
        // Less than glass, and the number is the difference: frosted
        // scatters what it transmits, so less of what is behind arrives.
        case .frosted: 0.45
        default: 0
        }
    }
    /// `clay` is AO-only and is the best material for reading shape — almost
    /// nobody knows to build it by hand, which is why it is named here.
    public var ambientOcclusionOnly: Bool { self == .clay }
    public var celShaded: Bool { self == .toon }
}

public enum Lighting: String, Sendable, Equatable, CaseIterable {
    case threePoint = "three point"
    case flat, rim, dramatic
    case ambientOnly = "ambient only"

    public static let `default` = Lighting.threePoint
}

/// Decorations (`STYLE.md` §3). A closed set with typed operands, so
/// `with 2 Å carve` carries its distance rather than being a string the
/// renderer re-parses.
public enum Decoration: Sendable, Equatable, Hashable {
    case carbons(String)          // "with yellow carbons"
    case hydrogens
    case labels
    case sidechains
    case outlines
    /// Cross-hatching: interior shading re-expressed as line density.
    ///
    /// The idiom of scientific illustration, and chosen over a brush or
    /// swirl effect because it **cannot move anything** — it re-expresses
    /// luminance the renderer already computed. A style that is beautiful
    /// and quietly dishonest is the failure v1.1 scope item 5 exists to
    /// avoid, and an effect with nowhere to hide a lie is the cheapest way
    /// to avoid it.
    case hatching
    /// Halftone: interior shading re-expressed as dot area, at a 45° screen.
    ///
    /// Hatching's sibling and the second stage v1.1 item 5 needs, for the
    /// reason the item itself gives: one pass makes the painter presets
    /// combinations of a single effect with the materials and lightings,
    /// which is the failure the item exists to avoid. Like hatching it
    /// **cannot move anything**; unlike hatching it reads as the press
    /// rather than the pen.
    case halftone
    /// Flat colour: the figure reduced to a few flat areas of one colour.
    ///
    /// **NOT `toon`'s `posterise`, which is a boolean inside one material's
    /// shader.** That reaches the toon material and nothing else; a surface,
    /// a sphere field or a ramp-coloured cartoon cannot. This quantises the
    /// FIGURE after everything is drawn, so every style and every colouring
    /// reaches it. Lightness is quantised and chromaticity is not, or a
    /// figure coloured by chain comes back with chains that no longer match
    /// their legend.
    case flatColour
    /// An ink wash: the figure's modelling softened.
    ///
    /// The fourth treatment of one quantity — line density, dot area,
    /// bands, and now softness — and the only one that needed narrowing to
    /// keep the rule the other three share. A blur over COLOUR bleeds a
    /// ligand's orange into the protein around it, and the legend stops
    /// being exact at the boundaries a reader is looking at. Blurring the
    /// LIGHTNESS alone cannot.
    case wash
    case shadows
    case ambientOcclusion
    /// **A LIGHTING PRESET, NAMED.** §12 lists "lighting presets" as a
    /// v1.1 item beside materials and style sheets, both of which ship.
    /// §11 defines `lighting := "three point" | flat | rim | dramatic |
    /// "ambient only"` as a grammar symbol and then **no production
    /// references it** — the vocabulary was specified and the sentence
    /// was not, so five modes existed in the renderer and four of them
    /// could be reached only by a command-line flag.
    ///
    /// Spelled as a decoration, because that is how `with ambient
    /// occlusion` already arrives and a figure should not have two
    /// grammars for one idea. `Lighting.ambientOnly` keeps its own
    /// spelling: `with ambient occlusion` is what §6 pairs with `clay`
    /// and what a reader of figures would say.
    case lighting(Lighting)
    case flatSheets
    case withoutArrows
    // THE NUCLEIC-ACID BASE OPTIONS, which all three reference packages
    // offer and GAWP offered as one hard-coded shape.
    //
    // Marc: *"Nucleic acid bases should be connected to the strands, see how
    // the other 3 packages do it and match the style options."* The style
    // options are these, and each one is a setting somebody else shipped:
    //
    // | GAWP | PyMOL | ChimeraX | Mol* |
    // |---|---|---|---|
    // | `with filled bases` | `cartoon_ring_mode 3` + `cartoon_ring_finder 1` | `nucleotides fill` | nucleotide-ring |
    // | `with base blocks` | — | `nucleotides slab shape box` | nucleotide-block |
    // | `with a base ladder` | `cartoon_ring_mode 0` + `cartoon_ladder_mode 1` | `nucleotides ladder` | — |
    // | `with base stubs` | — | `nucleotides stubs` | — |
    // | `without bases` | both modes `0` | `nucleotides atoms` | — |
    //
    // Filled is the default because it is PyMOL's and ChimeraX's own
    // filled-ring drawing, and because it is the one that reads as a duplex.
    case filledBases
    case baseBlocks
    case baseLadder
    case baseStubs
    case withoutBases
    case carve(Float)             // Å
    case probe(Float)             // Å
    case transparency(Float)      // 0–1

    public var describing: String {
        switch self {
        case .carbons(let c): "with \(c) carbons"
        case .hydrogens: "with hydrogens"
        case .labels: "with labels"
        case .sidechains: "with sidechains"
        case .outlines: "with outlines"
        case .hatching: "with hatching"
        case .halftone: "with halftone"
        case .flatColour: "with flat colour"
        case .wash: "with a wash"
        case .shadows: "with shadows"
        case .ambientOcclusion: "with ambient occlusion"
        case let .lighting(l): "with \(l.rawValue) lighting"
        case .flatSheets: "with flat sheets"
        case .withoutArrows: "without arrows"
        case .filledBases: "with filled bases"
        case .baseBlocks: "with base blocks"
        case .baseLadder: "with a base ladder"
        case .baseStubs: "with base stubs"
        case .withoutBases: "without bases"
        case .carve(let d): String(format: "with %g Å carve", d)
        case .probe(let d): String(format: "with a %g Å probe", d)
        case .transparency(let t): String(format: "%g%% transparent", t * 100)
        }
    }

    /// Which styles a decoration applies to. Applying `with flat sheets` to a
    /// sphere representation is a user error worth catching, not something to
    /// silently ignore.
    public func applies(to style: Style) -> Bool {
        switch self {
        case .carbons: style.group == .atomic
        case .hydrogens: style.group == .atomic
        case .sidechains: style.group == .polymer
        // **A LIGHTING IS NOT ABOUT THE SELECTION IT IS WRITTEN ON.** It
        // lights the whole figure, the way the background and the camera
        // do, so there is no style it fails to apply to — writing it on
        // `the ligand as sticks` is not a user error, it is just where
        // the sentence happened to be said.
        case .lighting: true
        case .flatSheets, .withoutArrows: style == .cartoon
        // The same two styles that draw the ladder at all. `as tube` on a
        // duplex is already a bare backbone — which is what PyMOL's two
        // zeroes and ChimeraX's `atoms` produce — so asking for a base
        // option there is a user error worth catching.
        case .filledBases, .baseBlocks, .baseLadder, .baseStubs,
             .withoutBases:
            style == .cartoon || style == .ribbon
        case .carve, .probe: style.group == .surface
        // Hatching and halftone are screen-space passes over whatever was
        // drawn, so they apply to every style for the same reason `with
        // outlines` does: they read the frame, not the representation.
        case .labels, .outlines, .hatching, .halftone, .flatColour, .wash,
             .shadows, .ambientOcclusion, .transparency: true
        }
    }
}

/// How one selection is drawn: the resolved appearance of a `show` statement.
public struct Appearance: Sendable, Equatable {
    public var style: Style
    /// A flat colour, or nil when a ramp supplies the colour instead.
    public var colour: Colour?
    public var ramp: Ramp?
    public var material: Material
    public var lighting: Lighting
    public var decorations: [Decoration]

    public init(style: Style, colour: Colour? = nil, ramp: Ramp? = nil,
                material: Material = .default, lighting: Lighting = .default,
                decorations: [Decoration] = []) {
        self.style = style
        self.colour = colour
        self.ramp = ramp
        self.material = material
        self.lighting = lighting
        self.decorations = decorations
    }

    public var transparency: Float {
        for d in decorations { if case .transparency(let t) = d { return t } }
        return 0
    }

    /// Decorations that do not apply to this style. Reported rather than
    /// dropped, so a statement that cannot mean what it says is caught.
    public var inapplicableDecorations: [Decoration] {
        decorations.filter { !$0.applies(to: style) }
    }
}

/// Defaults on load (`STYLE.md` §5).
/// **`use the opening look` — THE FOURTH NOUN `use` TAKES.**
///
/// A style sheet (`use the press style`), a saved view (`use the front
/// view`), a lens (`use the deuteranopia vision`), and this: the look the
/// structure opened in. Told apart by the word the phrase ends in, as the
/// other three are.
///
/// Both viewers have it — ChimeraX's “preset original look”, PyMOL's
/// default preset — and until 2027-01-01 GAWP refused both by name with
/// *no sentence goes back to the look a structure opened in yet*. A user
/// who had coloured, hidden and labelled their way somewhere they did not
/// want to be could only open the file again.
///
/// **IT IS A RESET AND THEN THE DEFAULTS, in that order, and the reset is
/// the part a style sheet could not do.** A sheet's statements are
/// applied on top of what is there: `show the ligand as spheres` and
/// `hide chain I` would survive it, because the opening look speaks of
/// “the small molecules” and says nothing about chain I. So
/// `SceneState.apply` clears what the figure LOOKS like — and only that:
/// the names a script gave, the selection, the camera, the ground, the
/// map, the furniture and the coordinates are not a look — and the
/// caller then applies `Defaults.scriptLines`, exactly as it did at load.
///
/// **THE HORIZON IS WHAT FOLLOWS, not the whole script.** A default does
/// not overwrite a statement the author made, and at load “made” means
/// anywhere in the file. After a reset it can only mean AFTER the reset:
/// the `show the protein as surface` above it is one of the things being
/// taken back.
public enum OpeningLookStatement {
    public static let canonical = "use the opening look"

    public static func names(_ st: Statement) -> Bool {
        guard st.verb == .use, let raw = st.object?.text else { return false }
        let k = raw.lowercased().trimmingCharacters(in: .whitespaces)
        return k == "the opening look" || k == "opening look"
    }

    /// What a reset at `index` must not overwrite: the statements after
    /// it, as far as the next reset.
    public static func horizon(after index: Int,
                               in statements: [Statement]) -> [Statement] {
        guard index + 1 < statements.count else { return [] }
        let rest = statements[(index + 1)...]
        let end = rest.firstIndex(where: names) ?? rest.endIndex
        return Array(rest[..<end])
    }

    /// What the opening look at LOAD must not overwrite: the statements
    /// before the first reset. Without one, the whole script.
    public static func horizonAtLoad(in statements: [Statement])
        -> [Statement] {
        guard let first = statements.firstIndex(where: names) else {
            return statements
        }
        return Array(statements[..<first])
    }
}

public enum Defaults {

    /// The predicted-model default is deliberate: if you load an AlphaFold or
    /// Boltz model, the first thing you should see is which parts to believe.
    /// A uniform colour invites over-trust, the field's current systemic
    /// problem. Overridable, but the default should be the honest one.
    public static func appearance(chainCount: Int, isPredicted: Bool) -> Appearance {
        if isPredicted {
            return Appearance(style: .cartoon, colour: nil, ramp: Ramps.pLDDT)
        }
        if chainCount <= 1 {
            // "single chain | light grey cartoon" (STYLE.md §5).
            return Appearance(style: .cartoon, colour: Palette.grey(percent: 80))
        }
        return Appearance(style: .cartoon, colour: nil, ramp: Ramps.categorical)
    }

    /// The default statements a `load` should write into the script.
    ///
    /// **§5's defaults were implemented and never applied.** `Defaults
    /// .appearance` has mapped chain count and predicted-ness to an
    /// appearance since Phase 2, and nothing called it — so loading an
    /// AlphaFold model showed a uniform colour, which §5 calls out by name:
    /// *"A uniform colour invites over-trust, the field's current systemic
    /// problem."*
    ///
    /// They are emitted as SCRIPT LINES rather than applied behind the
    /// script's back. §1 is absolute that nothing changes without a line, and
    /// a default that bypassed it would be invisible state — the figure would
    /// differ from the script, which is the one thing this project cannot
    /// allow. Written as lines, a default is visible, overridable by a later
    /// line, and part of the record a reviewer gets.
    /// **THE OPENING LOOK, MINUS WHATEVER THE SCRIPT ALREADY SAYS.**
    ///
    /// A default that overwrites an explicit statement is §1 broken in the
    /// live direction: `show the protein as spheres` followed by a load of
    /// 1crn rendered a RIBBON, so the script said spheres and the figure was
    /// a cartoon, with nothing said about it.
    ///
    /// **FOUR CALLERS, which is why this is a function and not a check at
    /// one of them.** `gawp-cli`'s runner had a suppression of its own and
    /// was right; the app's load path had none; and the two scene builders
    /// behind the snapshot panel and the store screenshot applied the
    /// defaults ON TOP of the script they had just replayed. I fixed the
    /// load path alone first — built-but-not-wired, in a fix ten minutes
    /// old, found by grepping for the other callers instead of assuming
    /// there was one.
    ///
    /// Keyed on verb and subject, which is what a default collides with: a
    /// `show` of the protein suppresses the style default and leaves the
    /// colour default alone, so a script that states only a style still gets
    /// its rainbow.
    ///
    /// `stated` is whatever the caller can see. The CLI passes the WHOLE
    /// script, because a load comes first and the style after it; the app's
    /// load path passes the cards so far; a scene builder passes what it has
    /// replayed. Same rule, different horizons, one implementation.
    /// What to apply, and what was kept out — in one call, because the
    /// caller that announces the suppression needs both and calling twice
    /// made two chances to disagree.
    public struct OpeningLook: Sendable, Equatable {
        public let emit: [String]
        public let kept: [String]
        /// **DECORATIONS THE SUPPRESSED DEFAULT WAS CARRYING.**
        ///
        /// Keyed by `verb object`, the same key the suppression uses.
        ///
        /// Marc, 2026-11-29: *"all structures should be raytraced as
        /// default on load"*, and the sentence that asks for it is `with
        /// shadows` on the opening `show` line. Suppression is by verb and
        /// object, so an author who writes `show the protein as surface`
        /// replaces that whole line — and the tracing goes with it. The
        /// figure comes out flat and untraced, which is the opposite of the
        /// rule, and it is why a surface looked nothing like ChimeraX: the
        /// SAME surface with `with shadows` traces and has the depth in it.
        ///
        /// The author's own style is theirs. The decoration they never
        /// mentioned is still the default's to give, and `without shadows`
        /// takes it away again.
        public let graft: [String: [String]]
        public init(emit: [String], kept: [String],
                    graft: [String: [String]] = [:]) {
            self.emit = emit
            self.kept = kept
            self.graft = graft
        }
    }

    public static func scriptLines(chainCount: Int,
                                   isPredicted: Bool,
                                   subject: String = "the protein",
                                   hasSmallMolecules: Bool = false,
                                   hasMetals: Bool = false,
                                   hasWater: Bool = false,
                                   hasBasePairs: Bool = false,
                                   notOverwriting stated: [Statement])
        -> OpeningLook {
        let keys = Set(stated.compactMap { st -> String? in
            guard let o = st.object?.text else { return nil }
            return "\(st.verb.rawValue) \(o.lowercased())"
        })
        // **A COLOUR THE AUTHOR WROTE AS A MODIFIER IS STILL A COLOUR THEY
        // WROTE.**
        //
        // The key above is `verb + object`, so `colour the protein by
        // rainbow` is suppressed by an author's `colour` statement and NOT
        // by their `show the protein as cartoon in deep blue` — a different
        // verb. The default was emitted in front of it and immediately
        // overridden, so a figure exported from that script carried, in its
        // own provenance, a statement the author never wrote and which did
        // nothing. Found 2026-12-16 by reading the provenance back out of a
        // PNG and comparing it with the file on disk.
        //
        // The comment on the rainbow default already says what should
        // happen: it is *"replaced by any explicit `colour` the author
        // writes"*, and `in deep blue` is one. This is that sentence being
        // true of the modifier spelling as well as the statement spelling.
        //
        // `byProperty` counts for the same reason `inColour` does — `by
        // B-factor` on a `show` line is the author choosing the colouring.
        let colouredSubjects = Set(stated.compactMap { st -> String? in
            guard let o = st.object?.text else { return nil }
            guard st.modifiers.contains(where: {
                $0.kind == .inColour || $0.kind == .byProperty
            }) else { return nil }
            return o.lowercased()
        })
        // **HIDING THE WATER IS SUPPRESSED BY ANY SENTENCE ABOUT WATER,
        // WHATEVER ITS VERB.**
        //
        // The `verb + object` key above is right for the other defaults —
        // `colour the protein by rainbow` should survive a `show the
        // protein`. It is wrong for this one, and the audit caught it the
        // hour it was written: an author's `show the water as spheres` has
        // a different verb from `hide the water`, so the default was
        // emitted anyway and hid the thing they had just asked for.
        //
        // A default that contradicts a sentence in the same script is worse
        // than no default. So any statement whose object is the water
        // silences it — `show`, `colour`, `select`, `measure`, all of them
        // are the author having an opinion about the water.
        let waterIsSpokenFor = stated.contains { st in
            guard let o = st.object?.text.lowercased() else { return false }
            return o.contains("water") || o.contains("solvent")
        }
        var emit: [String] = []
        var kept: [String] = []
        var graft: [String: [String]] = [:]
        for line in scriptLines(chainCount: chainCount,
                                isPredicted: isPredicted,
                                subject: subject,
                                hasSmallMolecules: hasSmallMolecules,
                                hasMetals: hasMetals, hasWater: hasWater,
                                hasBasePairs: hasBasePairs) {
            guard let st = try? Canon.parse(line),
                  let o = st.object?.text,
                  keys.contains("\(st.verb.rawValue) \(o.lowercased())")
                    || (st.verb == .hide
                        && o.lowercased().contains("water")
                        && waterIsSpokenFor)
                    || (st.verb == .colour
                        && colouredSubjects.contains(o.lowercased()))
            else {
                emit.append(line)
                continue
            }
            kept.append(line)
            // What the author's line does not say, and the default did.
            let key = "\(st.verb.rawValue) \(o.lowercased())"
            let theirs = stated.filter {
                guard let t = $0.object?.text else { return false }
                return "\($0.verb.rawValue) \(t.lowercased())" == key
            }
            for modifier in st.modifiers where modifier.kind == .withDecoration {
                let name = modifier.canonical
                let bare = name.hasPrefix("with ")
                    ? String(name.dropFirst(5)) : name
                // Said either way by the author, in any of their lines for
                // this subject: theirs stands, including `without shadows`.
                let spoken = theirs.contains { st2 in
                    st2.modifiers.contains { $0.canonical.contains(bare) }
                }
                if !spoken { graft[key, default: []].append(name) }
            }
        }
        return OpeningLook(emit: emit, kept: kept, graft: graft)
    }

    public static func scriptLines(chainCount: Int,
                                   isPredicted: Bool,
                                   subject: String = "the protein",
                                   hasSmallMolecules: Bool = false,
                                   hasMetals: Bool = false,
                                   hasWater: Bool = false,
                                   hasBasePairs: Bool = false)
        -> [String] {
        // THE POLYMER THE STRUCTURE ACTUALLY CONTAINS.
        //
        // These lines named "the protein" unconditionally, so the
        // Drew–Dickerson dodecamer — a pure B-DNA duplex — opened with
        // `colour the protein by chain`, which selects nothing. The default
        // did nothing at all and said it had.
        //
        // A gap my own nucleic-acid work created in my own defaults work, one
        // commit apart, and visible only by running every fixture through the
        // same path.
        let look = appearance(chainCount: chainCount, isPredicted: isPredicted)
        // **EVERY STRUCTURE OPENS TRACED.** Marc, 2026-11-29: *"all
        // structures should be raytraced as default on load"*.
        //
        // `with shadows` is the sentence that asks for it — `TracedFigure`
        // reads exactly this decoration — so the default is a LINE IN THE
        // SCRIPT rather than a setting of the renderer's. That matters for
        // three reasons, and they are the whole of why it is done this way:
        // the look replays on another machine from the same file; the
        // viewport and the exported figure cannot disagree about it; and a
        // reader who does not want it deletes a line they can see.
        //
        // Tracing happens on the SETTLED frame only. Dragging stays raster,
        // because §2 budgets 8.3 ms for an interactive frame and a traced
        // sample does not fit in it — so this costs nothing until the camera
        // stops, and then refines in place.
        //
        // **A GPU THAT CANNOT TRACE SAYS SO** rather than quietly drawing
        // the figure without them: see `shadowsUnavailable` in the app. The
        // line is emitted on every machine, because a default that depended
        // on the hardware would make one file open as two different scripts.
        var lines = ["show \(subject) as \(look.style.rawValue) with shadows"]
        if isPredicted {
            lines.append("colour \(subject) by pLDDT")
        } else if chainCount > 1 {
            lines.append("colour \(subject) by chain")
        } else if look.colour != nil {
            // RAINBOW N→C, by Marc's decision of 2026-11-20.
            //
            // This was `in light grey`, per STYLE.md §5 as originally written.
            // It is why 1UBQ and 1ATP came out monochrome in the G4 figure
            // comparison, and he ruled against it: a single chain now gets a
            // position-in-chain ramp like every other viewer gives you.
            //
            // THE DESIGN PRINCIPLE SURVIVES. Grey was justified as "never
            // silently pick" applied to colour, and nothing here picks
            // silently: this line is EMITTED INTO THE SCRIPT and printed as
            // `default   colour the protein by rainbow`, so it is declared,
            // regenerable, and replaced by any explicit `colour` the author
            // writes. Only the value changed.
            //
            // The grey that used to be here had its own hazard, now guarded
            // elsewhere: `Palette.all` is twelve chromatic hues with no greys,
            // so a reverse lookup matched the spec's grey to a LIGHT GREEN and
            // emitted that for every monomer. `GreyColourTests` covers that
            // for explicit `colour … in light grey` statements, which is where
            // it can still happen.
            lines.append("colour \(subject) by rainbow")
        }
        // **THE SMALL MOLECULES OPEN AS STICKS.** Marc, 2026-11-29: *"All
        // small molecules, ligands, co-factors and crystallization
        // components should load as sticks by default unless instructed
        // otherwise."*
        //
        // It was spheres, and spheres is the wrong default for the thing a
        // reader is usually looking AT: full van der Waals hides the bonds,
        // so ATP in a kinase site opened as a grey blob with no geometry in
        // it. `Defaults.ligandAppearance` has said `.sticks` since Phase 2
        // and nothing but a test ever called it.
        //
        // **A LINE, not a renderer setting** — the same argument as the
        // shadows above. The hetero style used to be state with no sentence
        // behind it, which is the one thing §1 forbids: it could not be
        // seen in the margin, could not be replayed, and could not be
        // changed by editing the script. "Unless instructed otherwise" is
        // then free: `notOverwriting` already drops any default whose verb
        // and object the author has written themselves.
        //
        // Emitted only when the file HAS any, because a default that
        // resolves to nothing is not a default, it is noise. The water is
        // not in the set: a hundred ordered waters as sticks is a white
        // hedge where the figure was, and the renderer's own PyMOL-sized
        // solvent handling stays in charge of them.
        if hasSmallMolecules {
            lines.append("show the small molecules as sticks")
        }
        // **AFTER the sticks line, because it has to win.** Sticks are
        // bonds and a monatomic ion has none, so the ions in the line
        // above draw as empty space — KcsA's three potassiums, the whole
        // point of 1BL8, were invisible with their labels correctly
        // placed on nothing. See `LoadDefaults.hasMetals`.
        if hasMetals {
            lines.append("show the metals as spheres")
        }
        // **AND THE ORDERED WATER IS HIDDEN, as a line like every other.**
        //
        // Marc, 2026-12-23: the bundled DNA duplex came up with its 80
        // waters scattered over the base pairs. The comment above says the
        // water is left to "the renderer's own PyMOL-sized solvent
        // handling" — which draws it, and on a 24-base duplex that is more
        // spheres than bases.
        //
        // LAST, so an author's own `show the water` wins: `notOverwriting`
        // drops any default whose verb and object the author has written,
        // and both of this repository's own DNA scripts already say `hide
        // water` on line two, which is the evidence that this is the
        // default they should never have had to write.
        if hasWater {
            lines.append("hide the water")
        }
        // **AND A DUPLEX OPENS WITH ITS BASE PAIRS DRAWN.**
        //
        // Marc, 2026-12-23: *"let's add the base-pairing hydrogen bond
        // interactions by default to DNA structures ... do this when
        // loading all DNA-containing structures"*.
        //
        // 1BNA's interaction panel said "no ligand" and drew nothing,
        // because every interaction GAWP computes is keyed on a ligand and
        // a bare duplex has none. The base pairs are not a side note on
        // this structure, they ARE it: 45 hydrogen bonds between the two
        // strands of the Dickerson dodecamer, the Watson-Crick pattern
        // exactly — N1 to N3 with N2 to O2 and N4 to O6 across every G·C.
        //
        // **SCOPED TO THE NUCLEIC ACID, not the whole structure.** A bare
        // duplex would read the same either way; a protein-DNA complex
        // would not, and `show the hydrogen bonds` unqualified would bury
        // the base pairs under every main-chain bond in the protein.
        //
        // A line like every other, so it appears in the margin, replays,
        // and is dropped by `notOverwriting` the moment an author writes
        // their own measurement.
        if hasBasePairs {
            lines.append("show the hydrogen bonds in the nucleic acid")
        }
        return lines
    }

    // **`ligandAppearance` WAS HERE, AND NOTHING EVER CALLED IT.**
    //
    // It returned `.sticks` with `.carbons(themeCarbon.hex)` — §4's rule
    // that "carbon takes the object's theme colour, so a ligand reads as
    // belonging to its structure" — and the only caller in the repository
    // was `StyleTests.ligandDefault`. A test standing at one end of a wire
    // that ends in nothing, which is the defect this project finds more
    // often than any other. The visible consequence was Marc's, on
    // 2026-12-02: *"stick colors should default to showing element colors
    // (C=current, N=blue, O=red)"* — every stick figure in the app came out
    // one flat colour.
    //
    // The rule lives in `SceneRenderer` now, after the `with <colour>
    // carbons` loop, where every selection drawn in a bond style reaches it
    // rather than only a ligand an `Appearance` was built for. See
    // `STYLE.md` §13, 2026-12-02.
}
