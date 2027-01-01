// ViewStatements.swift — the camera, read back out of the script.
//
// **THE LANGUAGE HAD NO VERB FOR THE CAMERA AT ALL**, which is what this
// file is here to fix the other half of. Measured on 2026-11-25 before
// anything was built: `view from the front`, `set the view to front` and
// `orbit the view by 30 degrees` were all refused, and only `look at NOUN`
// and `spin` recorded anything about where the author was standing. So a
// saved script reproduced every part of a figure EXCEPT its orientation —
// and for a binding-site figure the orientation IS the figure. INTERFACE.md
// §1 promises a script that regenerates the picture; for orientation it
// could not keep that promise.
//
// **ONE WALK, SHARED.** The CLI had a `look at` block and the app had its
// own, written separately, and the comment in the app's copy says why that
// is dangerous: "a script and the viewport disagreeing about where `look at
// the ligand` points would be a figure that cannot be reproduced from its
// own script". Both copies then handled `fromDirection` and neither handled
// anything else. Four camera statements arriving at once is three more
// chances for the two to diverge, so there is one walk and both call it.
//
// **IN SCRIPT ORDER, which the old code was not.** Both copies took the LAST
// `look at` and ignored every earlier line. That is right for two `look at`s
// — the second is the user changing their mind — and wrong the moment a
// `turn` follows one: `look at the ligand` then `turn the view 90 degrees
// about y` means frame the ligand and then turn, and taking only the last
// camera statement would have dropped the framing.
import Foundation
import simd
import GAWPGrammar

public enum ViewStatements {

    /// Whether a statement says anything about the camera.
    ///
    /// Exposed because the app has to know which lines to re-apply when the
    /// script changes, and a second list of verbs there would drift from
    /// this one.
    public static func isCameraStatement(_ st: Statement) -> Bool {
        switch st.verb {
        case .lookAt, .turn, .save, .pan, .zoom, .clip: return true
        case .use: return viewName(of: st) != nil
        default: return false
        }
    }

    /// The view a `use` statement names, or nil if it names a style sheet.
    ///
    /// `use the Elora style` and `use the closed view` are the same verb with
    /// the same literal object, so the two are told apart by the noun the
    /// phrase ends in — which is also how a reader tells them apart.
    /// The angle in `40° perspective`, `40 degree perspective` — a view
    /// name that is a field of view and not somewhere saved.
    public static func fieldOfView(named name: String) -> Float? {
        var words = name.lowercased().split(separator: " ").map(String.init)
        guard words.last == "perspective" else { return nil }
        words.removeLast()
        if words.count == 2, ["degree", "degrees", "°"].contains(words[1]) {
            words.removeLast()
        }
        guard words.count == 1 else { return nil }
        var number = words[0]
        if number.hasSuffix("°") { number.removeLast() }
        guard !number.isEmpty,
              number.allSatisfy({ $0.isNumber || $0 == "." }),
              let angle = Float(number) else { return nil }
        return angle
    }

    static func degrees(_ angle: Float) -> String {
        angle == angle.rounded() ? String(Int(angle))
                                 : String(format: "%.1f", angle)
    }

