// Camera (`RENDERER.md`, task 2.6).
//
// An orbit camera around a target point, which is what a structure viewer
// actually needs: the molecule stays put and the viewer moves around it. A
// free-flight camera is wrong for this domain — it lets the user get lost
// inside a protein with no way back, which is a real and common PyMOL
// experience.
//
// The projection is kept separate from the view so the renderer can swap one
// without rebuilding the other, and both are plain value types so a camera
// position is part of a figure's reproducible record rather than mouse state.

import Foundation
import simd
import GAWPStyle

public struct Camera: Sendable, Equatable {
    /// The point the camera orbits and looks at.
    public var target: SIMD3<Float>
    /// Distance from the target.
    public var distance: Float
    /// Rotation, as a quaternion so there is no gimbal lock and no accumulated
    /// Euler drift after a few thousand drags.
    public var orientation: simd_quatf
    /// Vertical field of view in degrees.
    public var fieldOfView: Float
    public var nearPlane: Float
    public var farPlane: Float

    /// **A DEPTH SLAB, which is the clipping Marc asked for on 2026-12-17.**
    ///
    /// His first item: *"simple key-mouse combinations to allow translation,
    /// zoom, clipping, and better navigation overall"*. Concept D's depth
    /// rows, which he chose, give ⌥ to depth; until this existed every one of
    /// them was `.planned` and `⌥` deliberately showed its meaning and no
    /// gesture.
    ///
    /// **SEPARATE STATE, LAYERED OVER THE AUTOMATIC PLANES, and that is
    /// forced.** `nearPlane` and `farPlane` are DERIVED: `zoom(factor:)`
    /// recovers the molecule's radius as `r = (distance - nearPlane) / 2` and
    /// rewrites both, because a molecule does not change size when the camera
    /// moves. A user-moved plane would therefore be wiped by the next scroll
    /// notch — which is why `NavigationBindings` recorded this as new state
    /// rather than a gesture bound to the planes that were already there.
    ///
    /// `nil` means no slab: the camera shows its whole framed extent, which
    /// is every figure GAWP has made so far.
    ///
    /// **AND `look at` CLEARS IT.** Marc's ruling of 2026-12-17,
    /// `slabOnLookAt: "clear"`: re-framing means *show me this thing*, and
    /// keeping a slab from the previous subject would hide the new one behind
    /// a plane nobody could see. `frame` and `frameOnScreenExtents` clear it;
    /// `zoom`, `pan` and an orbit leave it alone.
    public var slab: Slab?

    /// A slab of the view, in Å.
    ///
    /// Centred on the camera's TARGET rather than on its eye, so a slab
    /// survives a zoom: the molecule is at the target, and a slab measured
    /// from the eye would slide off it every time the distance changed. It
    /// is moved through the molecule by moving the target, which
    /// `pan the view to x y z` already says.
    public struct Slab: Sendable, Equatable, Hashable {
        /// Front-to-back thickness in Å. Clamped to `minimumThickness` when
        /// read, so no arithmetic here can invert the planes.
        public var thickness: Float

        // **NO OFFSET, DELIBERATELY, and it was written and then removed.**
        //
        // A slab needs a position as well as a thickness, and the first
        // version of this type carried `offset` for it. GAWP already has a
        // sentence that moves the slab: `pan the view to x y z` moves the
        // TARGET in three dimensions, the slab is centred on the target, and
        // a component along the view axis moves the slab through the
        // molecule. An `offset` would be a second way to say one thing, and
        // — since no sentence would have set it — a dead one, which is the
        // defect this repository finds most often.
        //
        // `NavigationBindings`' "Move the slab" rows say so: what they are
        // missing is a GESTURE for the depth pan, not state.

        /// **A SLAB THINNER THAN THIS IS AN EMPTY PICTURE.** An atom is about
        /// 3 Å across, so half an ångström of depth cuts through every one of
        /// them and shows the inside of a sphere, which reads as a hole. The
        /// floor is deliberately below one atom rather than above it: cutting
        /// into a pocket is the point of clipping, and a user who asks for
        /// 1 Å should get 1 Å.
        public static let minimumThickness: Float = 0.1

        public init(thickness: Float) {
            self.thickness = thickness
        }
    }

    /// The near plane actually used, slab included.
    ///
    /// **ONE ANSWER, so a consumer cannot read the raw plane by accident.**
    /// Every reader of the projection goes through `unjitteredProjection`,
    /// which reads these; `CameraUniforms.depthParams` and `SurfaceRaymarch`
    /// read them directly, and `TracedFigure` sets its own planes from the
    /// scene span and so is told about the slab separately.
    public var effectiveNear: Float {
        guard let slab else { return nearPlane }
        let half = max(slab.thickness, Slab.minimumThickness) / 2
        return max(0.01, distance - half)
    }

    /// The far plane actually used, slab included. Never closer than
    /// `effectiveNear`: a slab wider than twice the camera's distance clamps
    /// its near plane at 0.01 and would otherwise invert the frustum and draw
    /// nothing at all, silently.
    public var effectiveFar: Float {
        guard let slab else { return farPlane }
        let thickness = max(slab.thickness, Slab.minimumThickness)
        return max(effectiveNear + 0.01, effectiveNear + thickness)
    }
    /// True for an orthographic projection, which is what crystallographers
    /// expect for a figure: parallel lines stay parallel and distances are
    /// comparable across the image.
    public var isOrthographic: Bool

    /// **THE PROJECTION THE SCRIPT ASKED FOR, or nil when it asked for
    /// none** — `use the orthographic view`, 2026-12-31.
    ///
    /// `isOrthographic` alone could not carry this, because its value
    /// when nobody has said anything differs by path and always has: a
    /// rastered figure starts orthographic, the viewport starts in
    /// perspective, and a traced figure was FORCED to perspective
    /// whatever the camera said. So a script that asked had no way to be
    /// told apart from one that did not. With this set, every path draws
    /// what was asked; with it nil, each keeps the default it had.
    public var statedProjection: Projection?

    public enum Projection: String, Sendable, CaseIterable {
        case orthographic, perspective

        /// The projection a view's name is, if it is one: the two names a
        /// saved view cannot have.
        public init?(viewNamed name: String) {
            self.init(rawValue: name.lowercased())
        }
    }

    /// Ask for a projection, on every path.
    public mutating func use(_ projection: Projection) {
        statedProjection = projection
        isOrthographic = projection == .orthographic
    }

    /// **WHERE THE CENTRE OF THE PICTURE IS, when the chrome covers part of
    /// the viewport.**
    ///
    /// The canvas is full-bleed (`INTERFACE.md` §28): the figure runs under
    /// the glass margin on the right and the sequence panel at the bottom,
    /// and the translucent panels sample what is behind them. The
    /// consequence, which Marc reported on 2026-11-26 as *"structure
    /// rotation center not in the middle of the canvas"*, is that a figure
    /// framed about the middle of the VIEWPORT sits about 140 px right of
    /// and 118 px below the middle of what you can actually see, and pivots
    /// there.
    ///
    /// This shifts the frustum so the camera's target lands at the centre of
    /// the VISIBLE rectangle instead. It is a shift of the picture, not of
    /// the camera: `target` stays on the molecule, so an orbit still turns
    /// about the molecule and not about a point beside it — which is exactly
    /// what moving the target instead would have done.
    ///
    /// In NDC, so +x is right and +y is up, and it is in the same units and
    /// applied by the same arithmetic as the temporal-AA jitter below: that
    /// mechanism already existed and already reached every consumer.
    ///
    /// **IT BELONGS ON THE CAMERA so that nothing can be left out.** The
    /// renderer, the ID buffer a click and a lasso read, `screenFraction`
    /// for the overlays and the measurement placement all build their matrix
    /// from here, so they shift together or not at all. An export must set
    /// it to `.zero`: a PNG has no margin over it.
    public var viewportShift: SIMD2<Float> = .zero

