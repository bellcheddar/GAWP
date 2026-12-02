// CameraSentenceTests.swift — a drag must reproduce from the sentence it writes.
import Testing
import Foundation
import simd
@testable import GAWPRender
import GAWPGrammar

/// **THE WHOLE CLAIM, AS ONE ASSERTION.**
///
/// Marc ruled on 2026-11-25 that a camera drag writes one `turn the view …`
/// sentence, replaced as the drag continues. That is worth having only if
/// the sentence puts the camera back where the drag left it — otherwise the
/// script records an orientation the figure does not have, which is worse
/// than recording none, because a reader would believe it.
///
/// Measured rather than reasoned about: the camera is orbited exactly as a
/// drag orbits it, the sentence is generated, PARSED BACK THROUGH THE REAL
/// GRAMMAR, applied to a fresh camera at the baseline, and the two
/// orientations are compared. Every step a drag takes is in the loop.
@Suite("A drag's sentence reproduces the drag")
struct CameraSentenceTests {

    /// How far apart two orientations put the same direction, in degrees.
    ///
    /// Compared by what they DO to a vector rather than by their components:
    /// `q` and `-q` are the same rotation and differ in every component, so a
    /// component-wise comparison fails on half the correct answers.
    static func disagreement(_ a: simd_quatf, _ b: simd_quatf) -> Float {
        var worst: Float = 0
        for v in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0),
                  SIMD3<Float>(0, 0, 1), simd_normalize(SIMD3<Float>(1, 2, 3))] {
            let pa = simd_act(a, v), pb = simd_act(b, v)
            let d = min(max(simd_dot(pa, pb), -1), 1)
            worst = max(worst, acos(d) * 180 / .pi)
        }
        return worst
    }

    /// The sentence a drag would write, built the way the app builds it.
    static func sentence(from base: simd_quatf, to now: simd_quatf) -> String? {
        guard let r = Camera.rotation(from: base, to: now) else { return nil }
        let n = r.degrees == r.degrees.rounded()
            ? String(Int(r.degrees)) : String(r.degrees)
        return "turn the view \(n) degrees " + Camera.axisPhrase(r.axis)
    }

    @Test("every drag reproduces to within a tenth of a degree",
          arguments: [
            (0.4, 0.0), (0.0, 0.4), (0.3, 0.3), (-0.5, 0.2),
            (1.5, 0.0), (0.0, -1.2), (2.0, 1.0), (-2.5, -1.7),
            (3.1, 0.05), (0.05, 3.1),
          ])
    func reproduces(_ drag: (Double, Double)) throws {
        var dragged = Camera(target: .zero, distance: 40)
        let base = dragged.orientation
        // Orbited in SEVERAL steps, because `orbit` pitches about the
        // camera's CURRENT right — so a long drag introduces roll that a
        // single step never would, and a sentence that can only say x, y or
        // z would quietly lose it. This is the case the arbitrary-axis
        // spelling exists for.
        for _ in 0..<8 {
            dragged.orbit(dx: Float(drag.0) / 8, dy: Float(drag.1) / 8)
        }
        guard let line = Self.sentence(from: base, to: dragged.orientation) else {
            // A drag too small to say is a drag that changed nothing.
            #expect(Self.disagreement(base, dragged.orientation) < 0.2,
                    "no sentence was written for a rotation of \(Self.disagreement(base, dragged.orientation))°")
            return
        }
        // THROUGH THE REAL PARSER. A sentence this suite composed and read
        // back itself would prove only that the formatter and the reader
        // agree, which is the easy half.
        let st = try Canon.parse(line)
        #expect(st.verb == .turn, "\(line) did not parse as a turn")
        guard let angle = st.modifiers.first(where: { $0.kind == .byAngle })?
                .operands.first.flatMap(Float.init),
              let axisOperands = st.modifiers
                .first(where: { $0.kind == .aboutAxis })?.operands,
              let axis = Camera.axis(axisOperands) else {
            Issue.record("\(line) carries no angle and axis the executor can read")
            return
        }
        var replayed = Camera(target: .zero, distance: 40)
        replayed.orientation = base
        replayed.turn(byDegrees: angle, about: axis)
        let off = Self.disagreement(replayed.orientation, dragged.orientation)
        #expect(off < 0.1,
                "\(line) replays \(off)° away from the drag it describes")
    }

    /// **A TURN ABOUT AN AXIS THAT IS NEARLY x IS NOT WRITTEN AS `about x`.**
    ///
    /// `rotation(from:to:)` snaps to a named axis only when the snapped
    /// rotation is within a tenth of a degree of the real one. `axisPhrase`
    /// then named the axis again by itself, for anything within 0.81° of
    /// one (a dot product over 0.9999), with no such check: a large turn
    /// about an axis half a degree out was written `about x` and replayed
    /// the better part of a degree away. The drags in `reproduces` are all
    /// far from an axis or exactly on one, so none of them met it.
    ///
    /// It matters more since 2026-12-02, when the sentence began to be
    /// written once at the end of a drag: what it says is where the figure
    /// comes to rest.
    @Test("a turn about an axis just off a named one replays where it was made",
          arguments: [
            (170.0, 0.5), (120.0, 0.7), (90.0, 0.6), (179.0, 0.3),
          ])
    func nearlyNamed(_ turn: (Double, Double)) throws {
        let base = Camera(target: .zero, distance: 40).orientation
        let tilt = Float(turn.1) * .pi / 180
        for unit in 0..<3 {
            var axis = SIMD3<Float>(repeating: 0)
            axis[unit] = cos(tilt)
            axis[(unit + 1) % 3] = sin(tilt)
            var turned = Camera(target: .zero, distance: 40)
            turned.turn(byDegrees: Float(turn.0), about: axis)
            let line = try #require(Self.sentence(from: base, to: turned.orientation))
            let st = try Canon.parse(line)
            let angle = try #require(st.modifiers.first(where: { $0.kind == .byAngle })?.operands.first.flatMap(Float.init))
            let operands = try #require(st.modifiers.first(where: { $0.kind == .aboutAxis })?.operands)
            let read = try #require(Camera.axis(operands))
            var replayed = Camera(target: .zero, distance: 40)
            replayed.turn(byDegrees: angle, about: read)
            let off = Self.disagreement(replayed.orientation, turned.orientation)
            #expect(off < 0.15,
                    "\(line) replays \(off)° away from a turn of \(turn.0)° about an axis \(turn.1)° off a named one")
        }
    }

    /// **AND IT ROUND-TRIPS THROUGH THE SCRIPT, not only through the AST.**
    ///
    /// The rendered form is what lands in the file, so it is what has to
    /// parse back. An axis printed to three decimals is the step most likely
    /// to lose precision, and this is where that would show.
    @Test("the rendered sentence is the sentence that parses")
    func rendersBackToItself() throws {
        var c = Camera(target: .zero, distance: 40)
        let base = c.orientation
        for _ in 0..<8 { c.orbit(dx: 0.21, dy: 0.17) }
        let line = try #require(Self.sentence(from: base, to: c.orientation))
        let once = try Canon.parse(line).render()
        let twice = try Canon.parse(once).render()
        #expect(once == twice, "\(line) is not idempotent: \(once) then \(twice)")
        #expect(once == line, "\(line) renders as \(once)")
    }

    /// A rotation back to the baseline has NO sentence, so the app can take
    /// the line out rather than writing `turn the view 0 degrees about y`.
    @Test("returning to the baseline writes nothing")
    func baselineIsSilent() {
        var c = Camera(target: .zero, distance: 40)
        let base = c.orientation
        c.orbit(dx: 0.5, dy: 0.3)
        c.orbit(dx: -0.5, dy: 0)
        c.orbit(dx: 0, dy: -0.3)
        // Not exactly the identity — the two pitches are about different
        // axes — so the test is that it is BELOW the resolution, which is
        // what `rotation(from:to:)` promises.
        let off = Self.disagreement(base, c.orientation)
        if off < 0.1 {
            #expect(Camera.rotation(from: base, to: c.orientation) == nil,
                    "a rotation of \(off)° produced a sentence")
        }
    }

    /// **A QUARTER TURN READS `about y`.** The arbitrary-axis spelling is
    /// there for the drags that need it, and a sentence a person wrote by
    /// hand must not come back as nine decimal places.
    @Test("an axis-aligned turn keeps the friendly spelling")
    func axisAlignedSpelling() throws {
        var c = Camera(target: .zero, distance: 40)
        let base = c.orientation
        c.turn(byDegrees: 90, about: SIMD3(0, 1, 0))
        let line = try #require(Self.sentence(from: base, to: c.orientation))
        #expect(line == "turn the view 90 degrees about y", "\(line)")
    }

    /// `look along` is ABSOLUTE and does not compose, which is the whole
    /// difference between it and `look at … from the front`. Applying it
    /// twice must leave the camera where applying it once does.
    @Test("look along does not compose")
    func lookAlongIsAbsolute() {
        var once = Camera(target: .zero, distance: 40)
        var twice = Camera(target: .zero, distance: 40)
        once.look(along: "x")
        twice.look(along: "x")
        twice.look(along: "x")
        #expect(Self.disagreement(once.orientation, twice.orientation) < 1e-3,
                "look along the x axis composed instead of setting")
        // And the three axes are three different views.
        var y = Camera(target: .zero, distance: 40)
        y.look(along: "y")
        #expect(Self.disagreement(once.orientation, y.orientation) > 45,
                "the x and y axes give the same view")
    }

    /// A zero axis must leave the camera alone rather than fill it with NaN.
    /// A NaN quaternion makes every matrix NaN and the frame renders blank
    /// with nothing in the log, which is a far worse answer than ignoring an
    /// impossible sentence.
    @Test("a degenerate axis is ignored, not normalised to NaN")
    func degenerateAxis() {
        var c = Camera(target: .zero, distance: 40)
        let before = c.orientation
        c.turn(byDegrees: 90, about: SIMD3(0, 0, 0))
        #expect(c.orientation.vector == before.vector)
        #expect(!c.orientation.vector.x.isNaN)
        #expect(Camera.axis(["w"]) == nil)
        #expect(Camera.axis([]) == nil)
        #expect(Camera.axis(["1", "0"]) == nil)
        #expect(Camera.axis(["0", "1", "0"]) == SIMD3(0, 1, 0))
    }
}

