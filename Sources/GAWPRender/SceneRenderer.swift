// ONE place that turns a scene into GPU state.
//
// This logic existed three times: in the app's `Engine.apply`, in the CLI's
// `render` command, and in nothing at all for `gawp-cli run`, which validated
// scripts and produced no figure. Three copies is how
// `show the ligand as surface in orange` came out orange in the app and GREY
// from the CLI — the same script, two front ends, two figures, and the CLI is
// the one that writes the file that goes into a paper.
//
// A viewer whose claim is that the figure matches the script cannot have two
// opinions about what a script means.

import Foundation
import GAWPData
import GAWPGrammar
import GAWPStyle
import Metal
import simd

/// GPU state derived from a scene: what to draw and how.
public struct SceneGPUState {
    public var geometry: GPUGeometry
    public var bonds: BondGeometry?
    public var ribbon: RibbonMesh?
    /// The ribbon's geometry, kept beside its uploaded mesh.
    ///
    /// The VECTOR exporter needs the samples, not the GPU buffers — a PDF
    /// cartoon is paths, and `RibbonMesh` has already thrown the positions
    /// away into a `MTLBuffer` by the time anyone asks. Kept here rather than
    /// rebuilt, because a second build could disagree with the one on screen.
    public var ribbonGeometry: RibbonGeometry?
    /// Residue index → colour, for the same reason.
    public var ribbonResidueColours: [UInt8] = []
    /// The polymer style the ribbon was built with.
    ///
    /// **The PDF exporter was drawing every polymer as a cartoon.** It called
    /// `VectorExport.facets` without a `style:` argument, taking the default,
    /// so `show the protein as trace` rasterised as a 0.15 Å thread and
    /// printed as a full cartoon ribbon — measured as the same 3,364 facets
    /// for both. That is precisely the disagreement the exporter's own
    /// comment says is worse than not rasterising at all: *"a figure whose
    /// vector and raster forms disagree is worse than one that only
    /// rasterises."*
    public var ribbonStyle: Style = .cartoon
    /// The cartoon options the ribbon was built with.
    ///
    /// **Here for exactly the reason `ribbonStyle` is here**, one field
    /// later: the PDF exporter takes a default when it is not told, and a
    /// default that disagrees with the screen is the §1 failure in the format
    /// a journal receives. `with base blocks` rendering as blocks and
    /// printing as filled rings would be that bug again, so the options
    /// travel with the geometry rather than being re-derived.
    public var ribbonOptions = RibbonOptions()
    /// Centre and radius of what is actually visible, for framing.
    public var centre: SIMD3<Float> = .zero
    public var radius: Float = 1
    /// The visible atoms' positions, kept so the camera can ORIENT and not
    /// only centre.
    ///
    /// `Camera.orient` existed, was tested, and was called from exactly one
    /// place: the one-shot `render` command. Every figure built through a
    /// SCRIPT — which is the path the spec is about, the path CI exercises
    /// and the path a reader regenerates from — framed without ever rotating,
    /// so the view was whichever way the coordinates happened to be
    /// deposited. For 1BNA that is straight down the helix axis.
    public var visiblePoints: [SIMD4<Float>] = []

    /// **WHAT THE CAMERA MUST COVER, which is not always the atoms.**
    ///
    /// `visiblePoints` is atoms, and every camera read it — including
    /// `orient`, which chooses the view DIRECTION. A cell box is drawn
    /// furniture: it has to be inside the frame, and it must not turn the
    /// molecule, because a cell is axis-aligned and orienting on it would
    /// spin the structure to suit the crystal rather than the reader.
    ///
    /// So the two questions are separated. `orient` keeps reading
    /// `visiblePoints`; anything choosing an EXTENT reads this. They are
    /// the same array whenever nothing but atoms is drawn, which is most
    /// of the time.
    ///
    /// Added on 2026-12-13, after the cell box came out correct and ran
    /// off all four edges of the real window — photographed before it was
    /// believed.
    public var framingPoints: [SIMD4<Float>] = []
    /// Styles the scene asked for that this build cannot draw. Reported, never
    /// substituted — R2's "a missing feature must be LOUD".
    public var undrawable: [String] = []
    /// The signed distance field, when surfaces are drawn by RAYMARCH rather
    /// than meshed. §3: "'Regenerates during drag' is only achievable by never
    /// building a display mesh."
    /// **THE ATOMS A SURFACE WAS BUILT OVER**, for picking one.
    ///
    /// A surface figure hides the atoms it is made of — the surface replaces
    /// the impostors — so the visibility mask says they are not drawn, and a
    /// click on a surface restricted to "what is visible" would find
    /// nothing. These are the atoms the surface IS, which is what a click on
    /// it means. See `RayPick` and `handleViewportClick`.
    public var surfacedAtoms: [Int] = []
    public var surfaceField: SparseSDF?
    /// The palette index the surface is drawn in.
    public var surfacePaletteIndex: UInt8 = 0
    /// The surface's triangle mesh, kept beside its uploaded form.
    ///
    /// Task 4.2 runs marching cubes **on export only**, and the architecture
    /// already did that: the interactive path raymarches (4.1) and the export
    /// path meshes (4.2), both through `SurfaceBuilder.field` so they cannot
    /// disagree about what the surface IS. What was missing is that the mesh
    /// was uploaded to the GPU and **the triangles were thrown away** — so a
    /// vector figure had nothing to emit and fell back to raster.
    public var surfaceMesh: InterleavedMesh?
    /// **Whether the surface's triangles are in `ribbon`.**
    ///
    /// True when the surface was MESHED and either became `ribbon` or was
    /// appended to the polymer style's mesh — which is every surface the app
    /// draws since 1a29705. It is what makes a surface traceable: tier C
    /// takes `ribbon`'s vertex and index buffers as its triangles, so a
    /// surface in that buffer is traced as the surface on screen, and one
    /// that is not (a raymarched field, or a mesh whose polymer style never
    /// built) would be traced as the atoms underneath it. Set where the
    /// triangles actually go in, not inferred from the request.
    public var surfaceInRibbon = false
    /// `show atoms with mesh width 0.5`, carried to whoever draws: the
    /// weight is in points and only the drawer knows what a point is in
    /// its pixels (`linePixels(dpi:)`).
    public var meshWidthPoints: Float?
    /// What `ImpostorRenderer.lineWidthPixels` should be for a frame at
    /// `dpi`. One pixel when no weight was asked for, at any resolution:
    /// the figure as it was.
    public func linePixels(dpi: Float) -> Float {
        meshWidthPoints.map { MeshStroke.pixels(points: $0, dpi: dpi) } ?? 1
    }

    /// **A SURFACE TO DRAW TRANSPARENTLY, and the alpha to draw it at.**
    ///
    /// Set when a surface over a polymer style was asked for at less than
    /// full opacity. It is NOT in `ribbon`: that mesh is the opaque pass,
    /// and a surface appended there comes out solid.
    public var transparentSurface: RibbonMesh?

    /// Atoms the impostor pass draws, as opposed to `visiblePoints`,
    /// which is what the camera frames and what a click can land on.
    public var drawnAtoms = 0

    /// **WHICH ATOMS THE SCRIPT HAS HIDDEN — 2026-12-25.**
    ///
    /// Marc: *"The eye icon in the legend should function as a toggle,
    /// click once to hide, click a second time to show."* A toggle has to
    /// know which way it is pointing, and the only honest source for that
    /// is the mask the renderer actually drew with. An overlay keeping
    /// its own set of "rows I hid" would drift the moment a script, an
    /// undo or another row changed visibility -- the eye would then
    /// offer `show` for something already on screen.
    ///
    /// The HIDDEN atoms rather than the visible ones: hiding is the
    /// exception a user has to ask for, so this is empty for most
    /// figures and the common case costs nothing.
    public var hiddenAtoms: Set<Int> = []

    /// 1 is opaque. Meaningful only with `transparentSurface`.
    public var surfaceAlpha: Float = 1
    /// A map contour, kept SEPARATE from `ribbon` so a density figure can
    /// show the model and the density together — which is the only kind of
    /// density figure anybody makes.
    public var mapMesh: InterleavedMesh?
    /// What the contour resolved to, for the provenance line.
    public var mapContour: String?
    /// A density slice, drawn as its own layer like the contour.
    public var sliceMesh: InterleavedMesh?
    /// A surface to composite OVER a polymer style rather than instead of it.
    /// Task 2.13: "50% surface over cartoon correct, not approximate".
    public var surfaceOverModel: InterleavedMesh?
    /// The legend §4 rule ② requires, when the scene colours by a property.
    ///
    /// *"A property-coloured figure without a scale is uninterpretable."*
    /// `Legend` has existed since Phase 2 and nothing ever drew one, so every
    /// property-coloured figure this project produced went out with no scale
    /// — the exact PyMOL behaviour §4 cites as the thing to fix.
    public var legend: Legend?

    /// **THE RAMP THE FIGURE'S 64 SCALE SLOTS MUST HOLD**, or nil
    /// when nothing in the figure is coloured continuously.
    ///
    /// The colour indices and the palette they index are computed in
    /// different places — the scheme in `GAWPStyle`, the texture in
    /// `PaletteTexture` — and before this they agreed only because
    /// the table was the same every time. It is not any more, so the
    /// ramp travels WITH the colours rather than being looked up
    /// again by whoever draws them. Two lookups is how a figure and
    /// its key come to disagree.
    public var scale: Ramp?

    /// Biological assembly transforms, when the structure declares more than
    /// the identity.
    ///
    /// `GRAMMAR.md` §14: "Default view on load is biological assembly 1."
    /// `AssemblyExpander.instances` has been able to produce them since
    /// Phase 1 and **nothing called it**, so every structure opened as its
    /// asymmetric unit. For the committed fixtures — all monomers with
    /// identity-only assemblies — those are the same thing, which is exactly
    /// why it went unnoticed.
    public var instances: InstanceTransforms?
    /// How many copies the assembly asks for, including the identity.
    public var instanceCount: Int { instances?.count ?? 1 }
}

public enum SceneRenderer {

    /// The object of the opening `show the metals as spheres`
    /// (`LoadDefaults`), whose ions are drawn as the sticks' balls.
    static let openingMetalsKey = "the metals"

    /// **THE STYLES THAT DRAW BONDS**, named once because two places read
    /// them: the element-colouring pass, and the rule that keeps a residue
    /// drawn in one of them out of the cartoon.
    static let bondStyleNames: Set<String> = [Style.sticks.rawValue,
                                              Style.ballAndStick.rawValue,
                                              Style.lines.rawValue]

    /// **WHICH RESIDUES A SCENE DRAWS IN A BOND STYLE.**
    ///
    /// Pulled out of the build so the rule can be tested: the build itself
    /// needs a Metal device and a window, and the question "does `show
    /// residue 4 as sticks` take residue 4 out of the cartoon" does not.
    ///
    /// **EVERY ATOM OF THE RESIDUE, NOT ANY OF THEM — and the difference
    /// is the commonest figure in structural biology.**
    ///
    /// The first version took a residue out of the cartoon as soon as ANY
    /// of its atoms was in a bond style. `show the protein as cartoon`
    /// with `show the sidechains as sticks` is a figure every viewer makes
    /// and the sidechains of 1CRN touch 42 of its 46 residues, so that
    /// rule would have deleted almost the whole ribbon from under them —
    /// a far worse defect than the one it was written to fix, and caught
    /// by resolving the selection rather than by reasoning about it.
    ///
    /// Marc's rule is about a residue drawn TWICE OVER: `show residue 4 as
    /// sticks` claims all twenty-two atoms of that guanine, so the cartoon
    /// has nothing left to draw there that the sticks are not already
    /// drawing. A sidechain claims the sidechain; the backbone the ribbon
    /// traces is still the ribbon's, and the two do not overlap.
    static func bondStyledResidues(
        styles: [String: String], structure: Structure,
        resolving: (String) -> Selection?) -> Set<Int> {
        var claimed: [Int: Int] = [:]
        for (key, name) in styles where bondStyleNames.contains(name) {
            guard let sel = resolving(key) else { continue }
            for i in sel.atomIndices {
                let r = Int(structure.atoms.residueIndex[i])
                if r >= 0 { claimed[r, default: 0] += 1 }
            }
        }
        var out: Set<Int> = []
        for (r, n) in claimed where r < structure.residues.count {
            // The residue's own atom count. Two bond styles overlapping on
            // one residue could count an atom twice, so this is `>=` and
            // not `==`; either way it takes every atom to qualify.
            if n >= structure.residues[r].atoms.count { out.insert(r) }
        }
        return out
    }

    /// **WHETHER A STYLE'S SELECTION IS A STATEMENT ABOUT WATER.**
    ///
    /// Waters draw at the non-bonded radius unless a style names them,
    /// because `show water as spheres` is a thing people mean and the
    /// bigger radius is the whole point of saying it.
    ///
    /// Clicking a water writes `show residue 305 of chain A as sticks`,
    /// which is also a style, and also touches a water — so the exemption
    /// fired and the clicked water jumped to its full van der Waals
    /// radius: six times the area, from a click that was asking about it
    /// rather than restyling it. Marc reported it three times; the first
    /// repair stopped one click resizing EVERY water and left the clicked
    /// one resizing, which is what he kept seeing.
    ///
    /// A residue phrase names one molecule and says nothing about how
    /// water should be drawn. A class noun does. That is the whole rule,
    /// and it is here rather than inline so it can be exercised without a
    /// GPU.
    public static func styleExemptsWater(key: String) -> Bool {
        let text = key.trimmingCharacters(in: .whitespaces).lowercased()
        // `residue 305 of chain A`, `residues 10 to 20`, and the plural
        // and possessive forms the grammar writes.
        if text.hasPrefix("residue ") || text.hasPrefix("residues ") {
            return false
        }
        return true
    }


    /// Builds GPU state for `scene` over `structure`.
    ///
    /// `notify` receives one human-readable line per decision, which is what
    /// the CLI prints and the app ignores. Giving both the same narration
    /// means a disagreement between them shows up as different text rather
    /// than as a different picture noticed months later.
    /// How surfaces reach the screen.
    ///
    /// §3 splits this across two tasks and they are genuinely different
    /// pipelines: 4.1 raymarches an SDF so a drag stays interactive, 4.2
    /// meshes it **only on export**, because a PDF cannot hold a raymarch.
    /// The field is the same either way; only the route differs.
    public enum SurfaceMode: Sendable {
        /// Interactive. Contour and carve become shader uniforms.
        case raymarch
        /// Export. Triangles for a vector figure.
        case mesh
    }

    /// A palette slot for a parsed colour.
    ///
    /// A named hue keeps its exact slot; anything else — a grey, `white`,
    /// a hex — takes the nearest, because the GPU samples a fixed 1-D palette
    /// texture and an arbitrary colour has no slot of its own. The nearest is
    /// honest for greys, which the palette carries at five steps, and
    /// approximate for an arbitrary hex, which is worth knowing.
    static func paletteIndex(for colour: Colour, named name: String) -> UInt8 {
        if let idx = Palette.all.firstIndex(where: { $0.name == name }) {
            return UInt8(min(idx + 1, 255))
        }
        // A GREY GOES TO A GREY SLOT. Falling through to the nearest hue
        // sent `light grey` to green, because a desaturated colour has no
        // near hue — the figure came out green while the script said grey.
        if colour.C < 0.02,
           let slot = PaletteTexture.greySlot(
               percent: (colour.L * 100).rounded()) {
            return slot
        }
        return ColourScheme.nearestPaletteIndex(colour)
    }