    /// The closest `look at` will frame, as a half-extent in ångströms.
    /// See `frame(points:aspect:padding:minimumHalfExtent:)`.
    public static let lookAtMinimumExtent: Float = 8

    public init(target: SIMD3<Float> = .zero, distance: Float = 50,
                orientation: simd_quatf = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)),
                fieldOfView: Float = 30, nearPlane: Float = 0.1,
                farPlane: Float = 10000, isOrthographic: Bool = false) {
        self.target = target
        self.distance = max(distance, 0.001)
        self.orientation = orientation
        self.fieldOfView = fieldOfView
        self.nearPlane = nearPlane
        self.farPlane = farPlane
        self.isOrthographic = isOrthographic
    }

    public static func == (a: Camera, b: Camera) -> Bool {
        a.target == b.target && a.distance == b.distance
            && a.orientation.vector == b.orientation.vector
            && a.fieldOfView == b.fieldOfView && a.nearPlane == b.nearPlane
            && a.farPlane == b.farPlane && a.isOrthographic == b.isOrthographic
            && a.statedProjection == b.statedProjection
            // Without this a slab change compares equal to no slab and the
            // engine skips the redraw, so ⌥-scroll would move a number
            // nothing ever drew. `CameraSlabTests.equalityNoticesTheSlab`.
            && a.slab == b.slab
            && a.viewportShift == b.viewportShift
    }

    /// Where the eye is, derived rather than stored, so target and orientation
    /// cannot disagree with it.
    public var eye: SIMD3<Float> {
        target + simd_act(orientation, SIMD3<Float>(0, 0, distance))
    }
    public var forward: SIMD3<Float> { simd_normalize(target - eye) }
    public var up: SIMD3<Float> { simd_act(orientation, SIMD3<Float>(0, 1, 0)) }
    public var right: SIMD3<Float> { simd_act(orientation, SIMD3<Float>(1, 0, 0)) }

    public var viewMatrix: simd_float4x4 {
        let z = -forward                       // camera looks down -Z
        let x = simd_normalize(simd_cross(up, z))
        let y = simd_cross(z, x)
        let e = eye
        return simd_float4x4(columns: (
            SIMD4(x.x, y.x, z.x, 0),
            SIMD4(x.y, y.y, z.y, 0),
            SIMD4(x.z, y.z, z.z, 0),
            SIMD4(-simd_dot(x, e), -simd_dot(y, e), -simd_dot(z, e), 1)))
    }

    /// Metal's clip space has z in [0, 1], not OpenGL's [-1, 1], and view space
    /// is right-handed looking down −Z. Both signs matter and neither fails
    /// loudly: with the z row's sign flipped, every fragment lands outside the
    /// clip volume and the frame comes back empty, which is what the first
    /// version of this function did.
    ///
    /// Checked at both planes: a point at z = −near must give NDC z = 0, and a
    /// point at z = −far must give NDC z = 1.
    /// The projection, optionally jittered by a sub-pixel offset in NDC.
    ///
    /// Tier B settles by averaging frames taken through slightly different
    /// sub-pixel offsets, so the jitter has to live in the PROJECTION rather
    /// than in the camera's position: moving the eye would change parallax and
    /// average two genuinely different views into an image of neither, which
    /// is the failure §2's accumulator resets exist to prevent.
    public func projectionMatrix(aspect: Float,
                                 jitter: SIMD2<Float> = .zero) -> simd_float4x4 {
        var m = unjitteredProjection(aspect: aspect)
        // The viewport shift is the same arithmetic as the jitter and is
        // added to it, so a frame that is both jittered for temporal AA and
        // shifted for the chrome gets one matrix rather than two opinions.
        let jitter = jitter + viewportShift
        guard jitter != .zero else { return m }
        if isOrthographic {
            // Orthographic: the offset is a straight NDC translation.
            m.columns.3.x += jitter.x
            m.columns.3.y += jitter.y
        } else {
            // Perspective: a translation in column 3 would scale with depth.
            // The shear terms shift the frustum instead, which is what every
            // temporal-AA implementation does and why they put it here.
            m.columns.2.x += jitter.x
            m.columns.2.y += jitter.y
        }
        return m
    }

    private func unjitteredProjection(aspect: Float) -> simd_float4x4 {
        let a = max(aspect, 0.0001)
        // The SLAB's planes, not the raw ones. Both branches below read
        // these, which is why the slab needed no second code path: a clipped
        // orthographic figure and a clipped perspective one are the same
        // change to the same two numbers.
        let nearPlane = effectiveNear
        let farPlane = effectiveFar
        let zr = max(farPlane - nearPlane, 1e-6)
        if isOrthographic {
            // Framed so an orthographic and a perspective camera at the same
            // distance show the same extent, so toggling does not jump.
            let h = distance * tan(fieldOfView * .pi / 360)
            let w = h * a
            return simd_float4x4(columns: (
                SIMD4(1 / w, 0, 0, 0),
                SIMD4(0, 1 / h, 0, 0),
                SIMD4(0, 0, -1 / zr, 0),
                SIMD4(0, 0, -nearPlane / zr, 1)))
        }
        let f = 1 / tan(fieldOfView * .pi / 360)
        return simd_float4x4(columns: (
            SIMD4(f / a, 0, 0, 0),
            SIMD4(0, f, 0, 0),
            SIMD4(0, 0, -farPlane / zr, -1),
            SIMD4(0, 0, -farPlane * nearPlane / zr, 0)))
    }

    /// **WHERE A WORLD POINT LANDS ON SCREEN**, as a fraction of the
    /// viewport: (0, 0) top-left, (1, 1) bottom-right.
    ///
    /// For anchoring the selection popover beside the thing it acts on —
    /// Fable's step 3: "a small glass capsule anchored near the selection
    /// … it puts the verb about 20 pt from its object."
    ///
    /// **NIL WHEN THE POINT IS BEHIND THE CAMERA.** A perspective divide
    /// by a negative w flips the point to the opposite corner, so a
    /// selection the user has orbited out of sight would park its popover
    /// somewhere confident and wrong. Absent is the honest answer.
    public func screenFraction(of world: SIMD3<Float>,
                               aspect: Float) -> SIMD2<Float>? {
        let clip = viewProjection(aspect: aspect)
            * SIMD4<Float>(world, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
        // NDC is -1…1 with y up; a view's coordinates are 0…1 with y down.
        return SIMD2<Float>((ndc.x + 1) / 2, (1 - ndc.y) / 2)
    }

    public func viewProjection(aspect: Float) -> simd_float4x4 {
        projectionMatrix(aspect: aspect) * viewMatrix
    }

    // MARK: - navigation

    /// Orbits by screen-space deltas in radians. Rotation is applied in the
    /// camera's own frame, which is what makes a drag feel attached to the
    /// molecule rather than to the world axes.
    /// **RADIANS PER POINT OF DRAG.**
    ///
    /// `orbit` takes ANGLES, and the viewport's drag handler passed it raw
    /// pixel deltas: one point of mouse movement was one radian, 57.3°, so
    /// a 100-point drag was sixteen revolutions. Marc: *"the rotation speed
    /// is far to fast and erratic."* Erratic as well as fast, because
    /// composing quaternions of that size tumbles — the axis of each frame's
    /// huge rotation bears no relation to the one before.
    ///
    /// 0.25° per point is the convention PyMOL, ChimeraX and Mol* all sit
    /// near, and it makes a drag across a 1100 pt viewport a little under
    /// three-quarters of a turn.
    public static let radiansPerPoint: Float = 0.25 * .pi / 180

    /// **THE MOLECULE FOLLOWS THE CURSOR, and for a year it did not.**
    ///
    /// Marc, 2026-11-25: *"rotations are backwards"*. He is right, and it is
    /// measurable: with a camera looking down −Z at the origin, a 200 pt
    /// drag to the right moved the front face from x = 0.50 to x = 0.29 on
    /// screen, and a drag down moved it from y = 0.50 to y = 0.21. Both
    /// axes. PyMOL, ChimeraX, Mol\* and Coot all do the opposite, which is
    /// also what a hand expects: the face you are pushing goes where you
    /// push it.
    ///
    /// The sign error is the one this kind of code invites. `orbit` rotates
    /// the EYE, and an eye that swings right makes the molecule appear to
    /// swing left — so the rotation applied to the camera is the INVERSE of
    /// the one the user is asking for. Reasoning about it from the
    /// quaternion algebra is what produced the wrong answer twice;
    /// `OrbitDirectionTests` asserts it through the projection instead, in
    /// terms of where a point lands on screen.
    ///
    /// **AND IT FOLLOWS THE CURSOR IN EVERY ORIENTATION, which it did not.**
    ///
    /// Marc, 2026-12-01: *"in some orientations, it drags the correct way
    /// and in other directions it rotates the opposite way."* The yaw here
    /// was about WORLD +Y — `simd_quatf(angle: -dx, axis: SIMD3(0, 1, 0))` —
    /// while the pitch was about the camera's own right. That is a
    /// turntable, and a turntable is only right while world +Y is the
    /// screen's vertical. It is not: `Camera.orient` puts the molecule's
    /// principal axes on the screen at load, so world +Y points wherever the
    /// depositor's frame happens to leave it, and nothing stops a pitch
    /// going over the top. With the camera's up tipped past horizontal a
    /// drag to the right carried the front face LEFT; with the camera
    /// looking along world Y the same drag rolled the picture about the
    /// line of sight and carried the face nowhere.
    ///
    /// `OrbitDirectionTests` asserted the convention from the identity
    /// orientation alone, the one orientation where world Y and the screen's
    /// vertical agree — so it passed throughout.
    ///
    /// Both axes are the CAMERA'S now: yaw about its up, pitch about its
    /// right, which is a post-multiplication by a rotation in the camera's
    /// own frame. This is the virtual trackball PyMOL and ChimeraX use.
    ///
    /// `turn the view … about y` is unchanged and still means world +Y: it
    /// is a statement in a script and has to mean the same thing whatever
    /// the camera was doing. The drag's sentence is derived from the two
    /// orientations by `rotation(from:to:)`, not from this function's axes,
    /// so it reproduces the drag either way.
    public mutating func orbit(dx: Float, dy: Float) {
        let yaw = simd_quatf(angle: -dx, axis: SIMD3(0, 1, 0))
        let pitch = simd_quatf(angle: -dy, axis: SIMD3(1, 0, 0))
        orientation = simd_normalize(orientation * yaw * pitch)
    }

    /// **ROLL: the third axis of the same turn, and NOT NEW STATE.**
    ///
    /// Marc's first item of 2026-12-17 asked for "better navigation
    /// overall", and concept D's table carried a `Roll` row whose reason
    /// read *"`Camera.roll` does not exist; the sentence comes free from
    /// `writeDragSentence` once it does"*. Both halves were right, and the
    /// second is why this is three lines rather than a field.
    ///
    /// **THERE IS NO `roll` PROPERTY, deliberately, for the reason that
    /// deleted `Slab.offset` the same day.** `orbit` above turns the camera
    /// by composing a rotation into `orientation`; a roll is that same
    /// composition about the remaining axis. Storing an angle beside the
    /// quaternion would be a second way to say one thing, and every
    /// consumer — `viewMatrix`, the uniforms, `==`, the framing calls,
    /// `rotation(from:to:)` — already reads `orientation` and would have
    /// had to learn about the twin or quietly ignore it. That is the
    /// built-but-not-wired shape, and it is cheaper not to build it.
    ///
    /// **AND THE SENTENCE COSTS NOTHING.** `writeDragSentence` says the NET
    /// rotation from the last scripted orientation as an axis and an angle,
    /// so a twist writes `turn the view 12 degrees about 0.102 -0.267 0.958`
    /// through the path a drag already uses. No verb, no parser change, no
    /// corpus template: §1 is satisfied by machinery that was already there,
    /// which is what the row predicted.
    ///
    /// `radians`, positive counter-clockwise, matching `NSEvent.rotation`'s
    /// sign once converted — see `MetalLayerHost`'s `rotate(with:)`.
    public mutating func roll(by radians: Float) {
        let r = simd_quatf(angle: radians, axis: SIMD3(0, 0, 1))
        orientation = simd_normalize(orientation * r)
    }

    /// **THE RAY THROUGH A PIXEL, for picking what no ID buffer can name.**
    ///
    /// Added 2026-11-27. The ID buffer answers for atoms and for the cartoon
    /// (the ribbon writes the residue's first atom), and it CANNOT answer for
    /// a surface: `SurfaceRaymarch` writes `bondSentinel` there, "drawn, but
    /// not a selectable atom", and its own comment says resolving to the
    /// nearest atom "would be better still and is not what this fixes".
    ///
    /// Marc asked for exactly that on 2026-11-27: *"When I click on a residue
    /// of a cartoon or surface, I want the full residue structure to
    /// appear"*. A surface click needs a ray and the nearest atom along it.
    ///
    /// `x` and `y` are in DRAWABLE PIXELS with y running down, which is the
    /// space `pickLive` takes and the space the view hands a click in — the
    /// one convention in this codebase that has caused real defects when
    /// mixed up, so it is stated rather than inferred.
    public func ray(throughPixel x: Int, _ y: Int,
                    width: Int, height: Int)
        -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
        let w = Float(max(width, 1)), h = Float(max(height, 1))
        // Pixel CENTRES, so a click on the first pixel is not on the edge of
        // the frustum.
        let ndcX = (2 * (Float(x) + 0.5) / w) - 1
        let ndcY = 1 - (2 * (Float(y) + 0.5) / h)
        let tanHalf = tan(fieldOfView * .pi / 360)
        let aspect = w / h
        let dir = simd_normalize(forward
                                 + right * (ndcX * tanHalf * aspect)
                                 + up * (ndcY * tanHalf))
        return (eye, dir)
    }

    /// Pans in the camera plane. The distance scaling keeps a drag moving the
    /// molecule the same number of pixels whatever the zoom level.
    public mutating func pan(dx: Float, dy: Float) {
        let scale = distance * tan(fieldOfView * .pi / 360)
        target -= right * (dx * scale) - up * (dy * scale)
    }

    /// Multiplicative zoom, so each notch feels the same at every scale. An
    /// additive zoom crawls when far away and overshoots when close.
    ///
    /// **AND IT MOVES THE CLIP PLANES WITH IT.**
    ///
    /// `frame` sets them from the extent it framed — `near = distance - 2r`,
    /// `far = distance + 4r` — because a near plane of 0.1 against a 500 Å
    /// distance wastes almost all of the depth buffer and makes surfaces
    /// z-fight. This changed `distance` and left both where they were, so
    /// the molecule fell out of the slab: measured 2026-11-26, zero molecule
    /// pixels at about 2.5× out and again at about 0.3× in, with the
    /// viewport going blank and saying nothing.
    ///
    /// `r` is recovered from the planes rather than stored, because it is
    /// already in them: `frame` put `near` exactly `2r` in front of the
    /// target, and a molecule does not change size when the camera moves.
    /// If `near` was clamped at framing — which happens when the camera is
    /// inside the extent — the recovered `r` is the one implied by the
    /// clamp, which is the best available and still larger than the figure.
    public mutating func zoom(factor: Float) {
        let r = max((distance - nearPlane) / 2, 0.01)
        distance = max(0.01, distance * (factor <= 0 ? 1 : factor))
        nearPlane = max(0.01, distance - r * 2)
        farPlane = max(nearPlane + 0.02, distance + r * 4)
    }

    /// Frames a bounding sphere, which is what `look at` resolves to.
    /// Padding is a fraction, so a 0.1 pad leaves 10% margin.
    public mutating func frame(centre: SIMD3<Float>, radius: Float,
                               padding: Float = 0.1) {
        target = centre
        // **MARC'S RULING OF 2026-12-17, `slabOnLookAt: "clear"`.**
        // Re-framing means *show me this thing*; a slab kept from the last
        // subject would hide the new one behind a plane nobody can see.
        slab = nil
        let r = max(radius, 0.1) * (1 + padding)
        distance = r / tan(fieldOfView * .pi / 360)
        // Clip planes are set from the framed extent rather than left at
        // defaults: a near plane of 0.1 against a 500 Å distance wastes almost
        // all of the depth buffer and makes surfaces z-fight.
        nearPlane = max(0.01, distance - r * 2)
        farPlane = distance + r * 4
    }

    /// Frames the molecule on what it actually covers ON SCREEN.
    ///
    /// **A SPHERE ABOUT THE PIVOT, so that no rotation can clip the figure.**
    /// Marc's ruling of 2026-12-10.
    ///
    /// This fitted the extents in the camera's own basis for most of the
    /// app's life, and the argument for that is worth keeping because it was
    /// measured: a sphere frames an elongated molecule as though it were as
    /// tall as it is long, and against PyMOL on 1UBQ at the same preset,
    /// PyMOL's `orient` filled the canvas while GAWP's subject sat at a
    /// little over half the frame width with wide margins on every side.
    /// Side by side that reads as a worse figure.
    ///
    /// What it did not survive was turning. The extents describe ONE
    /// orientation; the camera turns about the target; so a wide-headed
    /// trimer framed broadside runs off the top of the canvas as soon as a
    /// hand moves it — 6VXX reached 79 pt from the middle of the canvas
    /// against a 72 pt limit, with the pivot itself exact to 0.00 pt. The
    /// ruling takes a figure that is whole at every orientation over a
    /// figure that fills the frame at one of them.
    ///
    /// The centre is still the middle of the extents, which is what the
    /// camera turns about; only the size fitted to the view has changed.
    ///
    /// Call it AFTER `orient`: it reads `right`, `up` and `forward`, so
    /// framing first and rotating afterwards would fit the extents of a
    /// different view.
    /// Each point carries its own radius in `w`.
    ///
    /// **The radius is not optional detail.** Framed on atom CENTRES, a
    /// space-filling figure of 1ATP came out with spheres cut off at the left
    /// and bottom edges: every atom reaches 1.7 Å or so past the point used
    /// to frame it, which at this scale is a visible slice off the molecule.
    /// A figure that clips its own subject is worse than one with a wide
    /// margin, so the extent each point contributes is its surface, not its
    /// centre.
    /// **`minimumHalfExtent` IS WHY `look at` NO LONGER FILLS THE WINDOW
    /// WITH ONE GLYCINE.**
    ///
    /// Framing fits what it is given, and one residue is about 2.5 Å of
    /// half-extent, so `look at residue 10 of chain A` filled the frame edge
    /// to edge with a glycine and no surroundings — correct arithmetic and a
    /// useless picture, because what a reader needs from "look at residue
    /// 10" is where residue 10 IS.
    ///
    /// A floor on the framed extent, not extra padding: padding scales with
    /// the subject, so 30% of a glycine is still a glycine. The floor is in
    /// ÅNGSTRÖMS and so means the same thing at every scale — below it the
    /// camera stops closing in, above it nothing changes and the whole
    /// protein frames exactly as before.
    ///
    /// Default 0, so only the caller that wants context asks for it.
    /// How much room `frame` leaves for a turn.
    ///
    /// `sphereAboutPivot` is Marc's ruling of 2026-12-10 and the only
    /// answer for a view somebody can drag: the figure is whole at every
    /// orientation. `thisOrientation` fits the silhouette presented RIGHT
    /// NOW, which is tighter and clips the moment anything turns — so it is
    /// correct only for a still, which cannot turn.
    /// **THE DEFAULT IS `thisOrientation`, and the view asks for the other
    /// one.**
    ///
    /// Seven call sites frame a camera and six of them render a FILE — the
    /// CLI's two, the app's two snapshot paths, the traced figure, and
    /// `look at` in a script the CLI is running. A file cannot be turned, so
    /// the allowance is white space in it: making the sphere the default put
    /// 1UBQ's exported cartoon at 7% of the page against the gate's 10%
    /// floor. The one site that can be dragged is `Engine.fitVisible`, and
    /// `ViewStatements.apply` carries the choice for `look at` so the app
    /// and the CLI can differ on the same statement. A new call site that
    /// writes a picture therefore gets the tight fit by default, which is
    /// the safe way round for this to be wrong.
    public enum Fit: Sendable, Equatable {
        case sphereAboutPivot, thisOrientation
    }

    public mutating func frame(points: [SIMD4<Float>], aspect: Float,
                               padding: Float = 0.06,
                               minimumHalfExtent: Float = 0,
                               fit: Fit = .thisOrientation) {
        guard !points.isEmpty else { return }
        // **MARC'S `slabOnLookAt: "clear"`, ON THIS PATH TOO, and at the top
        // of the function rather than beside the planes.**
        //
        // It was first written next to the `nearPlane`/`farPlane` assignment
        // in the bounding-sphere branch, which is one of two fits — so a
        // default `.thisOrientation` framing kept the slab.
        // `framingClearsIt` caught it, because it asks of every framing path
        // by name rather than of the one `look at` happens to call.
        slab = nil
        let r = right, u = up, f = forward
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in points {
            let v = SIMD3(p.x, p.y, p.z)
            let c = SIMD3(simd_dot(v, r), simd_dot(v, u), simd_dot(v, f))
            let e = SIMD3<Float>(repeating: max(p.w, 0))
            lo = simd_min(lo, c - e); hi = simd_max(hi, c + e)
        }
        let mid = (lo + hi) * 0.5
        // Back out of the camera basis: the target is the point whose camera
        // coordinates are the centre of the extents.
        target = r * mid.x + u * mid.y + f * mid.z
        // **THE RADIUS ABOUT THE PIVOT, NOT THE EXTENTS IN THIS VIEW.**
        //
        // Marc's ruling of 2026-12-10, from the decision page of that date:
        // frame so that no rotation can clip. The extents above describe the
        // molecule as it is turned RIGHT NOW, and the camera turns about
        // `target`, so any other orientation presents a different silhouette
        // — on 6VXX a 40° turn put the top of the spike off the edge of the
        // canvas. A sphere about the pivot is the same size from every angle,
        // which is what makes that impossible rather than unlikely.
        //
        // **WHAT IT COSTS, because it was measured and chosen before.** The
        // comment this replaces was right about the arithmetic: fitting a
        // sphere frames an elongated molecule as though it were as tall as it
        // is long, and against PyMOL at the same preset it left 1UBQ at a
        // little over half the frame width with wide margins where PyMOL
        // filled the canvas. That was a real comparison and it is still true.
        // The ruling weighs a figure that is whole at every orientation above
        // a figure that fills the frame at one of them.
        var radius: Float = 0
        for p in points {
            let v = SIMD3(p.x, p.y, p.z)
            radius = max(radius, simd_distance(v, target) + max(p.w, 0))
        }
        let a = max(aspect, 0.0001)
        // The vertical binds on a landscape view and the horizontal on a
        // portrait one; `1 / a` is the half-width the view can show for a
        // half-height of one.
        let t = tan(fieldOfView * .pi / 360)
        // HALF THE DEPTH IS ADDED to the distance, not to the extent. Under
        // perspective the near face of the molecule projects larger than its
        // middle; standing back by its own half-depth is what keeps the front
        // of a deep structure inside the frame. The depth is the radius under
        // a sphere fit, for the reason the width is: the deepest the subject
        // can be from any angle is the sphere it sits in.
        switch fit {
        case .sphereAboutPivot:
            var needed = radius * max(1, 1 / a) * (1 + padding)
            needed = max(needed, max(0.1, minimumHalfExtent))
            distance = needed / t + (isOrthographic ? 0 : radius)
            nearPlane = max(0.01, distance - radius * 2)
            farPlane = distance + radius * 4
        case .thisOrientation:
            // **WHAT IS PRESENTED NOW**, which is only ever right for a
            // picture that cannot turn. This is the fit the app used
            // everywhere until 2026-12-10 and it is kept for exactly one
            // caller, `exportCamera`: a PNG or a PDF is a still.
            let half = (hi - lo) * 0.5
            var needed = max(half.y, half.x / a) * (1 + padding)
            needed = max(needed, max(0.1, minimumHalfExtent))
            distance = needed / t + (isOrthographic ? 0 : half.z)
            let span = max(half.x, max(half.y, half.z))
            nearPlane = max(0.01, distance - span * 2)
            farPlane = distance + span * 4
        }
    }

    /// **THIS CAMERA AS A STILL: no chrome over it, and no turn to come.**
    ///
    /// Two corrections, and both of them are about the difference between a
    /// window and a file.
    ///
    /// `viewportShift` moves the picture's centre line so the figure sits in
    /// the middle of what the chrome leaves visible. A PNG, a PDF and a
    /// traced figure have no chrome, so it goes.
    ///
    /// And since 2026-12-10 the framing leaves room for any rotation (see
    /// `Fit`, and Marc's ruling). A still cannot rotate, so that room is
    /// white space in the file: 1UBQ as cartoon through
    /// `--export nature-single-column` fell from filling 16% of the page to
    /// 7%, measured both ways. The distance is scaled by the RATIO of the two fits rather than
    /// re-framed, so a `zoom` or a `look at` somebody typed survives: the
    /// export is their composition, one allowance tighter.
    ///
    /// **IT LIVES HERE so that both export paths get it.** The PNG path and
    /// the vector path each had their own copy of the two `viewportShift`
    /// lines, which is how a fix reaches one kind of file and not the other.
    public func asStill(points: [SIMD4<Float>], aspect: Float,
                        padding: Float = 0.06) -> Camera {
        var c = self
        c.viewportShift = .zero
        guard !points.isEmpty else { return c }
        var wide = self, tight = self
        wide.frame(points: points, aspect: aspect, padding: padding,
                   fit: .sphereAboutPivot)
        tight.frame(points: points, aspect: aspect, padding: padding,
                    fit: .thisOrientation)
        guard wide.distance > 0, tight.distance > 0 else { return c }
        let ratio = min(1, tight.distance / wide.distance)
        c.distance = max(0.001, c.distance * ratio)
        c.nearPlane = max(0.01, c.nearPlane * ratio)
        c.farPlane = max(c.nearPlane + 0.02, c.farPlane * ratio)
        return c
    }

    /// The spheres of a selection, for `frame(points:aspect:)`.
    ///
    /// `frame(on:in:)` answers with a centre and a radius, which is what the
    /// report line prints — and framing on that radius leaves `look at the
    /// ligand` showing a small subject in a wide margin, while the DEFAULT
    /// view fills the frame. Two framings in one tool, and the one reached
    /// by an explicit statement was the worse of them.
    public static func spheres(of atoms: [Int], in s: Structure)
        -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        out.reserveCapacity(atoms.count)
        for i in atoms where i >= 0 && i < s.atomCount {
            out.append(SIMD4(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i],
                             Element.radius(z: s.atoms.elementZ[i])))
        }
        return out
    }

    /// §4's `look at NOUN from DIRECTION`, applied to the oriented view.
    ///
    /// **Relative to the molecule, not to the world.** `orient` has just put
    /// the subject broadside, and "the top" means the top of what the user
    /// is looking at — not +Y in whatever frame the depositors happened to
    /// use. So the rotation composes with the current orientation rather
    /// than replacing it, and `from the front` is the oriented view itself
    /// and does nothing.
    ///
    /// Call it AFTER `orient` and BEFORE `frame(points:aspect:)`: turning
    /// the camera changes which extents face the screen, and a figure framed
    /// before the turn is framed for a view it is no longer showing.
    public mutating func look(from direction: String) {
        let quarter = Float.pi / 2
        let turn: simd_quatf
        switch direction {
        case "front": return
        case "back": turn = simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0))
        case "left": turn = simd_quatf(angle: -quarter, axis: SIMD3(0, 1, 0))
        case "right": turn = simd_quatf(angle: quarter, axis: SIMD3(0, 1, 0))
        case "top": turn = simd_quatf(angle: quarter, axis: SIMD3(1, 0, 0))
        case "bottom": turn = simd_quatf(angle: -quarter, axis: SIMD3(1, 0, 0))
        // UNKNOWN DIRECTIONS DO NOT MOVE THE CAMERA. The grammar's
        // vocabulary is closed, so this is unreachable from a parsed
        // statement; a silent default of "front" would make a future seventh
        // direction a no-op that looked like it worked.
        default: return
        }
        orientation = simd_normalize(orientation * turn)
    }

    /// **`turn the view 90 degrees about y` — ONE ROTATION, IN THE WORLD
    /// FRAME.**
    ///
    /// Pre-multiplied, so the axis is the WORLD'S: `about y` has to mean
    /// the same rotation whatever the camera was doing when the statement
    /// ran, or a script would not reproduce its figure. `orbit` is the
    /// opposite on purpose — it post-multiplies, turning about the camera's
    /// own axes so a drag follows the hand — and the two meet in
    /// `rotation(from:to:)`, which reduces whatever a drag did to the one
    /// world-frame rotation this function replays.
    ///
    /// That also makes `about y` mean what a user expects of it: for a
    /// freshly oriented molecule world +Y is the screen vertical, so `turn
    /// the view 90 degrees about y` is the quarter turn a horizontal drag
    /// would give.
    ///
    /// **A ZERO AXIS LEAVES THE CAMERA ALONE** rather than normalising to
    /// NaN. `simd_normalize` of a zero vector is NaN in every component, a
    /// NaN quaternion makes every matrix NaN, and the frame then renders
    /// blank with nothing in the log — which is a much worse answer than
    /// ignoring a sentence that asks for a rotation about nothing.
    public mutating func turn(byDegrees angle: Float, about axis: SIMD3<Float>) {
        let length = simd_length(axis)
        guard length > 1e-6, angle.isFinite else { return }
        // **THE OBJECT TURNS, NOT THE EYE**, by the right-hand rule about
        // the named axis — so `turn the view 90 degrees about y` carries the
        // front face to the right, which is the same direction a rightward
        // drag carries it and the direction the sentence reads as. Rotating
        // the object by R means rotating the camera by R⁻¹, which is the
        // negated angle. Same sign error as `orbit` had, and it had to be
        // fixed in both or the drag's own sentence would have replayed the
        // drag backwards.
        let q = simd_quatf(angle: -angle * .pi / 180, axis: axis / length)
        orientation = simd_normalize(q * orientation)
    }

    /// The named axis a `turn` or a `look along` statement carries.
    ///
    /// One place, because the parser hands both the same operand list —
    /// `["y"]` or three number strings — and two decoders of one wire format
    /// drift. Returns nil for anything else, so an unparseable axis is a
    /// statement that does nothing rather than a rotation about a guess.
    public static func axis(_ operands: [String]) -> SIMD3<Float>? {
        if operands.count == 1 {
            // **THE NEGATED NAMES RESOLVE TOO.** Marc's ruling of
            // 2026-12-18, `negative-named`: `about -y` is the shortest true
            // sentence for half of every drag, and until this returned a
            // vector for it the parser had to refuse the spelling.
            switch operands[0].lowercased() {
            case "x": return SIMD3(1, 0, 0)
            case "y": return SIMD3(0, 1, 0)
            case "z": return SIMD3(0, 0, 1)
            case "-x": return SIMD3(-1, 0, 0)
            case "-y": return SIMD3(0, -1, 0)
            case "-z": return SIMD3(0, 0, -1)
            default: return nil
            }
        }
        guard operands.count == 3 else { return nil }
        let v = operands.compactMap { Float($0) }
        guard v.count == 3 else { return nil }
        return SIMD3(v[0], v[1], v[2])
    }

    /// **`look along the x axis` — AN ABSOLUTE ORIENTATION, in the
    /// coordinates' own frame.**
    ///
    /// The opposite of `look(from:)`, deliberately. The six faces turn the
    /// camera relative to what it is already showing — the 2026-11-20
    /// decision is explicit that "the top" means the top of what the user is
    /// looking at — so they compose, and `from the top` twice is half a turn.
    /// An axis does not compose: `look along the z axis` is the depositors'
    /// +Z whatever the camera was doing, which is what a reader asking for
    /// the view down a helix or a crystallographic direction means.
    ///
    /// `eye` is `target + orientation · (0, 0, distance)`, so the identity
    /// orientation already looks along z, and the other two are the quarter
    /// turns that carry +Z onto +X and +Y. The TARGET IS NOT TOUCHED: this
    /// orients, it does not frame, so `look along` keeps whatever the camera
    /// was centred on. Framing after it is the caller's business, exactly as
    /// it is for `look(from:)`.
    /// Look along a direction of the structure's own, with a second
    /// direction across the page. `look along the long axis of …`.
    ///
    /// `eye` is `target + orientation·(0, 0, distance)`, so the camera's
    /// z points back at the eye and looking ALONG `direction` puts z at
    /// its negative. Right is `across` with whatever of it lies along the
    /// direction taken out, and up completes the right hand.
    public mutating func look(alongDirection direction: SIMD3<Float>,
                              across: SIMD3<Float>) {
        let length = simd_length(direction)
        guard length > 1e-6 else { return }
        let forward = direction / length
        var right = across - forward * simd_dot(across, forward)
        if simd_length(right) < 1e-6 {
            // Nothing across: any direction at right angles will do, and
            // this one is the same every time.
            let other: SIMD3<Float> = abs(forward.x) < 0.9
                ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
            right = other - forward * simd_dot(other, forward)
        }
        right = simd_normalize(right)
        let up = simd_cross(right, forward)
        orientation = simd_normalize(simd_quatf(
            simd_float3x3(columns: (right, up, -forward))))
    }

    public mutating func look(along axis: String) {
        let quarter = Float.pi / 2
        switch axis.lowercased() {
        case "z": orientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        case "x": orientation = simd_quatf(angle: quarter, axis: SIMD3(0, 1, 0))
        case "y": orientation = simd_quatf(angle: -quarter, axis: SIMD3(1, 0, 0))
        // As in `look(from:)`: an unknown axis leaves the camera alone, so a
        // fourth one added without a case here fails visibly instead of
        // quietly showing z.
        default: return
        }
    }

    /// **The net rotation from a baseline orientation to this one, as one
    /// sentence's worth of axis and angle.**
    ///
    /// This is what makes a camera drag sayable. Any two orientations differ
    /// by a single rotation about a single axis, so a drag of any length and
    /// any path collapses to `turn the view <angle> degrees about <axis>` —
    /// one statement, replaced as the drag continues, rather than a trail of
    /// them.
    ///
    /// Returns nil when the two are the same to within a tenth of a degree,
    /// which is the resolution the sentence is written at: below that the
    /// statement would say `turn the view 0 degrees` and mean nothing.
    ///
    /// **THE AXIS IS SNAPPED ONLY WHEN SNAPPING REPRODUCES THE VIEW**, and
    /// that is not a refinement — it is a bug this comment used to describe
    /// as a feature. The first version snapped on `dot > 0.999`, a fixed
    /// 2.5° of axis error, which is harmless near 0° and ruinous near 180°:
    /// the orientation error from an axis error δ grows as 2·sin(θ/2)·δ, so
    /// at θ = 177.6° a drag replayed **2.86° away from where it finished**.
    /// Found by the round-trip test, not by reading this. So the snapped
    /// candidate is now built and CHECKED against the real rotation, and
    /// kept only if it is within the same tenth of a degree the angle is
    /// written at.
    ///
    /// A rotation about the NEGATIVE of an axis is written as the long way
    /// round the positive one — 270° about y rather than −90° — because the
    /// grammar has no `about -y` and `turn the view -90 degrees` is worse
    /// English than either.
    public static func rotation(from base: simd_quatf, to now: simd_quatf)
        -> (degrees: Float, axis: SIMD3<Float>)? {
        // **THE ROTATION `turn` WOULD NEED, not the one between the two
        // orientations.** `turn` applies the inverse of what it is given,
        // because it turns the object and the camera holds the eye — so the
        // sentence has to carry that inverse, or a drag replays backwards.
        // `base * now⁻¹` and not `now * base⁻¹` for exactly that reason, and
        // `CameraSentenceTests` is what would catch it being the other way.
        let q = simd_normalize(base * now.inverse)
        // `simd_quatf.angle` is 2·acos(w) and loses sign near the identity,
        // so the axis is taken from the vector part and the sign handled here.
        let w = min(max(q.real, -1), 1)
        var degrees = 2 * acos(abs(w)) * 180 / .pi
        guard degrees.isFinite else { return nil }
        var axis = q.imag
        // A negative real part is the same rotation written the long way
        // round; flipping both keeps the angle in [0, 180].
        if w < 0 { axis = -axis }
        let length = simd_length(axis)
        guard length > 1e-6, degrees >= 0.1 else { return nil }
        axis /= length
        degrees = (degrees * 10).rounded() / 10
        // **THE SHORT ANGLE ABOUT A NEGATED AXIS, NOT THE LONG WAY ROUND A
        // POSITIVE ONE.** Marc's ruling of 2026-12-18, `negative-named`.
        //
        // This tried `(unit, degrees)` and `(unit, 360 - degrees)`, because
        // the only way to name an anti-aligned axis POSITIVELY is to go the
        // long way round it. So a drag one way wrote `22.9 degrees about y`
        // and the same drag the other way wrote `337.1 degrees about y` —
        // both correct, both replaying exactly, and the second looking like
        // a mistake to anyone reading their own script. No round-trip guard
        // could see it: those ask where the camera lands, never whether the
        // sentence can be read.
        //
        // `-y` now resolves, so the honest spelling is available and the
        // 360-complement is not needed: one angle, in [0, 180], about
        // whichever of the six named directions it actually turns around.
        for unit in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0),
                     SIMD3<Float>(0, 0, 1)] {
            for candidateAxis in [unit, -unit] {
                // The cheap test first, so the quaternion is only built for
                // an axis that is plausibly the right one.
                guard simd_dot(axis, candidateAxis) > 0.99 else { continue }
                let snapped = simd_quatf(angle: degrees * .pi / 180,
                                         axis: candidateAxis)
                if deviation(snapped, q) < 0.1 {
                    return (degrees, candidateAxis)
                }
            }
        }
        return (degrees, axis)
    }

    /// **How far apart two rotations put the same directions, in degrees.**
    ///
    /// Compared by what they DO rather than by their components, because `q`
    /// and `-q` are the same rotation and differ in every component — a
    /// component-wise comparison calls half the correct answers wrong.
    ///
    /// Three basis vectors and one in general position: the basis alone
    /// misses a rotation about a basis axis itself, since that axis is
    /// fixed by it.
    public static func deviation(_ a: simd_quatf, _ b: simd_quatf) -> Float {
        var worst: Float = 0
        for v in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0),
                  SIMD3<Float>(0, 0, 1),
                  simd_normalize(SIMD3<Float>(1, 2, 3))] {
            let d = min(max(simd_dot(simd_act(a, v), simd_act(b, v)), -1), 1)
            worst = max(worst, acos(d) * 180 / .pi)
        }
        return worst
    }

    /// The axis half of that rotation, spelled the way the grammar spells it.
    ///
    /// `about y` when it is axis-aligned and `about the axis a b c` when it
    /// is not — the two forms `ParserClauses` accepts. Here rather than in
    /// the app because the CLI's `--run` reporting wants the same string, and
    /// two formatters of one sentence drift.
    ///
    /// **A NEGATIVE AXIS IS NAMED, NOT SPELLED OUT.** Marc's ruling of
    /// 2026-12-18, `negative-named`.
    ///
    /// This used to fall through to the general form, under a comment
    /// reading *"a `-y` the grammar cannot read"* — true when it was
    /// written, and the thing the ruling changed. `rotation(from:to:)` now
    /// produces negated axes rather than going the long way round a
    /// positive one, so this is the common path for half of every drag.
    public static func axisPhrase(_ axis: SIMD3<Float>) -> String {
        for (name, unit) in [("x", SIMD3<Float>(1, 0, 0)),
                             ("y", SIMD3<Float>(0, 1, 0)),
                             ("z", SIMD3<Float>(0, 0, 1)),
                             ("-x", SIMD3<Float>(-1, 0, 0)),
                             ("-y", SIMD3<Float>(0, -1, 0)),
                             ("-z", SIMD3<Float>(0, 0, -1))] {
            // **ONLY WHEN THE NUMBERS WOULD SAY THE SAME.** This asked for
            // a dot product over 0.9999, which is anything within 0.81° of
            // the axis, and a turn of nearly 180° about an axis 0.8° out
            // lands 1.6° away. `rotation(from:to:)` had already declined
            // to snap exactly those, and this snapped them on the way to
            // the page. Found by reading on 2026-12-02 and reproduced by
            // `CameraSentenceTests.nearlyNamed`; not seen in a real drag.
            // Three decimals is what the general form writes, so an
            // axis that rounds to the unit vector at three decimals is one
            // the name states exactly as well as the numbers would.
            let d = simd_abs(axis - unit)
            if simd_reduce_max(d) < 0.0005 { return "about \(name)" }
        }
        return "about the axis "
            + [axis.x, axis.y, axis.z]
                .map { String(format: "%.3f", $0) }
                .joined(separator: " ")
    }

    /// Orients the camera along the molecule's principal axes.
    ///
    /// **`frame` centres and scales and never rotates**, so the view was
    /// whatever orientation the coordinates happened to be deposited in. For
    /// a globular protein that is merely arbitrary; for the Drew–Dickerson
    /// dodecamer it put the camera **down the helix axis**, and a B-DNA
    /// duplex rendered as two concentric circles. The geometry was right and
    /// the figure was unreadable.
    ///
    /// This is what PyMOL's `orient` does, and nearly every published figure
    /// uses it: the largest principal axis across the screen, the second
    /// vertical, the smallest towards the viewer — so the molecule shows its
    /// broadest face and a duplex looks like a duplex.
    ///
    /// Computed from the covariance matrix by Jacobi rotation. Twelve sweeps
    /// is far more than a symmetric 3×3 needs and still costs nothing against
    /// a single frame.
    public mutating func orient(_ points: [SIMD3<Float>]) {
        guard points.count >= 3 else { return }
        var centre = SIMD3<Float>.zero
        for p in points { centre += p }
        centre /= Float(points.count)

        var c = simd_float3x3(0)
        for p in points {
            let d = p - centre
            c.columns.0 += d * d.x
            c.columns.1 += d * d.y
            c.columns.2 += d * d.z
        }
        let n = Float(points.count)
        c.columns.0 /= n; c.columns.1 /= n; c.columns.2 /= n

        var a = c
        var v = matrix_identity_float3x3
        for _ in 0..<12 {
            // The largest off-diagonal element decides which plane to rotate.
            var p = 0, q = 1
            var best = abs(a[1][0])
            if abs(a[2][0]) > best { best = abs(a[2][0]); p = 0; q = 2 }
            if abs(a[2][1]) > best { best = abs(a[2][1]); p = 1; q = 2 }
            guard best > 1e-7 else { break }
            let app = a[p][p], aqq = a[q][q], apq = a[q][p]
            let theta = 0.5 * atan2(2 * apq, aqq - app)
            let cs = cos(theta), sn = sin(theta)
            var r = matrix_identity_float3x3
            r[p][p] = cs; r[q][q] = cs
            r[q][p] = -sn; r[p][q] = sn
            a = r.transpose * a * r
            v = v * r
        }

        // Sorted by eigenvalue: the widest extent first.
        var axes = [(value: a[0][0], axis: SIMD3(v[0][0], v[0][1], v[0][2])),
                    (value: a[1][1], axis: SIMD3(v[1][0], v[1][1], v[1][2])),
                    (value: a[2][2], axis: SIMD3(v[2][0], v[2][1], v[2][2]))]
        axes.sort { $0.value > $1.value }

        let right = simd_normalize(axes[0].axis)
        var up = simd_normalize(axes[1].axis)
        // The view direction is the SMALLEST axis, so the molecule presents
        // its broadest face rather than its thinnest.
        var forward = simd_normalize(simd_cross(right, up))
        // Re-orthogonalise: twelve Jacobi sweeps leave a little drift, and a
        // non-orthonormal basis shears the whole scene.
        up = simd_normalize(simd_cross(forward, right))
        if simd_length(forward) < 1e-6 { forward = SIMD3(0, 0, 1) }
        orientation = simd_quatf(simd_float3x3(columns: (right, up, forward)))
    }

    /// **THE SAME ORIENTATION, WITH BIOLOGY DECIDING WHICH WAY IS UP.**
    ///
    /// Marc, 2026-12-03: *"kinases should load with the N-lobe at the top,
    /// and GPCRs with the ECD at the top and TM helices vertical"*.
    ///
    /// `orient` above picks all three axes from the shape, which is right
    /// when nothing is known about what the molecule IS. When a database
    /// has said which end is which — `LoadOrientation.upDirection`, read
    /// from the KLIFS or GPCRdb assignment — that beats the shape, because
    /// the deposited frame carries no meaning and a kinase's inertia
    /// tensor does not know where its N-lobe is.
    ///
    /// **ONE AXIS IS FIXED, NOT THREE.** `up` is given; the rotation still
    /// free about it is chosen by the same widest-extent rule, applied to
    /// the points projected onto the plane perpendicular to `up`. So the
    /// molecule still presents its broadest face, and this is one
    /// orientation routine with a constraint rather than a second routine
    /// that could disagree with the first.
    public mutating func orient(_ points: [SIMD3<Float>],
                                up hint: SIMD3<Float>?) {
        guard let hint, simd_length(hint) > 1e-6, points.count >= 3 else {
            orient(points)
            return
        }
        let up = simd_normalize(hint)
        var centre = SIMD3<Float>.zero
        for p in points { centre += p }
        centre /= Float(points.count)

        // The 2×2 covariance of the points IN THE PLANE, in any basis of
        // that plane; its principal axis is the widest in-plane direction.
        var e0 = simd_cross(up, SIMD3<Float>(0, 0, 1))
        if simd_length(e0) < 1e-3 { e0 = simd_cross(up, SIMD3<Float>(1, 0, 0)) }
        e0 = simd_normalize(e0)
        let e1 = simd_normalize(simd_cross(up, e0))
        var sxx: Float = 0, syy: Float = 0, sxy: Float = 0
        for p in points {
            let d = p - centre
            let x = simd_dot(d, e0), y = simd_dot(d, e1)
            sxx += x * x; syy += y * y; sxy += x * y
        }
        // The principal angle of a symmetric 2×2.
        let angle = 0.5 * atan2(2 * sxy, sxx - syy)
        var right = simd_normalize(cos(angle) * e0 + sin(angle) * e1)
        var forward = simd_normalize(simd_cross(right, up))
        // Re-orthogonalise, as `orient` does: a non-orthonormal basis
        // shears the whole scene.
        right = simd_normalize(simd_cross(up, forward))
        if simd_length(forward) < 1e-6 { forward = SIMD3(0, 0, 1) }
        orientation = simd_quatf(simd_float3x3(columns: (right, up, forward)))
    }

    /// The bounding sphere of a set of points, for `frame`.
    public static func boundingSphere(_ points: [SIMD4<Float>])
        -> (centre: SIMD3<Float>, radius: Float) {
        guard !points.isEmpty else { return (.zero, 1) }
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in points {
            let v = SIMD3(p.x, p.y, p.z)
            // Include the atom's own radius, or the outermost atoms are clipped.
            lo = simd_min(lo, v - SIMD3(repeating: p.w))
            hi = simd_max(hi, v + SIMD3(repeating: p.w))
        }
        let centre = (lo + hi) / 2
        var radius: Float = 0
        for p in points {
            let v = SIMD3(p.x, p.y, p.z)
            radius = max(radius, simd_length(v - centre) + p.w)
        }
        return (centre, radius)
    }
}

