import Testing
import simd
@testable import GAWPRender

/// **THE RAY THROUGH A PIXEL**, which is what picking a surface needs: the
/// surface pass writes "drawn, but not a selectable atom" into the ID
/// buffer, so a click on one has nothing to resolve without a ray.
///
/// The arithmetic is four lines and every one of them is a convention that
/// has caused a real defect in this project when assumed: which way y runs,
/// whether the half-angle is the field of view or half of it, which axis the
/// aspect ratio multiplies, and whether a pixel means its corner or its
/// centre.
@Suite("a ray through a pixel")
struct CameraRayTests {

    static func camera() -> Camera {
        var c = Camera()
        c.target = SIMD3(0, 0, 0)
        c.distance = 50
        c.fieldOfView = 30
        return c
    }

    /// The centre pixel looks straight at the target. Anything else means
    /// the ray is not the camera's own axis.
    @Test("the centre of the frame points at the target")
    func centreHitsTheTarget() {
        let c = Self.camera()
        let r = c.ray(throughPixel: 480, 300, width: 960, height: 600)
        #expect(simd_length(r.origin - c.eye) < 1e-5)
        let toTarget = simd_normalize(c.target - c.eye)
        let off = simd_length(r.direction - toTarget)
        #expect(off < 0.003, "the centre ray is \(off) off the view axis")
    }

    /// **Y RUNS DOWN**, which is the space `pickLive` takes and the space a
    /// click arrives in. A ray built with y up puts every surface click on
    /// the residue mirrored about the horizon, which looks plausible and is
    /// wrong.
    @Test("the top of the frame is up in the world")
    func yRunsDown() {
        let c = Self.camera()
        let top = c.ray(throughPixel: 480, 10, width: 960, height: 600)
        let bottom = c.ray(throughPixel: 480, 590, width: 960, height: 600)
        #expect(simd_dot(top.direction, c.up) > 0,
                "pixel y=10 does not point up: the ray's y is inverted")
        #expect(simd_dot(bottom.direction, c.up) < 0,
                "pixel y=590 does not point down")
    }

    /// The horizontal half-angle is the vertical one times the aspect ratio.
    /// Multiplying the wrong axis is invisible on a square window and wrong
    /// on every other.
    @Test("the frame edges sit at the field of view")
    func theEdgesAreTheFieldOfView() {
        let c = Self.camera()
        let w = 1600, h = 900
        let right = c.ray(throughPixel: w - 1, h / 2, width: w, height: h)
        let tanHalf = tan(c.fieldOfView * .pi / 360)
        // The angle from the axis, horizontally.
        let along = simd_dot(right.direction, c.forward)
        let across = simd_dot(right.direction, c.right)
        let got = across / along
        let want = tanHalf * Float(w) / Float(h)
        #expect(abs(got - want) / want < 0.01,
                "the right edge is at tan \(got), expected \(want)")
        // And vertically the half-angle is the field of view itself.
        let top = c.ray(throughPixel: w / 2, 0, width: w, height: h)
        let vAlong = simd_dot(top.direction, c.forward)
        let vAcross = simd_dot(top.direction, c.up)
        #expect(abs(vAcross / vAlong - tanHalf) / tanHalf < 0.01,
                "the top edge is at tan \(vAcross / vAlong), expected \(tanHalf)")
    }

    /// Every ray starts at the eye and is a unit vector: a pick that walks
    /// a non-normalised direction measures distances in the wrong units.
    @Test("every ray is normalised and starts at the eye")
    func normalised() {
        let c = Self.camera()
        for (x, y) in [(0, 0), (959, 0), (0, 599), (959, 599), (480, 300),
                       (123, 456)] {
            let r = c.ray(throughPixel: x, y, width: 960, height: 600)
            #expect(abs(simd_length(r.direction) - 1) < 1e-5,
                    "the ray through \(x),\(y) is not a unit vector")
            #expect(simd_length(r.origin - c.eye) < 1e-5)
        }
    }

    /// **AND IT SURVIVES THE CAMERA MOVING**, which is the case a test with
    /// a camera at the origin cannot see: the ray is built from the
    /// camera's own basis, so an orbited camera's centre pixel must still
    /// point at the target.
    @Test("an orbited camera still looks at its target")
    func afterAnOrbit() {
        var c = Self.camera()
        c.orbit(dx: 0.7, dy: -0.4)
        c.target = SIMD3(12, -3, 5)
        let r = c.ray(throughPixel: 500, 250, width: 1000, height: 500)
        let toTarget = simd_normalize(c.target - c.eye)
        #expect(simd_length(r.direction - toTarget) < 0.004,
                "after an orbit the centre ray is off the view axis")
    }
}
