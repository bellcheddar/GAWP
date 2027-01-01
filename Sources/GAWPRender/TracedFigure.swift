// TracedFigure.swift — `with shadows`, for both binaries.
//
// `with shadows` routes to tier C, which path-traces. `gawp-cli` has done it
// since v1.1 item 4; the app accepted the decoration and drew the figure
// without shadows, SILENTLY — `reportUnrunVerbs` covers verbs and `show … with
// shadows` is a `show`, so nothing noticed the modifier it could not honour.
//
// The rules below are the CLI's and are moved rather than rewritten. Each was
// paid for:
//
// - **The traced figure must match the script.** The first version built the
//   tracer from every atom in the file, so `hide water` and `show the protein
//   as cartoon` traced a space-filling model WITH the waters in it. It looked
//   like a fine figure and was not the one the script described.
//
// - **Visibility is BIT-PACKED.** Reading it as bytes compiled, ran, and
//   traced 76 atoms of 602 — the first 76, not the visible ones. The count
//   happened to equal ubiquitin's residue count, which is the kind of
//   coincidence that sends you hunting a selection bug that is not there.
//
// - **A cartoon is REFUSED, not traced.** Tier C draws spheres. Tracing the
//   atoms under a ribbon hands back a space-filling model under the name of a
//   ribbon, which is the substitution R2 forbids. A warning above a wrong
//   figure is still a wrong figure, and it is the one a reader keeps.
import Foundation
import Metal
import GAWPData
import GAWPStyle
import GAWPGrammar

public enum TracedFigure {

    public enum Refusal: Error, Sendable, Equatable, CustomStringConvertible {
        case deviceCannotTrace
        /// Styles tier C cannot draw, named.
        case untraceableStyles([String])
        /// Things in the figure tier C does not draw, in words.
        case cannotTrace([String])
        case nothingVisible
        /// A cartoon was asked for and no ribbon mesh reached the tracer.
        case ribbonNotBuilt

        public var description: String {
            switch self {
            case .deviceCannotTrace:
                "this device cannot ray trace, so `with shadows` cannot be drawn"
            case .untraceableStyles(let names):
                "\(names.sorted().joined(separator: ", ")) cannot be traced "
                + "here — tier C traces a surface from its triangle mesh, "
                + "opaque, and this one is transparent or was not meshed. "
                + "Tracing the atoms underneath it would hand back a "
                + "space-filling model under the name of a surface. Export "
                + "without shadows for those."
            case .cannotTrace(let what):
                "this figure has \(what.joined(separator: ", and ")), "
                + "which tier C does not draw. Traced, the figure would "
                + "be missing it under a script that asks for it. Export "
                + "without shadows for this figure."
            case .nothingVisible:
                "nothing visible to trace — the script hides everything, or "
                + "asks only for a representation tier C cannot draw"
            case .ribbonNotBuilt:
                "the figure asks for a cartoon and no ribbon mesh was built, "
                + "so there is nothing to trace but the atoms underneath it "
                + "— which would be a different figure under the same name"
            }
        }
    }

    /// True when the script asks for shadows anywhere.
    public static func wanted(_ scene: SceneState) -> Bool {
        scene.decorations.values.contains {
            $0.contains("shadows") || $0.contains("ambient occlusion")
        }
    }

    /// **THE LIGHTING THE SCENE'S OWN SENTENCES ASK FOR.**
    ///
    /// `with ambient occlusion` is `Lighting.ambientOnly` — shape read by
    /// occlusion with no key light at all. That mode has worked since §6
    /// and could be reached only through the CLI's `--lighting` flag, so
    /// the app, which has no flags, could never ask for it; and the
    /// grammar refused the phrase, though `Decoration.ambientOcclusion`
    /// carries it and the completions offer it.
    ///
    /// Here rather than in any one caller, because THREE paths trace —
    /// the CLI, the app's export and the live viewport — and a lighting
    /// chosen in one of them is a figure that changes when you export it.
    public static func lighting(_ scene: SceneState) -> Lighting {
        var asked: Set<String> = []
        for set in scene.decorations.values { asked.formUnion(set) }
        if asked.contains("ambient occlusion") { return .ambientOnly }
        // **`with rim lighting`, and the three others §11 named and gave
        // no sentence to.** The decoration word is the mode's own name
        // followed by `lighting`, so `three point lighting` finds
        // `Lighting(rawValue: "three point")` and nothing else has to
        // know the list. A mode added to §6 arrives here for free.
        for word in asked where word.hasSuffix(" lighting") {
            let name = String(word.dropLast(" lighting".count))
            if let l = Lighting(rawValue: name) { return l }
        }
        return .threePoint
    }

