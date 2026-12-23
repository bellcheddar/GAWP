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
        /// The slider this row opens to, where it has one. Concept R: a row
        /// expands to the control that does the same thing without the
        /// gesture, and shows the sentence it will write.
        public let control: Control?

        public init(name: String, keys: String, hand: String,
                    sentence: String? = nil, control: Control? = nil) {
            self.name = name
            self.keys = keys
            self.hand = hand
            self.sentence = sentence
            self.control = control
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
        /// number as the grammar spells it.
        public let template: String

        public init(label: String, unit: String,
                    lowest: Double, highest: Double, step: Double,
                    start: Double, template: String) {
            self.label = label
            self.unit = unit
            self.lowest = lowest
            self.highest = highest
            self.step = step
            self.start = start
            self.template = template
        }

        /// **INTEGERS WHERE THE STEP IS WHOLE.** `turn the view 45.0 degrees`
        /// parses, but the margin would then carry a figure nobody typed
        /// that way, and the readout would disagree with the sentence.
        public func number(_ v: Double) -> String {
            let snapped = (v / step).rounded() * step
            if step == step.rounded() && snapped == snapped.rounded() {
                return String(Int(snapped.rounded()))
            }
            return String(format: "%.1f", snapped)
        }

        public func sentence(at v: Double) -> String {
            template.replacingOccurrences(of: "%@", with: number(v))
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
    public static let controls: [String: Control] = [
        "Turn the figure": Control(
            label: "roll about z", unit: "°",
            lowest: -180, highest: 180, step: 5, start: 0,
            template: "turn the view %@ degrees about z"),
        "Move the figure": Control(
            label: "pan along x", unit: " Å",
            lowest: -30, highest: 30, step: 1, start: 0,
            template: "pan the view to %@ 0 0"),
        "Zoom": Control(
            label: "distance", unit: " Å",
            lowest: 12, highest: 90, step: 1, start: 30,
            template: "zoom the view to %@ angstroms"),
        "Roll": Control(
            label: "roll about z", unit: "°",
            lowest: -180, highest: 180, step: 5, start: 0,
            template: "turn the view %@ degrees about z"),
        "Thicken the slab": Control(
            label: "clip thickness", unit: " Å",
            lowest: 4, highest: 60, step: 1, start: 20,
            template: "clip the view to %@ angstroms"),
        "Move the slab": Control(
            label: "slab depth", unit: " Å",
            lowest: -40, highest: 40, step: 1, start: 0,
            template: "pan the view to 0 0 %@"),
    ]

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
                       control: controls[action])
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
