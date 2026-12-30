import Testing
import simd
@testable import GAWPRender
import GAWPStyle

/// **ONE SPIN, FOR THE VIEWPORT AND FOR A STILL OF IT.**
///
/// The app's draw loop turned the camera itself and `gawp-cli run
/// --at-seconds` had nothing to turn it with, so a spin could not be
/// checked anywhere but on a screen. `Camera.spin` is the one both call.
@Suite("a spin, for a number of seconds")
struct CameraSpinTests {

    @Test("a second of spin about y is one second's turn of the camera")
    func oneSecond() {
        var spun = Camera()
        var orbited = Camera()
        spun.spin(about: SIMD3<Float>(0, 1, 0), forSeconds: 1)
        orbited.orbit(dx: Spin.radians(forFrameOf: 1), dy: 0)
        #expect(spun.viewMatrix == orbited.viewMatrix)
        #expect(spun.viewMatrix != Camera().viewMatrix,
                "a second of spin left the camera where it was")
    }

    @Test("no time is no turn")
    func noTime() {
        var spun = Camera()
        spun.spin(about: SIMD3<Float>(0, 1, 0), forSeconds: 0)
        #expect(spun.viewMatrix == Camera().viewMatrix)
    }

    @Test("x turns the other way round from y")
    func axisMatters() {
        var y = Camera(), x = Camera()
        y.spin(about: SIMD3<Float>(0, 1, 0), forSeconds: 1)
        x.spin(about: SIMD3<Float>(1, 0, 0), forSeconds: 1)
        #expect(x.viewMatrix != y.viewMatrix)
    }
}