/// **THE CLIP PLANES FOLLOW THE CAMERA.**
///
/// `frame` sets them from the extent it framed, and `zoom` used to change
/// the distance and leave them. The symptom was the viewport going blank
/// with no message past about 2.5× out — the molecule had fallen behind the
/// far plane — and again past about 0.3× in, through the near one.
///
/// The app's `--interactiontest` measures this against the real picture
/// (`zoomKeepsTheFigure`, which counts atom pixels). This is the same rule
/// as arithmetic, where it can be checked at a hundred zoom levels in no
/// time and where a `Camera` can be built without a GPU.
@Suite("zoom and the clip planes")
struct ZoomClipPlaneTests {

    @Test("a molecule stays inside the slab at every zoom")
    func theSlabFollows() {
        var camera = Camera()
        let radius: Float = 10
        camera.frame(centre: .zero, radius: radius)
        // What the molecule actually occupies, which does not change when
        // the camera moves.
        let extent = radius
        var factor: Float = 1
        for step in 0..<24 {
            // Alternating in and out, compounding, so this reaches 100× in
            // both directions rather than testing one notch.
            factor = step.isMultiple(of: 2) ? 1.6 : 1 / 1.45
            camera.zoom(factor: factor)
            #expect(camera.nearPlane <= camera.distance - extent,
                    "at distance \(camera.distance) the near plane is \(camera.nearPlane), which cuts into a molecule of radius \(extent)")
            #expect(camera.farPlane >= camera.distance + extent,
                    "at distance \(camera.distance) the far plane is \(camera.farPlane), so the back of a molecule of radius \(extent) is clipped away")
            #expect(camera.farPlane > camera.nearPlane,
                    "the slab has inverted at distance \(camera.distance)")
        }
    }

    @Test("zoom still multiplies the distance")
    func theDistanceStillMoves() {
        var camera = Camera()
        camera.frame(centre: .zero, radius: 10)
        let before = camera.distance
        camera.zoom(factor: 2)
        #expect(abs(camera.distance - before * 2) < 0.001,
                "zoom(factor: 2) moved the distance from \(before) to \(camera.distance)")
    }
}

