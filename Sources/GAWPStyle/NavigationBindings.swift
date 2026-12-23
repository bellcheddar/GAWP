// NavigationBindings.swift — how the figure is moved, as data.
//
// **MARC CHOSE CONCEPT D AND LEGEND 2+4**, 2026-12-17, from the four schemes
// in "How the figure should be moved": *"D · Surface — Apple hardware
// first"*, *"The one line on modifier-hold, plus a generated help section"*,
// `look at` clears a slab, and **keep the context menu — do not bind
// ⌃-drag**, because ⇧-drag already translates and a hint makes it
// discoverable.
//
// **THE FIRST THING WRONG WAS DISCOVERABILITY, NOT CAPABILITY.** GAWP has
// had XY translation since the camera was built — ⇧-drag, writing `pan the
// view to x y z` on release — and trackpad pinch-to-zoom as a SwiftUI
// `MagnifyGesture`. Neither was written down anywhere a user would look.
// Marc's request opened by asking for translation; translation was there.
//
// **ONE TABLE, THREE READERS, WHICH IS THE WHOLE POINT OF 2+4.** The hint on
// the one line, the help page's "Moving the figure" section, and this
// module's own tests all read the rows below. A fourth copy in a glass card
// was considered and rejected: this project has deleted five floating
// surfaces for saying things in a second place, and a legend drawn on the
// canvas is furniture, which exports — a navigation hint in the PNG is a
// defect, not a feature.
//
// **AND A ROW CARRIES WHETHER IT WORKS.** `MenuCatalogue` can put every item
// through `Canon.parse`, so a dead menu item is caught by construction. A
// gesture has no parser. The substitute is `status`: the help page and the
// hint show `.works` rows ONLY, so the one way to tell a user about a
// binding is to mark it working, and `NavigationBindingsTests` exercises
// each such claim against the routing that implements it. A binding cannot
// be documented and not exist, which is the sentence from the decision
// sheet this file is answering.
import Foundation

/// What is in the user's hand. Concept D is "designed for the hardware on
/// your desk rather than for a three-button mouse nobody there owns", so the
/// device is not a detail — it is what picks the row.
public enum PointingDevice: String, Sendable, CaseIterable, Hashable {
    case mouse = "Magic Mouse"
    case trackpad = "trackpad"
    case keyboard = "keyboard"
}

/// Whether GAWP does this today.
///
/// **NOT A LABEL ON A ROADMAP.** `.works` is a claim the tests check and the
/// help page repeats; `.planned` is invisible to the user and is the only
/// honest place for the eleven bindings concept D describes and GAWP does
/// not yet have. A row promoted to `.works` without its code is a row whose
/// test fails.
enum BindingStatus: Sendable, Hashable {
    case works
    /// With the reason it is not here yet, which is sometimes hardware and
    /// sometimes six wiring sites.
    case planned(String)

    var isLive: Bool { if case .works = self { return true }; return false }
}

/// A modifier a user can HOLD, which is what the one line watches for.
///
/// Concept D's rule is *"one finger moves the figure, the touch surface does
/// the rest, and one modifier — ⌥ — means depth"*. So there are two: ⇧ moves
/// and ⌥ goes deeper. ⌃ is deliberately absent — Marc kept the context menu.
public enum HeldModifier: String, Sendable, CaseIterable, Hashable {
    case shift = "⇧"
    case option = "⌥"

    /// What the modifier is FOR, in one word, so the hint can say it even
    /// where no row for this device is live yet.
    public var meaning: String {
        switch self {
        case .shift: return "move"
        case .option: return "depth"
        }
    }
}

struct NavigationBinding: Sendable, Hashable {
    /// The verb, as the help page heads it.
    let action: String
    let device: PointingDevice
    /// The gesture, written the way a user would read it off a key cap.
    let gesture: String
    let status: BindingStatus
    /// The modifier that reveals this row on the one line, if any. A bare
    /// drag has none and is shown at first load instead.
    let held: HeldModifier?

