import Testing
import Foundation
@testable import GAWPStyle

/// **THE OVERLAYS PROJECT FROM THE CAMERA THE PIXELS WERE DRAWN WITH.**
///
/// Marc, 2026-12-17: *"Pocket interaction bonds do not drag smoothly with the
/// atoms they connect to when the structure is rotated; they should always
/// stay connected to the atoms they connect to help the user orient the
/// system in three dimensions during rotation."*
///
/// `Engine.drawnCamera` is documented as *"the camera the last frame was
/// drawn from"*, has existed since build 66, was `private`, and was read by
/// `cameraMovedSinceLastFrame()` and by nothing that draws. Every overlay was
/// handed `camera: { engine.camera }` — the camera as it is NOW, read on
/// SwiftUI's tick, while the pixels beneath were built on the display link's
/// tick from whatever it was then. A drag delivers several events per
/// displayed frame, so the two reads disagree by however far the hand moved
/// in between, and the lines detach from the atoms in the direction of
/// travel. Built, named for the job, and wired to nothing.
///
/// **SOURCE ASSERTIONS, because the app target is not testable and this is
/// wiring.** What the lines look like during a real drag needs an unlocked
/// screen; which camera the overlay asks for does not.
@Suite("the overlays and the pixels agree about where the camera is")
struct OverlayCameraTests {

    private func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("the engine offers the camera the last frame was drawn with")
    func engineOffersIt() throws {
        let src = try app()
        #expect(src.contains("var overlayCamera: Camera { drawnCamera ?? camera }"),
                "nothing offers the drawn camera, so nothing can read it")
        // Read-only: the draw closure writes it through
        // `cameraMovedSinceLastFrame()` and a second writer would be the
        // two-sources defect the value exists to remove.
        #expect(src.contains("private(set) var drawnCamera: Camera?"),
                "drawnCamera is writable from outside the draw closure")
    }

    /// **EVERY OVERLAY, not three of four.** The commonest defect in this
    /// repository is a correct value read from one path and not the others,
    /// and four overlays sit over one viewport: a measurement line that
    /// tracked and a label that did not would be worse than neither doing it.
    @Test("no overlay is left reading the live camera")
    func everyOverlayReadsTheDrawnCamera() throws {
        let src = try app()
        let overlays = ["ViewportLabelOverlay", "MeasurementOverlay",
                        "ViewportAnnotationOverlay", "ViewportSiteOverlay"]
        for name in overlays {
            guard let r = src.range(of: name + "(") else {
                Issue.record("\(name) is gone — the overlay set changed")
                continue
            }
            // The call's own arguments: to the next closing of the call,
            // bounded so a later overlay's camera cannot answer for this one.
            let call = String(src[r.upperBound...].prefix(600))
            guard let cam = call.range(of: "camera: {") else {
                Issue.record("\(name) takes no camera closure any more")
                continue
            }
            let arg = String(call[cam.lowerBound...].prefix(60))
            let wrong = "\(name) projects from `engine.camera` — the live "
                + "camera, which is not the one its pixels were drawn with"
            #expect(arg.contains("engine.overlayCamera"), "\(wrong)")
        }
    }

    /// **AND THE HARNESS STILL READS THE LIVE ONE**, which is not an
    /// oversight. `--dragtest` and `--zoomtest` exist to measure how far the
    /// camera moved; handing them the DRAWN camera would have them measuring
    /// a lagged copy of the thing they measure, and every budget in
    /// `BENCHMARKS.md` would shift underneath them with nothing on screen to
    /// show why. `gawp-lookalike-harness-flags` is the memory of what that
    /// costs.
    @Test("the measurement harness is not rewired with the overlays")
    func harnessKeepsTheLiveCamera() throws {
        let src = try app()
        for entry in ["InteractionTest.run(", "runDragTest(", "runZoomTest("] {
            guard let r = src.range(of: entry) else {
                Issue.record("\(entry) is gone — the harness changed")
                continue
            }
            let call = String(src[r.upperBound...].prefix(400))
            guard call.contains("camera: {") else { continue }
            let wrong = "\(entry) measures the DRAWN camera, so it is "
                + "measuring a lagged copy of what it exists to measure"
            #expect(!call.contains("engine.overlayCamera"), "\(wrong)")
        }
    }
}
