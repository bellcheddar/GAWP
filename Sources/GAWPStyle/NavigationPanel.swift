// The glass navigation panel's CONTENT, which is not a fourth copy of the
// bindings.
//
// `NavigationHintTests.noFourthSource` polices the thing this file could most
// easily become: a surface that spells a gesture or a key out by hand. Every
// row below is assembled from a table that already exists and is already
// tested — `NavigationBindings` for what the hand does, `MenuCatalogue` for
// what a key says — and the one test that matters here asserts that no keyed
// command in the catalogue is missing from the panel, so a tree added to the
// menus cannot quietly fail to appear.
//
// **NO UI, for the reason `MenuCatalogue` gives at its top.** `GAWPStyle`
// imports no SwiftUI: these are the rows, their order and their grouping, and
// `NavigationPanelView` in `GAWPApp` draws them. Everything with a decision in
// it is therefore testable, which in this package means it is here and not
// in the app target.

import Foundation
import simd

public enum NavigationPanel {

    /// One line of the panel: a name, what the keyboard contributes, and what
    /// the hand does. Either column may be empty, and the view draws a dash
    /// there — a binding with no key is as much a fact as one with a key.
    public struct Row: Sendable, Equatable {
        public let name: String
        public let keys: String
        public let hand: String
        /// The sentence this row writes, where it writes one. Chrome rows —
        /// a workspace, a panel toggle — change no figure and say nothing.
        public let sentence: String?
        /// The sliders this row opens to. Concept R: a row expands to the
        /// controls that do the same thing without the gesture, and shows
        /// the sentence each will write.
        ///
        /// **A LIST, because a translation has three axes.** This was one
        /// optional `Control`, which is why `Move the figure` had a slider
        /// for x and none for y or z -- the model could not hold them.
        /// Marc, 2026-12-24: *"the translation sliders y and z need
        /// adding"*.
        public let controls: [Control]

        public init(name: String, keys: String, hand: String,
                    sentence: String? = nil, controls: [Control] = []) {
            self.name = name
            self.keys = keys
            self.hand = hand
            self.sentence = sentence
            self.controls = controls
        }
    }

    /// **A SLIDER THAT WRITES A SENTENCE.** Marc's brief asked for "sliders
    /// or control mechanism to aid in actual navigation", and concept R
    /// answers it by making the control a way of SAYING something rather
    /// than a second path into the renderer: the slider composes a
    /// statement and `submit` runs it, so dragging it leaves the same
    /// replayable line typing it would, and the figure has one way in.
    ///
    /// **THE TEMPLATE IS A FORMAT STRING, CHECKED.** Every one of these is
    /// a sentence the grammar must accept at both ends of its range — a
    /// panel whose slider emits a phrase GAWP refuses is worse than a panel
    /// with no slider, because it fails only when dragged. The test walks
    /// each control's whole range in its own step and parses every value.
    public struct Control: Sendable, Equatable {
        public let label: String
        public let unit: String
        public let lowest: Double
        public let highest: Double
        public let step: Double
        /// Where the handle sits before anyone has dragged it.
        public let start: Double
        /// Builds the sentence for a value. One `%@`, filled with the
        /// number as the grammar spells it. EMPTY for a control whose
        /// sentence depends on where the camera is -- see `motion`.
        public let template: String
        /// **WHAT THE SLIDER IS A SLIDER OF.**
        ///
        /// A `.fixed` control's sentence is its template and nothing else,
        /// which is right for a distance or a clip thickness: those are
        /// absolute quantities and mean the same wherever the camera sits.
        ///
        /// A pan and a roll do NOT. Their sentence has to be computed from
        /// the camera's own basis, because the axis the user is pointing at
        /// is the canvas's and the sentence has to name the file's. The view
        /// holds the camera and `CommandLayer.axisPan` / `.viewRoll` do the
        /// arithmetic; this field is how a row says which it needs.
        public let motion: Motion