    public static func build(scene: SceneState,
                             structure: Structure,
                             device: MTLDevice,
                             surfaces: SurfaceMode = .raymarch,
                             /// Measures what the surface mesh owes as a
                             /// closed surface. Off by default: the live
                             /// viewport rebuilds a surface on every
                             /// contour drag, inside §9's frame budget.
                             measureSurfaces: Bool = false,
                             selfName: String? = nil,
                             /// The other structures the script loaded.
                             ///
                             /// Without them `residues of the mutant` put
                             /// sticks on BOTH structures: `structureScope`
                             /// has always returned an empty selection for
                             /// another member's name, and `peers` was nil,
                             /// so it could not tell a peer from an unknown
                             /// word and fell through to the entity lookup.
                             /// A volume the script loaded with
                             /// `load x.ccp4 as the map`.
                             ///
                             /// Without it, `show the map as mesh` could only
                             /// say that v1 drew no isosurface. The field a
                             /// map makes is a `SparseSDF` like any other, so
                             /// it goes down the same raymarch path the atom
                             /// surface uses.
                             map: VolumeMap? = nil,
                             /// σ level for a map contour. §2.2 decision 3:
                             /// crystallographers think in σ, so that is the
                             /// unit, and the absolute value is reported.
                             mapSigma: Float = 1.5,
                             peers: StructureSet? = nil,
                             /// Draw only these atoms, whatever the scene
                             /// otherwise shows.
                             ///
                             /// A transparent selection is rendered as its
                             /// OWN layer and blended over the rest, which
                             /// needs the rest drawn without it and it drawn
                             /// without the rest. Ribbons write no atom IDs,
                             /// so masking the finished frame by ID cannot
                             /// separate a transparent CARTOON from what is
                             /// behind it — the layers have to be built.
                             restrictTo: Selection? = nil,
                             /// Draw everything EXCEPT these atoms.
                             excluding: Selection? = nil,
                             notify: (String) -> Void = { _ in })
        throws -> SceneGPUState {
        // WHICH MEMBER THIS IS.
        //
        // §12.2 colours structures by name — `colour wild type in light
        // grey`, `colour the mutant in light pink` — and the engine has
        // carried `selfName` since Phase 1 for exactly that: naming THIS
        // structure selects all of it, naming another selects none of it, so
        // one shared scene renders correctly for each member in turn.
        //
        // Without it both statements resolved to nothing and both structures
        // took the default grey, which is the §12.2 figure with its entire
        // point removed: the comparison is the colours.
        var engine = SelectionEngine(structure: structure)
        // **EVERY RESOLUTION HERE HONOURS THE SCRIPT'S OWN RECORD.**
        //
        // §6: replay uses the frozen binding. The record answers only where
        // the ordinary resolution REFUSES (Marc's decision of 2026-11-28),
        // so a figure that draws today draws identically tomorrow — but a
        // published figure whose term the resolver no longer agrees with now
        // draws as published instead of silently losing its statement.
        //
        // One closure, used by every site below, because a resolution path
        // that honours the record in three places out of five is the defect
        // this project keeps repairing.
        let resolving: (ObjectPhrase, String?) -> Selection? = { object, phrase in
            let record = phrase.flatMap { scene.frozen[$0.lowercased()] }
            return try? engine.resolve(object, honouringRecord: record)
        }
        if let selfName { engine.selfName = selfName }
        engine.peers = peers
        let total = structure.atomCount

        // **WHAT IS SELECTED, AS RESIDUES.**
        //
        // Resolved here, through the same `SelectionEngine` every other
        // statement goes through, so the highlight and the figure can never
        // disagree about what the selection meant. Resolved ONCE rather than
        // inside the ribbon builder's per-residue closure, which runs for
        // every sample.
        //
        // A selection that will not resolve selects nothing, and nothing is
        // highlighted. That is the same answer `applySelection` gives, and
        // the alternative — highlighting everything when the phrase is
        // unreadable — is the failure mode `GPUGeometry` already warns about
        // for the atom halo: "no halo rather than every halo".
        var selectedResidues = Set<Int>()
        /// **THE SAME SELECTION AS ATOMS, for the screen-space outline.**
        ///
        /// `MarkingPass` paints from the geometry's own selection bitmask
        /// and `ImpostorRenderer.render` applies it to an exported frame
        /// under a comment that says "the CLI and the app both come through
        /// here, so they cannot differ". They did: the APP writes the
        /// bitmask in `applySelection`, and nothing wrote it here, so a
        /// script run through `gawp-cli` produced a figure with no outline
        /// at all — measured on 1ATP, 0 pink pixels in 1,687,500, with
        /// `select residue 170 of chain E` in the script.
        ///
        /// Found on 2026-12-02 while measuring Marc's *"pink selection
        /// halos not consistently showing on waters"*: the measurement
        /// instrument turned out to be the thing that was broken.
        var selectedAtoms: [Int] = []
        if let key = scene.selected {
            let text = scene.names[key] ?? key
            if let object = try? Canon.parse("show \(text)").object,
               let sel = resolving(object, text) {
                for i in 0..<total where sel.contains(i) {
                    selectedAtoms.append(i)
                    let r = Int(structure.atoms.residueIndex[i])
                    if r >= 0 { selectedResidues.insert(r) }
                }
            }
        }

        /// Why a selection could not be resolved, for the caller to report.
        ///
        /// `atoms(of:)` returned nil for both "this selects nothing" and
        /// "this threw", and every caller skipped silently on nil. A
        /// statement whose selection could not be RESOLVED printed no line at
        /// all — so `colour residues of the mutant that moved more than 0.2 Å
        /// from wild type in deep red` vanished without a word.
        func failure(of objectText: String) -> String? {
            let text = scene.names[objectText] ?? objectText
            // THE RANKING PROPERTY THE STATEMENT NAMED.
            //
            // `the top 5 residues by B-factor` refused as a vague term while
            // the property sat in the same statement. `rankingProperty` has
            // existed as long as `ranked(…)` has, and `gawp-cli select` sets
            // it — so the subcommand answered and a script did not, for the
            // eighth time today.
            engine.rankingProperty = scene.rankingBy[objectText]
                ?? scene.rankingBy[text]
            guard let st = try? Canon.parse("show \(text)"),
                  let object = st.object else {
                return "'\(text)' does not parse as a selection"
            }
            // **THE RECORD SILENCES THE REFUSAL TOO**, and must: this is
            // the function that produces the "why did nothing happen"
            // message, so a frozen term the record CAN answer would
            // otherwise draw correctly above and still be complained about
            // underneath. A figure that is right beside a refusal saying it
            // is wrong is worse than either.
            do {
                _ = try engine.resolve(
                    object, honouringRecord: scene.frozen[text.lowercased()])
                return nil
            } catch { return "\(error)" }
        }

        func atoms(of objectText: String) -> Selection? {
            // A NAME BOUND BY `call that …` RESOLVES TO ITS PHRASE.
            //
            // Looked up first, so a user's name wins over an entity phrase
            // that happens to collide — `call that the protein` should mean
            // what they said it means, which is the point of naming.
            let text = scene.names[objectText] ?? objectText
            // THE RANKING PROPERTY THE STATEMENT NAMED.
            //
            // `the top 5 residues by B-factor` refused as a vague term while
            // the property sat in the same statement. `rankingProperty` has
            // existed as long as `ranked(…)` has, and `gawp-cli select` sets
            // it — so the subcommand answered and a script did not, for the
            // eighth time today.
            engine.rankingProperty = scene.rankingBy[objectText]
                ?? scene.rankingBy[text]
            guard let st = try? Canon.parse("show \(text)"),
                  let object = st.object,
                  let sel = resolving(object, text) else { return nil }
            return sel
        }

        // Everything visible unless the script hid it. Starting from "all
        // visible" rather than "all hidden" matches the grammar: `hide` is a
        // verb a user must say, and a viewer that showed nothing until told
        // would make `load` useless on its own.
        var visible = [Bool](repeating: true, count: total)
        // A `hide` THAT FAILED IS THE WORST ONE TO DROP IN SILENCE.
        //
        // `hide the catalytic triad`, `hide the pocket` and `hide chain Z`
        // all said nothing and hid nothing. A failed `colour` is at least
        // visible — the thing is the wrong colour. A failed `hide` leaves
        // the figure showing exactly what the user asked to remove, and
        // there is nothing in the image to notice.
        //
        // INTERFACE.md §0 lists that silence as PyMOL tell 7, and `hide` is
        // where it costs most: a reviewer sees waters in a binding-site
        // figure the author believed were gone.
        // **DRIVEN BY THE SCRIPT'S OWN ORDER, so a later `show` undoes an
        // earlier `hide`.**
        //
        // This iterated `scene.hidden`, a SET OF SELECTION TEXTS, and `show`
        // removed only its own key — so two spellings of overlapping atoms
        // never met. Measured on 1UBQ as the white fraction of the figure:
        //
        //     hide water       then show water as spheres     0.58  drawn
        //     hide the protein then show the protein cartoon  0.76  drawn
        //     hide atoms       then show the protein cartoon  1.00  NOTHING
        //
        // The first two worked only because the keys happened to match. The
        // third is `hide everything; show cartoon, polymer` — the commonest
        // idiom in PyMOL and the opening of GRAMMAR.md §12.1's migration
        // example, which is why `PymolReader` DROPS `hide everything` and
        // leaves waters in a figure whose script said to remove them.
        //
        // `scene.script` is the ordered record and is already the authority
        // elsewhere in this function — `polymerStyle` is chosen by walking it
        // in reverse for the last polymer `show`. Using it here makes hide
        // and show last-one-wins PER ATOM, which is what both PyMOL and the
        // reading of §5 give.
        //
        // My first two attempts used `assertionOrder`, which records a
        // subject's FIRST mention — and `load` applies a default
        // presentation that mentions `the protein` before any user
        // statement, so a later `show the protein` kept the earlier number
        // and lost to the hide. Both attempts compiled, ran, and restored
        // nothing.
        var hidReported = Set<String>()
        // **`hide the selection` HID NOTHING IN A SCRIPT — 2026-12-30.**
        // `apply` puts a referent back before it stores a colour or a
        // style, so `colour it in black` after `select the ligand`
        // coloured the ligand. A hide is not stored: it is replayed from
        // the script here, word for word, and the words were `it` and
        // `the selection` with nothing to say what they meant — "nothing
        // is selected", one line under the `select`. The referents are
        // walked alongside, by the same two functions `apply` uses.
        var selectedThen: String?
        var antecedentThen: String?
        for line in scene.script {
            // Bindings are indented under their statement; only statements
            // move visibility.
            guard !line.hasPrefix(" "),
                  let st = try? Canon.parse(line) else { continue }
            let raw = st.object?.text ?? "the scene"
            let resolved = SceneState.resolvingReferent(
                raw, selected: selectedThen, antecedent: antecedentThen,
                selecting: st.verb == .select)
            defer {
                SceneState.bindReferents(after: st, key: resolved,
                                         selected: &selectedThen,
                                         antecedent: &antecedentThen)
            }
            // `use the opening look` takes every hide back. The referents
            // above are not a look and carry on.
            if OpeningLookStatement.names(st) {
                visible = [Bool](repeating: true, count: total)
                continue
            }
            guard st.verb == .hide || st.verb == .show,
                  st.object != nil else { continue }
            let key = resolved
            // **WHAT IS ON SHOW, AT THIS STATEMENT.** `hide the visible
            // atoms` asks about the figure BEFORE it. Only when the
            // phrase asks: the mask is every atom, per statement.
            if SelectionEngine.mentionsVisibility(scene.names[key] ?? key) {
                engine.onShow = Selection(
                    universe: total,
                    atoms: (0..<total).lazy.filter { visible[$0] })
            }
            if st.verb == .show {
                // `show atoms with outlines` is about the figure; see
                // `SceneState.isFigureStatement`. It un-hid the waters.
                if SceneState.isFigureStatement(st) { continue }
                guard let sel = atoms(of: key) else { continue }
                for i in 0..<total where sel.contains(i) { visible[i] = true }
                continue
            }
            // **A HIDE THAT NAMES A STYLE TAKES THE STYLE OFF, NOT THE
            // ATOMS.** `hide the surface` reached here and hid 660 of 660
            // atoms — the whole of ubiquitin — because `the surface`
            // resolved like any other object, which is the failure the old
            // `hide atoms as surface` rewrite had and the reason that
            // rewrite was removed.
            //
            // **THERE ARE TWO IMPLEMENTATIONS OF HIDE**, and that is why
            // fixing the scene was not enough: `SceneState.apply` keeps a
            // model, and this loop re-walks `scene.script` and re-derives
            // visibility from the text. Dropping the style in the scene
            // stopped the surface being DRAWN and this loop still hid every
            // atom, so the figure came out empty while the scene dictionary
            // looked perfect. Measured by rendering it — a scene is not a
            // figure, and my first test for this asserted the dictionary.
            if SceneState.namesAStyle(key) != nil { continue }
            // `hide the sticks of ATP` takes a style off; it hides no atom.
            if SceneState.styleOfSelection(key) != nil { continue }
            // The scale bar and the legend are switched by the scene and
            // drawn by the exporter; there are no atoms here to hide, and
            // "HID NOTHING" under a bar that has just gone is a wrong line.
            if Furniture.names(key) { continue }
            guard let sel = atoms(of: key) else {
                if hidReported.insert(key).inserted {
                    notify("hide      \(key) HID NOTHING: "
                           + (failure(of: key) ?? "selects nothing"))
                }
                continue
            }
            // ONE LINE, WITH THE COUNT IN IT.
            //
            // My first version added a second line saying "matched 0 atoms",
            // which then sat beside the existing bare `hide water` — two
            // lines that half-contradict each other about one statement.
            //
            // A resolvable selection matching nothing is not an error:
            // `hide water` belongs in a script run over many structures and
            // some of them have no waters. The count says what happened and
            // the user can judge it.
            let n = (0..<total).filter(sel.contains).count
            for i in 0..<total where sel.contains(i) { visible[i] = false }
            if hidReported.insert(key).inserted {
                notify("hide      \(key) → \(n) atoms")
            }
        }

        // WHAT IS IN THE FIGURE, snapshot here and not read from `visible`
        // later.
        //
        // `visible` means "draw an atom impostor for this", and the style
        // passes below clear it for atoms that are still very much in the
        // picture — a cartoon suppresses its own backbone impostors, a
        // surface suppresses the atoms underneath it. So by the end of this
        // function `visible` is nearly all false for a cartoon figure and
        // framing on it would frame on the waters.
        //
        // Framing on `total` instead, which is what this did, has the
        // opposite fault: `hide water` removes 80 atoms from the picture and
        // the camera still backs off far enough to cover them. Right here,
        // after the hides and before any style, is the only point at which
        // the array means what the camera needs it to mean.
        // **`restrictTo` AND `excluding` ARE APPLIED LAST, BECAUSE THEY ARE
        // NOT SCENE STATE.**
        //
        // They are how `TransparentFigure.compose` renders one selection
        // over the rest: it builds the scene twice, once restricted to the
        // transparent atoms and once excluding them. They were applied
        // BEFORE the hides, which was harmless while `show` never touched
        // visibility — and the moment it did, the script walk above
        // cheerfully re-showed everything the restriction had just removed,
        // and the transparent layer blended 0 pixels where it had blended
        // 3879.
        //
        // `TransparentFigureTests` caught it on the first run. A parameter
        // of the render pass has to outrank what the script asked for, or
        // it is not a restriction.
        if let restrictTo {
            for i in 0..<total where !restrictTo.contains(i) {
                visible[i] = false
            }
        }
        if let excluding {
            for i in 0..<total where excluding.contains(i) {
                visible[i] = false
            }
        }
        let inFigure = visible
        // **AND FOR EVERYTHING RESOLVED BELOW — colours, styles, labels —
        // what is on show is the finished figure.** Not the figure as it
        // stood at each statement: those are resolved by phrase, in other
        // walks, with no position to ask about. The two differ only when
        // something is hidden or shown again AFTER the statement that
        // asked, and then only on atoms that are hidden anyway or were
        // not on show when it asked.
        engine.onShow = Selection(
            universe: total, atoms: (0..<total).lazy.filter { inFigure[$0] })
        // The selection was resolved above, before there was a mask.
        if let key = scene.selected, selectedAtoms.isEmpty,
           SelectionEngine.mentionsVisibility(scene.names[key] ?? key) {
            let text = scene.names[key] ?? key
            if let object = try? Canon.parse("show \(text)").object,
               let sel = resolving(object, text) {
                for i in 0..<total where sel.contains(i) {
                    selectedAtoms.append(i)
                    let r = Int(structure.atoms.residueIndex[i])
                    if r >= 0 { selectedResidues.insert(r) }
                }
            }
        }
        // **WHAT THE EYE READS.**
        //
        // Taken here, with the hides applied and no style yet, because
        // this is the only point where the mask answers "is this atom in
        // the figure" rather than "is it drawn by the pass I am writing".
        // Marc asked the legend's eye to be a toggle; a toggle has to ask
        // the figure which way round it is, and `--eyetest` found it
        // asking the wrong array.
        var hiddenNow: Set<Int> = []
        for (i, v) in inFigure.enumerated() where !v { hiddenNow.insert(i) }

        /// Atoms a surface was built over, for framing.
        ///
        /// A solvent-excluded surface reaches a probe radius beyond the van
        /// der Waals sphere it was built from, so framing on the atoms clips
        /// the surface — visibly, along the left edge of 1UBQ.
        var surfacedAtoms: [Int] = []
        /// A surface asked for over a polymer style, held until that style's
        /// mesh exists so the two can share one buffer. See `RibbonMesh.append`.
        var mapOverlay: InterleavedMesh?
        var overlaySurface: InterleavedMesh?
        // The same mesh when it was asked for transparently: see where
        // this is set. It is uploaded to its own `RibbonMesh` below rather
        // than appended to the polymer style's, because the polymer
        // style's mesh is the opaque pass.
        var transparentSurface: InterleavedMesh?

        var colours = [UInt8](repeating: 0, count: total)
        // Collected here and attached once `state` exists.
        var pendingLegend: Legend?
        // Which ramp the scale block holds. Set beside the colours it
        // belongs to, in the one place that knows the property.
        var pendingScale: Ramp?
        /// Atoms the pending legend actually describes.
        ///
        /// A LEGEND DESCRIBES VISIBLE COLOUR, OR IT IS FALSE.
        ///
        /// The default `colour the protein by chain` sets a chain legend.
        /// A later `colour the ligand by element` has no legend of its own,
        /// so the chain one survived — and on a figure that then hid the
        /// protein, the printed legend read "chain E, chain I" over a picture
        /// containing neither. Measured on 1ATP: the figure showed 31
        /// element-coloured ligand atoms under a two-entry chain key.
        ///
        /// A figure whose legend names colours that appear nowhere in it is
        /// worse than one with no legend at all: the reader has no way to
        /// tell, and the key looks authoritative.
        var legendAtoms: Set<Int> = []
        /// **ATOMS A `colour … by <property>` STATEMENT HAS PAINTED.**
        ///
        /// Read by the element default below, which must not overwrite a
        /// scheme the author asked for: `colour the pocket by b-factor`
        /// followed by `show the pocket as sticks` means the B-factors, not
        /// CPK, whatever order the two lines are in.
        var schemePainted: Set<Int> = []
        /// Atoms a `colour … in <colour>` statement painted, for the
        /// element default below — which must not take a lone ion back.
        var flatPainted: Set<Int> = []
        for (key, property) in scene.inOrder(scene.colourSchemes, .colourSchemes) {
            // LOUD, LIKE THE PLAIN-COLOUR LOOP TWENTY LINES BELOW.
            //
            // This was `guard let sel = atoms(of: key) else { continue }` —
            // a silent drop. `colour everything by charge` resolved nothing,
            // said nothing, and the figure came out coloured by chain from
            // the default. The user asked for charge and got identity, with
            // no indication the line had been ignored.
            //
            // The plain-colour path already reported its failures. A ramp is
            // not less important than a flat colour; it was simply written
            // later and the reporting was not copied across.
            guard let sel = atoms(of: key) else {
                notify("colour    by \(property) NOT APPLIED to \(key): "
                       + (failure(of: key) ?? "selects nothing"))
                continue
            }
            guard let indices = ColourScheme.indices(
                for: property, in: structure,
                range: scene.colourRanges[key]) else {
                let n = MissingInput.note(for: property, in: structure)
                notify("colour    by \(property) \(n.prefix) — \(n.reason)")
                continue
            }
            // **AND THE RAMP THOSE INDICES POINT INTO.** `scaleSlot`
            // emits slots in the figure's own block; without this they
            // would index whatever the last figure left there.
            // **COLOURING BY CHAIN IS A CLAIM ABOUT CARBONS, NOT ABOUT
            // OXYGEN.** PyMOL's `util.cbc` colours carbons by chain and
            // leaves N, O and S their element colours; so does ChimeraX's
            // `color bychain`. Marc's stick rule says the same thing in
            // his words — *"C=current, N=blue, O=red"*.
            //
            // Recording chain-painted atoms as scheme-painted made the
            // element pass below SKIP them, and since `colour the protein
            // by chain` is a default on every structure that loads, the
            // pass could only ever fire on ligands and waters. Binding
            // site sidechains came out flat chain-red: thirty-eight
            // interaction lines ending on sticks with no chemistry in
            // them, which is the figure that prompted this.
            //
            // A DATA scheme is different and keeps every atom: b-factor,
            // rainbow, hydrophobicity and the rest are per-atom claims,
            // and recolouring their oxygens would be overriding an answer
            // with a convention.
            let identityScheme = property == "chain"
            // **`by heteroatom` IS A CLAIM ABOUT THE NON-CARBONS ONLY.**
            //
            // ChimeraX's `byhetero` filters element 6 out of the set it
            // recolours, and PyMOL's `util.cnc` is the same rule said
            // another way; GAWP's own `with yellow carbons` is its mirror
            // image, colouring the carbons and leaving the rest CPK. So a
            // ligand drawn over a chain-coloured protein keeps its carbons
            // in the chain's hue and gains red oxygens and blue nitrogens,
            // which is the figure the idiom exists to make. Recolouring the
            // carbons too would just be `by element` under a second name.
            let nonCarbonOnly = property == "heteroatom"
            var painted = 0
            for i in 0..<total where sel.contains(i) && i < indices.count {
                if nonCarbonOnly && structure.atoms.elementZ[i] == 6 { continue }
                colours[i] = indices[i]
                if !identityScheme { schemePainted.insert(i) }
                painted += 1
            }
            // The range is REPORTED, because §4 rule ③'s whole purpose is
            // that a reader can tell whether two figures share a scale. A
            // frozen range that never appears in the output is a freeze
            // nobody can check.
            // A SCALE NOTE ONLY WHERE THERE IS A SCALE. `by element` and
            // `by chain` are categorical — §4's "categorical for identity" —
            // and reporting them as "auto-scaled" describes a normalisation
            // that does not exist.
            // NOT EVERY SCHEME HAS A SCALE, AND SAYING "auto-scaled" OF ONE
            // THAT HAS NONE IS A FALSE CLAIM ABOUT THE FIGURE.
            //
            // `categorical` listed only chain and element, so pLDDT reported
            // `auto-scaled` — about the one property STYLE.md §4 says must
            // use AlphaFold's OWN cut points, *"read instantly by everyone;
            // deviating is harmful"*. A reader told the bands were scaled to
            // this file would be right to distrust them against another
            // figure, and wrong, because they are fixed.
            //
            // Four kinds, and each says what it is:
            //  · categorical — no scale exists
                //  · banded — fixed cut points, named so they can be checked
            //  · positional — an axis with no units at all
            //  · continuous — auto-scaled, or frozen to a stated range
            let prop = property.lowercased()
            let scale: String
            switch prop {
            // `heteroatom` joined these on 2026-12-18. It is the element
            // convention applied to the non-carbons, so it is categorical
            // for exactly the reason `element` is — and the first version
            // of the change left it out, so the figure reported
            // "4 distinct over 26 atoms auto-scaled" about a colouring
            // with no scale at all.
            case "chain", "element", "heteroatom", "secondary structure":
                scale = ""
            case "plddt":
                scale = " in AlphaFold's fixed bands (<50, 50–70, 70–90, >90)"
            case "rainbow":
                scale = " N→C per chain (a position, not a scale)"
            // **A FIFTH KIND: FIXED BY WHAT THE NUMBER MEANS — 2026-12-18.**
            //
            // RSCC runs 0…1 because that is a correlation's range, not
            // because this file happened to. `ColourScheme.byResidueValue`
            // uses the ramp's declared domain unless a statement overrides
            // it, so reporting "auto-scaled" described a normalisation that
            // does not happen and told a reader not to compare this figure
            // with the next one — the opposite of the truth, and the same
            // false claim the pLDDT case above was added to stop.
            case "rscc" where scene.colourRanges[key] == nil:
                scale = " over 0…1, the correlation's own range"
            // RMSD's 0…5 Å is a DEFAULT and not a meaning, so the line says
            // which it is and how to change it. A reader comparing two
            // figures needs to know the scale was chosen for them rather
            // than measured from their data — and needs to know they can
            // override it, which `colour … by RMSD from 0 to 15` does.
            case "rmsd" where scene.colourRanges[key] == nil:
                scale = " over 0…5 Å, the default range — "
                      + "`from 0 to N` sets another"
            // **THE METHOD, ON THE LINE THAT SAYS IT WAS DRAWN.** The word
            // in the sentence is “electrostatics”, and a reader who sees
            // only that will take it for a Poisson–Boltzmann surface. The
            // range is fixed, not fitted, so “auto-scaled” would be false
            // as well as unhelpful.
            case "electrostatics" where scene.colourRanges[key] == nil:
                let census = Coulomb.census(structure)
                // Thirds of a charge do not add to exactly nothing, and
                // “net -0 e” is not a thing to print.
                let whole = census.net.rounded()
                let net = whole == 0 ? "0" : String(format: "%+.0f", whole)
                scale = " over ±\(Int(Coulomb.limit)) kcal/(mol·e) — the "
                      + "Coulomb potential of \(census.atoms) charged atoms "
                      + "(net " + net
                      + " e), ε = 4d, sampled 1.4 Å above each atom; "
                      + "formal charges only, histidine neutral, and not a "
                      + "Poisson–Boltzmann solve"
            default:
                scale = scene.colourRanges[key].map {
                    " over \($0.lowerBound)…\($0.upperBound) [frozen]"
                } ?? " auto-scaled"
            }
            // The legend for the ramp actually used, with the range that
            // was actually applied — a legend showing a different scale from
            // the figure would be worse than none.
            // A SCHEME WITHOUT A RAMP STILL NEEDS A LEGEND.
            //
            // The legend block below runs only for properties `Ramps` names,
            // and hydrophobicity is not one — it is banded by a published
            // scale rather than ramped. So it coloured a figure and carried
            // no key, which is exactly what §4 rule ② exists to stop.
            // **A SCHEME WITH ITS OWN CATEGORIES NEEDS NO RAMP TO NEED
            // A KEY.**
            //
            // This block used to sit INSIDE `if let ramp`, so a property
            // `Ramps` does not name coloured a figure and carried no
            // legend at all. Hydrophobicity was lifted out when that was
            // found; `chemistry` and `motif` then arrived and fell into
            // the same hole, because the hole was never filled in. It is
            // filled in now: the key is chosen for every property, and
            // the ramp supplies one only for the ramped ones.
            var shown: Ramp?
            if let ramp = Ramps.default(for: property) {
                shown = ramp
                // THE RANGE THE FIGURE ACTUALLY USED, frozen or auto-scaled.
                // The first version used the ramp's declared domain, so an
                // auto-scaled B-factor figure carried a legend reading
                // 0…100 Å² whatever the data contained.
                if let r = ColourScheme.effectiveRange(
                    for: property, in: structure,
                    range: scene.colourRanges[key]) {
                    shown = ramp.withDomain(min: r.lowerBound,
                                            max: r.upperBound)
                }
            }
            // **THE SCALE IN THE COLOURS THE SCRIPT NAMED.** `colour the
            // protein by B-factor from blue to white to red`: the atoms'
            // slots are unchanged — a position along the scale — and the
            // scale they index is drawn in these colours, so the figure
            // and its key are still one ramp. A property with no
            // continuous scale has no colours to rename, and says so.
            if let hues = scene.colourRampHues[key] {
                let named = hues.compactMap { try? ColourParser.parse($0) }
                if named.count == hues.count,
                   let ramp = shown?.inColours(named, named: hues) {
                    shown = ramp
                } else {
                    notify("colour    `from \(hues.joined(separator: " to "))`"
                           + " NOT APPLIED to \(key): \(property) is not "
                           + "drawn on a continuous scale, so there are no "
                           + "scale colours to name")
                }
            }
            // **THE KEY AND THE FIGURE ARE NOW ONE RAMP, not two.**
            //
            // `ColourScheme` emits indices into 64 slots that hold
            // whichever ramp the figure uses, and `shown` is the ramp
            // the key is drawn from — so assigning it here is what
            // makes them the same object rather than two lookups that
            // agreed by habit.
            //
            // They did NOT agree. `Ramps.default(for: "rmsf")` is
            // indigo→teal→yellow over 0–5 Å; the figure drew viridis
            // over 0–100 Å², because every continuous property went
            // through the B-factor ramp. An RMSF figure carried a key
            // naming a different ramp AND different units from the
            // picture beside it.
            if let r = shown, r.kind != .categorical {
                pendingScale = r
            }
            do {
                // What is on screen now, so a statement that has no
                // legend of its own can leave it there. See below.
                let previousLegend = pendingLegend
                // A CHAIN legend must come from the chains that exist, not
                // from the ramp's twelve fixed stops. Everything else —
                // B-factor, pLDDT, charge — is a real ramp whose own legend
                // describes it correctly.
                // Each categorical scheme describes ITS OWN categories.
                // `Ramps.categorical` is shared, so anything falling through
                // to it gets twelve numbered entries — which is how a
                // two-chain figure came to claim twelve chains.
                switch property {
                case "chain":
                    pendingLegend = ColourScheme.chainLegend(structure)
                case "secondary structure":
                    pendingLegend = ColourScheme.secondaryStructureLegend()
                case "motif":
                    // Marc asked for the legend back "as we had in
                    // previous builds for the chain colouring legend,
                    // showing the colour for each motif".
                    pendingLegend = ColourScheme.motifLegend(structure)
                case "domain":
                    // **A ONE-COLOUR FIGURE NEEDS THIS MOST.** 1ATP comes
                    // back with a single Pfam domain, so without a key the
                    // figure says "salmon" and never says salmon is the
                    // protein kinase domain.
                    pendingLegend = ColourScheme.domainLegend(structure)
                case "chemistry":
                    // Arrived with the ruler's buttons and carried no key.
                    pendingLegend = ColourScheme.chemistryLegend()
                case "hydrophobicity":
                    pendingLegend = ColourScheme.hydrophobicityLegend()
                case "rainbow", "spectrum":
                    pendingLegend = ColourScheme.rainbowLegend()
                default:
                    // Only a ramped property has a ramp to describe it.
                    pendingLegend = shown?.legend()
                }
                // The atoms this legend speaks for, so a later `hide` can be
                // checked against it.
                let speaksFor = Set((0..<total).filter(sel.contains))
                // **A SCHEME WITH NO KEY MUST NOT TAKE AWAY SOMEBODY
                // ELSE'S.**
                //
                // `colour the ligand by element` has no legend and never
                // could: element colours are a convention, not a scale.
                // It was still clearing the one on screen — so a kinase
                // coloured by its KLIFS motifs, with a ligand coloured by
                // element afterwards, drew a figure in eight motif
                // colours with nothing to say what any of them meant.
                // Measured on 1ATP: the motifs on the protein, the
                // legend gone.
                //
                // §4 rule ② is that a property-coloured figure without a
                // key is uninterpretable, and the figure here was still
                // property-coloured — the new statement had not touched
                // those atoms. `legendAtoms` already records which atoms
                // the standing legend speaks for, so the question is
                // answerable rather than guessable: if this statement
                // leaves any of them alone, their legend stands.
                if pendingLegend == nil, previousLegend != nil,
                   !legendAtoms.isEmpty,
                   !legendAtoms.isSubset(of: speaksFor) {
                    pendingLegend = previousLegend
                } else {
                    legendAtoms = speaksFor
                }
            }
            notify("colour    by \(property) → "
                   + "\(Set(indices.prefix(total)).count) distinct over "
                   + "\(painted) atoms\(scale)")
        }
        var namedMotifColours: [(label: String, colour: Colour)] = []
        for (key, name) in scene.inOrder(scene.colours, .colours) {
            guard let sel = atoms(of: key) else {
                // LOUD. A colour statement that cannot resolve its selection
                // is a line in the script the figure does not reflect.
                notify("colour    \(key): "
                       + (failure(of: key) ?? "selects nothing"))
                continue
            }
            // THROUGH THE COLOUR PARSER, NOT A NAME LOOKUP.
            //
            // This matched `name` against `Palette.all`, which holds the
            // twelve hues × five steps and NOTHING ELSE — so every grey,
            // `white`, `black` and every hex colour silently did nothing.
            // `colour wild type in light grey` is §12.2's own line and is
            // what the defaults emit for a single-chain structure: the most
            // common colour statement in the language was a no-op.
            //
            // It was invisible because the fallback colour is already grey,
            // so the figure looked right while the statement did nothing —
            // and a `white` or `#1a1a1a` figure would have looked grey too.
            guard let colour = try? ColourParser.parse(name) else {
                // LOUD: a colour GAWP cannot parse is named, rather than
                // leaving a figure quietly in the default.
                notify("colour    \(key): '\(name)' is not a colour I know")
                continue
            }
            let paletteIndex = Self.paletteIndex(for: colour, named: name)
            var touched = 0
            for i in 0..<total where sel.contains(i) {
                colours[i] = paletteIndex
                flatPainted.insert(i)
                touched += 1
            }
            // HOW MANY ATOMS, because the line printed either way.
            //
            // In a two-structure script every colour statement is reported
            // for every member — `colour wild type in light grey` appears
            // while building the mutant — and it correctly colours nothing
            // there, because a peer's name selects none of THIS structure.
            // Printing the statement without the count made that look like a
            // bug, and would have hidden a real one: a statement that
            // genuinely matched nothing read exactly the same.
            if touched == 0 {
                notify("colour    \(key) \(name) → no atoms here")
            } else {
                notify("colour    \(key) \(name) → palette index "
                       + "\(paletteIndex), \(touched) atoms")
                // It coloured something and it names a motif, so the
                // legend has to account for it. See `withNamedMotifs`.
                if let canonical = structure.motifNamed(key) {
                    namedMotifColours.append((label: canonical,
                                              colour: colour))
                }
            }
        }

        // `with yellow carbons` — CPK, but with carbon recoloured.
        //
        // The idiom §12.1 uses twice, and the one PyMOL spells `and elem C`.
        // It colours ONLY the carbons of that selection: nitrogen stays blue,
        // oxygen red, sulfur yellow. Recolouring everything would throw away
        // the element information the convention exists to carry, and two
        // ligands distinguished by their carbons is the whole point.
        for (key, hue) in scene.inOrder(scene.carbonColour, .carbonColour) {
            guard let sel = atoms(of: key) else {
                notify("carbons   \(key): "
                       + (failure(of: key) ?? "selects nothing"))
                continue
            }
            guard let colour = try? ColourParser.parse(hue) else {
                notify("carbons   '\(hue)' is not a colour I know")
                continue
            }
            let slot = Self.paletteIndex(for: colour, named: hue)
            var carbons = 0
            for i in sel.atomIndices where structure.atoms.elementZ[i] == 6 {
                colours[i] = slot
                carbons += 1
            }
            // The rest of the selection takes CPK, so the element convention
            // survives: a figure with yellow carbons still has red oxygens.
            let cpk = ColourScheme.indices(for: "element", in: structure,
                                           range: nil)
            if let cpk {
                for i in sel.atomIndices
                where structure.atoms.elementZ[i] != 6 {
                    colours[i] = cpk[i]
                }
            }
            notify("carbons   \(key) \(hue) → \(carbons) carbons, "
                   + "the rest CPK")
        }

        // **STICKS ARE ELEMENT-COLOURED BY DEFAULT: the carbons keep the
        // colour they have, and everything else takes CPK.**
        //
        // Marc, 2026-12-02: *"stick colors should default to showing
        // element colors (C=current, N=blue, O=red)"*.
        //
        // This is what every viewer in the field does and what `STYLE.md`
        // §4 already says of a LIGAND — "carbon takes the object's theme
        // colour, so a ligand reads as belonging to its structure",
        // `Style.ligandAppearance`. The rule was written once, for the
        // default script's ligand line, and a residue opened by a click —
        // the commonest sticks in the app — came out a single flat colour
        // with its oxygens and nitrogens indistinguishable from its
        // carbons. A stick figure that cannot be read by element is a stick
        // figure drawn for nothing: the geometry is there to show chemistry.
        //
        // **IT IS A DEFAULT AND EVERY STATEMENT BEATS IT.** Skipped where
        // the author said what they wanted:
        //
        //   · `with <colour> carbons` — the loop above has just done this,
        //     and more precisely.
        //   · `colour … by <property>` — B-factor, pLDDT, chain. Those
        //     atoms are recorded in `schemePainted` and left alone.
        //
        // A plain `colour the ligand in yellow` is NOT skipped: it sets the
        // carbons, which is exactly the `with yellow carbons` idiom said a
        // shorter way, and `STYLE.md` §4's own reading of it. Saying
        // `colour … by element` instead paints everything CPK including the
        // carbons, which is the other thing a reader can ask for and still
        // reaches.
        //
        // Only the BOND styles. Spheres are a space-filling picture whose
        // point is shape, and recolouring a van der Waals figure nobody
        // asked to be CPK would be a change to every surface-like figure in
        // the app.
        let bondStyles: Set<String> = Self.bondStyleNames
        var loneAtoms: Set<Int>?
        for (key, name) in scene.inOrder(scene.styles, .styles)
        where bondStyles.contains(name) {
            // Said by the author for this very selection: leave it alone.
            guard scene.carbonColour[key] == nil else { continue }
            guard let sel = atoms(of: key) else { continue }
            guard let cpk = ColourScheme.indices(for: "element",
                                                 in: structure,
                                                 range: nil) else { continue }
            // **A LONE ION IS NOT A HETEROATOM OF ANYTHING — 2026-12-30.**
            // "Carbons unchanged, the rest by element" is how a stick
            // model keeps its chemistry legible under a flat colour, and
            // it is about atoms that are PART of a molecule. A metal ion
            // is caught by the opening `show the small molecules as
            // sticks` and has no carbons to carry a colour for it, so
            // `colour the metal in violet` reported "2 atoms" and changed
            // 0.0000% of the figure, in any colour. An atom with no bond
            // anywhere, painted by the script, keeps the script's colour.
            if loneAtoms == nil {
                loneAtoms = Set(BondInference.infer(structure).bondless(
                    among: 0..<total, atomCount: total))
            }
            var touched = 0
            for i in sel.atomIndices
            where structure.atoms.elementZ[i] != 6
                && !schemePainted.contains(i) && i < cpk.count
                && !(flatPainted.contains(i)
                     && loneAtoms?.contains(i) == true) {
                colours[i] = cpk[i]
                touched += 1
            }
            // SAID, like every other colour decision in this function. A
            // figure whose colours GAWP chose, with nothing in the script
            // to account for them, is the silent default R2 objects to —
            // and this one changes a picture the author may have coloured
            // themselves a line earlier.
            notify("element   \(key) as \(name) → \(touched) non-carbon "
                   + "atom(s) by element, carbons unchanged")
        }

        // THE STYLE'S OWN SPHERE RADIUS.
        //
        // `spheres` is full van der Waals, `ball and stick` is 0.28 of it and
        // `dots` 0.06 — the numbers have been in `Style.sphereRadiusScale`
        // since Phase 2. Reading them is the difference between three
        // distinct styles and three names for the same picture.
        //
        // `ball and stick` is not in this minimum since 2026-12-30: its
        // balls are sized atom by atom where the sticks are (below), so
        // a ligand in ball and stick no longer shrinks the metal ions
        // beside it to 0.28 while the report says "full van der Waals" —
        // nor re-frames the whole figure, which is fitted to these radii.
        var sphereScale: Float = 1
        for (_, name) in scene.styles {
            guard let st = Style(rawValue: name), st.group == .atomic,
                  st != .ballAndStick,
                  let scale = st.sphereRadiusScale else { continue }
            sphereScale = min(sphereScale, scale)
        }
        // **THE SCRIPT'S OWN SCALE WINS**, and is said: `show atoms with
        // sphere scale 0.5`. One number for the whole structure, which is
        // what this has always been — see `FigureSize`.
        let sphereStyles = scene.styles.values.filter {
            Style(rawValue: $0)?.sphereRadiusScale != nil
        }
        // What the styles alone would have drawn at — the camera is
        // framed on that, below (`framingRadius`).
        let styleSphereScale = sphereScale
        if let asked = scene.sphereScale {
            if sphereStyles.isEmpty {
                notify("spheres   scale \(asked) NOT APPLIED — nothing in "
                       + "the figure is drawn as spheres, ball and stick or "
                       + "dots: `show the ligand as spheres`")
            } else {
                sphereScale = asked
                notify("spheres   scale \(asked) of van der Waals, as the "
                       + "script asks — every sphere in the figure")
            }
        }
        // `lines` draws no spheres at all: it is bonds and nothing else.
        let drawsSpheres = !scene.styles.values.contains("lines")
            || scene.styles.values.contains { $0 != "lines" }
        // EACH ATOMIC STYLE NAMES ITSELF.
        //
        // All four render distinctly — pixel-compared, `spheres`, `dots`,
        // `lines` and `sticks` differ from each other — and only two of them
        // said anything. `spheres` and `dots` drew and reported NOTHING,
        // while `lines` reported itself as "sticks", because it is drawn
        // through the stick path with a thin radius.
        //
        // A log line that names the wrong style is worse than a missing one:
        // a user checking why their figure looks like sticks reads
        // "sticks 608 bonds" and concludes the style never took.
        for (key, name) in scene.inOrder(scene.styles, .styles) {
            guard let st = Style(rawValue: name), st.group == .atomic
            else { continue }
            let radius = st.sphereRadiusScale
            let note: String
            switch name {
            // The script's own scale, when it gave one — or this line
            // and the one that reports it disagree.
            case "spheres" where scene.sphereScale != nil,
                 "dots" where scene.sphereScale != nil:
                note = "\(scene.sphereScale ?? 1) of van der Waals"
            case "ball and stick" where scene.sphereScale != nil:
                note = "\(scene.sphereScale ?? 1) of van der Waals, with bonds"
            case "spheres":
                note = "full van der Waals radii"
            case "dots":
                note = "0.06 of van der Waals"
            case "ball and stick":
                note = "0.28 of van der Waals, with bonds"
            case "lines":
                note = "bonds only, no spheres"
            case "sticks":
                // The radius, not just the word "bonds": `sticks` and
                // `lines` are both bonds and differ only in how thick, so a
                // note that says "bonds" for one and "bonds only" for the
                // other distinguishes them by accident rather than by fact.
                // The script's own radius, when it gave one — or this
                // line and the one that reports it disagree.
                let r = (scene.stickRadius ?? st.bondRadius)
                    .map { "\($0) Å" } ?? "default"
                note = "bonds at \(r) radius"
            default:
                note = radius.map { "\($0) of van der Waals" } ?? "bonds"
            }
            // Hoisted: a multi-line call inside an interpolation does not
            // parse, and the error names the line rather than the cause —
            // the third time today, after `?? "atom"` and a `String(format:)`.
            let pad = String(repeating: " ", count: max(1, 10 - name.count))
            notify("\(name)\(pad)\(key) — \(note)")
        }

        // **WATERS AT PyMOL'S SIZE UNLESS THE SCRIPT ASKS OTHERWISE.**
        //
        // `sphereScale` is one number for the whole structure, so before
        // this an ordered water was drawn at full van der Waals whenever
        // anything was — 1.52 Å of oxygen, six times PyMOL's 0.25, and on a
        // structure with a hundred waters the solvent swamped the molecule.
        //
        // A statement that NAMES water is left alone, because `show water as
        // spheres` is a thing people mean. Checked by resolving each style's
        // own selection rather than by looking for the word, so `show the
        // solvent as spheres` counts too and a structure called "water-1"
        // does not.
        // **WHICH WATERS, NOT WHETHER ANY.**
        //
        // This used to clear `waterRadius` for the WHOLE STRUCTURE as soon
        // as one style's selection touched one water, and break out of the
        // loop. Clicking a water in the viewport writes `show residue 305
        // of chain A as sticks`, which is a style, so one click on one
        // water put every water in the structure back to van der Waals —
        // six times the size, all at once, from a click that was asking
        // about a single molecule. Reported twice by Marc, and the first
        // repair fixed the selection OUTLINE, which was a different real
        // defect wearing the same symptom.
        //
        // The waters an explicit style names are collected instead, and
        // they are the only ones exempt. `show water as spheres` still
        // names them all, which is the case the exemption exists for.
        let waterRadius: Float? = Structure.pymolNonbondedRadius
        var styledWater = Selection(universe: total)
        for (key, style) in scene.styles {
            guard let sel = atoms(of: key) else { continue }
            // **A SURFACE NAMES ONLY THE WATERS IT SURFACES.** `show atoms
            // as surface` holds every water in its selection and surfaces
            // none of them (`SurfaceCoverage`), so counting them as "named
            // by an explicit style" here put every water in 1ATP back to
            // its full van der Waals radius: big white balls standing on
            // the surface in place of the white blobs the coverage rule had
            // just removed. Seen in the first screenshot after that fix.
            var named = (0..<total).filter(sel.contains)
            if Style(rawValue: style)?.group == .surface {
                named = SurfaceCoverage.atoms(named, in: structure).atoms
            }
            // **A CLICK IS NOT A STATEMENT ABOUT WATER.**
            //
            // Marc, three times: *"waters still change size on
            // selection"*. Clicking a water writes `show residue 305 of
            // chain A as sticks`, which is a style whose selection
            // touches a water — so the exemption fired and that water
            // jumped from the non-bonded radius to its full van der
            // Waals, six times the area, from a click that was asking
            // about it rather than restyling it.
            //
            // The earlier repair stopped ONE click resizing EVERY water.
            // It did not stop the clicked one resizing, which is what he
            // kept seeing.
            //
            // The exemption exists for `show water as spheres` — a
            // sentence naming water as a class, where the whole point is
            // the bigger radius. A per-residue phrase is the opposite: it
            // names one molecule and says nothing about how water should
            // be drawn. So a style keyed on a residue phrase does not
            // exempt anything.
            let namesOneResidue = !Self.styleExemptsWater(key: key)
            for i in named {
                let r = Int(structure.atoms.residueIndex[i])
                guard r >= 0, r < structure.residues.count else { continue }
                if ["HOH", "DOD", "WAT"]
                    .contains(structure.residues[r].compID),
                   !namesOneResidue {
                    styledWater.insert(i)
                }
            }
        }
        let attrs = structure.renderAttributes(
            radiusScale: drawsSpheres ? sphereScale : 0,
            waterRadius: waterRadius,
            fullSizeWater: styledWater.isEmpty ? nil : styledWater)
        guard attrs.atomCount > 0,
              let geometry = try? GPUGeometry(device: device,
                                              atomCount: attrs.atomCount)
        else { throw SceneRenderError.noGeometry }

        let pr = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: attrs.atomCount * 4)
        for (i, v) in attrs.positionRadius.enumerated() {
            pr[i * 4] = v.x; pr[i * 4 + 1] = v.y
            pr[i * 4 + 2] = v.z; pr[i * 4 + 3] = v.radius
        }