    /// **THE STYLES TIER C WILL NOT DRAW, named once.**
    ///
    /// `render` refuses these and says so. The LIVE view had the same rule
    /// written only in a doc comment — "Returns false when the figure asks
    /// for something tier C will not draw, a surface, say" — and no code, so
    /// it traced a surface figure as the ATOMS UNDERNEATH IT: lumpy van der
    /// Waals spheres standing in for a solvent-excluded surface, which is
    /// precisely the substitution `render` refuses by name a few lines down.
    ///
    /// Returning the names rather than a Bool so the caller can say which
    /// style it is refusing, and so there is one owner of the rule instead
    /// of two that drift.
    ///
    /// **A MESHED SURFACE IS TRACED, since 2026-12-01.** The refusal was
    /// written when the viewport's surface was a raymarched field with "no
    /// triangle buffer here to hand the tracer". Since 1a29705 the app
    /// meshes it and puts the triangles in `ribbon`, the very buffer tier C
    /// already builds its triangle structure from — so the refusal was
    /// rastering a figure for a reason that had stopped being true, and the
    /// viewport said "raymarched rather than built from triangles" about a
    /// surface built from triangles.
    ///
    /// What is still refused, because each would still be a substitution:
    ///   * a surface that is NOT in the ribbon buffer (`surfaceInRibbon`
    ///     false: the raymarched path, or a mesh that never reached it) —
    ///     tracing would show the atoms underneath;
    ///   * a TRANSPARENT surface — tier C's triangles are opaque, and a
    ///     solid surface under a script that says 50% is a different figure.
    public static func untraceable(_ scene: SceneState,
                                   state: SceneGPUState?) -> [String] {
        let surfaces = scene.styles.filter {
            Style(rawValue: $0.value)?.group == .surface
        }
        guard !surfaces.isEmpty else { return [] }
        let transparent = surfaces.keys.contains {
            (scene.transparency[$0] ?? 0) > 0
        }
        if state?.surfaceInRibbon == true, !transparent { return [] }
        return Array(Set(surfaces.values))
    }

    /// **EVERYTHING ELSE THE RASTERISER DRAWS AND TIER C DOES NOT.**
    ///
    /// Written on 2026-12-01 by reading what the raster `draw` is handed
    /// and the tracer is not, after the bonds turned out to be missing from
    /// every traced figure and the surface had been found the same way a
    /// week before. Each of these was being traced as a figure WITHOUT the
    /// thing, with nothing said:
    ///
    ///   * TRANSPARENCY. The tracer's geometry is opaque, so `50%
    ///     transparent` sticks or cartoon traced solid.
    ///   * INSTANCES. A biological assembly or symmetry mates are instance
    ///     transforms on the raster path; the tracer's structure holds one
    ///     copy, so a trimer traced as its asymmetric unit.
    ///   * A MATERIAL. Tier C shades every surface the same matte way, so
    ///     `in glossy` or a `toon` style sheet traced as matte.
    ///   * A MAP: the contour, a slice, or a raymarched field are layers of
    ///     their own that never reach the tracer.
    ///
    /// Refused by name until they are traced, which is what was already
    /// done for a surface. One owner, asked by the export and the viewport.
    public static func obstacles(_ scene: SceneState,
                                 state: SceneGPUState?) -> [String] {
        var out = statedObstacles(scene)
        if let n = state?.instances?.count, n > 1 {
            out.append("\(n) copies of the structure (an assembly or "
                       + "symmetry mates)")
        }
        if state?.mapMesh != nil || state?.sliceMesh != nil
            || (state?.surfaceField != nil && state?.surfaceInRibbon != true
                && untraceable(scene, state: state).isEmpty) {
            out.append("a density map")
        }
        return out
    }

