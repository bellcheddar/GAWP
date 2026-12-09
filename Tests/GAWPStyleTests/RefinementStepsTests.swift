import Testing
import Foundation
@testable import GAWPStyle

/// **THE SETTLING IMAGE IS SHOWN AT DOUBLINGS.**
///
/// The behaviour is measured in the running app — `--dragtest` reports how
/// many times the image was shown between the release and convergence, and
/// the patch captures behind `RefinementSteps` are what identified the
/// defect. These are the rule's edges, which no photograph can pin down.
@Suite("a settling image is shown at doublings, not every frame")
struct RefinementStepsTests {
    @Test("every doubling from the floor up is shown, and nothing between")
    func doublings() {
        let shown = (1...300).filter {
            RefinementSteps.shows(from: $0 - 1, to: $0)
        }
        let settling = shown.filter { $0 <= RefinementSteps.settled }
        #expect(settling == [16, 32, 64, 128, 256],
                "settling steps shown at \(settling)")
        // Past convergence every frame is the held image shown again,
        // which is pixel-identical and therefore still.
        #expect(shown.allSatisfy {
                    $0 >= RefinementSteps.settled || settling.contains($0)
                }, "a frame below the floor was shown: \(shown.prefix(8))")
    }

    /// **NOTHING IS SHOWN BELOW THE FLOOR**, because below it the new mean
    /// is grainier than the finished picture and the frame already on
    /// screen is of the same view. See `fewestWorthShowing`: measured at
    /// 5.90 grain against 4.13 settled at eight samples.
    @Test("the noisy first samples are not shown")
    func theFloor() {
        for n in 1..<RefinementSteps.fewestWorthShowing {
            #expect(!RefinementSteps.shows(from: n - 1, to: n),
                    "a \(n)-sample mean was shown, and it is grainier than the finished picture")
            #expect(!RefinementSteps.shows(from: 0, to: n),
                    "a batch reaching \(n) samples was shown")
        }
        #expect(RefinementSteps.shows(
                    from: 0, to: RefinementSteps.fewestWorthShowing))
    }

    /// **NINE SHOWINGS BEFORE IT SETTLES**, against one per frame. At the
    /// measured 1.58 s to convergence that is the whole of the difference
    /// between a step and a crawl.
    /// **FIVE SHOWINGS BEFORE IT SETTLES**, against about a hundred at one
    /// per frame. Nine before the floor was added; the four it removed
    /// were the grainy ones.
    @Test("a whole convergence is five showings")
    func howManyAltogether() {
        let shown = (1...RefinementSteps.settled).filter {
            RefinementSteps.shows(from: $0 - 1, to: $0)
        }
        #expect(shown.count == 5, "shown \(shown.count) times: \(shown)")
    }

    /// A batch may take the count over several boundaries at once. That is
    /// one showing, not three, and it must not be missed either.
    @Test("a batch that steps over boundaries shows once")
    func batched() {
        // Below the floor a batch shows nothing, however far it steps.
        #expect(!RefinementSteps.shows(from: 3, to: 11))
        #expect(RefinementSteps.shows(from: 3, to: 20))
        #expect(!RefinementSteps.shows(from: 17, to: 31))
        #expect(RefinementSteps.shows(from: 17, to: 32))
        #expect(RefinementSteps.shows(from: 20, to: 70))
    }

    /// **THE FIRST AFTER A RESET IS NOT SHOWN, and that was a correction.**
    ///
    /// It used to be: holding it back would leave the view the camera has
    /// just left on screen. That argument is about a MOVING camera, and a
    /// moving camera does not come through this rule at all — it resets
    /// every frame and shows every frame. What comes through here is a
    /// settle, where the camera has stopped and the held image is of the
    /// same view, only smoother. Measured, the one-sample mean is the
    /// grainiest picture the renderer makes.
    @Test("the first sample after a reset is not shown")
    func theFirst() {
        #expect(!RefinementSteps.shows(from: 0, to: 1))
        #expect(!RefinementSteps.shows(from: 0, to: 2))
    }

    /// And the converged one, whatever boundary a batch stepped over.
    @Test("the settled image is always shown")
    func theLast() {
        #expect(RefinementSteps.shows(from: 200, to: 256))
        #expect(RefinementSteps.shows(from: 255, to: 256))
        #expect(RefinementSteps.shows(from: 129, to: 300))
    }

    /// A frame that adds nothing shows nothing: it is the same image.
    @Test("a frame that adds no sample is not shown")
    func noProgress() {
        #expect(!RefinementSteps.shows(from: 40, to: 40))
        #expect(!RefinementSteps.shows(from: 40, to: 39))
    }
}

/// **THE REGRESSION MARC REPORTED AGAINST BUILD 66.**
///
/// *"GAWP 66 is a real regression, structure is not rotating at all"*.
///
/// A moving camera resets the accumulator every frame, so every frame of a
/// drag arrives as 0 → 1 samples. The grain floor added for the speckling
/// refused all of them, and the screen kept the picture from before the
/// gesture while the camera turned perfectly underneath it.
///
/// `shows`'s own docstring had warned about this before the code was
/// written: *"holding that back to wait for a doubling would leave the old
/// picture up while the camera has already moved, which is a worse artefact
/// than the one this fixes."*
@Suite("a frame of a view the screen is not showing")
struct ViewChangedShowsTests {
    @Test("every frame of a drag reaches the screen")
    func dragFramesShow() {
        // What a drag actually looks like: reset, one sample, repeat.
        for _ in 0..<8 {
            #expect(RefinementSteps.shows(from: 0, to: 1, viewChanged: true),
                    "a frame of the view the camera is on now was withheld")
        }
    }

    @Test("the floor still holds for a settling picture")
    func settlingIsStillThinned() {
        // The camera has stopped: the picture on screen IS this view, and a
        // two-sample mean is grainier than it. That is the speckling fix
        // and it has to survive.
        #expect(!RefinementSteps.shows(from: 0, to: 2, viewChanged: false))
        #expect(!RefinementSteps.shows(from: 2, to: 4, viewChanged: false))
        #expect(!RefinementSteps.shows(from: 4, to: 8, viewChanged: false))
        #expect(RefinementSteps.shows(from: 8, to: 16, viewChanged: false),
                "the first frame worth showing was withheld")
    }

    @Test("a changed view outranks the floor, at any sample count")
    func viewChangedBeatsTheFloor() {
        for (before, after) in [(0, 1), (0, 2), (1, 2), (3, 4), (7, 9)] {
            #expect(!RefinementSteps.shows(from: before, to: after,
                                           viewChanged: false), """
                \(before)→\(after) shows while settling, which is the \
                speckle Marc reported against 65
                """)
            #expect(RefinementSteps.shows(from: before, to: after,
                                          viewChanged: true), """
                \(before)→\(after) is withheld while the view has changed, \
                which is the freeze he reported against 66
                """)
        }
    }

    /// A frame that adds nothing is still not shown, moving or not: there is
    /// no new picture to put up.
    @Test("no new samples, no showing, however the camera moved")
    func nothingNewShowsNothing() {
        #expect(!RefinementSteps.shows(from: 4, to: 4, viewChanged: true))
        #expect(!RefinementSteps.shows(from: 9, to: 4, viewChanged: true))
    }
}