        var state = SceneGPUState(geometry: geometry)
        state.meshWidthPoints = scene.meshWidth
        // A LEGEND DESCRIBES VISIBLE COLOUR. If everything it speaks for has
        // since been hidden, it is a key to colours the reader cannot see.
        if !legendAtoms.isEmpty,
           !legendAtoms.contains(where: { $0 < visible.count && visible[$0] }) {
            pendingLegend = nil
        }
        // AND IT DESCRIBES THE COLOUR THE FIGURE ENDED UP WITH.
        //
        // A ramp's legend survived a later FLAT colour over the same atoms,
        // so `use the Ink style` after the load default produced a figure in
        // one blue under a legend reading "position in chain · N-terminus ·
        // C-terminus". §4 rule ② exists because a property-coloured figure
        // without a scale is uninterpretable; a flat figure WITH one is the
        // same fault inverted, and worse, because the reader has no reason
        // to doubt it.
        //
        // The script is the authority, not the order these dictionaries
        // happen to be walked in: `assertionOrder` keys on the selection, and
        // a ramp and a flat colour naming the same selection share a key.
        //
        // **AND SEVERAL FLAT COLOURS CAN DO IT BETWEEN THEM**, 2026-12-31.
        // This asked for ONE statement covering every atom the legend
        // speaks for. `colour chain E in deep red` and then `colour chain
        // I in blue`, after a chain legend, repaint all of them and
        // neither covers them all — so the figure was red and blue under
        // a key in two other colours. Walking back from the end, each
        // flat colour takes the atoms it paints out of what the legend
        // still describes; when none are left, nothing is.
        if !legendAtoms.isEmpty, let describing = pendingLegend?.title {
            var stillDescribed = legendAtoms
            var painters = 0
            for line in scene.lookScript.reversed() {
                // `show … in deep blue` REPAINTS TOO, and this looked only
                // at `colour`. The first version of this check left the
                // stale legend exactly where it was for the case that
                // prompted it, because a style sheet carries its colour on
                // the `show`: `show the protein as cartoon in toon deep blue
                // with hatching`. A rule about colour that reads only one of
                // the two verbs that set colour is half a rule.
                guard let st = try? Canon.parse(line),
                      st.verb == .colour || st.verb == .show,
                      let object = st.object,
                      let sel = resolving(object, object.text)
                else { continue }
                let painted = stillDescribed.filter { sel.contains($0) }
                guard !painted.isEmpty else { continue }
                let coversAll = painted.count == legendAtoms.count
                // A MATERIAL ALONE REPAINTS NOTHING. `colour atoms in
                // glossy` changes how the atoms take the light and leaves
                // each its colour, so the legend still describes them.
                let flat = st.modifiers.contains {
                    $0.kind == .inColour
                        && SceneState.splitMaterial($0.operands).colour != nil
                }
                let ramp = st.modifiers.contains { $0.kind == .byProperty }
                // A `show` that names no colour changes the representation
                // and not the palette, so it is not the statement that
                // decides what the legend describes.
                guard flat || ramp else { continue }
                // The last statement covering them wins, whichever kind it
                // is — a ramp applied last keeps its legend. A ramp over
                // PART of them is left out of the count both ways: it may
                // be a scheme with no key (`by element`), which says
                // nothing about whether the rest still wear the scale.
                if ramp {
                    if coversAll { break }
                    continue
                }
                stillDescribed.subtract(painted)
                painters += 1
                if stillDescribed.isEmpty {
                    notify(painters == 1
                        ? "legend    dropped: `\(line)` repaints every atom "
                          + "the \(describing) legend speaks for"
                        : "legend    dropped: \(painters) flat colours "
                          + "between them repaint every atom the "
                          + "\(describing) legend speaks for")
                    pendingLegend = nil
                    break
                }
            }
        }
        // **LAST, because the rules above take legends AWAY.**
        //
        // A flat colour that repaints everything the standing legend speaks
        // for drops that legend, and hiding those atoms drops it too. Both
        // are right, and both would throw away a motif key that is still on
        // screen. Adding it here means the magenta survives whatever
        // happened to the chain legend — and if the chain legend did go, the
        // motif gets a legend of its own rather than none.
        pendingLegend = ColourScheme.withNamedMotifs(pendingLegend,
                                                     namedMotifColours)
        state.legend = pendingLegend
        // **THE KEY THE SCRIPT STATES, IN PLACE OF THE FIGURE'S OWN.**
        // 2027-01-02. The figure's legend is written from what it is
        // coloured by; this one is the author's word for what the
        // colours mean, and nothing checks it against the atoms. Said
        // every time, so a key that is not the figure's is never taken
        // for one that is.
        if let stops = scene.statedKey {
            var entries: [Legend.Entry] = []
            var unknown: [String] = []
            for stop in stops {
                if let c = try? ColourParser.parse(stop.colour) {
                    entries.append(Legend.Entry(label: stop.value,
                                                colour: c))
                } else {
                    unknown.append(stop.colour)
                }
            }
            if unknown.isEmpty {
                let was = pendingLegend.map {
                    ", in place of the figure's own (\($0.title))" } ?? ""
                state.legend = Legend.stated(entries)
                notify("legend    the key the script states, "
                       + "\(entries.count) colours\(was) — the values are "
                       + "the script's, and are not checked against what "
                       + "is coloured")
            } else {
                notify("legend    the stated key is NOT DRAWN: "
                       + unknown.map { "'\($0)'" }.joined(separator: ", ")
                       + (unknown.count == 1 ? " is not a colour"
                          : " are not colours") + " I know")
            }
        }
        state.scale = pendingScale

