import AppKit
import GAWPStyle
import SwiftUI

/// **THE WINDOW'S OWN STRIP IS NOT THE CANVAS'S.**
///
/// Marc, against build 64 and twice before it: *"the structure jiggles when
/// i move the app window"*. Measured by `--movetest` on 2026-12-07: a real
/// title-bar drag of 96 points moved the window 90.2 pt **and turned the
/// camera 4.39 Å at the same time**, which left the figure 3.0 pt from
/// where it had been inside its own frame and discarded the settled image
/// (130 traced samples → 94). A drag that the app performs on itself with
/// `setFrameOrigin` does neither — 0.00 pt, 0 restarts — which is why no
/// instrument here had ever seen it: nothing moved the window the way a
/// hand does.
///
/// The cause is the shape of the window. `INTERFACE.md` §28 keeps the
/// figure full-bleed under the glass, so the window carries
/// `fullSizeContentView` and the canvas reaches the top edge: the molecule
/// is drawn under the 32-point strip that AppKit drags the window by. Both
/// take the gesture, so one hand moves the window and orbits the figure
/// together.
///
/// Full-bleed is Marc's ruling and stays. What changes is that a drag
/// BEGINNING in that strip belongs to the window: the figure still DRAWS
/// there, it just does not take the gesture. Drags that begin anywhere
/// else, including ones that wander up into the strip, are unaffected —
/// the test is on where the hand went down, which is where the window
/// server made its own decision.
@MainActor
enum TitleStrip {
    /// The strip's height in points, asked of the window rather than
    /// typed: a window's title bar is 28 points at the default size and
    /// taller with a toolbar or at larger text sizes, and a number typed
    /// here would be right until it was not.
    static var height: CGFloat {
        let window = NSApp.keyWindow
            ?? NSApp.windows.first(where: { $0.isVisible })
        guard let window, window.styleMask.contains(.fullSizeContentView)
        else { return 0 }
        let strip = window.frame.height - window.contentLayoutRect.height
        // A window with no title bar at all gives zero or less, and the
        // canvas should then take the whole surface.
        return strip > 0 ? strip : 0
    }

    /// Whether a gesture starting here belongs to the window.
    ///
    /// **THE START, NOT THE CURRENT POINT.** A drag that begins on the
    /// molecule and travels up into the strip is still that drag, and
    /// cancelling it half way would be a worse defect than the one this
    /// fixes.
    static func owns(_ start: CGPoint) -> Bool {
        // The rule itself is `WindowChrome.titleStripOwns`, in GAWPStyle,
        // where a test can reach it: no test target imports this one, so a
        // predicate written here could only ever be checked by running the
        // app. What stays here is the one thing that needs AppKit — asking
        // the window how tall its strip is.
        WindowChrome.titleStripOwns(startY: Double(start.y),
                                    stripHeight: Double(height))
    }
}
