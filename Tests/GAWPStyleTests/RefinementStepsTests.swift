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
    @Test("every doubling is shown, and nothing between them")
    func doublings() {
        let shown = (1...300).filter {
            RefinementSteps.shows(from: $0 - 1, to: $0)
        }
        #expect(shown == [1, 2, 4, 8, 16, 32, 64, 128, 256, 257, 258, 259,
                          260, 261, 262, 263, 264, 265, 266, 267, 268, 269,
                          270, 271, 272, 273, 274, 275, 276, 277, 278, 279,
                          280, 281, 282, 283, 284, 285, 286, 287, 288, 289,
                          290, 291, 292, 293, 294, 295, 296, 297, 298, 299,
                          300],
                "shown at \(shown.prefix(12))…")
    }

    /// **NINE SHOWINGS BEFORE IT SETTLES**, against one per frame. At the
    /// measured 1.58 s to convergence that is the whole of the difference
    /// between a step and a crawl.
    @Test("a whole convergence is nine showings")
    func howManyAltogether() {
        let shown = (1...RefinementSteps.settled).filter {
            RefinementSteps.shows(from: $0 - 1, to: $0)
        }
        #expect(shown.count == 9, "shown \(shown.count) times: \(shown)")
    }

    /// A batch may take the count over several boundaries at once. That is
    /// one showing, not three, and it must not be missed either.
    @Test("a batch that steps over boundaries shows once")
    func batched() {
        #expect(RefinementSteps.shows(from: 3, to: 11))
        #expect(RefinementSteps.shows(from: 1, to: 9))
        #expect(!RefinementSteps.shows(from: 9, to: 15))
        #expect(!RefinementSteps.shows(from: 17, to: 31))
        #expect(RefinementSteps.shows(from: 17, to: 32))
    }

    /// **THE FIRST AFTER A RESET ALWAYS SHOWS.** Holding it back would
    /// leave the view the camera has just left on screen, which is worse
    /// than the crawl this rule removes.
    @Test("the first sample after a reset is shown")
    func theFirst() {
        #expect(RefinementSteps.shows(from: 0, to: 1))
        #expect(RefinementSteps.shows(from: 0, to: 2))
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