        // The assembly, read from the file rather than assumed. A structure
        // that declares a dimer must open as a dimer: showing one chain of a
        // two-chain biological unit is a claim about the molecule, not a
        // display choice, and it is the claim most likely to be wrong.
        if let list = try? AssemblyExpander.instances(of: structure),
           list.contains(where: { !$0.isIdentity }),
           let transforms = try? InstanceTransforms(device: device,
                                                    instances: list) {
            state.instances = transforms
            notify("assembly  \(transforms.count) copies "
                   + "(\(Set(transforms.provenance).count) distinct "
                   + "operations)")
        }

        // **AND THE CRYSTAL COPIES, when the script asked for them.**
        //
        // `SYMMETRY_MAPS.md` §1.3. The radius is on the scene because the
        // script said it; which operators fall inside it is a property of
        // the structure, resolved here where the atoms are.
        //
        // **THE ASSEMBLY WINS IF BOTH ARE ASKED FOR**, and says so rather
        // than silently composing: an assembly transform and a crystal
        // operator multiplied together place a copy nowhere the file
        // describes, and §1.1's three sources are a LIST of transform sets
        // rather than something to compose. Composing them is a figure that
        // looks like a lattice and is not one.
        if let radius = scene.symmetryMateRadius {
            if state.instances != nil {
                notify("symmetry  not drawn: this structure already draws "
                       + "its biological assembly, and an assembly operator "
                       + "composed with a crystal operator places a copy "
                       + "nowhere the file describes. Hide the assembly "
                       + "first.")
            } else if let mates = try? SymmetryExpander.mates(
                        of: structure, within: radius),
                      mates.contains(where: { !$0.isIdentity }),
                      let transforms = try? InstanceTransforms(
                        device: device, instances: mates) {
                state.instances = transforms
                // Split out: the compiler could not type-check the one
                // expression in reasonable time.
                let drawn = transforms.count - 1
                let distinct = Set(mates.dropFirst().map(\.provenance)).count
                notify("symmetry  \(drawn) mate(s) within \(radius) Å, by "
                       + "\(distinct) operator-and-translation(s)")
            } else {
                // Named, never silent: a crystal with no near neighbour at
                // this radius is a real answer, and so is a file with no
                // cell.
                notify("symmetry  no mate comes within \(radius) Å"
                       + (structure.cell == nil
                          ? " — this file states no unit cell" : ""))
            }
        }