    /// **WHETHER THE GESTURE NEEDS SOMETHING UNDER THE POINTER.**
    ///
    /// A drag and a scroll work anywhere on the canvas, including over empty
    /// background. A double-click needs an atom: on background it writes
    /// nothing, by design — see `PivotRecentre.sentence(atom:x:y:z:)`.
    ///
    /// The first-load hint shows only the gestures that always work, because
    /// a hint is read once, before the user has pointed at anything, and one
    /// that promised a gesture which silently does nothing would teach them
    /// that GAWP ignores them. The help section lists every live row,
    /// targeted or not, because it is read with the molecule in front of
    /// you.
    var needsATarget: Bool { action.hasPrefix("Centre on") }

    init(_ action: String, _ device: PointingDevice, _ gesture: String,
         _ status: BindingStatus, held: HeldModifier? = nil) {
        self.action = action
        self.device = device
        self.gesture = gesture
        self.status = status
        self.held = held
    }
}

public enum NavigationBindings {

    /// **CONCEPT D's TABLE, with today's truth in the third column.**
    ///
    /// Three rows are `.works` and were working before Marc asked: the bare
    /// drag orbits, ⇧-drag translates, and scroll and pinch zoom. Everything
    /// else is `.planned` with its reason, and the reasons are not
    /// interchangeable — the trackpad's two-finger pan is blocked on
    /// hardware nobody can test with the screen locked, while the slab is
    /// blocked on six wiring sites and a positive control on the impostor
    /// shaders.
    static let all: [NavigationBinding] = [
        // ---- Orbit. The default drag, and the one thing nobody had to be
        // told. Listed anyway: the first-load hint reads off this table, and
        // a hint that skipped the gesture the user is already making would
        // read as though the other two were alternatives to it.
        NavigationBinding("Turn the figure", .mouse, "drag", .works),
        NavigationBinding("Turn the figure", .trackpad, "click-drag", .works),
        NavigationBinding("Turn the figure", .keyboard, "⌥⌘ arrows",
                          .planned("no view is ever first responder; the "
                                   + "command field holds focus")),

        // ---- Translate. **THE REQUEST, AND IT WAS ALREADY BUILT.**
        NavigationBinding("Move the figure", .mouse, "⇧-drag", .works,
                          held: .shift),
        // **⇧-CLICK-DRAG, NOT ⇧-DRAG, and the difference is the table's
        // own consistency.** Turning on a trackpad is `click-drag` one row
        // above; moving was `⇧-drag`, so the two read as different gestures
        // when they are the same hand doing the same thing with one key
        // added. Found by putting the rows in columns beside each other
        // (the navigation panel Marc chose on 2026-12-23): side by side,
        // `click-drag` against `drag` is a difference a reader has to
        // explain away. A trackpad has no dragging without a click.
        NavigationBinding("Move the figure", .trackpad, "⇧-click-drag",
                          .works, held: .shift),
        // Concept D's one hard part, verbatim from the sheet: *"the
        // trackpad's two-finger scroll must pan while the Magic Mouse's
        // scroll must zoom, and both arrive as precise `scrollWheel`
        // events. There is no public flag that separates them."* The
        // candidate signal is indirect touches, and it cannot be tried
        // without a hand on the hardware.
        NavigationBinding("Move the figure", .trackpad, "two-finger scroll",
                          .planned("a Magic Mouse and a trackpad send the "
                                   + "same precise scroll; telling them "
                                   + "apart needs a hand on both")),
        NavigationBinding("Move the figure", .keyboard, "⇧⌥⌘ arrows",
                          .planned("no view is ever first responder")),

        // ---- Zoom. Also already built, also undocumented.
        NavigationBinding("Zoom", .mouse, "scroll", .works),
        NavigationBinding("Zoom", .trackpad, "pinch", .works),
        NavigationBinding("Zoom", .trackpad, "scroll", .works),
        NavigationBinding("Zoom", .keyboard, "⌘= and ⌘-",
                          .planned("unbound; ⌘[ and ⌘] are sequence zoom")),

        // ---- Depth. **BUILT ON 2026-12-17**, which is the clipping Marc
        // named in his first item of the day. This comment used to say why
        // every row here was planned: `nearPlane` and `farPlane` are DERIVED
        // — `zoom(factor:)` recovers the molecule radius as
        // `r = (distance - nearPlane) / 2` and rewrites both — so a
        // user-moved plane is corrupted by the next scroll notch, and a slab
        // had to be separate state layered over the automatic planes. It now
        // is: `Camera.Slab`, read by `unjitteredProjection`,
        // `CameraUniforms.depthParams`, `SurfaceRaymarch` and `Camera`'s
        // custom `==`, said as `clip the view to N angstroms`, and cleared
        // by every framing path per Marc's `slabOnLookAt: "clear"`.
        NavigationBinding("Thicken the slab", .mouse, "⌥-scroll", .works,
                          held: .option),
        // The trackpad's two-finger scroll arrives as the same
        // `scrollWheel` with `hasPreciseScrollingDeltas`, so it is the same
        // branch and the same gearing — not a second gesture to route.
        NavigationBinding("Thicken the slab", .trackpad, "⌥-scroll", .works,
                          held: .option),
        // **MOVING A SLAB IS `pan the view to x y z`.** The slab is centred
        // on the camera's target, so a pan with a component along the view
        // axis moves it through the molecule; what is missing is a GESTURE
        // for a depth pan, not state and not a sentence. See `Camera.Slab`
        // for why an `offset` was written and then removed.
        // **BUILT 2026-12-17, and the reason above was the whole spec.** The
        // gesture carries `camera.target` along `camera.forward`, which
        // carries the slab with it, and writes `pan the view to x y z` —
        // through `PivotRecentre.sentence`, the one pan formatter that
        // round-trips. ⇧⌥ is tested before ⌥ in `scrollWheel`, since ⇧⌥
        // contains ⌥ and the thickness branch would otherwise swallow it.
        NavigationBinding("Move the slab", .mouse, "⇧⌥-scroll", .works,
                          held: .option),
        NavigationBinding("Move the slab", .trackpad, "⇧⌥-scroll", .works,
                          held: .option),

        // ---- Pivot and roll.
        // Joined on 2026-12-17: `MetalLayerHost.onDoubleClick`,
        // `CanvasWorkspace.recentreSentence` and `PivotRecentre.sentence`.
        // The trackpad row comes free — macOS reports a two-finger tap as a
        // click on the same `mouseUp`, so one gesture routed both.
        NavigationBinding("Centre on a residue", .mouse, "double-click it",
                          .works),
        // **`double-tap it`, FOR BOTH HALVES OF WHAT THIS SAID WRONG.**
        //
        // It said `two-finger double-tap`, which differs from the mouse row
        // twice over: it dropped the `it` that `needsATarget` rows carry to
        // say a target is required, and it named a finger count the code
        // does not check. The comment above is the reason — macOS reports a
        // two-finger tap as a click on the same `mouseUp` — but a
        // ONE-finger double-tap arrives on that same path, and always did.
        // Naming two fingers taught the narrower of the two gestures that
        // work, which is the same defect as documenting one that does not.
        NavigationBinding("Centre on a residue", .trackpad,
                          "double-tap it", .works),
        // **BOTH HALVES OF THAT REASON HELD, 2026-12-17.** `Camera.roll` is
        // three lines and no stored property — it composes into
        // `orientation` the way `orbit` does — and the sentence did come
        // free: `writeDragSentence` already says the net rotation as an
        // axis and an angle, so a twist writes `turn the view N degrees
        // about z` through the path a drag uses. No verb, no parser change,
        // no corpus template.
        //
        // Trackpad only, and that is the hardware: a twist is a two-finger
        // gesture and a Magic Mouse has one surface. The mouse column would
        // be a row promising something no mouse can do.
        NavigationBinding("Roll", .trackpad, "two-finger twist", .works),

        // ---- Stepping along the chain.
        // **THE FIRST KEYBOARD ROW EVER TO LEAVE `.planned`**, Marc
        // 2026-12-23: the last row of the navigation panel's "move the
        // view" group.
        //
        // Every other keyboard row here carries one reason — *"no view is
        // ever first responder; the command field holds focus"* — and that
        // reason has NOT been overturned. This row goes around it instead,
        // the way `LayerBackedView.onModifiers` goes around the same
        // problem for `flagsChanged`: a local event monitor sees the key
        // before the focused field. What makes it safe for space and not
        // for the arrows is that the monitor takes the key only while the
        // field is EMPTY, where a space would insert a leading space and no
        // sentence in the language begins with one. The arrow rows cannot
        // use that argument: arrows move the insertion point in text the
        // user is editing, so they stay planned.
        //
        // `MetalLayerHost.onNextResidue` holds the monitor,
        // `CanvasWorkspace.nextResidueSentence` the cursor, and
        // `ViewportLabels.nextAnchored` which residue is next.
        NavigationBinding("Next residue", .keyboard, "space", .works),
    ]

