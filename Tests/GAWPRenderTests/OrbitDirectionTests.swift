// OrbitDirectionTests.swift — the molecule follows the cursor.
import Testing
import Foundation
import simd
@testable import GAWPRender

/// **WHICH WAY A DRAG TURNS THE MOLECULE.**
///
/// Marc, 2026-11-25: *"rotations are backwards"*. Every viewer in the field —
/// PyMOL, ChimeraX, Mol\*, Coot — uses the same convention, and it is the one
/// a hand expects: the molecule follows the cursor. Drag right and the face
/// that was facing you swings to the right; drag down and the top tips
/// towards you.
///
/// Measured through the projection rather than reasoned about from the
/// quaternion algebra, because that reasoning is what produced the wrong
/// sign: `orbit` rotates the EYE, and an eye that moves right makes the
/// molecule appear to move left. Written in terms of where a point lands on
/// screen, which is the only thing a user can see.
@Suite("A drag turns the molecule the way the hand expects")
struct OrbitDirectionTests {

    static let aspect: Float = 4.0 / 3.0

    /// Where a world point lands on screen: 0…1, x right, y DOWN (the
    /// convention `screenFraction` uses and the one a view's coordinates
    /// use, so a drag's own `translation` is in the same frame).
    static func onScreen(_ c: Camera, _ p: SIMD3<Float>) -> SIMD2<Float>? {
        c.screenFraction(of: p, aspect: aspect)
    }

    /// A camera looking down −Z at the origin, as a freshly loaded structure
    /// is. The front of the molecule is +Z, towards the eye.
    static func camera() -> Camera {
        Camera(target: .zero, distance: 40, isOrthographic: true)
    }

    /// The point on the front face, which is the one a hand is pushing.
    static let front = SIMD3<Float>(0, 0, 8)
    /// **THE PROBE IS THE FRONT FACE FOR BOTH AXES.**
    ///
    /// My first version probed the pitch with a point on the TOP face, and
    /// the test passed for a drag down and failed for a drag up — which is
    /// not a sign error, it is a useless probe. A point on the rotation's
    /// own plane moves toward the centre of the screen whichever way you
    /// turn it, because its height goes as cos and cos is even. The point
    /// under the user's finger is the front face, and that is the one whose
    /// motion they are judging.
    static let top = SIMD3<Float>(0, 8, 0)