    /// The obstacles a SCRIPT states, with no built scene to ask: the half
    /// of `obstacles` that can be evaluated for a prefix of a script.
    static func statedObstacles(_ scene: SceneState) -> [String] {
        var out: [String] = []
        if scene.transparency.values.contains(where: { $0 > 0 }) {
            out.append("a transparent selection")
        }
        let materials = Set(scene.materials.values
            .compactMap { Material(rawValue: $0) }
            .filter { $0 != .matte }.map(\.rawValue))
        if !materials.isEmpty {
            out.append("the \(materials.sorted().joined(separator: " and ")) "
                       + "material")
        }
        return out
    }

    /// What to do with a figure whose script asks for shadows.
    public enum Verdict: Equatable, Sendable {
        /// Nothing is in the way.
        case trace
        /// Something tier C cannot draw was asked for AFTER the shadows
        /// were: the figure is rastered, and the reasons are said.
        case raster([String])
        /// Shadows were asked for with the obstacle already there: the two
        /// cannot both be drawn and the author is told so.
        case refuse([String])
    }

    /// **A LATER STATEMENT BEATS AN EARLIER ONE, here as everywhere.**
    ///
    /// `obstacles` refused every figure that had one, and the first figure
    /// it refused was one whose author had never asked to trace anything:
    ///
    ///     load 1ubq
    ///     hide water
    ///     use the Ink style
    ///
    /// The loader's default opens every structure `as cartoon with
    /// shadows`; the Ink sheet then restyles it `in toon`. The CLI exited 1
    /// on a toon figure because of a `with shadows` the default had written,
    /// and the gate's own stylisation stage was the figure. A default exists
    /// to make an unstyled figure look good, and must never turn an explicit
    /// style into a failure.
    ///
    /// The default cannot be told from a request by WHO wrote it: it is a
    /// line in the script, deliberately, and a saved script replays it as
    /// any other line. It can be told by WHERE it is. The script is read top
    /// to bottom and the default is written at the load, so anything the
    /// author states comes after it. So:
    ///
    ///   * an obstacle stated AFTER the last `with shadows` wins: the figure
    ///     is rastered, with a notice naming what could not be traced;
    ///   * a `with shadows` stated with the obstacle already in the script —
    ///     in the same statement or a later one — is a request for two
    ///     things that cannot both be drawn, and is refused by name.
    ///
    /// This holds for an author's own `with shadows` too, and should: `show
    /// the protein as cartoon with shadows` followed by `use the Ink style`
    /// is a change of mind, read the way every other pair of statements is.
    ///
    /// An obstacle that only the built scene knows about (an assembly's
    /// instances, a map's mesh) is not attributed to a line, and yields to
    /// raster: of the two honest outcomes that is the one that still
    /// produces the figure.
    /// True when the script asked for shadows with the obstacle ALREADY
    /// in the figure — the author insisting, rather than inheriting.
    ///
    /// **`verdict` answers this question too, and only for obstacles it can
    /// name in advance.** A refusal raised inside `render` is one it could
    /// not: `verdict` returned `.trace`, the trace began, and the whole
    /// figure in front of the renderer said otherwise. The caller still has
    /// to decide whether that refusal is the author's own contradiction or
    /// a default's, and it is the same question with the same answer — so
    /// it is the same scan, factored out rather than guessed at again.
    ///
    /// `with shadows` on the statement itself, after the transparency is
    /// stated, is insisting. The opening default carries `with shadows`
    /// before any of the author's lines have run, so it never is.
    public static func insistedOnShadows(_ scene: SceneState) -> Bool {
        var prefix = SceneState()
        var atShadows: SceneState?
        for line in scene.script {
            guard let st = try? Canon.parse(line) else { continue }
            _ = prefix.apply(st)
            // A request for shadows above a `use the opening look` was
            // taken back with everything else; the default that follows
            // asks again if it is going to.
            if OpeningLookStatement.names(st) { atShadows = nil }
            let asks = st.modifiers.contains {
                // `without shadows` contains `shadows`; it does not ask.
                $0.kind == .withDecoration
                    && $0.canonical.contains("shadows")
                    && !$0.canonical.hasPrefix("without ")
            }
            if asks { atShadows = prefix }
        }
        guard let then = atShadows else { return false }
        return !statedObstacles(then).isEmpty
            || !untraceableStated(then).isEmpty
    }