    // ------------------------------------------------------------------
    // WHAT THE USER IS TOLD. Both readers filter on `.works` first, so
    // there is exactly one way for a binding to become visible.

    /// Live rows for a device, in table order.
    static func live(on device: PointingDevice) -> [NavigationBinding] {
        all.filter { $0.device == device && $0.status.isLive }
    }

    /// **THE HELP PAGE'S "MOVING THE FIGURE" SECTION.** One row per live
    /// binding, grouped by action in the order the table declares them, so
    /// the page cannot drift from the hint or from the code.
    ///
    /// Planned rows are left out on purpose. The sheet offered *"the
    /// complete table, every device"*, and a complete table is the wrong
    /// thing: a help page listing ⌥-scroll for a slab GAWP has no state for
    /// is a page that teaches a gesture which does nothing, which is worse
    /// than a short page. The planned rows stay in `all` because that is the
    /// record of what Marc chose and where the next one goes.
    public static func helpRows() -> [(action: String, gestures: String)] {
        var seen: [String] = []
        for b in all where b.status.isLive {
            if !seen.contains(b.action) { seen.append(b.action) }
        }
        return seen.map { action in
            let gestures = all
                .filter { $0.action == action && $0.status.isLive }
                .map { "\($0.gesture) (\($0.device.rawValue))" }
                .joined(separator: " · ")
            return (action, gestures)
        }
    }