    @Test("dragging right carries the front face to the right")
    func dragRight() throws {
        var c = Self.camera()
        let before = try #require(Self.onScreen(c, Self.front))
        // A drag to the right: positive translation.width, converted to
        // radians exactly as the viewport converts it.
        c.orbit(dx: 200 * Camera.radiansPerPoint, dy: 0)
        let after = try #require(Self.onScreen(c, Self.front))
        #expect(after.x > before.x + 0.05,
                "the front face went from x=\(before.x) to x=\(after.x); a drag to the right must carry it right, as it does in PyMOL, ChimeraX and Mol*")
    }

    @Test("dragging left carries the front face to the left")
    func dragLeft() throws {
        var c = Self.camera()
        let before = try #require(Self.onScreen(c, Self.front))
        c.orbit(dx: -200 * Camera.radiansPerPoint, dy: 0)
        let after = try #require(Self.onScreen(c, Self.front))
        #expect(after.x < before.x - 0.05,
                "the front face went from x=\(before.x) to x=\(after.x)")
    }

    /// **DOWN TIPS THE TOP TOWARDS YOU**, which on screen means the top face
    /// moves DOWN the view — y grows downward in a view's coordinates, so
    /// the sign here is the opposite of the one intuition reaches for, and
    /// that is exactly why it is asserted against the projection.
    @Test("dragging down carries the front face down")
    func dragDown() throws {
        var c = Self.camera()
        let before = try #require(Self.onScreen(c, Self.front))
        // SwiftUI's translation.height is POSITIVE downwards.
        c.orbit(dx: 0, dy: 200 * Camera.radiansPerPoint)
        let after = try #require(Self.onScreen(c, Self.front))
        #expect(after.y > before.y + 0.05,
                "the front face went from y=\(before.y) to y=\(after.y); dragging down must carry the face under the cursor down with it")
    }

    @Test("dragging up carries the front face up")
    func dragUp() throws {
        var c = Self.camera()
        let before = try #require(Self.onScreen(c, Self.front))
        c.orbit(dx: 0, dy: -200 * Camera.radiansPerPoint)
        let after = try #require(Self.onScreen(c, Self.front))
        #expect(after.y < before.y - 0.05,
                "the front face went from y=\(before.y) to y=\(after.y)")
    }

    /// A drag and its reverse return the camera to where it started, which
    /// is what makes the sentence a drag writes removable.
    @Test("a drag and its reverse cancel")
    func reverseCancels() {
        var c = Self.camera()
        let before = c.orientation
        c.orbit(dx: 0.4, dy: 0)
        c.orbit(dx: -0.4, dy: 0)
        // 0.05° and not zero: `deviation` reads the angle back out of
        // a dot product, which quantises near 1.
        #expect(Camera.deviation(before, c.orientation) < 0.05)
    }

    /// `spin about y` must turn the same way a rightward drag does, or the
    /// animation and the hand disagree about which way is which.
    @Test("spin about y agrees with a rightward drag")
    func spinAgreesWithDrag() throws {
        var dragged = Self.camera()
        var spun = Self.camera()
        dragged.orbit(dx: 0.3, dy: 0)
        spun.turn(byDegrees: 0.3 * 180 / .pi, about: SIMD3(0, 1, 0))
        let a = try #require(Self.onScreen(dragged, Self.front))
        let b = try #require(Self.onScreen(spun, Self.front))
        #expect(abs(a.x - b.x) < 0.02,
                "a drag puts the front face at x=\(a.x) and `turn … about y` at x=\(b.x); the drag's own sentence would then not reproduce it")
    }

    /// **FROM EVERY ORIENTATION, not only the one a camera is born in.**
    ///
    /// Marc, 2026-12-01: *"in some orientations, it drags the correct way
    /// and in other directions it rotates the opposite way."* Every test
    /// above starts from the identity orientation, where world +Y is the
    /// screen's vertical, and `orbit` yawed about world +Y — so the suite
    /// was green while a view tipped over the top turned backwards.
    ///
    /// The probe is the point nearest the eye, eight ångströms up the line
    /// of sight from the target: the point under the hand, in whatever
    /// orientation the camera is in.
    static let orientations: [simd_quatf] = [
        simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)),
        // Tipped over the top: the camera's up now points along world −Y.
        simd_quatf(angle: 2.6, axis: SIMD3(1, 0, 0)),
        // Rolled half over about the line of sight.
        simd_quatf(angle: 3.0, axis: SIMD3(0, 0, 1)),
        // Looking straight down world Y, where a world-Y yaw is a roll.
        simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)),
        // And the kind of orientation `Camera.orient` leaves at load.
        simd_quatf(angle: 2.1,
                   axis: simd_normalize(SIMD3<Float>(0.5, -0.3, 0.8))),
        simd_quatf(angle: 1.3,
                   axis: simd_normalize(SIMD3<Float>(-0.7, 0.6, 0.2))),
    ]

    @Test("a drag carries the face under the hand the way it was dragged, from any orientation",
          arguments: 0..<6)
    func followsTheHandEverywhere(_ index: Int) throws {
        var start = Self.camera()
        start.orientation = Self.orientations[index]
        let probe = start.target + simd_normalize(start.eye - start.target) * 8
        let before = try #require(Self.onScreen(start, probe))
        let step = 200 * Camera.radiansPerPoint
        for (dx, dy, name) in [(step, Float(0), "right"),
                               (-step, Float(0), "left"),
                               (Float(0), step, "down"),
                               (Float(0), -step, "up")] {
            var c = start
            c.orbit(dx: dx, dy: dy)
            let after = try #require(Self.onScreen(c, probe))
            let moved = after - before
            // Along the drag, and not across it: a drag to the right that
            // also carried the face up would be a roll.
            let along = dx != 0 ? moved.x * (dx > 0 ? 1 : -1)
                                : moved.y * (dy > 0 ? 1 : -1)
            let across = dx != 0 ? abs(moved.y) : abs(moved.x)
            #expect(along > 0.05,
                    "orientation \(index): a drag \(name) moved the face under the hand by \(moved); it must follow the drag")
            #expect(across < 0.01,
                    "orientation \(index): a drag \(name) also moved the face \(across) across the drag, which is a roll the hand did not ask for")
        }
    }
}