    public static func verdict(_ scene: SceneState,
                               state: SceneGPUState?) -> Verdict {
        let blocked = untraceable(scene, state: state)
            + obstacles(scene, state: state)
        guard !blocked.isEmpty else { return .trace }
        // Where shadows were last asked for.
        var prefix = SceneState()
        var atShadows: SceneState?
        for line in scene.script {
            guard let st = try? Canon.parse(line) else { continue }
            _ = prefix.apply(st)
            // A request for shadows above a `use the opening look` was
            // taken back with everything else; the default that follows
            // asks again if it is going to.
            if OpeningLookStatement.names(st) { atShadows = nil }
            let asks = st.modifiers.contains {
                // `without shadows` contains `shadows`; it does not ask.
                $0.kind == .withDecoration
                    && $0.canonical.contains("shadows")
                    && !$0.canonical.hasPrefix("without ")
            }
            if asks { atShadows = prefix }
        }
        // No statement asks: the request came from outside the script
        // (`--trace`), which is as explicit as a request gets.
        guard let then = atShadows else { return .refuse(blocked) }
        let already = !statedObstacles(then).isEmpty
            || !untraceableStated(then).isEmpty
        return already ? .refuse(blocked) : .raster(blocked)
    }

    /// A transparent surface, from the script alone. The other way a
    /// surface is untraceable — no mesh — is the built scene's to say.
    static func untraceableStated(_ scene: SceneState) -> [String] {
        scene.styles.filter {
            Style(rawValue: $0.value)?.group == .surface
                && (scene.transparency[$0.key] ?? 0) > 0
        }.map(\.value)
    }

    /// Why, in the words a notice can print.
    public static func untraceableReason(_ scene: SceneState,
                                         state: SceneGPUState?) -> String {
        let transparent = scene.styles.contains {
            Style(rawValue: $0.value)?.group == .surface
                && (scene.transparency[$0.key] ?? 0) > 0
        }
        return transparent
            ? "which is transparent here, and tier C traces opaque triangles"
            : "which has no triangle mesh in this figure for it to trace"
    }