    /// **THE FIRST-LOAD HINT**, which is the smallest thing worth shipping
    /// on its own: *drag turns · ⇧-drag moves · scroll zooms*. Generated, so
    /// it cannot say something the table does not.
    ///
    /// The bare-drag rows only — a hint shown once, before any modifier has
    /// been held, should name what the hand is about to do and the two ways
    /// out of it, not the whole table.
    public static func firstLoadHint(on device: PointingDevice = .mouse)
        -> String {
        let rows = live(on: device)
            .filter { $0.held == nil && !$0.needsATarget }
        guard !rows.isEmpty else { return "" }
        return rows.map { "\($0.gesture) \(verb(for: $0.action))" }
            .joined(separator: " · ")
    }

    /// **WHAT THE ONE LINE SAYS WHILE A MODIFIER IS HELD**, which is legend
    /// option 2. Nil when there is nothing true to say: ⌥ means depth and
    /// GAWP has no slab, so holding ⌥ says nothing rather than naming a
    /// gesture that does nothing.
    public static func hint(holding m: HeldModifier,
                           on device: PointingDevice) -> String? {
        let rows = all.filter {
            $0.held == m && $0.device == device && $0.status.isLive
        }
        guard !rows.isEmpty else { return nil }
        return rows.map { "\($0.gesture) \(verb(for: $0.action))" }
            .joined(separator: " · ")
    }

    /// How long a modifier is held before the line speaks.
    ///
    /// A modifier is held for a moment at the start of most chords, so a
    /// hint on keyDown would flash on every ⇧-drag the user already knows
    /// how to do. 300 ms is long enough to mean "I am looking for
    /// something" and short enough not to feel like a wait.
    public static let holdBeforeHint: TimeInterval = 0.3

    /// The action's verb, lower-cased, for the one line — which is a
    /// sentence fragment and not a table heading.
    static func verb(for action: String) -> String {
        switch action {
        case "Turn the figure": return "turns"
        case "Move the figure": return "moves"
        case "Zoom": return "zooms"
        // Without this the hint would read "space next residue". No caller
        // asks for a keyboard hint today — `hint(holding:on:)` is called
        // with `.mouse` and `.trackpad` — but a verb table with a hole in
        // it is a hole that gets found by the first caller who does.
        case "Next residue": return "steps along the chain"
        default: return action.lowercased()
        }
    }
}
