import Foundation
import GAWPStyle

/// **WHAT A DRAG ACROSS THE VIEWPORT DOES, AS A VALUE RATHER THAN A
/// CLOSURE.**
///
/// Marc ruled on 2026-12-16 that the pointer checks deleted with the
/// locked screen should be replaced by tests of the routing they
/// exercised, and that the gesture closure should keep the
/// performance-sensitive work and only dispatch. This is that routing.
///
/// `DragGesture.onChanged` decides three things before it does anything,
/// and each of the three has been wrong in a shipped build:
///
/// - **the window's own strip drags the WINDOW, not the camera.** Measured
///   on 2026-12-07: one hand was doing both, so dragging the title area
///   moved the window and orbited the figure inside it at the same time.
///   See `TitleStrip`.
/// - **in lasso mode a drag draws a path instead of orbiting.** §2 groups
///   the lasso with select and measure as a mode that "changes what a drag
///   DOES", and for a release no drag did anything different: the rail's
///   only use of the active tool was the button's own highlight.
/// - **the translation is in POINTS and `orbit` takes RADIANS.** These went
///   in raw, so one point was one radian and the smallest drag threw the
///   camera across the molecule. See `Camera.radiansPerPoint`.
///
/// None of those three needs a pointer to decide, and none of them was
/// checked by anything except a synthetic drag on an unlocked screen.
///
/// **WHAT STAYS IN THE CLOSURE.** `beginInteraction`, the `orbit` itself,
/// `lastDrag`, and `scheduleDragSentence` — the ordering of which is
/// load-bearing for the frame budget and is measured by `--dragtest`
/// rather than asserted here. This type answers "which of the three is
/// this drag", and the deltas for the one case that needs them. It touches
/// no engine, no camera and no view state, which is why a test can call
/// it.
public enum DragRouting {

    /// What the drag turned out to be.
    public enum Action: Equatable, Sendable {
        /// The window's strip owns this drag. The camera must not move.
        case titleStrip
        /// Lasso mode: append this point to the path being drawn.
        case lasso(CGPoint)
        /// Orbit the camera by these angles, **in radians**.
        case orbit(dx: Float, dy: Float)
    }

    /// Routes one `onChanged`.
    ///
    /// `titleStripOwnsStart` is passed in rather than asked, so this type
    /// needs no AppKit and no window: `TitleStrip.owns` is the caller's
    /// question to answer.
    ///
    /// The deltas are **incremental** — `translation` is cumulative from
    /// the gesture's start, so the angle for this frame is the difference
    /// from the last one. Handing `orbit` the cumulative translation
    /// instead makes every frame re-apply the whole drag, which spins the
    /// figure at an accelerating rate for as long as the button is held.
    public static func change(tool: Shell.Tool,
                              titleStripOwnsStart: Bool,
                              location: CGPoint,
                              translation: CGSize,
                              lastDrag: CGSize) -> Action {
        if titleStripOwnsStart { return .titleStrip }
        if tool == .lasso { return .lasso(location) }
        let k = Camera.radiansPerPoint
        return .orbit(dx: Float(translation.width - lastDrag.width) * k,
                      dy: Float(translation.height - lastDrag.height) * k)
    }

    /// What the drag's end does, which is a different question with the
    /// same first branch.
    public enum Ending: Equatable, Sendable {
        /// Close the lasso path and spend the tool.
        case finishLasso
        /// Write the sentence the drag earned and settle the image.
        case writeSentenceAndSettle
    }

    /// Routes one `onEnded`.
    ///
    /// **THE LASSO SPENDS THE TOOL EVEN WHEN THE PATH WAS TOO SHORT TO BE A
    /// LOOP.** `finishLasso` returns without a sentence in that case, and
    /// the tool is still spent: an accidental flick leaves the tool armed
    /// otherwise, which is the same trap as a mode that never exits.
    public static func ended(tool: Shell.Tool) -> Ending {
        tool == .lasso ? .finishLasso : .writeSentenceAndSettle
    }
}
