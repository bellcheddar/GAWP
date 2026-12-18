import Foundation

/// **WHAT A SCROLL IS WORTH, as a value rather than two constants inside an
/// `NSView` override.**
///
/// The third pointer input, extracted for the reason Marc gave for the
/// other two on 2026-12-16: `theWheelZooms` and `--zoomtest` were the only
/// things that ever exercised this, and both died with the locked screen.
/// It is the same shape as `DragRouting` — one branch and one conversion,
/// each of which has a way of being wrong that looks fine from outside.
///
/// **THE BRANCH IS A 20× DIFFERENCE.** `hasPreciseScrollingDeltas`
/// separates a trackpad's continuous stream of small deltas from a mouse
/// wheel's discrete notches, which arrive as 1. Using the mouse step for a
/// trackpad is a 20-fold overshoot on every one of the several deltas a
/// trackpad sends per displayed frame.
///
/// **THE SIGN IS THE OPPOSITE OF THE NAIVE ONE.** Scrolling up zooms IN,
/// which is what PyMOL, ChimeraX and Mol* all do and the opposite of what
/// `distance * (1 + delta)` gives.
///
/// **AND IT IS MULTIPLICATIVE ON PURPOSE.** A notch is a few percent of
/// whatever the distance currently is, so one notch feels the same at every
/// scale, and a notch up undoes a notch down exactly. An additive step
/// crawls when zoomed out and leaps through the molecule when zoomed in.
///
/// **INTERNAL, NOT PUBLIC, and `ReachabilityTests` is why.** It was
/// written `public` by habit alongside `DragRouting`, which genuinely is
/// public because `GAWPApp` dispatches through it. Nothing outside
/// `GAWPRender` mentions this one — `MetalLayerHost.scrollWheel` is in
/// the same module — and the gate's "a type is not a feature" check named
/// it within the hour: a public type no other module mentions is either
/// dead or a feature nothing can reach.
enum ScrollZoom {

    /// A trackpad's delta is continuous and small; a wheel notch arrives
    /// as 1. These are the two steps, and the ratio between them is the
    /// whole of the branch.
    static let preciseStep: Float = 0.004
    static let notchStep: Float = 0.08

    /// The multiplier to hand `Camera.zoom(factor:)` for one scroll event.
    ///
    /// Returns exactly 1 for a zero delta — no movement, no zoom — so a
    /// caller that does not filter them cannot drift.
    static func factor(deltaY: Float, precise: Bool) -> Float {
        guard deltaY != 0 else { return 1 }
        return exp(-deltaY * (precise ? preciseStep : notchStep))
    }

    /// **THE SIGNED FRACTION A SLAB MOVES BY, where `factor` is the
    /// multiplier a distance scales by.**
    ///
    /// A thickness scales and a POSITION adds, so ⇧⌥-scroll cannot use
    /// `factor`: multiplying a target's coordinate by 1.08 moves it away
    /// from the origin, which is nothing to do with where the camera is
    /// looking.
    ///
    /// **A FRACTION RATHER THAN ÅNGSTRÖMS, for `factor`'s own reason.** An
    /// absolute step crawls through a ribosome and leaps through a ligand;
    /// the caller multiplies this by the slab's own thickness, so one notch
    /// is the same share of the slab whatever is loaded and walking a
    /// structure slab by slab takes the same number of notches.
    ///
    /// The two constants are `factor`'s, so the three wheel gestures are
    /// geared alike: a notch that moves the camera 8% closer thins the slab
    /// by 8% and slides it 8% of its own depth. Returns 0 for a zero delta,
    /// so a caller that does not filter them cannot drift.
    static func steps(deltaY: Float, precise: Bool) -> Float {
        guard deltaY != 0 else { return 0 }
        return -deltaY * (precise ? preciseStep : notchStep)
    }
}