    /// Path-traces the scene, or refuses with a reason.
    ///
    /// `camera` keeps its ORIENTATION and loses its projection: tier C is a
    /// perspective tracer, and building a fresh camera here gave a traced
    /// figure framed on a bounding sphere and pointed down whichever axis the
    /// coordinates were deposited in, while the raster figure from the SAME
    /// script was oriented and framed on its screen extents. Two images of
    /// one script that did not agree about where the camera was.
    public static func render(scene: SceneState,
                              state: SceneGPUState,
                              renderer: ImpostorRenderer,
                              camera: Camera,
                              /// **WHETHER TO RE-FRAME, or to keep where
                              /// the caller put the camera.**
                              ///
                              /// This always re-framed, which is right
                              /// when the camera arrived straight from
                              /// `orient` and wrong the moment a script
                              /// said where to look. `look at the ligand`
                              /// moved the caller's camera onto the ATP,
                              /// this copy threw that away and framed the
                              /// whole structure, and the figure came out
                              /// at the old zoom carrying a scale bar
                              /// drawn for the new one: 5 Å printed on a
                              /// 20 Å view.
                              ///
                              /// Measured on 1ATP: the ink bounding box
                              /// was identical with and without
                              /// `look at the ligand` — 956 by 624 px
                              /// both times — and 629 pixels differed,
                              /// every one of them in the scale bar.
                              reframe: Bool = true,
                              width: Int, height: Int,
                              samples: Int = 64,
                              bounces: Int = 3,
                              denoise: Bool = true,
                              lighting: Lighting = .threePoint,
                              /// **THE GROUND THE SCRIPT ASKED FOR.**
                              ///
                              /// `renderTraced` has taken a background
                              /// since tier C was written and nothing ever
                              /// passed one, so every traced figure came
                              /// out on the default white — including one
                              /// whose script said `colour the background
                              /// black`. The raster path reads `ground`
                              /// and obeys, which is how this survived:
                              /// the two paths drew different figures from
                              /// one statement, and which you got depended
                              /// on whether anything in the scene stopped
                              /// the trace. A density map stops it, so the
                              /// same script traced white without a map
                              /// and rastered black with one — the pair
                              /// that found this.
                              background: SIMD3<Float> = SIMD3(1, 1, 1))
        throws -> (frame: ImpostorRenderer.Frame, atoms: Int, triangles: Int,
                   bonds: Int) {
        guard let tracer = try? RayTracedTierC(device: renderer.device) else {
            // Reported, never worked around. Falling back to the raster path
            // would hand back a different image under the same request.
            throw Refusal.deviceCannotTrace
        }
        // **CARTOONS ARE TRACED NOW, and surfaces still are not.**
        //
        // This used to refuse `.polymer` as well, on the true premise that
        // tier C drew only spheres. That made `with shadows` inapplicable to
        // the DEFAULT STYLE and therefore to most figures anyone draws. The
        // acceleration structure now carries the ribbon's own triangles, so
        // a traced cartoon is the cartoon on screen rather than the
        // space-filling substitute the comment at the top of this file
        // forbids.
        //
        // A surface is traced FROM ITS OWN TRIANGLES when they are in the
        // ribbon buffer, and refused by name when they are not or when it
        // is transparent. `untraceable` is the one owner of that rule, so
        // the export and the viewport cannot disagree about it.
        let refused = Self.untraceable(scene, state: state)
        guard refused.isEmpty else {
            throw Refusal.untraceableStyles(refused)
        }
        let blocked = Self.obstacles(scene, state: state)
        guard blocked.isEmpty else { throw Refusal.cannotTrace(blocked) }
        // A polymer style with no ribbon mesh would trace as bare atoms,
        // so it is refused rather than silently substituted.
        let wantsPolymer = scene.styles.contains {
            Style(rawValue: $0.value)?.group == .polymer
        }
        if wantsPolymer, (state.ribbon?.indexCount ?? 0) < 3 {
            throw Refusal.ribbonNotBuilt
        }
        let n = state.geometry.atomCount
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: max(n * 4, 1))
        // ONE GATHER, shared with the viewport: `RayTracedTierC.build(from:)`
        // takes the spheres, the palette, the ribbon AND the bonds. This
        // function used to walk the scene itself, as the app did, and
        // neither walk looked at `state.bonds`.
        let traced = try tracer.build(from: state)
        // A CARTOON HAS NO VISIBLE SPHERES, and that is not "nothing
        // visible" — the ribbon is the figure. Only a scene with no
        // spheres, no triangles and no bonds is actually empty.
        guard traced.atoms > 0 || traced.triangles > 0 || traced.bonds > 0
        else { throw Refusal.nothingVisible }
        var traceCam = camera
        // **PERSPECTIVE UNLESS THE SCRIPT ASKED OTHERWISE.** This line
        // read `= false` since 2026-11-22, so a traced figure was in
        // perspective whatever the camera said — and the camera a figure
        // is handed says orthographic by default, which is why it could
        // not simply be believed. `statedProjection` is what the script
        // said, and the tracer's rays are unprojected from the matrix, so
        // parallel ones need nothing else.
        traceCam.isOrthographic = camera.statedProjection == .orthographic
        // FRAMED ON THE RIBBON WHEN THERE ARE NO VISIBLE ATOMS. A cartoon's
        // `visiblePoints` is empty, and framing on an empty set points the
        // camera at the origin with nothing in shot.
        // `state.framingPoints` is `visiblePoints` plus the drawn
        // furniture that must be inside the frame — the cell box. The
        // empty test stays on `visiblePoints`, because a cartoon with a
        // cell box shown has eight corners and no atoms, and falling back
        // to the ribbon is still the right answer there.
        var framingPoints = state.visiblePoints.isEmpty
            ? (state.ribbonGeometry?.samples.map {
                   SIMD4($0.position.x, $0.position.y, $0.position.z, 1)
               } ?? []) + state.framingPoints.suffix(
                   state.framingPoints.count - state.visiblePoints.count)
            : state.framingPoints
        // AND THE ATOMS A SURFACE COVERS, which are hidden and so are in
        // neither list: a surface-only figure would otherwise be framed on
        // nothing at all, and a surface over a cartoon on the cartoon's
        // spline, which the surface stands a probe radius outside.
        if state.surfaceInRibbon {
            for i in state.surfacedAtoms where i >= 0 && i < n {
                framingPoints.append(SIMD4(pr[i * 4], pr[i * 4 + 1],
                                           pr[i * 4 + 2], pr[i * 4 + 3]))
            }
        }
        if reframe {
            traceCam.frame(points: framingPoints,
                           aspect: Float(width) / Float(max(height, 1)))
        } else {
            // **THE CALLER'S VIEW, with only the projection changed.**
            //
            // An orthographic camera at distance d shows a half-height of
            // d·tan(fov/2); a perspective one shows the same half-height
            // at the target plane. So the scale is already right and only
            // the clipping planes have to be re-derived, from how far the
            // geometry reaches either side of where the camera is looking.
            var span: Float = 1
            var nearest: Float = 0
            // The camera looks along -forward; `eye - target` is the
            // direction "towards the viewer", which is what counts as in
            // front. Taken from the camera's own derived properties so
            // this cannot disagree with the projection.
            let toward = traceCam.eye - traceCam.target
            for p in framingPoints {
                let v = SIMD3(p.x, p.y, p.z) - traceCam.target
                span = max(span, (v * v).sum().squareRoot() + max(p.w, 0))
                // How far this point stands IN FRONT of the target, along
                // the view axis.
                let along = (v.x * toward.x + v.y * toward.y
                             + v.z * toward.z)
                    / max((toward * toward).sum().squareRoot(), 1e-6)
                nearest = max(nearest, along + max(p.w, 0))
            }
            // **STAND BACK BY THE HALF-DEPTH**, which is what `frame` does
            // for a perspective camera and the reason it cannot simply be
            // skipped. Under perspective the near face of a deep scene
            // projects larger than its middle, so a view that fits exactly
            // at the target plane clips whatever is closer: the ligand
            // this was framed on came out cut off at the top edge.
            traceCam.distance += nearest
            traceCam.nearPlane = max(0.01, traceCam.distance - span * 2)
            traceCam.farPlane = traceCam.distance + span * 4
        }
        let image = try renderer.renderTraced(
            tracer, camera: traceCam, width: width, height: height,
            samples: samples, bounces: bounces, denoise: denoise,
            lighting: lighting, background: background)
        // **AND THE TRACED FRAME CARRIES ids AND depth, which it did not.**
        //
        // `renderTraced` returns `ids: [], depth: []` — the path tracer
        // accumulates colour and has no rasteriser to fill either buffer.
        // Every consumer that asks what is at a pixel therefore got nothing,
        // and each one fails the same silent way: §3's four stylisation
        // passes guard on `depth.count >= width * height` and return 0, so
        // `with a wash`, `with hatching`, `with halftone` and `with flat
        // colour` ALL reported their own success having touched no pixel.
        //
        // It mattered little while tracing was opt-in. On 2026-11-29 the
        // loader began emitting `with shadows` into every script, which made
        // the empty buffers the DEFAULT and §3 dead on arrival. Shipped that
        // way in 1.47 (47); found by asking why a wash softened 0 pixels.
        //
        // **THE GUIDES COME FROM `traceCam`, NOT THE EXPORT CAMERA.** The
        // trace reframes a perspective copy of the camera (above), so depth
        // rendered from the caller's orthographic `camera` would be a
        // plausible buffer describing a DIFFERENT image — every pass would
        // then soften and ink the wrong pixels, which is worse than zero. A
        // raster pass over the same geometry with the same camera at the same
        // size is aligned by construction. One sample: nothing here is
        // looked at, only which atom is nearest and how far away it is.
        let guides = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: state.ribbon, instances: state.instances,
            camera: traceCam, width: width, height: height,
            samples: 1)
        let withGuides = ImpostorRenderer.Frame(
            width: image.width, height: image.height,
            colour: image.colour, ids: guides.ids, depth: guides.depth)
        // THE TRIANGLES ARE REPORTED TOO. A traced cartoon has no visible
        // atoms, so the run said "0 atoms traced" beside a finished figure —
        // true, and an exact description of the pure-white image the same
        // line described an hour earlier.
        return (withGuides, traced.atoms, traced.triangles, traced.bonds)
    }
}