/// What the shaders need, laid out to match the Metal struct exactly.
///
/// `MemoryLayout` agreement is asserted in the tests rather than assumed: a
/// mismatch here does not fail to compile, it draws garbage.
public struct CameraUniforms: Sendable, Equatable {
    public var viewProjection: simd_float4x4
    public var view: simd_float4x4
    /// The projection alone. The impostor vertex shader offsets the quad in
    /// VIEW space and must then project that — it cannot use viewProjection,
    /// which would apply the view transform a second time.
    public var projection: simd_float4x4
    public var eye: SIMD4<Float>
    /// (width, height, 1/width, 1/height)
    public var viewport: SIMD4<Float>
    /// (near, far, isOrthographic, unused)
    public var depthParams: SIMD4<Float>
    /// (atomCount, instanceCount, 0, 0). The instanced draw issues
    /// atomCount × instanceCount instances and the shader divides to recover
    /// which atom and which symmetry operator it is — so one copy of the
    /// geometry serves every copy of the assembly.
    public var instancing: SIMD4<Float>
    /// (specularExponent, specularStrength, posterise, boundaryAA). The
    /// last is read by the ribbon's fragment alone: see `ColourBoundary`.
    ///
    /// §6'S MATERIALS REACHED THE SHADER THROUGH NOTHING.
    ///
    /// `Material`, `TierAAppearance` and `MaterialApproximation` have existed
    /// since Phase 2 with the specular and roughness figures §6 implies;
    /// `SceneState.materials` records what a script asks for; and
    /// `SurfaceRaymarch` reads them. The IMPOSTOR path — every cartoon,
    /// stick and sphere in every figure — used a fixed Lambert, so all seven
    /// materials rendered **byte-identically**.
    ///
    /// The fragment shader's own comment claimed otherwise: *"Tier A
    /// lighting: Lambert plus ambient. The material model lands with tiers B
    /// and C, and tier A approximates it."* It did not approximate it. A
    /// comment asserting behaviour the code does not have is worse than no
    /// comment, because it stops the next reader checking.
    public var material: SIMD4<Float>
    /// (key, fill, rim, ambient) — §6's named light rig.
    ///
    /// STYLE.md's own decision log says the five presets are "implemented as
    /// a view-space light rig and reached through `--lighting`". That was
    /// true of `gawp-cli raymarch` and false of the figure path every user
    /// takes: `run --lighting flat` rendered byte-identically to the default,
    /// because the three shaders every figure uses had one hard-coded light.
    ///
    /// `Lighting.intensities` and `Lighting.ambient` have carried the numbers
    /// since the materials work in task 4.14. Nothing read them here.
    public var lighting: SIMD4<Float>
    /// **THE SEAM BAND — (half width in Å, on/off, 0, 0).**
    ///
    /// A surface's colour boundary is EXACT and perfectly hard: the mesh
    /// cuts each two-colour triangle along the real boundary and puts two
    /// vertices there, one labelled per side, so every sub-triangle is one
    /// colour and `boundaryChoice`'s soft path — which only fires on a
    /// triangle that spans two — never runs. The two fixes cancelled: the
    /// boundary became a geometrically perfect knife edge. Measured, a one
    /// pixel transition across it.
    ///
    /// Marc, 2026-12-14: *"the surface should be smoother and I want
    /// smoother transitions between colors, and not straight line edge
    /// transitions"*.
    ///
    /// LAST IN THE STRUCT, and that is not an accident: three Metal files
    /// declare their own copy of this layout, two of them stop short of the
    /// end, and a field added anywhere else would misalign every matrix
    /// after it in those copies. A field at the end is simply not read by a
    /// shader that does not know about it.
    ///
    /// Off by default, so only the draw that asks for it — the surface —
    /// pays any attention to `normal.w`, which the cartoon packs its pick
    /// ID into.
    public var seam: SIMD4<Float> = .zero