    public static func viewName(of st: Statement) -> String? {
        guard st.verb == .use, case .literal(let text, _)? = st.object else {
            return nil
        }
        var words = text.split(separator: " ").map(String.init)
        guard words.last?.lowercased() == "view" else { return nil }
        words.removeLast()
        if words.first?.lowercased() == "the" { words.removeFirst() }
        let name = words.joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    /// The name a `save the view as NAME` statement gives it.
    public static func savedName(of st: Statement) -> String? {
        guard st.verb == .save else { return nil }
        // **NOT `save the session as yesterday`**, which is a file and not a
        // camera. `save` took only `the view` until 2026-11-27, so this
        // asked no question about the object — and with the session added it
        // would have stored the camera under the session's name and the
        // session would never have been written at all. A new noun under an
        // existing verb silently reuses that verb's executor.
        if case .noun(let n) = st.object, n.entity == .session { return nil }
        return st.modifiers.first(where: { $0.kind == .asName })?
            .operands.first
    }

    /// The names `save the view as …` gave, in the order they were given;
    /// a name saved twice is listed once, where it was first said. What
    /// `show the views` reports.
    public static func savedNames(_ statements: [Statement]) -> [String] {
        var names: [String] = []
        for st in statements {
            guard let name = savedName(of: st), !names.contains(name)
            else { continue }
            names.append(name)
        }
        return names
    }

    /// The camera's view matrix as sixteen numbers, row by row — what
    /// `show the view matrix` reports. simd stores columns; a reader
    /// expects rows.
    public static func rows(of m: simd_float4x4) -> [Float] {
        (0..<4).flatMap { r in (0..<4).map { c in m[c][r] } }
    }

    /// **Every camera statement in the script, applied in order.**
    ///
    /// **`spheres` RESOLVES A NOUN AND THE WALK DOES THE FRAMING.**
    ///
    /// Resolving a noun to atoms needs a structure and a selection engine,
    /// neither of which belongs in a camera walk, so the caller supplies
    /// that. The framing itself is here, and that split is not stylistic:
    /// the first version took a `frame` closure that moved the camera, which
    /// Swift refuses outright — "overlapping accesses to 'camera', but
    /// modification requires exclusive access" — because the camera is
    /// already `inout`. Returning the points instead keeps one writer.
    ///
    /// nil means the noun resolved to nothing, which is reported rather than
    /// passed over: a `look at` that selects nothing would otherwise leave
    /// the camera where it was while the script claimed a framing the figure
    /// does not have.
    ///
    /// Returns one line per statement applied, for the CLI's report and the
    /// app's instruments. An empty return means the script says nothing
    /// about the camera, which is the common case and not a failure.
    @discardableResult
    /// **`padding` IS NOT DECORATION, IT IS THE CHROME.**
    ///
    /// The app's panels sit OVER the drawable, so the part of the viewport
    /// nobody is standing in front of is smaller than the window.
    /// `Engine.fitVisible` has framed the load against that visible box
    /// since 1.60 — it passes the visible aspect and the extra room as
    /// padding — and this walk did not, so it framed to the full drawable
    /// with `frame`'s own 6%. Two framings in one app, and the one an
    /// explicit `look at` reached was the one that left the figure partly
    /// behind the sequence panel and hanging off the top.
    ///
    /// Measured on 1HHO at 1440x900: without `look at the protein` the
    /// molecule sits inside the frame with the bar reading 10 Å; with it,
    /// the same molecule in the same window was clipped on all four edges
    /// and the bar read 5 Å.
    ///
    /// The defaults are the no-chrome case, which is what `gawp-cli` has:
    /// an exported figure has no panels over it, so it frames to the whole
    /// page and these two arguments do not apply to it.
    /// `fit` is for `look at`: see `Camera.Fit`. A view somebody can drag
    /// wants the sphere so that no later turn clips the figure; a file wants
    /// what is in front of the camera now. The caller knows which it is
    /// making and this function cannot.
    public static func apply(_ script: [String], to camera: inout Camera,
                             aspect: Float = 4.0 / 3.0,
                             padding: Float = 0.06,
                             fit: Camera.Fit = .thisOrientation,
                             spheres: (ObjectPhrase) -> [SIMD4<Float>]?,
                             observe: ((Statement) -> Void)? = nil)
        -> [String] {
        var said: [String] = []
        var saved: [String: Camera] = [:]
        for line in script {
            guard let st = try? Canon.parse(line) else { continue }
            // **EVERY STATEMENT, NOT ONLY THE CAMERA'S.**
            //
            // The walk reads the WHOLE script and acts on the camera verbs,
            // so it is the only place that knows what the script had already
            // said by the time a `look at` ran. `the selection` needs
            // exactly that, and before this hook existed nothing supplied
            // it: see `SelectionBinding`.
            //
            // Called before the switch, so a `look at the selection` sees
            // the selects that precede it and not the ones that follow.
            observe?(st)
            switch st.verb {
            case .lookAt:
                // `look along the x axis` — an ABSOLUTE orientation, and no
                // object to frame. Handled before the framing branch
                // because it shares the verb and shares nothing else.
                // **`look along the long axis of the protein`**,
                // 2026-12-31. The thing's own axis: the direction its
                // atoms are most spread in. The camera looks down it with
                // the next-longest direction across the page, and frames
                // the thing, since an axis nobody is looking at the end
                // of is no view of anything.
                if let a = st.modifiers.first(where: { $0.kind == .alongAxis }),
                   a.operands.count == 2, a.operands[0] == "long" {
                    let target = a.operands[1]
                    guard let object = try? Canon.parse("select " + target)
                              .object,
                          let points = spheres(object), points.count >= 3,
                          let axes = PrincipalAxes(points)
                    else {
                        said.append("look along the long axis of \(target) "
                            + "NOT DONE — \(target) selects "
                            + "too little to have an axis")
                        continue
                    }
                    camera.look(alongDirection: axes.long, across: axes.across)
                    camera.frame(points: points, aspect: aspect,
                                 padding: padding,
                                 minimumHalfExtent: Camera.lookAtMinimumExtent,
                                 fit: fit)
                    said.append("look along the long axis of \(target) — "
                        + String(format: "%.1f Å long, %.1f Å across",
                                 axes.length, axes.width))
                    continue
                }
                if let a = st.modifiers.first(where: { $0.kind == .alongAxis }),
                   let axis = a.operands.first {
                    camera.look(along: axis)
                    said.append("look along the \(axis) axis")
                    continue
                }
                guard let object = st.object else { continue }
                guard let points = spheres(object) else {
                    said.append("look at \(object.text) selects nothing")
                    continue
                }
                // **THE DIRECTION FIRST, THE FRAMING SECOND.** Turning the
                // camera changes which extents face the screen, so a figure
                // framed before the turn is framed for a view it is no
                // longer showing. Both call sites used to frame, turn and
                // frame again to get this right; here it is simply in the
                // right order once.
                if let d = st.modifiers.first(where: { $0.kind == .fromDirection }),
                   let name = d.operands.first {
                    camera.look(from: name)
                    said.append("look at \(object.text) from the \(name)")
                } else {
                    said.append("look at \(object.text)")
                }
                // Framed the way the default view is framed, on the SCREEN
                // extents. `frame(on:in:)` fits a bounding sphere, which
                // left `look at the ligand` small in a wide margin while
                // the default view filled the frame — two framings in one
                // tool, and the worse one reached by an explicit statement.
                // **WITH ROOM AROUND IT.** `look at residue 10 of chain A`
                // used to fill the window with one glycine: the framing is
                // exact and the picture is useless, because what the reader
                // needs is where residue 10 is. 8 Å of half-extent is about
                // a residue and its neighbours — below that the camera
                // stops closing in, and for anything bigger than a small
                // ligand nothing changes at all.
                camera.frame(points: points, aspect: aspect,
                             padding: padding,
                             minimumHalfExtent: Camera.lookAtMinimumExtent,
                             fit: fit)
            case .turn:
                guard let angle = st.modifiers
                        .first(where: { $0.kind == .byAngle })?
                        .operands.first.flatMap(Float.init),
                      let axisOperands = st.modifiers
                        .first(where: { $0.kind == .aboutAxis })?.operands,
                      let axis = Camera.axis(axisOperands) else {
                    // A `turn` with no axis is not a rotation about a
                    // default: it is a statement the parser should not have
                    // produced, and guessing y would make a future spelling
                    // a silent quarter turn.
                    continue
                }
                camera.turn(byDegrees: angle, about: axis)
                said.append("turn \(angle)° \(Camera.axisPhrase(axis))")
            case .pan:
                // **RELATIVE, WITH AN AMOUNT — 2026-12-30.** The view is
                // what moves: along x the camera goes right, so the
                // figure sits further left; along y it goes up; along z
                // it backs away from what it is looking at. Said in the
                // report both ways round, because `move` means the model
                // in one viewer and the camera in another, and a reader
                // should not have to know which this is.
                if let m = st.modifiers
                       .first(where: { $0.kind == .byDistanceAlong }),
                   m.operands.count == 2, let d = Float(m.operands[0]) {
                    let amount = String(format: "%.1f", abs(d))
                    switch m.operands[1] {
                    case "x":
                        camera.target += camera.right * d
                        said.append("pan \(m.operands[0]) Å along x — the "
                            + "view moved \(d > 0 ? "right" : "left"), so "
                            + "the figure sits \(amount) Å further "
                            + (d > 0 ? "left" : "right"))
                    case "y":
                        camera.target += camera.up * d
                        said.append("pan \(m.operands[0]) Å along y — the "
                            + "view moved \(d > 0 ? "up" : "down"), so "
                            + "the figure sits \(amount) Å "
                            + (d > 0 ? "lower" : "higher"))
                    case "z":
                        // The camera cannot pass what it is looking at.
                        let wanted = camera.distance + d
                        guard wanted > 0.5 else {
                            said.append("pan \(m.operands[0]) Å along z "
                                + "NOT DONE — the camera is "
                                + String(format: "%.1f", camera.distance)
                                + " Å from what it is looking at, and "
                                + "cannot move through it")
                            continue
                        }
                        camera.zoom(factor: wanted / camera.distance)
                        said.append("pan \(m.operands[0]) Å along z — the "
                            + "camera is now "
                            + String(format: "%.1f", camera.distance)
                            + " Å from what it is looking at")
                    default:
                        continue
                    }
                    continue
                }
                // **ABSOLUTE, so replaying cannot drift.** The operands are
                // the target in the structure's own coordinates, which is
                // what makes a pan reproducible from the script rather than
                // approximately recoverable.
                guard let m = st.modifiers.first(where: { $0.kind == .toPoint }),
                      m.operands.count == 3,
                      let x = Float(m.operands[0]),
                      let y = Float(m.operands[1]),
                      let z = Float(m.operands[2]) else { continue }
                camera.target = SIMD3(x, y, z)
                said.append("pan to \(m.operands.joined(separator: " "))")
            case .zoom:
                // **`zoom the view by 0.8` — THE RELATIVE FORM, 2026-12-19.**
                //
                // Same `zoom(factor:)` call as the absolute below, and the
                // factor convention is already the right one: that line
                // computes `new / current`, which for `by 0.8` IS the
                // operand. So a script's `zoom in` and a wheel notch move
                // the camera and its clip planes through one code path.
                if let f = st.modifiers
                    .first(where: { $0.kind == .byFactor })?
                    .operands.first.flatMap(Float.init), f > 0 {
                    camera.zoom(factor: f)
                    said.append("zoom by \(f)×")
                    continue
                }
                guard let m = st.modifiers
                        .first(where: { $0.kind == .toDistance }),
                      let d = m.operands.first.flatMap(Float.init),
                      d > 0 else { continue }
                // Through `zoom(factor:)` rather than by setting `distance`,
                // so the clip planes move with it exactly as they do for a
                // wheel or a pinch. Setting the distance alone is what left
                // the canvas blank past 2.5× out until this morning.
                camera.zoom(factor: d / max(camera.distance, 0.0001))
                said.append("zoom to \(m.operands[0]) Å")
            case .clip:
                if st.object?.text.lowercased() == "nothing" {
                    // Said even when there was no slab to take off: a
                    // line answered with silence looks ignored.
                    said.append(camera.slab == nil
                        ? "clip nothing — the view was not clipped"
                        : "clip nothing — the slab is off")
                    camera.slab = nil
                    continue
                }
                // **`clip the view to the ligand`: A SLAB THAT HOLDS IT**,
                // 2026-12-31. The slab is centred on what the camera
                // looks at and has no position of its own (`Camera.Slab`
                // says why), so the camera is turned to look at the
                // thing — its direction and its distance kept, nothing
                // re-framed — and the slab is as thick as the thing is
                // wide: the sphere that holds it, so that no later turn
                // cuts into it.
                if let target = st.modifiers
                       .first(where: { $0.kind == .toTarget })?
                       .operands.first {
                    guard let object = try? Canon.parse("select " + target)
                              .object,
                          let points = spheres(object), !points.isEmpty
                    else {
                        said.append("clip to \(target) NOT DONE — "
                            + "\(target) selects nothing")
                        continue
                    }
                    var centre = SIMD3<Float>(repeating: 0)
                    for p in points { centre += SIMD3(p.x, p.y, p.z) }
                    centre /= Float(points.count)
                    var radius: Float = 0
                    for p in points {
                        let d = SIMD3(p.x, p.y, p.z) - centre
                        radius = max(radius, (d * d).sum().squareRoot() + p.w)
                    }
                    let thickness = max(2 * radius,
                                        Camera.Slab.minimumThickness)
                    camera.target = centre
                    camera.slab = Camera.Slab(thickness: thickness)
                    said.append("clip to \(target) — the view is centred "
                        + "on it, in a slab "
                        + String(format: "%.1f", thickness) + " Å thick")
                    continue
                }
                guard let m = st.modifiers
                        .first(where: { $0.kind == .toDistance }),
                      let t = m.operands.first.flatMap(Float.init),
                      t > 0 else { continue }
                // **AFTER ANY `look at` IN THE SAME SCRIPT, by position.**
                //
                // `frame` clears the slab (Marc's `slabOnLookAt: "clear"`),
                // and these statements are applied in script order, so a
                // `clip` line written after a `look at` survives and one
                // written before it does not. That is the same rule as every
                // other camera line here — a later statement wins — and it
                // is why the app WITHDRAWS the clip line on a re-frame
                // instead of leaving a dead one above it.
                camera.slab = Camera.Slab(thickness: t)
                said.append("clip to \(m.operands[0]) Å")
            case .save:
                guard let name = savedName(of: st) else { continue }
                // The two names a saved view cannot have, or `use the
                // orthographic view` would mean two things.
                if Camera.Projection(viewNamed: name) != nil {
                    said.append("no view is saved as \(name): that is the "
                        + "name of a projection, and `use the "
                        + "\(name.lowercased()) view` asks for it")
                    continue
                }
                if fieldOfView(named: name) != nil {
                    said.append("no view is saved as \(name): that is a "
                        + "field of view, and `use the \(name) view` asks "
                        + "for it")
                    continue
                }
                saved[name] = camera
                said.append("save the view as \(name)")
            case .use:
                guard let name = viewName(of: st) else { continue }
                // **A PROJECTION, NOT A PLACE.** The camera stays where it
                // is and the rays change: parallel, so a thing is the same
                // size near and far and a distance can be compared across
                // the picture; or converging on the eye.
                // **A FIELD OF VIEW IS A PERSPECTIVE'S.** `use the 40°
                // perspective view`: PyMOL's `set field_of_view`, whose
                // own view is in perspective unless told otherwise. In
                // parallel rays the angle changes nothing that can be
                // seen, so asking for one asks for perspective too — and
                // the line says so, because a projection nobody named is
                // how a figure ends up compared with one it cannot be
                // compared with.
                if let angle = fieldOfView(named: name) {
                    guard Camera.fieldOfViewRange.contains(angle) else {
                        said.append("use the \(name) view NOT APPLIED — a "
                            + "field of view is between "
                            + "\(Int(Camera.fieldOfViewRange.lowerBound))° "
                            + "and "
                            + "\(Int(Camera.fieldOfViewRange.upperBound))°, "
                            + "top of the picture to bottom")
                        continue
                    }
                    camera.setFieldOfView(angle)
                    camera.use(.perspective)
                    said.append("use the \(name) view — perspective, "
                        + "\(degrees(angle))° from the top of the picture "
                        + "to the bottom; what is looked at stays the size "
                        + "it was. `use the orthographic view` goes back "
                        + "to parallel rays")
                    continue
                }
                if let projection = Camera.Projection(viewNamed: name) {
                    camera.use(projection)
                    said.append(projection == .orthographic
                        ? "use the orthographic view — parallel rays: a "
                          + "thing is the same size near and far"
                        : "use the perspective view — rays that meet at "
                          + "the eye: a nearer thing is larger")
                    continue
                }
                guard var c = saved[name] else {
                    // **LOUD, because the alternative is a no-op.** `use the
                    // closed view` before any `save the view as closed` is a
                    // typo or a reordered script, and leaving the camera
                    // where it is would make the figure silently wrong in
                    // the one way a reader cannot check.
                    said.append("no view called \(name) has been saved")
                    continue
                }
                // A saved view is where the camera was, and the projection
                // is the figure's: going back to a view does not undo it.
                c.statedProjection = camera.statedProjection
                c.isOrthographic = camera.isOrthographic
                camera = c
                said.append("use the \(name) view")
            default:
                continue
            }
        }
        return said
    }
}

import GAWPData

/// **KEEPS `the selection` BOUND WHILE THE CAMERA WALK RUNS.**
///
/// Marc's item 1 list named three defects in the DNA figure and this is a
/// fourth, found while photographing it: a script reading
///
///     select residue 4 of chain A
///     look at the selection
///
/// left the camera exactly where it was, and `gawp-cli` said why —
/// *"not applied — `look at the selection` — nothing in this structure is
/// called 'the selection'"*.
///
/// **THE SELECT HAD RUN. THE RESOLVER COULD NOT SEE IT.** Every caller of
/// `apply` built a `SelectionEngine(structure:)` of its own, fresh, purely
/// to answer noun questions for the camera — three of them, in `GAWPApp`'s
/// `applyCamera` and in the CLI's script and single-line paths. A fresh
/// engine has nothing bound, and `the selection` is a BOUND name: it is
/// written by `binding(selectionTo:)` when a `select` executes, and that
/// execution happens somewhere else entirely.
///
/// So the statement parsed, canonicalised, was accepted, was written into
/// the script by ⌘J and by ⌥⌘F's submit, and did nothing. GAWP's commonest
/// defect — correct code reachable from one path and not the others — with
/// the twist that here the two paths are the executor and the camera, and
/// only one of them had ever been given the binding.
///
/// **WHY THE GATE WAS GREEN.** The ⌥⌘F check asserts the sentence pair is
/// WRITTEN (`… select … | look at the selection`). A sentence being written
/// is not a camera moving, and nothing downstream compared the two.
///
/// This type is the binding the walk needed, in one place so the three
/// callers cannot drift: `spheres` answers the noun questions, `observe`
/// goes to `apply`'s per-statement hook and rebinds on every `select`. The
/// two share one engine, which is why they are one object and not two
/// closures a caller could pass half of.
public final class SelectionBinding {