        public enum Motion: Sendable, Equatable {
            /// The template, filled in. Absolute, camera-independent.
            case fixed
            /// An offset in ångströms along one axis OF THE CANVAS.
            case pan(CommandLayer.ViewAxis)
            /// Degrees about the axis the camera looks along.
            case roll
        }

        public init(label: String, unit: String,
                    lowest: Double, highest: Double, step: Double,
                    start: Double, template: String = "",
                    motion: Motion = .fixed) {
            self.label = label
            self.unit = unit
            self.lowest = lowest
            self.highest = highest
            self.step = step
            self.start = start
            self.template = template
            self.motion = motion
        }

        /// **INTEGERS WHERE THE STEP IS WHOLE.** `turn the view 45.0 degrees`
        /// parses, but the margin would then carry a figure nobody typed
        /// that way, and the readout would disagree with the sentence.
        /// The value the slider actually commits to, as a NUMBER.
        ///
        /// `number` already snapped to the step on its way to a string, and
        /// a camera-relative control needs the same value as a `Double` to
        /// do arithmetic with. Factored out rather than repeated: two
        /// snappings that drift would put one figure in the readout and a
        /// different one in the camera, which is the defect
        /// `CommandLayer.coordinate`'s own comment records from the drag
        /// card.
        public func snapped(_ v: Double) -> Double {
            (v / step).rounded() * step
        }

        public func number(_ v: Double) -> String {
            let snapped = snapped(v)
            if step == step.rounded() && snapped == snapped.rounded() {
                return String(Int(snapped.rounded()))
            }
            return String(format: "%.1f", snapped)
        }

        /// **THE SENTENCE, WHICH FOR A PAN OR A ROLL NEEDS A CAMERA.**
        ///
        /// This lives here and not in `NavigationPanelView` for the reason
        /// the file's header gives: everything with a decision in it is
        /// testable, and in this package that means it is in `GAWPStyle`.
        /// Written in the view, the switch below would have been reachable
        /// only by running the app, and `NavigationControlTests` could no
        /// longer walk every slider value -- it would have had to skip the
        /// camera-relative ones, which are exactly the ones that changed.
        ///
        /// Nil when a camera is needed and none is supplied. The splash
        /// screen has no camera; a sentence computed from an absent basis
        /// would be a lie or a NaN.
        public func sentence(at v: Double, basis: ViewBasis?) -> String? {
            sentence(at: v, basis: basis, others: [:])
        }

        /// **AND THE ROW'S OTHER SLIDERS, because one `pan` line carries
        /// all three.**
        ///
        /// `others` is the row's values keyed by axis. A pan's sentence is
        /// built from every one of them at once: `replaceTrailingCamera`
        /// replaces a trailing `pan` rather than appending, so a sentence
        /// naming only its own axis would discard the other two the moment
        /// it was written. `CommandLayer.canvasPan` carries the reasoning.
        public func sentence(at v: Double, basis: ViewBasis?,
                             others: [CommandLayer.ViewAxis: Double])
            -> String? {
            switch motion {
            case .fixed:
                return template.replacingOccurrences(of: "%@",
                                                     with: number(v))
            case .pan(let axis):
                guard let b = basis else { return nil }
                var v3 = others
                v3[axis] = snapped(v)
                return CommandLayer.canvasPan(
                    from: b.target, right: b.right, up: b.up,
                    forward: b.forward,
                    across: v3[.across] ?? 0, upward: v3[.up] ?? 0,
                    towards: v3[.towards] ?? 0)
            case .roll:
                guard let b = basis else { return nil }
                return CommandLayer.viewRoll(degrees: snapped(v),
                                             about: b.forwardPhrase)
            }
        }

        /// The readout beside the label: the number with its unit.
        public func readout(at v: Double) -> String { number(v) + unit }

        /// Every value this control can take, which is what a test walks.
        public var values: [Double] {
            var out: [Double] = []
            var v = lowest
            while v <= highest + step / 2 {
                out.append(v)
                v += step
            }
            return out
        }
    }

