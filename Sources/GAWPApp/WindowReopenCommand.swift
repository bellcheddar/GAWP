// WindowReopenCommand.swift — the way back to a window the user closed.
import SwiftUI
import AppKit

/// **THE WINDOW MENU, BECAUSE APP REVIEW CLOSED THE WINDOW AND COULD NOT GET
/// IT BACK.** Guideline 4 — Design, submission caa9346a, build 1.79, reviewed
/// 21 December 2026 on a 15-inch M3 MacBook Air: *"when the user closes the
/// main application window there is no menu item to re-open it."*
///
/// The report is exact and the cause is in this file. `CommandGroup(replacing:
/// .newItem)` took SwiftUI's "New Window" out of the File menu — correctly, on
/// the reasoning three screens up, that GAWP has no empty document to make —
/// and nothing put a way back in. `AppDelegate` implements neither
/// `applicationShouldTerminateAfterLastWindowClosed` (default false, so the
/// app stays running) nor `applicationShouldHandleReopen`. So the red button
/// left GAWP alive, windowless and unreachable: every menu still there, every
/// one of them acting on a canvas the user could not see.
///
/// It reopens rather than making a second window. `openWindow(id:)` on a
/// `WindowGroup` opens a NEW one each time, and a second GAWP window is not
/// what the item promises — the script, the structure and the canvas are one
/// session. So an existing window is raised and only a missing one is made.
///
/// NO KEY, deliberately. ⌘N is "New", which is the thing this is not, and
/// every other candidate is taken by the table in README.md. `menu-check.sh`
/// asserts the item's presence by title instead, which is the claim App
/// Review actually made.
struct WindowReopenCommand: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .windowList) {
            Button("GAWP Window") {
                NSApp.activate(ignoringOtherApps: true)
                if let existing = NSApp.windows.first(where: {
                    $0.canBecomeMain && $0.contentViewController != nil
                }) {
                    existing.makeKeyAndOrderFront(nil)
                } else {
                    openWindow(id: GAWPApp.mainWindowID)
                }
            }
        }
    }
}