    private let structure: Structure
    private var engine: SelectionEngine

    public init(_ structure: Structure) {
        self.structure = structure
        self.engine = SelectionEngine(structure: structure)
    }

    /// Resolve a noun to the spheres the camera frames, or nil for a noun
    /// that names nothing — which `apply` reports rather than passes over.
    public func spheres(_ object: ObjectPhrase) -> [SIMD4<Float>]? {
        guard let sel = try? engine.resolve(object), sel.count > 0 else {
            return nil
        }
        return Camera.spheres(of: Array(sel.atomIndices), in: structure)
    }

    /// **REBINDS ON A `select`, AND ONLY ON A `select`.**
    ///
    /// `binding(selectionTo:)` exists separately from
    /// `binding(pronounsTo:)` precisely so this word cannot be bound by
    /// accident from an antecedent — Marc's ruling, after `colour the
    /// selection in red` answered with whatever was last coloured. The
    /// same discipline here: a `colour` or a `show` names atoms and does
    /// not select them, so neither moves this binding.
    public func observe(_ st: Statement) {
        guard st.verb == .select, let object = st.object,
              let sel = try? engine.resolve(object), sel.count > 0 else {
            return
        }
        engine = engine.binding(selectionTo: sel)
    }
}


/// The directions a set of atoms is most spread in: the first, and the
/// next at right angles to it. `look along the long axis of …`.
///
/// Found by power iteration on the covariance of the centres, which for
/// a 3×3 symmetric matrix converges in a few dozen steps and needs no
/// library. **THE SIGN IS FIXED, because an axis has none**: each
/// direction is turned so its largest component is positive, so the same
/// atoms give the same view on every run and on both surfaces.
// Internal: `ViewStatements.apply` is its one caller, and a public type no
// other module mentions is what `ReachabilityTests` exists to refuse.
struct PrincipalAxes: Sendable {
    let long: SIMD3<Float>
    let across: SIMD3<Float>
    /// The extent of the atoms along `long`, radii included, in Å.
    let length: Float
    /// And along `across`.
    let width: Float