    /// **THE CONTROLS, BY THE ACTION THEY BELONG TO.** Keyed by the name in
    /// `NavigationBindings`, so a row that loses its binding loses its
    /// slider with it rather than becoming a control for a gesture the app
    /// no longer has. `controlsAreReachable` holds that over this table.
    public static let controls: [String: [Control]] = [
        // **THE TWO ROLLS TURN ABOUT THE AXIS THE EYE LOOKS ALONG**, not
        // about the file's z. `about z` is a roll only while the camera has
        // not been orbited; after that it is a tumble. See
        // `CommandLayer.viewRoll`.
        "Turn the figure": [Control(
            label: "roll", unit: "°",
            lowest: -180, highest: 180, step: 5, start: 0,
            motion: .roll)],

        // **THREE AXES, AND EACH MOVES ALONG ITSELF ALONE.**
        //
        // This was one slider, `pan the view to %@ 0 0`: a world x, with
        // the other two components of the target SET TO ZERO. Both halves
        // were wrong, and `CommandLayer.axisPan` carries the measurement --
        // the resting value alone threw 6XOX 209 Å out of frame.
        //
        // Named for where they point on the screen rather than for a
        // letter, because the letter was the thing that lied: `x` was the
        // crystallographer's x, and the slider sat under a heading about
        // moving the figure across the canvas.
        "Move the figure": [
            Control(label: "across the canvas", unit: " Å",
                    lowest: -30, highest: 30, step: 1, start: 0,
                    motion: .pan(.across)),
            Control(label: "up the canvas", unit: " Å",
                    lowest: -30, highest: 30, step: 1, start: 0,
                    motion: .pan(.up)),
            Control(label: "into the screen", unit: " Å",
                    lowest: -30, highest: 30, step: 1, start: 0,
                    motion: .pan(.towards)),
        ],

        "Zoom": [Control(
            label: "distance", unit: " Å",
            lowest: 12, highest: 90, step: 1, start: 30,
            template: "zoom the view to %@ angstroms")],

        "Roll": [Control(
            label: "roll", unit: "°",
            lowest: -180, highest: 180, step: 5, start: 0,
            motion: .roll)],

        // A thickness is a length, not a direction: it means the same from
        // every angle, so it keeps its template.
        "Thicken the slab": [Control(
            label: "clip thickness", unit: " Å",
            lowest: 4, highest: 60, step: 1, start: 20,
            template: "clip the view to %@ angstroms")],

        // **AND THE SLAB MOVES ALONG THE VIEW**, which is the one direction
        // that moves it at all. `pan the view to 0 0 %@` swept the file's z
        // through the molecule and zeroed x and y on the way -- the same
        // defect as the translate row, in the row whose whole purpose is
        // depth.
        "Move the slab": [Control(
            label: "slab depth", unit: " Å",
            lowest: -40, highest: 40, step: 1, start: 0,
            motion: .pan(.towards))],
    ]

    /// **THE CARD STARTS AS ITS PILL.** Marc, 2026-12-23. The top-left
    /// corner is the part of the window this project has twice emptied on
    /// purpose, so a reference card that opens over the figure every launch
    /// is the furniture that was removed, returning.
    ///
    /// **A FUNCTION RATHER THAN A LITERAL IN THE VIEW, because the test for
    /// it was reading the source.** `startsMinimised` asserted
    /// `shell.contains("var navigationMinimised = true")` -- a prose match
    /// on the app's text, which went red on 2026-12-24 for an edit that did
    /// not change the behaviour at all: the default became an expression
    /// that evaluates to `true`. A test that breaks when the spelling moves
    /// and stays green if the MEANING moves is measuring the wrong thing.
    /// Here it is a decision with arguments, and the test runs it.
    ///
    /// `--navrow` opens the card, because that flag names a row inside it
    /// and a row inside a pill is not on screen -- the first screenshot
    /// taken with it photographed the pill and no sliders.
    public static func startsMinimised(launchArguments: [String]) -> Bool {
        !launchArguments.contains("--navrow")
    }