    public init(camera: Camera, width: Int, height: Int,
                atomCount: Int = 0, instanceCount: Int = 1,
                jitter: SIMD2<Float> = .zero,
                material: TierAAppearance
                    = TierAAppearance(approximating: .matte),
                lighting: Lighting = .threePoint,
                boundaryAA: Bool = true,
                /// Half the width of the colour blend, in Ångström. Zero
                /// leaves the boundary as it was.
                seamBand: Float = 0) {
        let aspect = Float(width) / Float(max(height, 1))
        // The jitter reaches the shaders through BOTH matrices or the impostor
        // quads land on the jittered projection while their depths come from
        // an unjittered one — which reads as z-fighting that appears only when
        // the image settles, the worst kind to track down.
        let p = camera.projectionMatrix(aspect: aspect, jitter: jitter)
        viewProjection = p * camera.viewMatrix
        view = camera.viewMatrix
        projection = p
        let e = camera.eye
        eye = SIMD4(e.x, e.y, e.z, 1)
        viewport = SIMD4(Float(width), Float(height),
                         1 / Float(max(width, 1)), 1 / Float(max(height, 1)))
        // **THE SLAB'S PLANES, not the raw ones.** The shaders linearise
        // depth against this range; fed the unclipped planes while the
        // projection used the clipped ones, every impostor's reconstructed
        // depth would be wrong by the slab's own ratio — a figure that
        // clipped correctly and shaded as if it had not.
        depthParams = SIMD4(camera.effectiveNear, camera.effectiveFar,
                            camera.isOrthographic ? 1 : 0, 0)
        instancing = SIMD4(Float(atomCount), Float(instanceCount), 0, 0)
        self.material = SIMD4(material.specularExponent,
                              material.specularStrength,
                              material.posterise ? 1 : 0,
                              boundaryAA ? 1 : 0)
        let i = lighting.intensities
        self.lighting = SIMD4(i.key, i.fill, i.rim, lighting.ambient)
        seam = SIMD4(seamBand, seamBand > 0 ? 1 : 0, 0, 0)
    }
}