    init?(_ spheres: [SIMD4<Float>]) {
        guard spheres.count >= 3 else { return nil }
        var mean = SIMD3<Double>(repeating: 0)
        for p in spheres { mean += SIMD3(Double(p.x), Double(p.y), Double(p.z)) }
        mean /= Double(spheres.count)
        var c = simd_double3x3(0)
        for p in spheres {
            let d = SIMD3(Double(p.x), Double(p.y), Double(p.z)) - mean
            c += simd_double3x3(columns: (d * d.x, d * d.y, d * d.z))
        }
        func dominant(_ m: simd_double3x3) -> (SIMD3<Double>, Double)? {
            var best: (SIMD3<Double>, Double)?
            // Three starts, so a start at right angles to the answer
            // cannot hide it.
            for start in [SIMD3<Double>(1, 0.3, 0.1), SIMD3(0.1, 1, 0.3),
                          SIMD3(0.3, 0.1, 1)] {
                var v = simd_normalize(start)
                var value = 0.0
                for _ in 0..<200 {
                    let w = m * v
                    let n = simd_length(w)
                    guard n > 1e-12 else { break }
                    v = w / n
                    value = n
                }
                if best == nil || value > best!.1 { best = (v, value) }
            }
            guard let b = best, b.1 > 1e-9 else { return nil }
            return b
        }
        func signed(_ v: SIMD3<Double>) -> SIMD3<Double> {
            let a = [abs(v.x), abs(v.y), abs(v.z)]
            let k = a.firstIndex(of: a.max()!)!
            return v[k] < 0 ? -v : v
        }
        guard let (first, l1) = dominant(c) else { return nil }
        let v1 = signed(first)
        // Deflated: the same matrix with the first direction taken out.
        let outer = simd_double3x3(columns: (v1 * v1.x, v1 * v1.y, v1 * v1.z))
        let rest = c - outer * l1
        var v2: SIMD3<Double>
        if let (second, _) = dominant(rest) {
            v2 = second - v1 * simd_dot(second, v1)
            v2 = simd_length(v2) > 1e-9 ? signed(simd_normalize(v2)) : .zero
        } else {
            v2 = .zero
        }
        func extent(_ v: SIMD3<Double>) -> Float {
            guard simd_length(v) > 0 else { return 0 }
            var lo = Double.infinity, hi = -Double.infinity
            for p in spheres {
                let s = simd_dot(SIMD3(Double(p.x), Double(p.y), Double(p.z)), v)
                lo = min(lo, s - Double(p.w)); hi = max(hi, s + Double(p.w))
            }
            return Float(hi - lo)
        }
        long = SIMD3(Float(v1.x), Float(v1.y), Float(v1.z))
        across = SIMD3(Float(v2.x), Float(v2.y), Float(v2.z))
        length = extent(v1)
        width = extent(v2)
    }
}