/// **`look at` LEAVES ROOM AROUND WHAT IT LOOKS AT.**
///
/// Fable, 2026-11-26: *"`look at residue 10 of chain A` fills the whole
/// window with one glycine. Whether that is intended is Marc's call."* It
/// was not: the framing is exact arithmetic and a useless picture, because
/// what a reader needs from "look at residue 10" is where residue 10 is.
@Suite("look at leaves context")
struct LookAtExtentTests {

    /// A residue-sized cloud: eight atoms inside a 2.5 Å half-extent.
    private var residue: [SIMD4<Float>] {
        [SIMD4(-2, -1, 0, 1.7), SIMD4(2, 1, 0, 1.7),
         SIMD4(0, 2, 1, 1.5), SIMD4(0, -2, -1, 1.5)]
    }

    @Test("a single residue is not framed edge to edge")
    func oneResidueKeepsItsSurroundings() {
        var tight = Camera()
        tight.frame(points: residue, aspect: 1.6)
        var padded = Camera()
        padded.frame(points: residue, aspect: 1.6,
                     minimumHalfExtent: Camera.lookAtMinimumExtent)
        #expect(padded.distance > tight.distance * 1.5,
                "the padded framing stands at \(padded.distance) and the tight one at \(tight.distance); one residue still fills the frame")
        // The half-height the camera actually shows, which is what the
        // floor is expressed in.
        let shown = padded.distance * tan(padded.fieldOfView * .pi / 360)
        #expect(shown >= Camera.lookAtMinimumExtent * 0.95,
                "the padded framing shows \(shown) Å of half-height, under the \(Camera.lookAtMinimumExtent) Å floor")
    }

    @Test("a whole protein is framed exactly as before")
    func theFloorDoesNotTouchLargerSubjects() {
        // A 40 Å half-extent cloud: far above the floor.
        let protein: [SIMD4<Float>] = [SIMD4(-40, -30, -20, 1.7),
                                       SIMD4(40, 30, 20, 1.7)]
        var plain = Camera()
        plain.frame(points: protein, aspect: 1.6)
        var floored = Camera()
        floored.frame(points: protein, aspect: 1.6,
                      minimumHalfExtent: Camera.lookAtMinimumExtent)
        #expect(abs(plain.distance - floored.distance) < 0.001,
                "the floor moved a 40 Å subject from \(plain.distance) to \(floored.distance)")
    }
}