import GAWPData

extension Camera {
    /// Frames the camera on a selection, as `look at X` means.
    ///
    /// EXTRACTED RATHER THAN COPIED. The CLI had this inline, and the app had
    /// nothing — so `look at the ligand` worked in a script and **did nothing
    /// in the viewport**, silently, which is the failure `INTERFACE.md` §0
    /// lists as PyMOL tell 7. In an interactive viewer it is also one of the
    /// most natural things a user types.
    ///
    /// A second copy in the app would have been the other failure this
    /// codebase already records: *"This was a second implementation of
    /// `SceneRenderer.build`, and the two drifted exactly as two
    /// implementations do."* A script and the viewport disagreeing about
    /// where `look at the ligand` points is a figure that cannot be
    /// reproduced from its own script.
    ///
    /// The 4 Å padding is the CLI's, kept verbatim: it is what stops a
    /// tightly-framed ligand touching the edge of the figure.
    public mutating func frame(on atoms: [Int], in s: Structure) -> (
        centre: SIMD3<Float>, radius: Float)? {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var any = false
        for i in atoms where i >= 0 && i < s.atomCount {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            lo = simd_min(lo, p); hi = simd_max(hi, p)
            any = true
        }
        guard any else { return nil }
        let centre = (lo + hi) * 0.5
        let radius = simd_length(hi - lo) * 0.5 + 4
        frame(centre: centre, radius: radius)
        return (centre, radius)
    }
}