        // DOES THE SCRIPT ASK FOR A POLYMER STYLE?
        //
        // Needed HERE, before the surface block, and `polymerStyle` is
        // resolved two hundred lines below — so the surface could not tell
        // whether a cartoon was coming. Two earlier attempts read
        // `state.ribbon == nil` (always true at that point, so the change
        // silently did nothing) and then `polymerStyle` itself (before its
        // declaration, so it would not compile).
        //
        // A flag rather than moving the resolution: the loop below does more
        // than answer this question, and moving it put a 200-line block
        // through a text edit that corrupted the file.
        let wantsPolymerStyle = scene.lookScript.contains { line in
            guard let st = try? Canon.parse(line), st.verb == .show,
                  let name = st.modifiers
                      .first(where: { $0.kind == .asStyle })?.operands.first
            else { return false }
            return Style(rawValue: name)?.group == .polymer
        }

        // A SURFACE AND A POLYMER STYLE CAN NOW BOTH BE LIVE.
        //
        // This comment used to end "so the two cannot both be live", and
        // task 2.13's acceptance is "50% surface over cartoon correct, not
        // approximate" — a sentence that needs both.
        // `let` AGAIN. I made this `var` to inject `the map` as a surface
        // key, then replaced that approach with a slot of the map's own —
        // and left the mutability behind. The compiler noticed; a `var` that
        // is never mutated is a false signal about what the code does.
        let surfaceKeys = scene.styles.filter {
            Style(rawValue: $0.value)?.group == .surface
        }
        // THE MAP GETS ITS OWN SLOT, NOT `surfaceKeys`.
        //
        // My first version injected `the map` into `surfaceKeys`, which made
        // it non-empty — and `if let polymerStyle, surfaceKeys.isEmpty`
        // then SUPPRESSED THE CARTOON. `show the map at 3 sigma` destroyed
        // the protein ribbon and drew nothing in its place.
        //
        // The pixel comparison said 15.5% of the image had changed and I
        // nearly recorded that as the surface appearing. It was the ribbon
        // vanishing. A diff tells you THAT something changed, never WHAT,
        // and the flattering explanation is the one that comes to mind.
        //
        // A density figure is a model AND a contour — §2.2 decision 1's
        // "carve by default" assumes exactly that — so the two cannot share
        // the single ribbon slot. The map mesh is built here and composited
        // as its own layer, the way the transparency layers already are.
        // §2.3's `slice the map through ATP`.
        //
        // The plane passes through the CENTROID of what the user named,
        // which is the only reading of "through ATP" that does not need a
        // normal they did not give. Face-on to the camera's z, because a
        // slice edge-on is a line.
        // THE SAME SILENCE AS `show the map`, one statement along.
        //
        // `slice the map through ATP` with no density open fell through this
        // `if` exactly as `show the map` did. Found by looking for the
        // pattern rather than waiting for the next report: `map` is optional
        // and every branch that needs it had the same shape.
        if scene.mapSliceThrough != nil, map == nil {
            notify("map       `slice the map` needs density, and none is "
                   + "open. Open a CCP4, MRC or MTZ file first.")
        }
        if let through = scene.mapSliceThrough, let map {
            if let sel = atoms(of: through) {
                var centre = SIMD3<Float>(repeating: 0)
                var count = 0
                for i in 0..<total where sel.contains(i) {
                    centre += SIMD3<Float>(structure.atoms.x[i],
                                           structure.atoms.y[i],
                                           structure.atoms.z[i])
                    count += 1
                }
                if count > 0 {
                    centre /= Float(count)
                    if let (m, note) = MapIsosurface.slice(
                        of: map, through: centre,
                        // GAWP's sequential scale, which since 2026-12-08
                        // is the figure's own 64-slot block rather than
                        // nine approximations of viridis — so a slice reads
                        // on the same scale as every other continuous
                        // quantity in the figure rather than inventing one.
                        //
                        // 0…4σ, because that is the range a crystallographer
                        // reads: below zero is noise and above four is a
                        // heavy atom.
                        colourFor: { sigma in
                            ColourScheme.sequentialIndex(
                                min(1, max(0, sigma / 4)))
                        }) {
                        state.sliceMesh = m
                        // **AND THE BLOCK IT READS MUST HOLD VIRIDIS.**
                        //
                        // `sequentialIndex` emits scale slots now, so a
                        // slice drawn into a figure with no other
                        // continuous property would read whatever ramp was
                        // left there. Only set when nothing else has
                        // claimed the scale: §4 rule ③ allows one, and if a
                        // colouring already named its ramp then the slice
                        // is on that reader's scale, which is the rule
                        // working rather than a conflict.
                        if pendingScale == nil { pendingScale = Ramps.bFactor }
                        notify("slice     through \(through) at "
                               + "(\(Int(centre.x)), \(Int(centre.y)), "
                               + "\(Int(centre.z))) — \(note)")
                    } else {
                        notify("slice     through \(through): the plane lies "
                               + "outside the map, so there is nothing to "
                               + "draw — not a region of zero density")
                    }
                }
            } else {
                notify("slice     through \(through): "
                       + (failure(of: through) ?? "selects nothing"))
            }
        }

