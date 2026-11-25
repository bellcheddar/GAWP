// ScreenFractionTests.swift — anchoring the selection popover.
import Testing
import simd
@testable import GAWPRender

@Suite("projecting a world point to the viewport")
struct ScreenFractionTests {

    /// The point the camera is looking at lands in the middle.
    @Test("the target projects to the centre")
    func centre() {
        var c = Camera()
        c.target = SIMD3<Float>(1, 2, 3)
        c.distance = 40
        let p = c.screenFraction(of: c.target, aspect: 1.6)
        let q = try? #require(p)
        #expect(abs((q?.x ?? 0) - 0.5) < 0.01, "x: \(String(describing: p))")
        #expect(abs((q?.y ?? 0) - 0.5) < 0.01, "y: \(String(describing: p))")
    }

    /// **BEHIND THE CAMERA IS NIL, NOT A CONFIDENT WRONG ANSWER.**
    ///
    /// A perspective divide by a negative w flips the point to the
    /// opposite corner, so a selection orbited out of sight would park its
    /// popover somewhere plausible and wrong — which is the failure mode
    /// R2 exists to prevent.
    @Test("a point behind the camera has no screen position")
    func behind() {
        var c = Camera()
        c.target = .zero
        c.distance = 10
        // The camera sits on +z looking at the origin, so a point far
        // along +z is behind it.
        let p = c.screenFraction(of: SIMD3<Float>(0, 0, 1000), aspect: 1.6)
        #expect(p == nil, "a point behind the camera projected to \(String(describing: p))")
    }

    /// Up in the world is up on screen: a higher y gives a SMALLER
    /// fraction, because a view's y runs downward. Getting this backwards
    /// puts the popover on the wrong side of the molecule.
    @Test("world up is screen up")
    func upIsUp() throws {
        var c = Camera()
        c.target = .zero
        c.distance = 40
        let above = try #require(
            c.screenFraction(of: SIMD3<Float>(0, 5, 0), aspect: 1.6))
        let below = try #require(
            c.screenFraction(of: SIMD3<Float>(0, -5, 0), aspect: 1.6))
        #expect(above.y < below.y,
                "above: \(above.y), below: \(below.y)")
    }
}
