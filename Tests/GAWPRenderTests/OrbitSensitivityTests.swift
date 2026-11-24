// OrbitSensitivityTests.swift — a drag is an angle, not a pixel count.
import Testing
import Foundation
@testable import GAWPRender

@Suite("dragging rotates by a sane angle")
struct OrbitSensitivityTests {

    /// **MARC: "the rotation speed is far to fast and erratic."**
    ///
    /// `Camera.orbit(dx:dy:)` takes RADIANS. The viewport's drag handler
    /// passed it `v.translation.width - lastDrag.width` — points. One point
    /// of mouse movement was one radian, 57.3°, so a 100-point drag was
    /// sixteen revolutions. "Erratic" as well as "fast": composing
    /// quaternions of that magnitude tumbles, because each frame's axis
    /// bears no relation to the last.
    @Test("a drag across a viewport is under one full turn")
    func aDragIsNotSixteenRevolutions() {
        let viewportPoints: Float = 1100
        let turn = viewportPoints * Camera.radiansPerPoint
        #expect(turn < 2 * .pi,
                "a drag across the viewport is \(turn / (2 * .pi)) turns")
        #expect(turn > .pi / 2,
                "a drag across the viewport is only \(turn * 180 / .pi)°, too slow to be useful")
    }

    /// The number itself, so a change to it is deliberate. 0.25° per point
    /// is where PyMOL, ChimeraX and Mol* all sit.
    @Test("the sensitivity is a quarter degree per point")
    func sensitivityIsConventional() {
        let degrees = Camera.radiansPerPoint * 180 / .pi
        #expect(abs(degrees - 0.25) < 0.001,
                "the orbit sensitivity is \(degrees)°/pt, not the conventional 0.25")
    }

    /// And the call site must actually apply it — the bug was never in
    /// `Camera`, which was correct all along.
    @Test("the drag handler converts points to radians")
    func callSiteConverts() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        guard let r = src.range(of: "engine.camera.orbit(dx: dx, dy: dy)") else {
            Issue.record("the orbit drag handler is gone")
            return
        }
        // The six lines above the call must scale the deltas.
        let start = src.index(r.lowerBound, offsetBy: -420,
                              limitedBy: src.startIndex) ?? src.startIndex
        let before = String(src[start..<r.lowerBound])
        #expect(before.contains("Camera.radiansPerPoint"),
                "the drag handler passes raw points into a function that takes radians")
    }
}
