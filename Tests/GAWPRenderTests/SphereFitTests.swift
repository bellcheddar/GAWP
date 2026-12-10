import Testing
import Foundation
import simd
@testable import GAWPRender

/// **THE RULING, AT THE LEVEL WHERE IT CANNOT ROT.**
///
/// Marc, 2026-12-10: *"Frame so no rotation can clip. Fit the bounding
/// sphere about the pivot: the figure can then be turned to any orientation
/// and stays whole."*
///
/// The app check that measures this is `--dragtest`'s clipping gate, which
/// needs a window and a session nobody has locked. This is the same claim
/// as arithmetic: a sphere about the pivot is the same size from every
/// angle, so the distance the fit chooses must not depend on the
/// orientation it is chosen from. Nothing here renders.
@Suite("a sphere about the pivot is the same from every angle")
struct SphereFitTests {

    /// An elongated subject: 60 Å along x, 8 Å across.
    private var rod: [SIMD4<Float>] {
        (0..<41).map { i in
            SIMD4(Float(i) * 3 - 60, 0, 0, 4)
        }
    }

    @Test("the sphere fit chooses one distance for every orientation")
    func sphereFitIsOrientationFree() {
        var distances: [Float] = []
        for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
            var c = Camera()
            c.orientation = simd_quatf(angle: Float(degrees) * .pi / 180,
                                       axis: SIMD3(0, 0, 1))
            c.frame(points: rod, aspect: 16.0 / 9.0,
                    fit: .sphereAboutPivot)
            distances.append(c.distance)
        }
        let lo = distances.min() ?? 0, hi = distances.max() ?? 0
        // One subject, one bounding sphere: the spread is rounding.
        #expect(hi - lo < 0.01,
                "a sphere fit varied with the orientation: \(lo) to \(hi)")
    }

    @Test("fitting this orientation does vary, which is why it clips")
    func tightFitFollowsTheSilhouette() {
        var broadside = Camera()
        broadside.frame(points: rod, aspect: 16.0 / 9.0,
                        fit: .thisOrientation)
        var endOn = Camera()
        endOn.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        endOn.frame(points: rod, aspect: 16.0 / 9.0, fit: .thisOrientation)
        // End on, the rod is 8 Å across instead of 120 long, so the tight
        // fit moves in — and a turn back to broadside would then clip.
        //
        // **NOT BY THE WHOLE RATIO, because half the DEPTH is added to the
        // distance.** End on, the rod is 120 Å deep, and `frame` stands
        // back by half of that so the near end does not project outside the
        // frame: the first version of this test asked for less than half of
        // broadside, which the depth term makes impossible. The claim is
        // that the fit follows the silhouette at all; the sphere fit, tested
        // above, does not move by so much as 0.01.
        #expect(endOn.distance < broadside.distance,
                "the tight fit did not follow the silhouette: \(endOn.distance) against \(broadside.distance)")
        #expect(endOn.distance > 0,
                "the end-on fit collapsed to \(endOn.distance)")
    }

    @Test("the tight fit is never further out than the sphere fit")
    func tightIsNeverLooser() {
        for degrees in stride(from: 0.0, to: 180.0, by: 20.0) {
            let q = simd_quatf(angle: Float(degrees) * .pi / 180,
                               axis: normalize(SIMD3<Float>(1, 1, 0)))
            var wide = Camera(), tight = Camera()
            wide.orientation = q
            tight.orientation = q
            wide.frame(points: rod, aspect: 4.0 / 3.0,
                       fit: .sphereAboutPivot)
            tight.frame(points: rod, aspect: 4.0 / 3.0,
                        fit: .thisOrientation)
            #expect(tight.distance <= wide.distance + 0.01,
                    "at \(degrees)° the tight fit stood further back: \(tight.distance) against \(wide.distance)")
        }
    }

    /// **A STILL TAKES THE ALLOWANCE BACK OFF**, and never zooms out.
    ///
    /// `asStill` is a ratio rather than a refit so that a `zoom` or a
    /// `look at` somebody typed survives into the file. So it is checked
    /// both ways: on a camera at the fit it tightens, and on one somebody
    /// zoomed in on it leaves the composition alone in proportion.
    @Test("a still tightens a sphere-framed camera and keeps a zoom")
    func stillTightensWithoutDiscardingAZoom() {
        var framed = Camera()
        framed.viewportShift = SIMD2(0.2, -0.1)
        framed.frame(points: rod, aspect: 4.0 / 3.0, fit: .sphereAboutPivot)
        let still = framed.asStill(points: rod, aspect: 4.0 / 3.0)
        #expect(still.viewportShift == .zero,
                "a file has no chrome over it")
        #expect(still.distance < framed.distance,
                "the still did not take the rotation allowance off: \(still.distance) against \(framed.distance)")

        // The same camera, zoomed to a third of the way in by hand.
        var zoomed = framed
        zoomed.distance = framed.distance / 3
        let zoomedStill = zoomed.asStill(points: rod, aspect: 4.0 / 3.0)
        let ratio = still.distance / framed.distance
        #expect(abs(zoomedStill.distance
                    - zoomed.distance * ratio) < 0.01,
                "the zoom was not carried through the still: \(zoomedStill.distance) against \(zoomed.distance * ratio)")
        #expect(zoomedStill.distance < zoomed.distance,
                "a still must never stand further back than the view")
    }

    /// The default matters: six of the seven framing call sites render a
    /// file, so a new one must get the tight fit without asking.
    @Test("frame defaults to this orientation")
    func defaultIsTheTightFit() {
        var byDefault = Camera(), explicit = Camera()
        byDefault.frame(points: rod, aspect: 4.0 / 3.0)
        explicit.frame(points: rod, aspect: 4.0 / 3.0,
                       fit: .thisOrientation)
        #expect(byDefault.distance == explicit.distance,
                "the default stopped being the tight fit")
    }
}