    /// **WHERE THE CAMERA IS POINTING, as much of it as a sentence needs.**
    ///
    /// The app fills this in from `FrameCounter`, which is where `pan left`
    /// reads the same four values -- the gesture that has always panned
    /// along the canvas correctly. One source, so a slider and a key cannot
    /// disagree about which way is up.
    ///
    /// `forwardPhrase` is a STRING rather than a vector because naming an
    /// axis is `Camera.axisPhrase`'s job and `GAWPRender` is not a
    /// dependency of this package. It snaps to `about z` when the numbers
    /// would say the same, so an un-orbited camera rolls with the short
    /// sentence a reader would type.
    public struct ViewBasis: Sendable, Equatable {
        public let target: SIMD3<Float>
        public let right: SIMD3<Float>
        public let up: SIMD3<Float>
        public let forward: SIMD3<Float>
        public let forwardPhrase: String

        public init(target: SIMD3<Float>, right: SIMD3<Float>,
                    up: SIMD3<Float>, forward: SIMD3<Float>,
                    forwardPhrase: String) {
            self.target = target
            self.right = right
            self.up = up
            self.forward = forward
            self.forwardPhrase = forwardPhrase
        }
    }

    public struct Group: Sendable, Equatable {
        public let title: String
        public let rows: [Row]
        /// Marc, 2026-12-23: the view group is open and the rest are shut.
        /// One group's worth of rows is a legend; eight is a directory.
        public let openOnLoad: Bool
    }

    // ------------------------------------------------------------------
    // THE CHORD SPLIT.

    static let modifierGlyphs: Set<Character> = ["⇧", "⌥", "⌘", "⌃"]

    /// **A GESTURE SPLIT INTO WHAT IS HELD AND WHAT IS DONE.**
    ///
    /// `⇧⌥-scroll` becomes `⇧⌥` and `scroll`, so the panel's KEY column and
    /// its hand column each say one thing.
    ///
    /// **AND IT IS NOT `NavigationBinding.held`, WHICH IS THE OBVIOUS WRONG
    /// ANSWER.** `held` is one `HeldModifier` and answers *which
    /// modifier-hold hint does this row belong to* — `Move the slab` is
    /// `⇧⌥-scroll` carrying `held: .option`. A key column driven by `held`
    /// would tell the user to hold ⌥ on a binding that needs ⇧⌥, and they
    /// would thicken the slab instead of moving it.
    ///
    /// **THE HYPHEN IS NOT THE SEPARATOR; THE GLYPHS ARE.** `click-drag` and
    /// `two-finger twist` contain hyphens and no modifier, so splitting on
    /// the first `-` would file `click` as a key. Only a leading run of
    /// modifier glyphs followed by `-` counts.
    public static func split(_ gesture: String) -> (keys: String, hand: String) {
        let prefix = gesture.prefix { modifierGlyphs.contains($0) }
        guard !prefix.isEmpty else { return ("", gesture) }
        let rest = gesture.dropFirst(prefix.count)
        guard rest.first == "-" else { return ("", gesture) }
        return (String(prefix), String(rest.dropFirst()))
    }

    /// A menu command's shortcut, spelled the way a cap is read.
    ///
    /// Built from `key`, `shift` and `option` rather than from a string in
    /// the catalogue, because the catalogue deliberately stores no glyphs:
    /// its own header says shortcuts are *"a character and a modifier set of
    /// our own ... so this file has no UI dependency"*. ⌘ is implicit on
    /// every one of them — `GAWPApp.modifiers(_:)` starts from `[.command]`
    /// — which is why ⌥⌘1 and not ⌥1 styles the protein.
    public static func cap(for c: MenuCommand) -> String? {
        guard let k = c.key else { return nil }
        var out = ""
        if c.shift { out += "⇧" }
        if c.option { out += "⌥" }
        return out + "⌘" + String(k).uppercased()
    }