        // **`show the map` WITH NO MAP OPEN WAS SILENT IN BOTH BINARIES.**
        //
        // `scene.mapShown` with `map == nil` fell through this `if` and said
        // nothing: the CLI wrote the figure without a word and the app showed
        // no card. The rail's own `map` tool emits exactly this statement, so
        // the most likely way to produce it was a button that then appeared
        // to do nothing at all.
        //
        // Reported here rather than in either caller, because both already
        // wire `notify` — the CLI prints it and the app makes it a card — and
        // a rule kept in one of them is the divergence this whole audit is
        // about.
        if scene.mapShown, map == nil {
            notify("map       `show the map` asked for density and none is "
                   + "open. Open a CCP4, MRC or MTZ file first.")
        }
        if scene.mapShown, let map {
            // **CARVED BY DEFAULT — §2.2 decision 1.**
            //
            // *"a whole map is visual fog; default to a carve radius
            // around the selection or view."* Marc, 2026-12-12: *"it needs
            // a selection and should default to the whole structure that
            // is displayed, unless instructed otherwise."* Those are the
            // same rule, so the default target is every atom the figure is
            // drawing and `with N Å carve around <selection>` overrides
            // both the radius and the target.
            //
            // 2.0 Å because §2.2's own worked example ends "carved 2 Å
            // around the ligand".
            let xs = structure.atoms.x, ys = structure.atoms.y
            let zs = structure.atoms.z
            var carveAround = (0..<xs.count).map {
                SIMD3<Float>(xs[$0], ys[$0], zs[$0])
            }
            var carveRadius: Float = 2.0
            if let c = scene.inOrder(scene.carve, .carve).first(where: {
                $0.key.lowercased().contains("map")
            }) {
                carveRadius = c.value.radius
                if !c.value.around.isEmpty,
                   let target = atoms(of: c.value.around) {
                    carveAround = (0..<xs.count).filter(target.contains)
                        .map { SIMD3<Float>(xs[$0], ys[$0], zs[$0]) }
                }
            }
            // **SIGNED, PAIRED CONTOURS — §2.2 decision 2.**
            //
            // *"detect Fo-Fc and set +3σ green / −3σ red symmetrically
            // unasked — the most-used operation in ligand fitting,
            // currently four commands."* Marc's own table, 2026-12-12,
            // says the same: 2mFo-DFc blue at 1.0 σ, mFo-DFc green and red
            // at ±3.0 σ.
            //
            // **DETECTED, NOT ASKED FOR.** `MapKind.isResidual` has been
            // the test since `MTZ.swift` was written and nothing had ever
            // read it. The user says `show the difference map`; they do
            // not say "and also contour it at minus three and colour that
            // one red", and a crystallographer who had to would notice.
            let residual = scene.mapKind.isResidual
            // **THE HUES COME FROM `MapContourColour`, not from indices
            // counted here.** They were `hue(residual ? 4 : 7)` and
            // `hue(0)`, with `// green/blue` beside them — correct, and a
            // second opinion about what colour the density is. The legend
            // Marc asked for on 2026-12-28 draws a swatch per contour, and
            // a swatch picked independently of the mesh is the two-sources
            // defect wearing a key.
            var positiveSlot = MapContourColour.slot(
                residual ? MapContourColour.positive
                         : MapContourColour.twoFoFc)
            // **THE COLOUR A SCRIPT GAVE THE CONTOUR.** `SceneState
            // .mapColour`. Through the colour parser and the one function
            // that gives an atom's colour its slot, so `colour the map in
            // light grey` is the grey an atom would be.
            //
            // Not for a difference map: its two colours are the claim —
            // green where the model lacks density and red where it has
            // too much — and one colour over both would say less than
            // the map does. Said, rather than done to half of it.
            if let name = scene.mapColour {
                if residual {
                    notify("colour    the map in \(name) NOT APPLIED — a "
                           + "difference map is green above and red below, "
                           + "and that pair is what it says; `show the "
                           + "map` is the one contour that takes a colour")
                } else if let colour = try? ColourParser.parse(name) {
                    positiveSlot = Self.paletteIndex(for: colour, named: name)
                    notify("colour    the map in \(name)")
                } else {
                    notify("colour    the map: '\(name)' is not a colour "
                           + "I know")
                }
            }
            let negativeSlot = MapContourColour.slot(
                MapContourColour.negative)
            if let (m, contour) = MapIsosurface.mesh(
                from: map, sigmaLevel: mapSigma,
                near: carveAround, carve: carveRadius) {
                // `InterleavedMesh(_:colourFor:)` already does this
                // conversion — I was hand-rolling a vertex type that does
                // not exist. A density contour is conventionally neutral, so
                // palette 0.
                var mesh = InterleavedMesh(m,
                                           colourFor: { _ in positiveSlot })
                // The negative lobe, for a residual map only. Built from
                // the same carve and the same radius, so the two halves of
                // one claim cannot be contoured over different regions.
                if residual, let (neg, _) = MapIsosurface.mesh(
                    from: map, sigmaLevel: -mapSigma,
                    near: carveAround, carve: carveRadius),
                   neg.triangleCount > 0 {
                    let red = InterleavedMesh(neg,
                                              colourFor: { _ in negativeSlot })
                    mesh = mesh.appending(red)
                    notify("mesh      and −\(mapSigma)σ, "
                           + "\(neg.triangleCount) triangles in red — "
                           + "§2.2 decision 2 contours a residual map "
                           + "both ways without being asked")
                }
                state.mapMesh = mesh
                state.mapContour = contour.describe
                notify("mesh      the map at \(contour.describe), "
                       + "\(m.triangleCount) triangles")
                // **AND INTO THE SLOT THE APP ACTUALLY DRAWS.**
                //
                // Marc, 2026-12-12: *"'show electron density' currently
                // doesn't work."* It worked in `gawp-cli`, which is why it
                // looked like a grammar problem. It was not.
                // `state.mapMesh` had exactly ONE consumer in the whole
                // repository — `ExecuteScript.swift`, which uploads it to
                // its own `RibbonMesh` and composites it — and the app had
                // none. The mesh was built on every `show the map` in the
                // app, handed back on the scene, and dropped. Opening a
                // CCP4 file by hand drew nothing either; the fetch I added
                // first was only half the defect.
                //
                // `mapMesh` stays set, because the CLI's compositing path
                // and `TracedFigure` both read it. This ADDS the app's
                // route: the same single-slot trick `overlaySurface` uses
                // twenty lines down — one buffer, one draw, per-vertex
                // colour — so the viewport and the exported file draw the
                // same contour from the same mesh.
                mapOverlay = mesh
            } else {
                notify("mesh      the map has no contour at \(mapSigma)σ: "
                       + "σ is \(map.sigma)")
            }
        }
        if !surfaceKeys.isEmpty {
            var surfaced: [Int] = []
            // ORDERED, and LOUD on failure — the same two defects the colour
            // ramp loop had.
            //
            // `surfaced.first` below picks the surface colour, so hash order
            // chose it; and `guard … else { continue }` meant
            // `show the map as mesh` was dropped in SILENCE. The map had
            // loaded, its columns were detected and reported, and then
            // nothing was said about it at all.
            for (key, _) in scene.inOrder(surfaceKeys, .styles) {
                guard let sel = atoms(of: key) else {
                    if key.lowercased().contains("map") {
                        // TASK 4.3 — AN ISOSURFACE FROM THE VOLUME.
                        //
                        // A map is not an atom selection, so `atoms(of:)`
                        // rightly fails here. The mesh comes from the FIELD
                        // instead: `threshold − density`, which puts the
                        // contour at zero and the dense side negative — the
                        // mesher's own convention, unchanged.
                        guard let map else {
                            notify("mesh      the map: no volume was loaded. "
                                   + "`load refine.mtz as the map` first "
                                   + "(SYMMETRY_MAPS.md §2.1)")
                            continue
                        }
                        guard let (field, contour) = MapIsosurface.field(
                            from: map, sigmaLevel: mapSigma) else {
                            notify("mesh      the map has no contour: σ is "
                                   + "\(map.sigma), so no level is "
                                   + "meaningful")
                            continue
                        }
                        // BOTH SURFACES WANT THE SAME SLOT, and one silently
                        // winning is the defect shape this file has given up
                        // four times today.
                        if state.surfaceField != nil {
                            notify("mesh      the map and an atom surface "
                                   + "both asked for the surface slot; the "
                                   + "map is drawn and the atom surface is "
                                   + "not — say one or the other")
                        }
                        state.surfaceField = field
                        state.surfacePaletteIndex = 0
                        notify("mesh      the map at \(contour.describe)")
                        continue
                    } else {
                        notify("surface   \(key): "
                               + (failure(of: key) ?? "selects nothing"))
                    }
                    continue
                }
                // **THE MACROMOLECULE, NOT ITS SOLVENT.** See
                // `SurfaceCoverage`: `show atoms as surface` selected every
                // water in the file and each one became a white blob on the
                // protein. Said, because atoms a selection held and the
                // figure does not draw are otherwise a silent difference.
                let cover = SurfaceCoverage.atoms(
                    (0..<total).filter(sel.contains), in: structure)
                if cover.watersLeftOut + cover.othersLeftOut > 0 {
                    var left: [String] = []
                    if cover.watersLeftOut > 0 {
                        left.append("\(cover.watersLeftOut) water atoms")
                    }
                    if cover.othersLeftOut > 0 {
                        left.append("\(cover.othersLeftOut) ion and "
                                    + "small-molecule atoms")
                    }
                    notify("surface   \(key): built over "
                           + "\(cover.atoms.count) atoms; "
                           + left.joined(separator: " and ")
                           + " left out, because a surface covers the "
                           + "macromolecule. `show water as surface` or "
                           + "`show the ligand as surface` surfaces those.")
                }
                surfaced.append(contentsOf: cover.atoms)
                surfacedAtoms = surfaced
            }
            // The colour of a SURFACED atom, never of atom zero: a selection
            // that is not the whole molecule does not contain atom zero, and
            // `in orange` then rendered grey.
            let surfaceColour = surfaced.first { colours[$0] != 0 }
                .map { colours[$0] } ?? 0
            // THE RAYMARCHED PATH CARRIES ONE COLOUR, AND SAYS SO.
            //
            // `state.surfacePaletteIndex` is a single palette slot for the
            // whole traced surface. That is right for `show the ligand as
            // surface in orange`, which is what 4.1 was built for, and it is
            // a FALSE FIGURE for `colour the protein by hydrophobicity`: the
            // legend offers three categories and the surface is painted in
            // whichever one the first surfaced atom belongs to. Haemoglobin
            // came out uniformly greasy.
            //
            // ROUTING TO THE MESH INSTEAD WAS TRIED AND REVERTED. The mesh
            // carries per-vertex colour and the CLI draws it correctly, but
            // in the app the meshed surface does not reach the screen at all:
            // the figure became bare spheres, right colours and no surface,
            // which is worse than the wrong colour. The app loads with a
            // default cartoon, so a surface over it takes the composite
            // branch into `state.surfaceOverModel`, which ONLY THE CLI READS
            // — and the CLI reads it by rendering a second frame offscreen
            // and blending the two on the CPU, which a live `CAMetalLayer`
            // cannot do. Giving the app that composite is a renderer feature,
            // not a wiring fix, and not something to leave half-done behind
            // a silent route change.
            //
            // So the limitation is spoken instead of hidden. R2 forbids the
            // plausible wrong answer; it does not require this to be fixed
            // today, and a figure whose caveat is printed beside it is not
            // the same thing as a figure that lies.
            let surfaceColours = Set(surfaced.map { colours[$0] })
            if surfaces == .raymarch && surfaceColours.count > 1 {
                notify("surface   DRAWN IN ONE COLOUR. The colouring has "
                       + "\(surfaceColours.count) over these atoms and the "
                       + "interactive surface carries one, so the legend "
                       + "describes the atoms and NOT the surface you are "
                       + "looking at. Export the figure to get the real "
                       + "thing: the exported mesh is coloured per vertex.")
            }
            switch surfaces {
            case .raymarch:
                // TASK 4.1. The field goes to the GPU and the surface is
                // traced per pixel, so contour and carve are uniforms and a
                // drag costs one shader parameter rather than a rebuild.
                if let sdf = SurfaceBuilder.field(for: structure,
                                                  atoms: surfaced) {
                    state.surfaceField = sdf
                    // Kept so the VECTOR exporter can colour the mesh it
                    // builds at export time. Task 4.2 runs marching cubes
                    // "on export only", which means the colour has to
                    // outlive the raymarch that does not need it.
                    state.surfacePaletteIndex = surfaceColour
                    for i in surfaced where i < total { visible[i] = false }
                    notify("surface   \(sdf.brickCount) bricks, "
                           + "\(sdf.storedBytes / 1024) KB — raymarched")
                }
            case .mesh:
                // PER VERTEX, from the nearest surfaced atom.
                //
                // This was `colourFor: { _ in surfaceColour }`: one colour
                // for the entire mesh. `colour the protein by hydrophobicity`
                // therefore drew a three-entry legend over a haemoglobin
                // painted uniformly greasy, and `by chain` drew a two-chain
                // legend over a surface entirely in chain A. The shape was
                // right, which is exactly why nobody looked.
                //
                // `surfaceColour` stays as the fallback for a vertex with no
                // atom anywhere near it.
                let atomTable = structure.atoms
                let colourField = SurfaceBuilder.AtomColourField(
                    positions: surfaced.map {
                        SIMD3(atomTable.x[$0], atomTable.y[$0], atomTable.z[$0])
                    },
                    colours: surfaced.map { colours[$0] },
                    fallback: surfaceColour)
                var mesh = SurfaceBuilder.mesh(
                    for: structure, atoms: surfaced,
                    measuring: measureSurfaces,
                    colourFor: { colourField.colour(at: $0) })
                // `with 2 Å carve around the ligand` — §3's med-chem idiom.
                //
                // Clipped AFTER meshing rather than by shrinking the field,
                // because the surface must keep its shape where it survives:
                // carving the field would round the cut edge into a new
                // surface that does not exist, and a med-chem figure is read
                // for exactly that edge.
                for (key, c) in scene.inOrder(scene.carve, .carve) where surfaceKeys[key] != nil {
                    guard !c.around.isEmpty else {
                        notify("carve     \(key): `with \(c.radius) Å carve` "
                               + "names nothing to carve around — say "
                               + "`around <selection>`")
                        continue
                    }
                    guard let target = atoms(of: c.around) else {
                        notify("carve     \(c.around): "
                               + (failure(of: c.around) ?? "selects nothing"))
                        continue
                    }
                    // TRIANGLES, not vertices: carving drops faces and
                    // leaves the vertex array alone, so a vertex count
                    // reports no change and reads as a no-op.
                    let before = mesh.indices.count / 3
                    mesh = SurfaceBuilder.carve(
                        mesh, to: target.atomIndices.map {
                            SIMD3(structure.atoms.x[$0],
                                  structure.atoms.y[$0],
                                  structure.atoms.z[$0])
                        }, within: c.radius)
                    notify(String(format:
                        "carve     %@ to %.1f Å around %@ · %d → %d triangles",
                        key, c.radius, c.around, before,
                        mesh.indices.count / 3))
                }
                if mesh.vertexCount > 0,
                   let m = try? RibbonMesh(device: device),
                   m.upload(vertices: mesh.vertices, indices: mesh.indices) {
                    // A SURFACE NO LONGER EVICTS THE CARTOON.
                    //
                    // Both claimed `state.ribbon`, so `show X as cartoon`
                    // followed by `show X as surface` left only the surface —
                    // and a 50% transparent surface then blended over
                    // nothing, reporting `0 pixels blended` while the figure
                    // showed a solid surface either way.
                    //
                    // The remedy is the one the map contour already uses: its
                    // own slot, composited as a layer. `surfaceMesh` was
                    // already stored for the vector exporter, so the mesh was
                    // here all along; only the eviction had to go.
                    state.surfaceMesh = mesh
                    state.surfacePaletteIndex = surfaceColour
                    for i in surfaced where i < total { visible[i] = false }
                    if wantsPolymerStyle {
                        state.surfaceOverModel = mesh
                        // **AND IT IS DRAWN, not only handed to the vector
                        // exporter.** `surfaceOverModel` is read by
                        // `gawp-cli`, which composites two offscreen frames
                        // on the CPU — something a live `CAMetalLayer`
                        // cannot do — so in the app a surface over the
                        // default cartoon went into this slot and never
                        // reached the screen. What the reader saw was the
                        // raymarched surface in ONE colour with the atoms
                        // showing past it. Marc, 2026-11-29.
                        //
                        // Held here and appended to the polymer style's own
                        // mesh once that is built, below: same pipeline,
                        // same vertex layout, one buffer, one draw. See
                        // `RibbonMesh.append`.
                        // **A TRANSPARENT SURFACE IS NOT BAKED IN.**
                        //
                        // `overlaySurface` is appended to the polymer
                        // style's own mesh — one buffer, one draw — and
                        // that mesh is the OPAQUE pass. A surface asked
                        // for at 50% went in there and came out solid,
                        // hiding the cartoon it exists to reveal: the
                        // script said one thing and the viewport showed
                        // another, §1's own failure, photographed on
                        // 2026-12-13 with "in force: the protein as
                        // surface" beside an opaque blob.
                        //
                        // Held apart instead, for `TransparencyPass` to
                        // accumulate against the opaque depth buffer. The
                        // CPU mesh stays in `surfaceOverModel` for the
                        // vector exporter, which does not care.
                        let asked = scene.inOrder(scene.transparency, .transparency)
                            .first { surfaceKeys[$0.key] != nil }?.value
                        if let asked, asked > 0, asked < 1 {
                            transparentSurface = mesh
                            state.surfaceAlpha = 1 - asked
                        } else {
                            overlaySurface = mesh
                        }
                        notify("surface   \(mesh.vertexCount) vertices, "
                               + "\(mesh.triangleCount) triangles, "
                               + "\(SurfaceBuilder.distinctColours(in: mesh)) "
                               + "colours — drawn over the polymer style "
                               + "rather than replacing it (task 2.13)")
                    } else if let asked = scene.inOrder(scene.transparency, .transparency)
                        .first(where: { surfaceKeys[$0.key] != nil })?.value,
                        asked > 0, asked < 1 {
                        // **A SURFACE WITH NOTHING UNDER IT IS STILL
                        // TRANSPARENT.** The first version of the
                        // accumulation path only looked at the branch
                        // where a polymer style sits underneath, so
                        // `show the protein as surface, 50% transparent`
                        // on its own came out solid — the same defect
                        // that path was written to fix, two lines away
                        // from the fix. Seen in a figure, not reasoned
                        // about: it rendered identically to the opaque
                        // one, pixel for pixel.
                        transparentSurface = mesh
                        state.surfaceAlpha = 1 - asked
                    } else {
                        // The surface IS the figure, and the single slot is
                        // the cheapest way to draw it.
                        state.ribbon = m
                        state.surfaceInRibbon = true
                        // THE COLOUR COUNT IS THE GUARD. A mesh that
                        // collapsed to one colour is indistinguishable from
                        // one that was asked for one colour, in the picture
                        // and in every test that checks vertex counts. The
                        // number is read off the mesh, so it reports what
                        // will be drawn rather than what the palette holds.
                        notify("surface   \(mesh.vertexCount) vertices, "
                               + "\(mesh.triangleCount) triangles, "
                               + "\(SurfaceBuilder.distinctColours(in: mesh)) "
                               + "colours")
                    }
                }
            }
        }

