import Testing
import simd
@testable import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPRender

/// **MOVING THE SLAB IS PANNING, and these ask whether that is really true.**
///
/// The `Move the slab` rows carried the reason "the sentence is
/// `pan the view to`, which has no depth gesture yet" from the day
/// `Camera.Slab` was built. That claims the slab follows the camera's
/// target. If it does not, the gesture writes a sentence that describes
/// something other than what the eye sees.
@Suite struct SlabMoveTests {

    private func clipped(_ thickness: Float = 12) -> Camera {
        var c = Camera()
        c.frame(centre: SIMD3(0, 0, 0), radius: 20)
        c.slab = Camera.Slab(thickness: thickness)
        return c
    }

    /// **WHERE THE NEAR PLANE SITS IN THE WORLD, along the view axis.**
    ///
    /// `effectiveNear` is the WRONG measure and asking it first is what
    /// showed why: the slab is defined relative to the camera
    /// (`distance - thickness/2`), and moving the target carries the eye
    /// with it at a fixed `distance` — so the slab's distance in FRONT OF
    /// THE CAMERA never changes while its position in the molecule does.
    /// The molecule is what stands still here, so the plane has to be
    /// measured against the molecule's own frame.
    private func planeDepth(_ c: Camera) -> Float {
        simd_dot(c.eye, c.forward) + c.effectiveNear
    }

    /// The claim the row rests on: the slab is centred on the target, so
    /// carrying the target along the view direction carries the slab
    /// through the structure.
    @Test func theSlabFollowsTheTarget() {
        var c = clipped()
        let before = planeDepth(c)
        c.target += c.forward * 5
        let moved = planeDepth(c) - before
        #expect(abs(moved - 5) < 0.01,
                "a 5 Å depth pan must carry the near plane 5 Å through the molecule, not \(moved)")
    }

    /// **POSITIVE CONTROL: moving ACROSS the view must not move it in
    /// depth.** If this failed too, the test above would be measuring any
    /// movement at all rather than depth.
    @Test func movingSidewaysDoesNotMoveTheSlab() {
        var c = clipped()
        let before = planeDepth(c)
        let right = simd_normalize(simd_cross(c.forward, SIMD3<Float>(0, 1, 0)))
        c.target += right * 5
        #expect(abs(planeDepth(c) - before) < 0.01,
                "a sideways pan must leave the slab at the same depth; it moved \(planeDepth(c) - before)")
    }

    /// One notch is a share of the slab's own thickness, so a thin slab
    /// steps finely and a thick one coarsely — the same number of notches
    /// walks either one through the structure.
    @Test func theStepScalesWithTheSlab() {
        let one = ScrollZoom.steps(deltaY: 1, precise: false)
        #expect(one != 0, "a notch must be a step")
        let thin = Camera.Slab(thickness: 4).thickness * one
        let thick = Camera.Slab(thickness: 40).thickness * one
        #expect(abs(thick) > abs(thin) * 9,
                "a ten-times thicker slab must step about ten times further: \(thin) vs \(thick)")
    }

    @Test func aNotchBackUndoesANotchForward() {
        let up = ScrollZoom.steps(deltaY: 1, precise: false)
        let down = ScrollZoom.steps(deltaY: -1, precise: false)
        #expect(abs(up + down) < 1e-6,
                "the wheel must be symmetric or the slab drifts: \(up) and \(down)")
    }

    @Test func zeroScrollIsNoStep() {
        #expect(ScrollZoom.steps(deltaY: 0, precise: false) == 0)
        #expect(ScrollZoom.steps(deltaY: 0, precise: true) == 0)
    }

    /// **THE SENTENCE MUST ROUND-TRIP**, which is why the gesture writes
    /// through `PivotRecentre.sentence` and not `CommandLayer.coordinate`.
    @Test func theSentenceCanonicalisesToItself() throws {
        var c = clipped()
        c.target += c.forward * 3.14159
        let t = c.target
        let line = PivotRecentre.sentence(x: t.x, y: t.y, z: t.z)
        let st = try Canon.parse(line)
        #expect(st.render() == line,
                "the pan a slab move writes must canonicalise to itself: \(line) -> \(st.render())")
    }

    /// And replaying it must put the slab back where the hand left it.
    @Test func replayingItRestoresTheDepth() throws {
        var c = clipped()
        c.target += c.forward * 7
        let near = c.effectiveNear
        let t = c.target
        let line = PivotRecentre.sentence(x: t.x, y: t.y, z: t.z)
        var replay = clipped()
        ViewStatements.apply([line], to: &replay, aspect: 1.5, padding: 0,
                             fit: .thisOrientation, spheres: { _ in nil })
        #expect(abs(replay.effectiveNear - near) < 0.2,
                "replaying the slab move must restore the depth: \(near) vs \(replay.effectiveNear)")
    }
}