    // ------------------------------------------------------------------
    // THE GROUPS.

    /// **WHAT THE HAND DOES, FOR ONE DEVICE AND THE KEYBOARD.**
    ///
    /// One row per ACTION, not per binding: the trackpad has two live `Zoom`
    /// rows, `pinch` and `scroll`, and a panel that listed both would imply
    /// two different things to learn. They join with `or`, in table order.
    ///
    /// Keyboard rows are carried whichever device is showing, because a key
    /// is a key on both — `space` is the only one today.
    public static func viewRows(on device: PointingDevice) -> [Row] {
        var order: [String] = []
        var byAction: [String: [NavigationBinding]] = [:]
        for b in NavigationBindings.all
        where b.status.isLive && (b.device == device || b.device == .keyboard) {
            if byAction[b.action] == nil { order.append(b.action) }
            byAction[b.action, default: []].append(b)
        }
        return order.map { action in
            let rows = byAction[action] ?? []
            // A keyboard row's whole gesture IS the key: `space` belongs in
            // the KEY column, with nothing for the hand.
            let keys = rows.compactMap { b -> String? in
                if b.device == .keyboard { return b.gesture }
                let k = split(b.gesture).keys
                return k.isEmpty ? nil : k
            }
            let hands = rows.compactMap { b -> String? in
                guard b.device != .keyboard else { return nil }
                let h = split(b.gesture).hand
                return h.isEmpty ? nil : h
            }
            // Deduplicated: both of the trackpad's Zoom rows split to no
            // modifier, and `⇧ or ⇧` is not a thing anyone needs to read.
            return Row(name: action,
                       keys: unique(keys).joined(separator: " or "),
                       hand: unique(hands).joined(separator: " or "),
                       controls: controls[action] ?? [])
        }
    }

    static func unique(_ xs: [String]) -> [String] {
        var seen = Set<String>()
        return xs.filter { seen.insert($0).inserted }
    }

    /// The catalogue's keyed commands, grouped as the menus group them.
    ///
    /// `view` is listed separately because it is the one group the catalogue
    /// keeps as a flat `[MenuCommand]` rather than a tree — see `viewTree`,
    /// which exists to wrap it for exactly this kind of caller.
    public static var commandSources: [(title: String, entries: [MenuEntry])] {
        [("Frame it", MenuCatalogue.viewTree)] + MenuCatalogue.trees.map {
            (title: $0.name, entries: $0.entries)
        }
    }

    /// Every group the panel shows, in order, for one pointing device.
    public static func groups(on device: PointingDevice) -> [Group] {
        var out = [Group(title: "Move the view", rows: viewRows(on: device),
                         openOnLoad: true)]
        for source in commandSources {
            let rows = source.entries.flatMap(\.commands).compactMap { c in
                cap(for: c).map {
                    Row(name: c.title, keys: $0, hand: "", sentence: c.sentence)
                }
            }
            guard !rows.isEmpty else { continue }
            // **NOT DEDUPLICATED BY NAME.** This collapsed rows sharing a
            // title, which would have been a silent drop the first time two
            // keyed commands collided — and `MenuCatalogue.paths` exists
            // precisely because leaf titles stopped being unique once nouns
            // moved into submenus ("Sticks" is three items). No keyed pair
            // collides today; `titlesAreUnique` fails the moment one does,
            // which is the behaviour a drop should have.
            out.append(Group(title: source.title, rows: rows,
                             openOnLoad: false))
        }
        return out
    }

    /// Every keyed command the catalogue holds, for the test that asserts the
    /// panel drops none of them.
    public static var keyedCommands: [MenuCommand] {
        (MenuCatalogue.view + MenuCatalogue.treeCommands).filter {
            $0.key != nil
        }
    }
}
