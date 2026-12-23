// WindowKeepsItsSession.swift — the red button hides the window, it does
// not destroy the session behind it.
//
// **MARC, 2026-12-23: "on restoring a closed canvas the splash screen is
// overlaid."** He is describing the defect that `WindowReopenCommand`
// created the day before while fixing App Review's. Reopening gave him a
// window with the splash drawn over a molecule.
//
// The whole session is `ShellView`'s `@State` — `structure`, `structureName`,
// `structureRevision`, `contents`, `measurements`, `ledger`, the annotation
// layers, the camera. A `WindowGroup` window that closes takes its scene with
// it, so `openWindow` built a SECOND session: `structure` nil, therefore the
// splash, while the Metal view underneath still held the molecule the old one
// had drawn. Two states, one window, and the splash on top of the wrong one.
//
// **SO THE WINDOW IS NEVER DESTROYED.** `orderOut` hides it; SwiftUI never
// tears the scene down; every piece of that state is still there when the
// window comes back, because nothing happened to it. The alternative — lifting
// a dozen `@State` properties into a shared model — is the right shape
// eventually and is not a change to make with a build in review.
//
// **THERE IS EXACTLY ONE CLOSE PATH TO COVER, and that is checked rather than
// assumed.** `--dumpmenus` shows no Close item anywhere in the menu bar and no
// ⌘W: GAWP's File menu is Open, Save, Export and Recover. So the red button is
// the only way a user closes this window, and rewiring its target and action
// covers all of it. `menu-check.sh` claim 5 fails the gate the day a Close
// item appears, because that item would reach `performClose:` and go round
// this.
//
// Not an `NSWindowDelegate`: SwiftUI installs its own on a `WindowGroup`
// window and uses it for scene bookkeeping, and replacing it to catch
// `windowShouldClose` trades a visible defect for an invisible one.
import SwiftUI
import AppKit

/// Rewires the window's close button, once, when the view reaches a window.
struct WindowKeepsItsSession: NSViewRepresentable {
    func makeCoordinator() -> Keeper { Keeper() }

    func makeNSView(context: Context) -> NSView {
        let view = Catcher()
        view.onWindow = { [keeper = context.coordinator] window in
            keeper.take(window)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    /// A zero-sized view whose only job is to notice which window it is in.
    /// `makeNSView` runs before the view has one, so the moment to ask is
    /// `viewDidMoveToWindow` and not any earlier.
    final class Catcher: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onWindow?(window) }
        }
    }

    /// **THE SHELL'S OWN WINDOW, NAMED RATHER THAN GUESSED AT.**
    ///
    /// Marc, 2026-12-23: *"Restoring a closed GAWP window with 'Window ->
    /// GAWP window' STILL restores it with the splash screen overlaid"* —
    /// the second report of this, after the close button was rewired.
    ///
    /// `WindowReopenCommand` was looking for the window to raise with a
    /// predicate: `canBecomeMain && contentViewController != nil`. A
    /// SwiftUI `WindowGroup` window is built around a `contentView` and
    /// need not carry a `contentViewController` at all, so the predicate
    /// could match NOTHING while our ordered-out window sat right there —
    /// and `openWindow(id:)` then did what it is documented to do and made
    /// a SECOND one. A second scene has `structure` nil, hence the splash,
    /// over a Metal layer still holding the molecule the first one drew.
    /// That is exactly the picture he described, and it also explains why
    /// it was intermittent: it depended on which window came back.
    ///
    /// So the window identifies itself here, where it is already being
    /// caught for the close button, and the menu raises THAT one. Weak,
    /// because this is a cache of a thing AppKit owns.
    @MainActor static weak var shellWindow: NSWindow?

    @MainActor
    final class Keeper: NSObject {
        private weak var window: NSWindow?

        func take(_ window: NSWindow) {
            guard self.window !== window else { return }
            self.window = window
            WindowKeepsItsSession.shellWindow = window
            // **AND IT IS NOT RELEASED EITHER.** A window that is ordered out
            // and then released would take the session with it after all, and
            // the crash would arrive later, somewhere else.
            window.isReleasedWhenClosed = false
            guard let button = window.standardWindowButton(.closeButton)
            else { return }
            button.target = self
            button.action = #selector(hide)
        }

        @objc private func hide() {
            window?.orderOut(nil)
        }
    }
}