        // POLYMER styles — all five, not just cartoon.
        // THE LAST POLYMER STYLE THE SCRIPT ASKED FOR.
        //
        // This read `scene.styles.values.first` — **dictionary iteration
        // order**, which Swift does not guarantee between processes because
        // it seeds its hasher per run. Which style a two-style script got was
        // therefore not guaranteed to be the same twice, in a tool whose
        // entire premise is that a script reproduces a figure.
        //
        // I could not make it vary in five runs. The dependency is still
        // wrong, and script order is also the CORRECT semantics: a script is
        // read top to bottom, so a later statement beats an earlier one —
        // which is what makes `show both as spheres` override the default
        // `show the protein as cartoon` that the loader emitted before it.
        // A POLYMER STYLE APPLIES TO WHAT THE STATEMENT SELECTED.
        //
        // This read the style and dropped the statement's object, so
        // `show residues 22 to 35 as cartoon` drew a cartoon over the WHOLE
        // chain. Measured: that statement printed `cartoon 601 samples` —
        // 76 residues' worth — while `as spheres` and `as sticks` on the same
        // selection correctly reported `residues from 22 to 35`. The polymer
        // styles were the only ones ignoring their selection.
        // **THE LAST POLYMER STYLE THAT MATCHES SOMETHING WINS.**
        //
        // This took the last polymer `show` in the script and stopped, which
        // is right for a user who typed one and wrong the moment a STYLE
        // SHEET is used: a sheet has to name both polymers to be useful
        // across structures —
        //
        //     show the protein as cartoon in toon deep blue with hatching
        //     show the nucleic acid as cartoon in toon deep blue with hatching
        //
        // — and on a protein the second matches nothing, so it won, the
        // ribbon drew no residues, and the figure fell back to SPHERES.
        // Measured on 1UBQ with the `Ink` sheet: a space-filling model where
        // the sheet says cartoon.
        //
        // An empty resolution still does not draw the whole chain — that is
        // the plausible wrong answer R2 forbids, and the comment that used to
        // sit here was right about it. What it misses is that a statement
        // matching nothing should not DELETE one that matched. Declining to
        // let a no-op erase a real instruction is not a substitution; and it
        // is said out loud either way.
        var polymerStyle: Style?
        var styledResidues: Set<Int>?
        var emptyPolymerStyles: [String] = []
        // THE DECORATIONS BELONG TO THE STATEMENT THAT SET THE STYLE.
        //
        // Not to the scene as a whole: `show the protein as cartoon` and
        // `show the nucleic acid as cartoon with base blocks` are two
        // statements, and the rule one line down is that the last polymer
        // style wins. Its decorations have to win with it, or a base option
        // would outlive the statement that asked for it.
        var polymerOptions = RibbonOptions()
        func cartoonOptions(_ st: Statement) -> RibbonOptions {
            RibbonOptions(decorations: st.modifiers
                .filter { $0.kind == .withDecoration }
                .compactMap { Decoration(decorationWord: $0.canonical) })
        }
        for line in scene.lookScript.reversed() {
            guard let st = try? Canon.parse(line), st.verb == .show,
                  let name = st.modifiers
                      .first(where: { $0.kind == .asStyle })?.operands.first,
                  let style = Style(rawValue: name),
                  style.group == .polymer else { continue }
            var residues: Set<Int>?
            if let object = st.object, let sel = resolving(object, object.text) {
                var found: Set<Int> = []
                for i in 0..<total where sel.contains(i) {
                    let r = Int(structure.atoms.residueIndex[i])
                    if r >= 0 { found.insert(r) }
                }
                residues = found
            }
            if let residues, residues.isEmpty {
                // Remember it to report, and keep looking further back.
                if let object = st.object { emptyPolymerStyles.append(object.text) }
                if polymerStyle == nil {
                    // Nothing has matched yet, so this is still the answer
                    // if nothing earlier matches either.
                    polymerStyle = style
                    styledResidues = residues
                    polymerOptions = cartoonOptions(st)
                }
                continue
            }
            polymerStyle = style
            styledResidues = residues
            polymerOptions = cartoonOptions(st)
            break
        }
        // **A RIBBON OPTION SAID ON ITS OWN IS STILL A RIBBON OPTION —
        // 2026-12-30.** The options were read from the one statement
        // that named the style, so `show the nucleic acid as cartoon
        // with base blocks` drew blocks and `show the nucleic acid with
        // base blocks` on the next line drew nothing — while the report
        // said "applied" (0.0000% of the figure against 3.4447%). The
        // script is read forwards: a polymer style starts again from its
        // own clause, and what is said after it is laid over that.
        if polymerStyle != nil {
            var later: [Decoration] = []
            for line in scene.lookScript {
                guard let st = try? Canon.parse(line), st.verb == .show
                else { continue }
                if let name = st.modifiers
                    .first(where: { $0.kind == .asStyle })?.operands.first {
                    if Style(rawValue: name)?.group == .polymer { later = [] }
                    continue
                }
                later += st.modifiers
                    .filter { $0.kind == .withDecoration }
                    .compactMap { Decoration(decorationWord: $0.canonical) }
            }
            polymerOptions.apply(later)
        }
        for name in emptyPolymerStyles where styledResidues?.isEmpty == false {
            notify("show      \(name) as a polymer style matched nothing "
                   + "here; the earlier polymer style stands")
        }
        // `surfaceKeys.isEmpty` NO LONGER GATES THIS.
        //
        // It did, so asking for a surface stopped the cartoon being BUILT —
        // which is why giving the surface its own mesh slot changed nothing
        // on its own: there was never a ribbon for it to composite over.
        if let polymerStyle {
            // Only the residues this layer is drawing. A chain break is
            // still a break, so a restricted ribbon stops where the selection
            // does rather than bridging across it.
            var ribbonResidues: Set<Int>? = styledResidues
            // **`hide` DID NOTHING TO A CARTOON, INCLUDING `hide everything`.**
            //
            // This ran only under `restrictTo`/`excluding` — the transparency
            // split's own narrowing — so a plain `hide` left every residue in
            // the ribbon. On 1BNA, `hide residues from 5 to 24` reported
            // "→ 407 atoms" and the figure still drew 178 samples and all 24
            // bases; `hide everything` reported "→ 566 atoms" and drew the
            // whole duplex. A failed `hide` is the worst statement to drop in
            // silence — the comment two hundred lines up says exactly that —
            // and this was not even a failed hide, it was one that reported
            // the right count and then had no effect on the only thing in the
            // picture.
            //
            // **`inFigure`, NOT `visible`.** By this point `visible` means
            // "draw an atom impostor", and the surface pass above has already
            // cleared it for every atom under a surface. Reading it here
            // would delete the cartoon from the commonest two-layer figure
            // there is — a transparent surface over a ribbon. `inFigure` is
            // the snapshot taken after the hides and before any style pass,
            // which is the one point where the array means "in the picture".
            var keep: Set<Int> = []
            for i in 0..<total where inFigure[i] {
                let r = Int(structure.atoms.residueIndex[i])
                if r >= 0 { keep.insert(r) }
            }
            ribbonResidues = styledResidues.map { keep.intersection($0) }
                ?? keep
            if restrictTo != nil || excluding != nil {
                var keep: Set<Int> = []
                // **`inFigure`, NOT `visible` — HERE TOO.**
                //
                // The block immediately above says why, in those words,
                // and this one went on reading `visible` anyway: the fix
                // was applied to the general path and not to the narrowed
                // path four lines below it. These two branches are the
                // same question asked twice, and only one of them had been
                // answered.
                //
                // It matters precisely when the narrowing happens, which
                // is the transparency split — the one place this branch
                // runs. Under a surface, `visible` is false for every atom
                // beneath it, so `keep` came out EMPTY, the restricted
                // ribbon had no residues, and the front layer of the split
                // drew nothing. `show the protein as cartoon` then `show
                // the protein as surface, 50% transparent` on 1CRN
                // produced a blank page carrying a legend and a scale bar:
                // 99.76% of it the ground colour, "0 pixels blended"
                // printed underneath, and the scene report above saying
                // 21,136 surface vertices and 361 cartoon samples had been
                // built. Task 2.13 — "50% surface over cartoon correct,
                // not approximate" — is the thing this broke, and the
                // comment describing the defect was written in the same
                // edit that left it here.
                for i in 0..<total where inFigure[i] {
                    let r = Int(structure.atoms.residueIndex[i])
                    if r >= 0 { keep.insert(r) }
                }
                // AND THE NARROWING ITSELF, which is what this branch is
                // for: `restrictTo`/`excluding` have already been applied
                // to `inFigure` by the split, so intersecting with the
                // statement's own selection still narrows both ways.
                ribbonResidues = styledResidues.map { keep.intersection($0) }
                    ?? keep
            }
            // **A RESIDUE DRAWN AS STICKS IS NOT ALSO DRAWN AS CARTOON.**
            //
            // Marc's ruling, 2026-12-23: *"cartoons are never displayed at
            // the same time as sticks"*. He reached it from a photograph
            // of a guanine in 1BNA — *"why is there an orange rod along
            // side the bonds highlighted with selection halos?"* — and
            // the rod is this mesh.
            //
            // Clicking a residue in the figure writes `show residue N as
            // sticks`, and nothing took that residue out of the cartoon.
            // So the base's filled ring, its sugar plate and its
            // glycosidic rung were all still drawn, in the figure colour,
            // straight over the element-coloured bonds underneath. All
            // three of the complaints in that report are this one cause:
            //
            //   · "a rod overlapping bonds" — the cartoon's rung over the
            //     sticks' own C1'-N9 bond.
            //   · "gaps where the bond corners join in the ring groups" —
            //     the sticks' cylinders showing through the plate they are
            //     inside.
            //   · "the selection halo has multiple lines; it should only
            //     be a single outer outline" — the halo traces the edge of
            //     what is marked, and what was marked was a cartoon plate
            //     AND a set of sticks occupying the same space. A single
            //     solid body has one silhouette; a body with another body
            //     inside it has as many as it has edges.
            //
            // Removing the residue from the ribbon fixes all three at
            // once, and the halo becomes one outline without the marking
            // code being touched.
            //
            // **ONLY WHERE THE TWO CLAIM THE SAME RESIDUE.** A protein as
            // cartoon with its ligand as sticks is the commonest figure
            // there is and is untouched: the ligand is not a polymer
            // residue, so it was never in this set. The opening defaults
            // say `show the small molecules as sticks` on every structure
            // that has any, and nothing about them changes.
            let inBondStyle = Self.bondStyledResidues(
                styles: scene.styles, structure: structure,
                resolving: { atoms(of: $0) })
            if !inBondStyle.isEmpty {
                let before = ribbonResidues?.count ?? 0
                ribbonResidues = (ribbonResidues ?? keep)
                    .subtracting(inBondStyle)
                let gone = before - (ribbonResidues?.count ?? 0)
                if gone > 0 {
                    notify("cartoon   \(gone) residue(s) drawn in a bond "
                           + "style are left out of the cartoon, so the "
                           + "two do not draw over each other")
                }
            }
            let geo = RibbonBuilder.build(structure,
                                          residues: ribbonResidues)
            // A RESIDUE INDEX, NOT AN ATOM INDEX.
            //
            // `RibbonMesh.build` documents its closure as "maps a RESIDUE
            // index to a palette index" and this read `colours[atom]`, an
            // atom-indexed array. Residue 0..n therefore took the colour of
            // ATOMS 0..n — which for any structure is the first few hundred
            // atoms, all in the first chain.
            //
            // It looked right on every fixture until one needed more than one
            // colour: the SARS-CoV-2 spike trimer came out monochrome under
            // `colour by chain`, because every residue index landed inside
            // chain A.
            // `RibbonResidueColour` carries the whole explanation: the
            // ribbon used to take the FIRST atom's colour, which is the
            // backbone nitrogen, which `show … as sticks` paints CPK blue.
            let residueColour = RibbonResidueColour.table(
                residueCount: structure.residues.count,
                residueIndex: structure.atoms.residueIndex,
                nameID: structure.atoms.nameID,
                atomNames: structure.atomNames,
                colours: colours)
            if let m = try? RibbonMesh(device: device),
               (try? m.build(geo, style: polymerStyle,
                             options: polymerOptions,
                             colourFor: { residue in
                   let r = Int(residue)
                   return r >= 0 && r < residueColour.count
                       ? residueColour[r] : 0
               },
                             // THE CARTOON SHOWS WHAT IS SELECTED. Until now
                             // only the atom impostors did, and the default
                             // view is a cartoon, so a click highlighted
                             // geometry nobody was drawing.
                             selectedResidue: { residue in
                   let r = Int(residue)
                   return r >= 0 && selectedResidues.contains(r)
               },
                             // **WHAT A CLICK ON THE CARTOON MEANS.**
                             // The residue's first atom, so picking a ribbon
                             // resolves to a real atom index and the click
                             // handler's existing atom → residue mapping
                             // does the rest. Without it the cartoon wrote
                             // no IDs and clicking the default view of any
                             // structure selected nothing.
                             atomFor: { residue in
                   let r = Int(residue)
                   guard r >= 0, r < structure.residues.count else { return -1 }
                   return structure.residues[r].atoms.lowerBound
               })) == true {
                state.ribbon = m
                // **THE SURFACE RIDES WITH THE CARTOON.** See the note where
                // `overlaySurface` is set: one buffer, one draw, per-vertex
                // colour, and the atoms beneath it already hidden.
                if let over = overlaySurface, over.vertexCount > 0 {
                    state.surfaceInRibbon = m.append(
                        vertices: over.vertices, indices: over.indices)
                }
                // **AND THE DENSITY, carved.** See the note where
                // `mapOverlay` is set: nothing in the app ever read
                // `state.mapMesh`, so `show the map` drew nothing there
                // however the map arrived. Sharing the slot is only
                // tolerable because §2.2 decision 1's carve keeps the
                // contour to a shell around the model instead of the
                // white thicket the whole asymmetric unit produced.
                // **AND JOINED AS LINES, NOT TRIANGLES.** Marc,
                // 2026-12-13: *"The electron density should be a fine
                // mesh, not a surface, use pymol like defaults."*
                //
                // The carve above stopped the map being a white thicket
                // around the whole asymmetric unit; it did not stop it
                // being opaque, because a solid isosurface hides the
                // model inside it however tightly it is cropped. A
                // wireframe is mostly holes, so the chain shows through
                // and the fit can be judged — which is the only reason
                // to draw density at all, and why PyMOL's `isomesh`,
                // Coot and O all draw maps this way.
                if let dens = mapOverlay, dens.vertexCount > 0 {
                    _ = m.appendLines(
                        vertices: dens.vertices,
                        lines: MapIsosurface.wireIndices(dens.indices))
                }
                // **THE CELL BOX, ON THE SAME LINE PIPELINE.** Twelve
                // edges from a, b, c, α, β and γ — the six numbers the
                // old refusal printed back to the reader while declining
                // to draw them. It rides the pipeline the density mesh
                // brought in this morning, which is the whole reason this
                // is twenty lines rather than a new pass: a wireframe is
                // a wireframe.
                if scene.unitCellShown, let cell = structure.cell {
                    let pts = cell.corners
                    var verts: [Float] = []
                    verts.reserveCapacity(pts.count
                                          * InterleavedMesh.floatsPerVertex)
                    // **SLOT 0 DREW TWELVE INVISIBLE LINES.** The first
                    // version packed 0 as the colour because slot 0 means
                    // "the style's default", and it seemed right that the
                    // box should follow the figure. The geometry reached
                    // the GPU — 8 vertices, 24 indices, the draw call
                    // issued — and the exported PNG was identical to the
                    // one without it, on a white ground and on a black
                    // one. The density mesh on the same pipeline draws
                    // perfectly, and the only difference was the slot: it
                    // asks for `PaletteSlots.hue`, an actual colour.
                    //
                    // Grey 55%, which `greySlot` resolves against the
                    // palette's own grey block, because a cell box is
                    // furniture: it has to be legible on a white ground
                    // and a dark one without competing with the molecule
                    // for attention the way a hue would.
                    let slot = Float(PaletteTexture.greySlot(percent: 55)
                                     ?? 0)
                    for p in pts {
                        // An unlit line needs no real normal.
                        verts.append(contentsOf: [p.x, p.y, p.z, slot,
                                                  0, 0, 1, 0])
                    }
                    var idx: [UInt32] = []
                    for (a, b) in UnitCell.edges {
                        idx.append(UInt32(a)); idx.append(UInt32(b))
                    }
                    _ = m.appendLines(vertices: verts, lines: idx)
                }
                state.ribbonGeometry = geo
                state.ribbonResidueColours = residueColour
                // **WHAT THE SCRIPT HID STAYS HIDDEN — 2026-12-30.** The
                // loop below hands back the atoms another statement
                // asked to draw, and handed them back unconditionally:
                // every atom under an atomic style became visible again,
                // whatever `hide` had said since. A figure opens with a
                // cartoon and `show the small molecules as sticks`, so
                // in every default figure `hide the ligand` reported
                // "hide the ligand → 31 atoms" and drew all 31, bonds
                // included — while the camera, which is fitted to what
                // the script says is in the figure, turned to frame a
                // molecule without it (20.25% of 1ATP's figure moved,
                // and none of it was the ligand going). Since
                // 2026-11-19. Nothing measured it: a `hide` was scored
                // on whether its object selected atoms.
                //
                // So what is handed back is what was visible before the
                // cartoon took its atoms away, and no more.
                let shownByTheScript = visible
                for (key, style) in scene.styles
                where Style(rawValue: style)?.group == .polymer {
                    guard let sel = atoms(of: key) else { continue }
                    for i in 0..<total where sel.contains(i) { visible[i] = false }
                }
                // BUT NOT ATOMS ANOTHER STATEMENT ASKED TO DRAW.
                //
                // A cartoon suppresses the polymer's atom impostors, which is
                // right — the ribbon IS the protein. It suppressed them for
                // the whole protein though, including the sidechains a later
                // statement had asked for as sticks.
                //
                // So §12.1's figure — `show the protein as cartoon` then
                // `show sidechains within 4.5 Å of ATP as sticks` — drew the
                // cartoon and NONE of the sidechains, and reported "0 atoms"
                // for a selection that resolves to 101. The binding site, in
                // a binding-site figure.
                //
                // **BUT NOT A SURFACE'S ATOMS.** A surface IS the
                // representation of the atoms it was built from — that is
                // why the branch that builds it hides them — and this
                // loop handed them straight back, so every figure with a
                // surface over a cartoon drew the whole molecule in
                // spheres INSIDE the surface. It cost nothing to look at
                // while surfaces were opaque, which is the only reason it
                // survived: the spheres were behind a wall. The first
                // transparent surface that actually worked showed them,
                // 2026-12-13, and the sidechain figure this loop was
                // written for is unaffected — sticks are not a surface.
                for (key, style) in scene.styles
                where Style(rawValue: style)?.group != .polymer
                   && Style(rawValue: style)?.group != .surface {
                    guard let sel = atoms(of: key) else { continue }
                    for i in 0..<total where sel.contains(i) {
                        visible[i] = shownByTheScript[i]
                    }
                }
                state.ribbonStyle = polymerStyle
                state.ribbonOptions = polymerOptions
                notify("\(polymerStyle.rawValue)   \(geo.samples.count) samples, "
                       + "\(geo.segments.count) segments")
                // THE LADDER SAYS SO IN THE LOG.
                //
                // A nucleic-acid figure now makes a second claim — that the
                // bases are drawn, and drawn from the ring atoms — and a
                // claim a figure makes should be a claim its own report
                // states. It is also the only way CI can check the ladder
                // survived a change, short of comparing pixels.
                if !geo.rungs.isEmpty, polymerOptions.bases != .hidden {
                    let purines = geo.rungs.filter { $0.ring.count == 9 }.count
                    let sugars = geo.rungs.filter { $0.sugar != nil }.count
                    // THE GAP, REPORTED. A rung that does not reach its
                    // strand is the defect Marc saw, and the figure's own
                    // report is where a claim like "attached" belongs — it
                    // is also the only way CI can check it without comparing
                    // pixels. Measured as the distance from each rung's
                    // start to the nearest point on the drawn path, which is
                    // zero by construction and therefore worth printing: if
                    // it is ever not zero, the construction broke.
                    var gap: Float = 0
                    for rung in geo.rungs {
                        let start = geo.attachment(rung,
                                                   bases: polymerOptions.bases)
                        gap = max(gap, simd_distance(
                            start, geo.onBackbone(start,
                                                  residue: rung.residueIndex)))
                    }
                    // The ribose is only filled in the one mode that
                    // fills it, so only that mode claims it.
                    let ribose = polymerOptions.bases == .filled
                        ? " + \(sugars) ribose" : ""
                    notify(String(format:
                        "ladder    %d bases %@%@ (%d purine, %d pyrimidine), "
                        + "joined to the strand, widest gap %.3f Å",
                        geo.rungs.count, polymerOptions.bases.describing,
                        ribose, purines, geo.rungs.count - purines, gap))
                }
            }
        }

