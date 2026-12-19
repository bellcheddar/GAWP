// RelativeZoomExecutionTests.swift — `zoom in` moves the camera, and `zoom out` undoes it.
import Testing
import Foundation
import simd
@testable import GAWPRender
import GAWPGrammar

/// **MARC'S FIFTH RULING OF 2026-12-19, MEASURED ON A CAMERA.**
///
/// `zoom in` used to be refused in a `.gawp` file and resolved only by the
/// command bar, which has a live camera to be relative to. He ruled that a
/// default beats a refusal here too, so the parser now writes `zoom the view
/// by 0.8` — the one relative camera statement GAWP's sentences can say.
///
/// Asserted through the REAL GRAMMAR and the REAL EXECUTOR, the way
/// `CameraSentenceTests` does, because the defect this guards against is
/// precisely a statement that parses and moves nothing: `byFactor` was read
/// by no code at all for the first half hour it existed.
@Suite("a relative zoom moves the camera and returns")
struct RelativeZoomExecutionTests {

    private func camera() -> Camera {
        var c = Camera()
        c.frame(centre: SIMD3(0, 0, 0), radius: 10)
        return c
    }

    /// Runs a sentence through `Canon` and the view executor, as a script does.
    private func run(_ said: String, on c: inout Camera) throws {
        let line = try Canon.parse(said).render()
        ViewStatements.apply([line], to: &c, aspect: 1.5, padding: 0,
                             fit: .thisOrientation, spheres: { _ in nil })
    }

    @Test("`zoom in` brings the camera a fifth closer")
    func inMoves() throws {
        var c = camera()
        let before = c.distance
        try run("zoom in", on: &c)
        let want = before * Float(ZoomSteps.zoomStep)
        #expect(abs(c.distance - want) < 0.01,
                "zoom in should land at \(want), it was \(c.distance)")
        #expect(c.distance < before,
                "zoom in must DECREASE the distance; \(before) → \(c.distance)")
    }

    @Test("`zoom out` takes it a fifth further")
    func outMoves() throws {
        var c = camera()
        let before = c.distance
        try run("zoom out", on: &c)
        #expect(c.distance > before,
                "zoom out must INCREASE the distance; \(before) → \(c.distance)")
    }

    /// **THE POSITIVE CONTROL FOR ×1.25 RATHER THAN ×1.2.**
    ///
    /// `Vocab.zoomStep`'s comment says out is the exact inverse of in so that
    /// "in and out cancel exactly", and that taking it literally as ×1.2
    /// would leave the camera at 0.96 of where it started — "a figure that
    /// drifts every time somebody changes their mind". That claim is only
    /// worth having if something checks it: ×1.2 would fail this by 4%,
    /// which is 40× the tolerance below.
    @Test("in then out returns the camera to where it started")
    func inThenOutCancels() throws {
        var c = camera()
        let before = c.distance
        try run("zoom in", on: &c)
        try run("zoom out", on: &c)
        let drift = abs(c.distance - before) / before
        #expect(drift < 0.001,
                "in then out must return to \(before), it was \(c.distance), a drift of \(drift * 100)%")
    }

    @Test("the explicit factor is obeyed as written", arguments: [
        ("zoom the view by 0.5", Float(0.5)),
        ("zoom the view by 2", Float(2)),
        ("zoom the view by 0.8", Float(0.8)),
    ])
    func explicitFactor(_ said: String, _ factor: Float) throws {
        var c = camera()
        let before = c.distance
        try run(said, on: &c)
        #expect(abs(c.distance - before * factor) < 0.01,
                "\(said) should land at \(before * factor), it was \(c.distance)")
    }

    /// The absolute form must not have changed, because both now run through
    /// the same `case .zoom` and a new branch at the top of a switch is the
    /// classic way to shadow the one below it.
    @Test("the absolute form still sets the distance")
    func absoluteStillWorks() throws {
        var c = camera()
        try run("zoom the view to 32 angstroms", on: &c)
        #expect(abs(c.distance - 32) < 0.01,
                "the absolute form should land at 32, it was \(c.distance)")
    }
}
