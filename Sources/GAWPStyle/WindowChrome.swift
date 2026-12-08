import Foundation

/// **WHICH GESTURES BELONG TO THE WINDOW RATHER THAN TO WHAT IS DRAWN
/// UNDER IT.**
///
/// `INTERFACE.md` §28 keeps GAWP's figure full-bleed under the glass, so
/// the canvas reaches the window's top edge and is drawn under the strip
/// AppKit drags the window by. On 2026-12-07 both took the gesture: one
/// title-bar drag moved the window 90.2 pt and turned the camera 4.39 Å,
/// which is Marc's *"the structure jiggles when i move the app window"*.
///
/// The rule lives here, away from AppKit, because that is the only way it
/// can be measured without a window: `TitleStrip` in GAWPApp asks the
/// window how tall its strip is and asks this whether the gesture started
/// inside it. No test target can import the app, so a rule left in there
/// is a rule only the running app can check.
public enum WindowChrome {
    /// Whether a gesture starting at `startY` points from the top of a
    /// full-bleed canvas belongs to the window's own drag strip.
    ///
    /// **THE START, NOT THE CURRENT POINT.** A drag that begins on the
    /// molecule and travels up into the strip is still that drag;
    /// cancelling it half way would be a worse defect than the one this
    /// fixes. The caller passes where the hand went down, which is where
    /// the window server made its own decision.
    ///
    /// A strip of zero — a window with no title bar, or one that does not
    /// extend its content under one — owns nothing, so the canvas keeps
    /// the whole surface.
    public static func titleStripOwns(startY: Double,
                                      stripHeight: Double) -> Bool {
        stripHeight > 0 && startY >= 0 && startY < stripHeight
    }
}