        // EVERY STYLE THAT DRAWS BONDS, not just `sticks`.
        //
        // `lines` and `ball and stick` both have a `bondRadius` and neither
        // reached this filter, so both fell back to plain spheres — three of
        // §10's "all fourteen styles" were one picture under three names.
        let stickKeys = scene.styles.filter {
            Style(rawValue: $0.value)?.bondRadius != nil
        }
        // **AN ATOM IS DRAWN IN THE LAST ATOMIC STYLE THAT NAMED IT —
        // 2026-12-30.**
        //
        // A figure opens with `show the small molecules as sticks`. Every
        // key with a bond style was gathered here whatever was said
        // afterwards, so `show the ligand as spheres` — a different key,
        // over the same atoms — was reported "spheres the ligand — full
        // van der Waals radii" and drawn as the sticks it already was:
        // 0.0000% of the figure changed. Only a statement that reused the
        // default's own words (`show the small molecules as spheres`)
        // could replace it.
        //
        // Nothing measured it, because a `show … as …` was scored on
        // whether its object resolved. Found by looking at the picture a
        // sphere scale was supposed to have changed.
        //
        // The styles are walked in the order they were written and the
        // last atomic one to select an atom owns it. A polymer style
        // does not take an atom back: `show the protein as cartoon` over
        // side chains in sticks leaves the sticks, as it always has.
        var lastAtomic = [Style?](repeating: nil, count: attrs.atomCount)
        var openingMetals = [Bool](repeating: false, count: attrs.atomCount)
        for (key, name) in scene.inOrder(scene.styles, .styles) {
            guard let st = Style(rawValue: name), st.group == .atomic,
                  let sel = atoms(of: key) else { continue }
            for i in sel.atomIndices where i < attrs.atomCount {
                lastAtomic[i] = st
                openingMetals[i] = SceneState.key(
                    key, isOrExcludesFrom: Self.openingMetalsKey)
            }
        }
        //
        // **AND A LONE ION UNDER STICKS STAYS A BALL**, which is how every
        // figure with a metal in it has opened since 2026-12-14 (below:
        // "A BALL, NOT A FULL SPHERE"). The opening `show the metals as
        // spheres` is a later sphere style over atoms the sticks line
        // also names, and by the rule above it would now take them — and
        // put a 2 Å manganese beside 0.18 Å sticks in every default
        // figure (0.2157% of 1ATP's, measured). That is a change to the
        // look of the program, not a repair, and it is not made here: an
        // atom with no bond anywhere in the structure, selected by a
        // stick key, is still gathered with the sticks and drawn as
        // their ball.
        let everyBond = BondInference.infer(structure)
        let lone = Set(everyBond.bondless(among: 0..<attrs.atomCount,
                                          atomCount: attrs.atomCount))
        //
        // That is the OPENING line's look and nobody else's. `show the
        // manganese as spheres`, `show the metal ions as spheres` and
        // PyMOL's `show spheres, name MN` name the same atoms under
        // other words, and they are the script asking for spheres: they
        // get them. Told apart by the key, because the opening line is
        // the one sentence that is written for the author.
        func sticksOwn(_ i: Int) -> Bool {
            guard i < attrs.atomCount else { return false }
            if lastAtomic[i]?.bondRadius != nil { return true }
            return lone.contains(i)
                && (lastAtomic[i] == nil || openingMetals[i])
        }
        if !stickKeys.isEmpty {
            var stickAtoms: Set<Int32> = []
            for key in stickKeys.keys.sorted() {
                guard let sel = atoms(of: key) else {
                    // LOUD: a stick selection that cannot resolve would
                    // otherwise just contribute nothing, and the figure would
                    // be short of sticks with no line to say why.
                    notify("sticks    \(key): "
                           + (failure(of: key) ?? "selects nothing"))
                    continue
                }
                var added = 0
                var taken = 0
                for i in sel.atomIndices where visible[i] {
                    guard sticksOwn(i) else { taken += 1; continue }
                    stickAtoms.insert(Int32(i))
                    added += 1
                }
                notify("sticks    \(key) → \(added) atoms"
                       + (taken > 0 ? " (\(taken) more were given another "
                          + "style by a later statement)" : ""))
            }
            let table = everyBond.restricted(to: stickAtoms)
            if table.bonds.count > 0,
               let b = try? BondGeometry(device: device,
                                         bondCount: table.bonds.count) {
                // The thinnest bond any stick-ish style asked for, so
                // `lines` is a line (0.02) and `sticks` a stick (0.18).
                var bondRadius = BondGeometry.defaultRadius
                for (_, name) in scene.styles {
                    guard let st = Style(rawValue: name),
                          let r = st.bondRadius else { continue }
                    bondRadius = min(bondRadius, r)
                }
                // **THE SCRIPT'S OWN RADIUS WINS**, and is said: `show
                // atoms with stick radius 0.3`. One number for every
                // bond, which is what this function has always drawn.
                if let asked = scene.stickRadius {
                    bondRadius = asked
                    notify("sticks    radius \(asked) Å, as the script "
                           + "asks — every stick in the figure")
                }
                b.write(structure: structure, bonds: table,
                        radius: bondRadius, colourIndices: colours)
                state.bonds = b
                notify("sticks    \(table.bonds.count) bonds")
            }
            // STICKS ARE NOT SPHERES.
            //
            // The cylinders were drawn and the atom impostors stayed at full
            // van der Waals radius, so `show the ligand as sticks` rendered a
            // cluster of fat spheres with the bonds buried inside them —
            // which reads as a space-filling model, a different claim about
            // the molecule entirely.
            //
            // The atoms are kept rather than hidden: they cap the cylinders
            // and round the joints, which is what every viewer draws and what
            // stops a bent chain showing daylight at its elbows. They are
            // just shrunk to the bond radius.
            //
            // **A LONE ION CAPS NOTHING.**
            //
            // The shrink above is justified entirely by the cylinders it
            // serves. An atom with NO BONDS has no cylinder to cap and no
            // elbow to round, so shrinking it to 0.18 Å does not make it a
            // joint — it deletes it. KcsA's three potassiums, which are the
            // entire point of 1BL8, were caught by the opening default
            // `show the small molecules as sticks` and rendered as nothing:
            // zero pixels, measured, while the log cheerfully reported
            // "spheres the metals — full van der Waals radii". The label
            // sat correctly on an atom that was not there, which is what
            // Marc reported on 2026-12-14: *"the metal label on K 403 ...
            // is displaced and not on the metal"*.
            //
            // It was on the metal. There was no metal.
            //
            // So a bondless atom keeps the radius the sphere pass gave it.
            // Water is unaffected: it is not in `the small molecules`, and
            // where a script does name it `waterRadius` has already sized
            // it, above, and that is the radius kept here.
            var kept = 0
            for key in stickKeys.keys {
                guard let sel = atoms(of: key) else { continue }
                // **ON SHOW ONLY.** The bond table above is restricted to
                // the visible stick atoms, so a hidden atom has no bond in
                // it — and `hide ATP` was answered “33 atom(s) have no
                // bonds — drawn as spheres” about a figure that drew two
                // (2027-01-01). The count was of what was hidden.
                let selected = (0..<attrs.atomCount).filter {
                    sel.contains($0) && visible[$0] && sticksOwn($0)
                }
                let spared = Set(table.bondless(among: selected,
                                                atomCount: attrs.atomCount))
                kept += spared.count
                for i in selected {
                    if lastAtomic[i] == .ballAndStick {
                        // **A BALL AND STICK HAS BALLS.** Its atoms were
                        // shrunk to the stick's joint like any other —
                        // 0.18 Å beads on 0.12 Å bonds — while the report
                        // said "0.28 of van der Waals, with bonds". Now
                        // they are that, or the scale the script asked
                        // for (`show atoms with sphere scale 0.4`).
                        let z = structure.atoms.elementZ[i]
                        let ball = scene.sphereScale
                            ?? Style.ballAndStick.sphereRadiusScale ?? 0.28
                        pr[i * 4 + 3] = Element.radius(z: z) * ball
                    } else if spared.contains(i) {
                        // **A BALL, NOT A FULL SPHERE.**
                        //
                        // Keeping the van der Waals radius made the point
                        // — the ion was drawn — and made it too loudly: a
                        // potassium at 2.75 Å beside sticks of 0.18 Å is
                        // the largest thing in the figure. `TracedBondsTests`
                        // measured it: `show the small molecules as sticks`
                        // on a file with bondless ions covered so many
                        // pixels WITHOUT its bonds that the bonds no longer
                        // added half as much again.
                        //
                        // 0.28 of van der Waals is the ball-and-stick
                        // scale `Style` already defines, and an atom that
                        // cannot be bonded is exactly what ball-and-stick
                        // draws as a ball. Visible, larger than the sticks
                        // around it, and not the subject.
                        //
                        // Or the scale the script asks for: `show atoms
                        // with sphere scale 1` is how an ion is drawn at
                        // its full radius, and says so.
                        let z = structure.atoms.elementZ[i]
                        let ball = scene.sphereScale
                            ?? Style.ballAndStick.sphereRadiusScale ?? 0.28
                        pr[i * 4 + 3] = Element.radius(z: z) * ball
                    } else {
                        // The joint is the stick's own radius, or two
                        // cylinders meet in a bead (or a notch).
                        pr[i * 4 + 3] = scene.stickRadius
                            ?? BondGeometry.defaultRadius
                    }
                }
            }
            if kept > 0 {
                notify("sticks    \(kept) atom(s) have no bonds — drawn as "
                       + "spheres, because a stick with no cylinder to cap "
                       + "is not drawn at all")
            }
        }

        // COINCIDENT GEOMETRY IS REPORTED, BECAUSE IT IS AMBIGUOUS BY
        // CONSTRUCTION.
        //
        // `show everything as sticks` followed by `show the protein as
        // cartoon` draws cylinders along the same bonds the ribbon already
        // covers. A reviewer cannot tell which is which, and neither can the
        // author a month later.
        //
        // It is also the only place in the renderer that is not
        // bit-reproducible: at a coplanar tie the rasteriser's winner varies
        // between runs. Measured on 1ATP it is 3 bytes of 3,313,540 — one or
        // two pixels on two scanlines of 788 — and disjoint selections are
        // byte-identical across every run. Nothing scientific changes, but
        // §6 promises replay gives an identical figure, so the honest thing
        // is to name the one case where "identical" means "to within a
        // rasterisation tie".
        var polymerCovered = Set<Int>()
        for (key, style) in scene.inOrder(scene.styles, .styles)
        where Style(rawValue: style)?.group == .polymer {
            if let sel = atoms(of: key) {
                polymerCovered.formUnion((0..<total).filter(sel.contains))
            }
        }
        if !polymerCovered.isEmpty {
            for (key, style) in scene.inOrder(scene.styles, .styles)
            where Style(rawValue: style)?.group == .atomic {
                guard let sel = atoms(of: key) else { continue }
                let both = polymerCovered.filter(sel.contains).count
                guard both > 0 else { continue }
                notify("overlap   \(style) on \(key) covers \(both) atoms a "
                       + "polymer style already draws — the two are "
                       + "coincident, and a tie between them is the one thing "
                       + "a replay may rasterise differently")
            }
        }

        for (key, style) in scene.styles {
            guard let st = Style(rawValue: style), !st.isRenderable else {
                continue
            }
            state.undrawable.append(style)
            notify("style     \(style) on \(key) NOT DRAWN in v1")
        }

        // **THE TRANSPARENT SURFACE, UPLOADED WHEREVER IT CAME FROM.**
        //
        // This lived inside the branch that builds a polymer style's mesh,
        // so `show the protein as surface, 50% transparent` with no
        // cartoon under it reached this far with the mesh in hand and
        // nothing to draw it from — a blank page, found by rendering one.
        // Both branches that can set it are above; this is below both.
        if let clear = transparentSurface, clear.vertexCount > 0,
           let sm = try? RibbonMesh(device: device),
           sm.upload(vertices: clear.vertices, indices: clear.indices) {
            state.transparentSurface = sm
        }
        geometry.write(visible: visible)
        // **HOW MANY ATOMS THE IMPOSTOR PASS ACTUALLY DRAWS.**
        //
        // Not `visiblePoints.count`, which is built from `inFigure` and is
        // the camera's set — it holds the atoms under a surface on purpose,
        // so a click can resolve to one. This is the draw list, and it is
        // the only number that answers "are there spheres in the picture".
        state.drawnAtoms = visible.filter { $0 }.count
        // **`hiddenAtoms` IS SET FROM `inFigure`, NOT FROM HERE.**
        //
        // It was set from this mask, one line below `drawnAtoms`, on the
        // reasoning that two numbers from one mask cannot disagree. They
        // cannot -- but `visible` has stopped meaning "in the figure" by
        // this point: the comment directly above says so, and this is the
        // IMPOSTOR DRAW LIST. A cartooned protein draws no spheres, so
        // every residue in it counted as hidden and the eye's question
        // was answered by which atoms happen to be balls.
        //
        // See where `inFigure` is taken: right after the hides and before
        // any style, the one point at which the array means what was
        // asked for.
        state.hiddenAtoms = hiddenNow

        // ANNOTATION.md §7 — the model-honesty texture.
        //
        // Computed from the mmCIF ALONE, which is §7's whole constraint: no
        // network, no reference sequence, no curation. What the file does not
        // determine is reported as not determinable rather than guessed.
        let flagged = ModelHonesty.analyse(structure)
        if !flagged.isEmpty {
            var textures = [HonestyTexture](repeating: .none, count: total)
            var residueTexture = [HonestyTexture](
                repeating: .none, count: structure.residues.count)
            for f in flagged {
                guard f.residueIndex >= 0,
                      f.residueIndex < residueTexture.count else { continue }
                // A residue can carry several flags; the first that maps to a
                // texture wins, in the ENUM's order, so the choice is stable
                // rather than dependent on Set iteration order.
                for flag in HonestyFlag.allCases where f.flags.contains(flag) {
                    let t = ModelHonesty.texture(for: flag)
                    if t != .none { residueTexture[f.residueIndex] = t; break }
                }
            }
            for i in 0..<total {
                let r = Int(structure.atoms.residueIndex[i])
                guard r >= 0, r < residueTexture.count else { continue }
                textures[i] = residueTexture[r]
            }
            geometry.write(honesty: textures)

            // §1: NOTHING CHANGES STATE WITHOUT A SCRIPT LINE, and that
            // applies to automatic behaviour most of all. A texture appearing
            // in a figure with nothing to explain it would be exactly the
            // unexplained mark §7 exists to prevent.
            let summary = ModelHonesty.summarise(flagged)
            for (flag, n) in summary.counts.sorted(by: { $0.value > $1.value })
            where ModelHonesty.texture(for: flag) != .none {
                notify("model     \(n) residue(s) \(flag.label) → "
                       + "\(ModelHonesty.texture(for: flag))")
            }
        }
        geometry.write(colourIndices: colours)
        // The outline's own input. See `selectedAtoms`: the app wrote this
        // and the renderer did not, so every figure the CLI exported came
        // out with no selection outline on it.
        geometry.write(selectedIndices: selectedAtoms)

        // Framed on the atoms' bounding sphere — half a box diagonal over-pads
        // a protein, which is not a cube.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        state.visiblePoints.reserveCapacity(total)
        // **A SIZE THE SCRIPT ASKS FOR DOES NOT MOVE THE CAMERA.** The
        // frame is fitted to every atom's drawn radius, cartoon atoms
        // included, and that radius carries the figure's one sphere
        // scale — so `show atoms with sphere scale 0.5` on a kinase with
        // two metal ions re-framed the whole protein (10.96% of the
        // figure, of which the spheres were a sliver; the same number
        // with and without a ligand in spheres, which is what gave it
        // away). The camera is framed as the styles alone would have had
        // it, and the size changes the spheres. Water keeps its own
        // radius, which the scale never touched.
        func framingRadius(_ i: Int, _ v: PositionRadius) -> Float {
            guard sphereScale != styleSphereScale, sphereScale > 0
            else { return v.radius }
            let own = Element.radius(z: structure.atoms.elementZ[i])
            guard abs(v.radius - own * sphereScale) < 1e-4
            else { return v.radius }
            return own * styleSphereScale
        }
        for (i, v) in attrs.positionRadius.enumerated()
        where i < total && inFigure[i] {
            lo = simd_min(lo, SIMD3(v.x, v.y, v.z))
            hi = simd_max(hi, SIMD3(v.x, v.y, v.z))
            state.visiblePoints.append(
                SIMD4(v.x, v.y, v.z, framingRadius(i, v)))
        }
        // **AND THE SET REACHES THE STATE**, so a click on a surface can
        // resolve to the atom beneath it. It was local to this function and
        // used for framing alone, which is why clicking a surface picked
        // nothing: the one piece of information needed to answer the click
        // was computed, used once and dropped.
        state.surfacedAtoms = surfacedAtoms
        // **AND THE COPIES ARE PART OF THE FIGURE**, so the camera frames
        // them.
        //
        // `visiblePoints` held the asymmetric unit alone and the camera
        // frames on it, so a figure drawing instances framed ONE of them:
        // the crystal packing ran off all four edges with ribbons cut
        // mid-strand, and a biological dimer framed one monomer. Found by
        // looking at the first symmetry figure rather than at its numbers —
        // the geometry was right and the picture was wrong.
        //
        // Pre-existing: the assembly path has drawn instances since its own
        // gap was closed, and nothing framed them. The mates only made it
        // visible, because a crystal has copies on every side and a dimer
        // has one.
        if let instances = state.instances, instances.count > 1 {
            let asu = state.visiblePoints
            state.visiblePoints.reserveCapacity(asu.count * instances.count)
            for t in instances.transforms where !t.isIdentity {
                for p in asu {
                    let m = t.apply(x: p.x, y: p.y, z: p.z)
                    state.visiblePoints.append(SIMD4(m.x, m.y, m.z, p.w))
                }
            }
        }
        // The surface reaches a probe radius past the atoms under it.
        if !surfacedAtoms.isEmpty {
            let probe = SurfaceBuilder.Parameters().probeRadius
            let set = Set(surfacedAtoms)
            var k = 0
            for (i, _) in attrs.positionRadius.enumerated()
            where i < total && inFigure[i] {
                if set.contains(i) { state.visiblePoints[k].w += probe }
                k += 1
            }
        }
        // A script that hid everything still has to produce a camera.
        if state.visiblePoints.isEmpty {
            for (i, v) in attrs.positionRadius.enumerated() where i < total {
                lo = simd_min(lo, SIMD3(v.x, v.y, v.z))
                hi = simd_max(hi, SIMD3(v.x, v.y, v.z))
                state.visiblePoints.append(
                    SIMD4(v.x, v.y, v.z, framingRadius(i, v)))
            }
        }
        // **THE CELL BOX JOINS THE EXTENT, not the orientation.** See
        // `framingPoints`.
        //
        // LAST, after everything that can still change `visiblePoints`:
        // the surface's probe widening, which is how a surface figure is
        // framed around the surface rather than the atoms under it, and
        // the empty-scene fallback above. A copy taken before either would
        // have silently undone it — a tight frame on a surface, or an
        // empty extent for a script that hid everything.
        state.framingPoints = state.visiblePoints
        if scene.unitCellShown, let cell = structure.cell {
            state.framingPoints.append(contentsOf: cell.corners.map {
                SIMD4($0.x, $0.y, $0.z, 0)
            })
        }
        state.centre = (lo + hi) * 0.5
        var r2: Float = 0
        for p in state.visiblePoints {
            r2 = max(r2, simd_length_squared(
                SIMD3(p.x, p.y, p.z) - state.centre))
        }
        state.radius = max(r2.squareRoot(), 1)
        return state
    }
}

public enum SceneRenderError: Error {
    case noGeometry
}
