import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData
import GAWPGrammar

/// **THE CLIPPING MARC ASKED FOR, as the camera's own state.**
///
/// His first item of 2026-12-17: *"simple key-mouse combinations to allow
/// translation, zoom, clipping, and better navigation overall"*. Clipping was
/// the one of the four that did not exist — concept D's depth rows were all
/// `.planned`, and `⌥` deliberately showed its meaning and no gesture because
/// there was nothing to bind it to.
@Suite("the camera's depth slab")
struct CameraSlabTests {

    static func framed() -> Camera {
        var c = Camera(isOrthographic: false)
        c.frame(centre: .zero, radius: 20)
        return c
    }

    /// Nothing changes until a slab is set. Every figure GAWP has made was
    /// made without one, and the planes it uses are the derived ones.
    @Test("no slab means the planes the camera already had")
    func noSlabChangesNothing() {
        let c = Self.framed()
        #expect(c.slab == nil)
        #expect(c.effectiveNear == c.nearPlane)
        #expect(c.effectiveFar == c.farPlane)
    }

    @Test("a slab is a thickness about the target, in angstroms")
    func thicknessAboutTheTarget() {
        var c = Self.framed()
        c.slab = Camera.Slab(thickness: 10)
        #expect(abs(c.effectiveFar - c.effectiveNear - 10) < 1e-4,
                "the slab is \(c.effectiveFar - c.effectiveNear) Å thick")
        // Centred on the TARGET, which is where the molecule is — a slab
        // measured from the eye would slide off it on every zoom.
        let centre = (c.effectiveNear + c.effectiveFar) / 2
        let adrift = "the slab is centred \(centre) from the eye, not at "
            + "the target's \(c.distance)"
        #expect(abs(centre - c.distance) < 1e-3, "\(adrift)")
    }

    /// **THE WHOLE REASON THE SLAB IS SEPARATE STATE.** `zoom(factor:)`
    /// recovers the molecule's radius from the planes — `(distance -
    /// nearPlane) / 2` — and rewrites both. A slab stored in `nearPlane`
    /// would be wiped by the next scroll notch, which is what
    /// `NavigationBindings` recorded as the reason these rows were planned.
    @Test("a zoom does not wipe the slab")
    func zoomKeepsIt() {
        var c = Self.framed()
        c.slab = Camera.Slab(thickness: 8)
        for _ in 0..<12 { c.zoom(factor: 1.1) }
        for _ in 0..<12 { c.zoom(factor: 0.9) }
        let wiped = "twenty-four scroll notches changed the slab to "
            + "\(String(describing: c.slab))"
        #expect(c.slab == Camera.Slab(thickness: 8), "\(wiped)")
        let thinned = "the slab is \(c.effectiveFar - c.effectiveNear) Å "
            + "after zooming"
        #expect(abs(c.effectiveFar - c.effectiveNear - 8) < 1e-3,
                "\(thinned)")
    }

    /// **AND A PAN AND AN ORBIT DO NOT EITHER.** A slab that survived zoom
    /// and vanished on a drag would be worse than one that never worked:
    /// the user would learn it is unreliable rather than absent.
    @Test("panning and orbiting leave the slab alone")
    func panAndOrbitKeepIt() {
        var c = Self.framed()
        let slab = Camera.Slab(thickness: 6)
        c.slab = slab
        c.target += SIMD3<Float>(5, -2, 1)
        c.orbit(dx: 0.4, dy: -0.3)
        #expect(c.slab == slab, "a drag changed the slab")
    }

    /// **MARC'S RULING: `look at` CLEARS IT.** Re-framing means *show me this
    /// thing*; a slab kept from the last subject hides the new one behind a
    /// plane nobody can see.
    ///
    /// Asserted of EVERY framing path, by name, rather than of the one that
    /// `look at` happens to call today — a fourth path added later must not
    /// quietly keep a slab.
    @Test("every way of framing clears the slab")
    func framingClearsIt() throws {
        let slab = Camera.Slab(thickness: 5)
        var a = Self.framed(); a.slab = slab
        a.frame(centre: SIMD3(1, 2, 3), radius: 12)
        #expect(a.slab == nil, "frame(centre:radius:) kept the slab")

        var b = Self.framed(); b.slab = slab
        b.frame(points: [SIMD4(0, 0, 0, 1.7), SIMD4(10, 4, -3, 1.7)],
                aspect: 1.6)
        #expect(b.slab == nil, "frame(points:aspect:) kept the slab")

        let s = try VectorFigureTests.structure("1ubq.cif")
        var d = Self.framed(); d.slab = slab
        _ = d.frame(on: Array(0..<s.atomCount), in: s)
        #expect(d.slab == nil, "frame(on:in:) kept the slab")

        // And the guard is not satisfied by a camera that never had one.
        var e = Self.framed(); e.slab = slab
        let vacuous = "the fixture does not set a slab, so the three "
            + "checks above would pass on an empty camera"
        #expect(e.slab != nil, "\(vacuous)")
    }

    /// **THE PROJECTION HAS TO READ IT**, or the slab is a number nothing
    /// draws — this repository's commonest defect. Measured through the
    /// matrix rather than by reading the source: a clipped camera and an
    /// unclipped one must not produce the same depth mapping.
    @Test("the projection changes when the slab does, in both modes")
    func projectionReadsIt() {
        for ortho in [false, true] {
            var c = Camera(isOrthographic: ortho)
            c.frame(centre: .zero, radius: 20)
            let open = c.projectionMatrix(aspect: 1.6)
            c.slab = Camera.Slab(thickness: 4)
            let clipped = c.projectionMatrix(aspect: 1.6)
            let mode = ortho ? "orthographic" : "perspective"
            #expect(open != clipped,
                    "the \(mode) projection ignores the slab")
            // And it is the DEPTH columns that moved, not the extent: a
            // slab must not change how wide the picture is.
            #expect(open.columns.0 == clipped.columns.0,
                    "the \(mode) slab changed the horizontal extent")
            #expect(open.columns.1 == clipped.columns.1,
                    "the \(mode) slab changed the vertical extent")
        }
    }

    /// A point inside the slab must land inside the depth range and a point
    /// behind it outside — the claim "clipping" actually makes. Checked in
    /// clip space, which is what the GPU tests against.
    @Test("a point behind the slab falls outside the depth range")
    func pointsAreCut() {
        var c = Camera(isOrthographic: true)
        c.frame(centre: .zero, radius: 20)
        c.slab = Camera.Slab(thickness: 6)
        let m = c.projectionMatrix(aspect: 1.0) * c.viewMatrix
        func depth(_ p: SIMD3<Float>) -> Float {
            let v = m * SIMD4(p.x, p.y, p.z, 1)
            return v.z / (v.w == 0 ? 1 : v.w)
        }
        let inside = depth(.zero)
        #expect(inside >= 0 && inside <= 1,
                "the target itself is clipped, at depth \(inside)")
        let behind = depth(c.forward * 20)
        let front = depth(c.forward * -20)
        let kept = "a point 20 Å behind the slab has depth \(behind) and one "
            + "20 Å in front has \(front); neither is outside 0...1, so "
            + "nothing is being cut"
        #expect(behind > 1 || behind < 0 || front > 1 || front < 0,
                "\(kept)")
    }

    /// **EQUALITY HAS TO NOTICE.** `Camera` has a hand-written `==` listing
    /// its fields; a slab left out of it compares equal to no slab, the
    /// engine skips the redraw, and ⌥-scroll moves a number nothing draws.
    @Test("two cameras differing only in their slab are not equal")
    func equalityNoticesTheSlab() {
        let a = Self.framed()
        var b = a
        b.slab = Camera.Slab(thickness: 9)
        #expect(a != b, "a slab change compares equal, so no frame is drawn")
        var d = a
        d.slab = Camera.Slab(thickness: 9.5)
        #expect(b != d, "two thicknesses compare equal")
    }

    /// **NO SETTING CAN INVERT THE FRUSTUM.** A slab pushed far enough in
    /// front of the camera, or given a zero or negative thickness, would
    /// otherwise produce near >= far and draw an empty picture with no error
    /// anywhere — the silent failure this project keeps finding.
    @Test("no thickness inverts the planes")
    func neverInverted() {
        var c = Self.framed()
        // Including thicknesses far wider than the camera's own distance,
        // which clamp the near plane and are the only way to invert this.
        for t in [Float(-5), -0.001, 0, 0.001, 0.1, 1, 1000, 1e6,
                  c.distance, c.distance * 2, c.distance * 100] {
            c.slab = Camera.Slab(thickness: t)
            let broken = "thickness \(t) gives near \(c.effectiveNear) and "
                + "far \(c.effectiveFar)"
            #expect(c.effectiveNear > 0, "\(broken)")
            #expect(c.effectiveFar > c.effectiveNear, "\(broken)")
        }
    }
    /// **`clip nothing` TAKES THE SLAB OFF, AND ONLY THE SLAB.** Before
    /// 2026-12-30 the one thing that cleared it was `look at`, which
    /// re-frames as well — so a figure could be un-clipped only by losing
    /// its view.
    @Test("clip nothing clears the slab and leaves the view where it was")
    func clipNothing() {
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { _ in nil }
        var camera = Camera()
        _ = ViewStatements.apply(["turn the view 30 degrees about y",
                                  "clip the view to 12 angstroms"],
                                 to: &camera, aspect: 1.6, padding: 0.06,
                                 spheres: spheres)
        #expect(camera.slab != nil, "the control: the slab was put on")
        let before = camera
        let said = ViewStatements.apply(["clip nothing"], to: &camera,
                                        aspect: 1.6, padding: 0.06,
                                        spheres: spheres)
        #expect(camera.slab == nil)
        var unclipped = before
        unclipped.slab = nil
        #expect(camera == unclipped,
                "clip nothing moved something other than the slab")
        #expect(said.contains { $0.contains("the slab is off") },
                "said: \(said)")
        // Asked of a view with no slab, it says so and changes nothing.
        let again = ViewStatements.apply(["clip nothing"], to: &camera,
                                         aspect: 1.6, padding: 0.06,
                                         spheres: spheres)
        #expect(camera == unclipped)
        #expect(again.contains { $0.contains("was not clipped") },
                "said: \(again)")
    }

    /// **`clip the view to the ligand`: A SLAB THAT HOLDS IT**, 2026-12-31.
    /// The slab is about what the camera looks at, so the camera looks at
    /// the thing; the direction and the distance are kept, and the slab is
    /// the diameter of the sphere that holds it.
    @Test("clipping to a thing centres the view on it and holds all of it")
    func clipToATarget() {
        // Three atoms of radius 1.5 on a line, centred on (10, 0, 0).
        let atoms: [SIMD4<Float>] = [SIMD4(6, 0, 0, 1.5), SIMD4(10, 0, 0, 1.5),
                                     SIMD4(14, 0, 0, 1.5)]
        var asked: [String] = []
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { object in
            asked.append(object.text)
            return object.text.contains("ligand") ? atoms : nil
        }
        var camera = Camera()
        _ = ViewStatements.apply(["turn the view 30 degrees about y"],
                                 to: &camera, aspect: 1.6, padding: 0.06,
                                 spheres: spheres)
        let before = camera
        let said = ViewStatements.apply(["clip the view to the ligand"],
                                        to: &camera, aspect: 1.6,
                                        padding: 0.06, spheres: spheres)
        #expect(asked.contains { $0.contains("ligand") },
                "the target was never resolved: \(asked)")
        #expect(simd_distance(camera.target, SIMD3(10, 0, 0)) < 1e-4)
        // 4 Å to the furthest centre, and its 1.5 Å of radius, twice.
        #expect(abs((camera.slab?.thickness ?? 0) - 11) < 1e-4,
                "\(String(describing: camera.slab))")
        // Nothing else moved: the same direction, the same distance.
        var expected = before
        expected.target = camera.target
        expected.slab = camera.slab
        #expect(camera == expected, "something other than the target moved")
        #expect(said.contains { $0.contains("11.0 Å") }, "said: \(said)")
        // Every atom is inside the slab, from any direction.
        for p in atoms {
            let d = simd_distance(SIMD3(p.x, p.y, p.z), camera.target) + p.w
            #expect(d <= (camera.slab?.thickness ?? 0) / 2 + 1e-4)
        }
    }

    @Test("clipping to what is not there says so and moves nothing")
    func clipToNothing() {
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { _ in nil }
        var camera = Camera()
        let before = camera
        let said = ViewStatements.apply(["clip the view to banana"],
                                        to: &camera, aspect: 1.6,
                                        padding: 0.06, spheres: spheres)
        #expect(camera == before)
        #expect(said.contains { $0.contains("NOT DONE") }, "said: \(said)")
    }

    @Test("clip the view with no thickness is ten ångströms")
    func clipDefault() {
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { _ in nil }
        var camera = Camera()
        _ = ViewStatements.apply(["clip the view"], to: &camera,
                                 aspect: 1.6, padding: 0.06, spheres: spheres)
        #expect(camera.slab?.thickness == 10)
    }

    /// **THE PAN MOVES THE VIEW, BY THE AMOUNT WRITTEN.** Along x and y
    /// the target moves on the screen's own axes and the camera keeps its
    /// distance; along z only the distance changes. Checked on the
    /// camera, which is what both binaries hand to the renderer.
    @Test("a pan by a distance moves the target, or the distance, by exactly that")
    func panByADistance() throws {
        var camera = Camera()
        camera.target = SIMD3<Float>(1, 2, 3)
        camera.distance = 80
        let before = camera
        func run(_ line: String) -> [String] {
            ViewStatements.apply([line], to: &camera, aspect: 1.6,
                                 padding: 0.06, spheres: { _ in nil })
        }
        let x = run("pan the view by 5 angstroms along x")
        #expect(x.first?.contains("further left") == true, "\(x)")
        let moved = camera.target - before.target
        #expect(abs(simd_length(moved) - 5) < 1e-4, "moved \(simd_length(moved)) Å")
        #expect(abs(simd_dot(simd_normalize(moved), before.right) - 1) < 1e-4,
                "not along the screen's x: \(moved)")
        #expect(abs(camera.distance - before.distance) < 1e-5)

        _ = run("pan the view by -5 angstroms along x")
        #expect(simd_length(camera.target - before.target) < 1e-4,
                "there and back is not where it started")

        let z = run("pan the view by 10 angstroms along z")
        #expect(abs(camera.distance - (before.distance + 10)) < 1e-3,
                "distance \(camera.distance), was \(before.distance)")
        #expect(z.first?.contains("from what it is looking at") == true, "\(z)")

        // The camera cannot be sent through what it is looking at.
        let held = camera.distance
        let through = run("pan the view by -5000 angstroms along z")
        #expect(through.first?.contains("NOT DONE") == true, "\(through)")
        #expect(camera.distance == held, "it moved anyway")
    }
}
