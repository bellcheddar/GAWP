import Testing
import Foundation
@testable import GAWPRender

@Suite("The frame driver")
struct FrameDriverTests {

    /// **`MetalCanvas` declared a per-frame draw callback and nothing ever
    /// called it.** No display link, no timer, nothing. The viewport had never
    /// drawn a single frame in the app: every structure, colour, cartoon and
    /// selection wired into it reached a closure nobody ran.
    ///
    /// The commits before this one said the structure "reaches the viewport".
    /// It reached the callback. That is a different claim, and the difference
    /// is the whole application.
    @Test("the canvas drives frames")
    func canvasHasAFrameDriver() throws {
        let src = try FrameDriverTests.source("Sources/GAWPRender/MetalLayerHost.swift")
        #expect(src.contains("CADisplayLink"),
                "nothing drives frames; the draw callback is never called")
        #expect(src.contains("displayLink(target: self"),
                "the link is not bound to the view's own screen")
        // Through the scheduler, not the layer: a frame that cannot start is
        // skipped, never waited on, so `neverBlocked` still means something.
        #expect(src.contains("host.beginFrame()"),
                "frames bypass the triple-buffer scheduler")
        #expect(src.contains("token.complete()"),
                "frame slots are never released; the scheduler starves")
    }

    /// The draw closure captures the current camera and geometry, so a stale
    /// one freezes the viewport on whatever the first frame happened to show.
    @Test("the draw closure is refreshed on update")
    func closureIsRefreshed() throws {
        let src = try FrameDriverTests.source("Sources/GAWPRender/MetalLayerHost.swift")
        let update = src.components(separatedBy: "func updateNSView")
        #expect(update.count == 2, "updateNSView is missing")
        #expect(update[1].contains("view.draw = draw"),
                "the draw closure is never refreshed, so the viewport freezes")
    }

    /// The scheduler's own invariant, asserted directly rather than inferred
    /// from the source: a frame that cannot start must release its slot.
    @Test("a skipped frame does not starve the scheduler")
    func skippedFramesReleaseTheirSlot() throws {
        let scheduler = FrameScheduler(capacity: 3)
        for _ in 0..<50 {
            guard let token = scheduler.beginFrame() else {
                Issue.record("the scheduler starved after a skipped frame")
                return
            }
            token.complete()
        }
        let report = scheduler.report
        #expect(scheduler.neverBlocked, "\(report)")
    }

    /// CAMERA VERBS, tested where the camera lives.
    ///
    /// The bindings are PyMOL's and ChimeraX's, because a structural
    /// biologist's hands already know them. Inventing new ones buys nothing
    /// and costs the one thing this project is trying to preserve: that the
    /// tool feels familiar to someone who has used the others for twenty
    /// years.
    @Test("camera verbs behave as a user expects")
    func cameraVerbsWork() {
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 10)
        let before = cam.viewProjection(aspect: 1)
        cam.orbit(dx: 30, dy: 0)
        #expect(cam.viewProjection(aspect: 1) != before,
                "orbit did not move the camera")

        var zoomed = Camera(isOrthographic: true)
        zoomed.frame(centre: .zero, radius: 10)
        let wide = zoomed.viewProjection(aspect: 1)
        zoomed.zoom(factor: 2)
        #expect(zoomed.viewProjection(aspect: 1) != wide,
                "zoom did not change the projection")
    }

    static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
