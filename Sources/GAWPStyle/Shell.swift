// The shell's layout model (`INTERFACE.md` §2, §7, task 2.14).
//
// The model lives here, apart from any SwiftUI view, for the same reason the
// scene model lives on the CPU: the behaviour §2 and §7 specify is checkable,
// and checking it in a view means not checking it. What is specified and
// therefore asserted:
//
//  - Workspace tabs appear only when there is data for them. §3 names the risk
//    directly — "nobody who just wants to spin a structure ever sees a code
//    panel" — so the tab list is derived from session state, never a fixed set
//    with disabled members.
//  - The tool rail is exactly the eight constant actions, at 47px.
//  - Nothing that names a selection may be left open. The transient glass
//    inspector that satisfied this was deleted on 2026-11-25 once the one
//    line said the same thing beside the field the user types in.
//  - ⌘K is never the only route to a feature (§2's managed risk), which means
//    every workspace must also be reachable from a visible tab.

import Foundation

public enum Workspace: String, Sendable, Equatable, CaseIterable {
    case canvas, script, timeline, sheet

    /// ⌘1–4 (`INTERFACE.md` §1).
    public var shortcutIndex: Int {
        switch self {
        case .canvas: 1
        case .script: 2
        case .timeline: 3
        case .sheet: 4
        }
    }
    public var title: String {
        switch self {
        case .canvas: "Canvas"
        case .script: "Script"
        case .timeline: "Timeline"
        case .sheet: "Sheet"
        }
    }
}

/// What the session currently holds. The tab list is a function of this.
public struct SessionContents: Sendable, Equatable {
    public var hasStructure: Bool
    /// A script with at least one statement.
    public var scriptStatementCount: Int
    /// Frames, from a trajectory or an ensemble.
    public var frameCount: Int
    /// Rows, from a comparison or a prediction set.
    public var tableRowCount: Int

    public init(hasStructure: Bool = false, scriptStatementCount: Int = 0,
                frameCount: Int = 0, tableRowCount: Int = 0) {
        self.hasStructure = hasStructure
        self.scriptStatementCount = scriptStatementCount
        self.frameCount = frameCount
        self.tableRowCount = tableRowCount
    }

    public static let empty = SessionContents()
}

public enum Shell {

    // MARK: - The command capsule (Fable step 5)

    /// **BOTTOM-CENTRE, NOT FULL WIDTH.** The command bar was a strip
    /// across the whole window, which put the input as far from the
    /// molecule as the window allowed and spent that width on a line of
    /// text rarely more than a few words long.
    ///
    /// 480 to 720: narrow enough to sit under the figure rather than
    /// against the window's edges, wide enough for the longest sentence
    /// the grammar routinely produces — `measure the distance between
    /// residue 10 of chain A and residue 20 of chain A` is about 500 pt
    /// at 13 pt.
    ///
    /// `Float`, like every other number in this file, because `GAWPStyle`
    /// imports Foundation and not SwiftUI: geometry kept where only the
    /// view can see it is geometry nothing checks.
    public static let capsuleMinWidth: Float = 480
    public static let capsuleMaxWidth: Float = 720
    /// A capsule reads as one object rather than as a panel edge.
    /// 16, the panel radius every glass surface now uses. At 18 the capsule
    /// was the only surface with that curve, and the 9.6 pt wells inside it
    /// were not concentric with it either. See `Chrome` in `GAWPApp`.
    public static let capsuleCornerRadius: Float = 16


    /// The eight constant actions, in §2's order and grouping.
    ///
    /// Eight is a decision, not a count that happened: §7.3's first Python tell
    /// is "toolbars of 16px icons stacked three rows deep", and a rail that
    /// accepts a ninth item has already started down that road. Everything else
    /// is reached through a workspace or ⌘K.
    public enum Tool: String, Sendable, Equatable, CaseIterable {
        case select, lasso, measure
        case cartoon, sticks, surface
        case map

        /// §2 groups them with separators: select/lasso/measure — cartoon/
        /// sticks/surface — map.
        public var group: Int {
            switch self {
            case .select, .lasso, .measure: 0
            case .cartoon, .sticks, .surface: 1
            case .map: 2
            }
        }

        /// **The statement this tool means, or nil if it is a mode.**
        ///
        /// §2 manages discoverability by saying *"the rail carries the
        /// constant actions… so **⌘K is never the only route** to a
        /// feature"*. The rail drew seven icons with tooltips and no actions,
        /// so ⌘K was the only route, and the risk that sentence manages was
        /// unmanaged. A tester clicking `cartoon` got nothing.
        ///
        /// A tool that changes the figure RETURNS A STATEMENT rather than
        /// touching the scene, because §1 allows no state change without a
        /// script line. That is also what makes a button legitimate in this
        /// app at all: the click is a way of typing, not a way around typing,
        /// and the line it writes is the line the user could have written.
        ///
        /// `select`, `lasso` and `measure` return nil: they change what a
        /// drag DOES, not what the figure is, and a mode that alters no
        /// figure needs no line — the same exemption the camera has.
        public func statement(subject: String) -> String? {
            switch self {
            case .cartoon: "show \(subject) as cartoon"
            case .sticks: "show \(subject) as sticks"
            case .surface: "show \(subject) as surface"
            case .map: "show the map"
            case .select, .lasso, .measure: nil
            }
        }

        /// A mode rather than a statement.
        public var isMode: Bool { statement(subject: "the protein") == nil }
    }

    /// **The scale bar's length and label, from the camera.**
    ///
    /// The bar was a fixed 6 grid units wide, labelled a hard-coded `10 Å`,
    /// at every zoom level. Its own comment admitted it — *"fixed until the
    /// camera reports its scale"* — and that is not a limitation, it is a
    /// **measurement that is wrong at every zoom but one**. A scale bar is
    /// the single piece of chrome whose entire job is to state a distance;
    /// one that states the wrong distance is worse than none at all, because
    /// a reader measures off it and believes the answer. It is the
    /// "beautiful and quietly dishonest" failure this project exists to
    /// prevent, in the smallest possible component.
    ///
    /// A 1-2-5 sequence, because those are the numbers a reader can halve
    /// and quarter by eye against the bar. The bar lands near `target`
    /// points and never exceeds it, so it cannot grow across the viewport at
    /// low zoom.
    ///
    /// **`asked` IS A LENGTH THE SCRIPT STATED** — `show a 10 Å scale bar`
    /// — and then nothing is chosen here: the bar is that long, whatever
    /// that comes to on the page. Whether it FITS is the drawer's question
    /// (`ScaleBarRenderer.layout`), because only the drawer knows the page.
    public static func scaleBar(pointsPerAngstrom: Double,
                                target: Double = 96,
                                asked: Double? = nil)
        -> (angstroms: Double, points: Double) {
        guard pointsPerAngstrom > 0, pointsPerAngstrom.isFinite else {
            return (0, 0)
        }
        if let asked, asked > 0, asked.isFinite {
            return (asked, asked * pointsPerAngstrom)
        }
        let wanted = target / pointsPerAngstrom
        // The largest 1-2-5 step at or below what fits.
        let decade = pow(10, (log10(wanted)).rounded(.down))
        var best = decade
        for step in [1.0, 2.0, 5.0] where decade * step <= wanted {
            best = decade * step
        }
        return (best, best * pointsPerAngstrom)
    }

    /// Writes the bar's label the way a figure caption would.
    ///
    /// Sub-ångström bars appear when someone zooms into a single side chain,
    /// which is a thing this tool is for; `0 Å` would be a lie of a
    /// different kind from the fixed bar's.
    public static func scaleBarLabel(_ angstroms: Double) -> String {
        if angstroms >= 1 {
            // A length somebody asked for need not be whole: `a 2.5 Å scale
            // bar` labelled `3 Å` is the wrong-distance bar again, written
            // by the label instead of the rule.
            if abs(angstroms - angstroms.rounded()) < 0.005 {
                return "\(Int(angstroms.rounded())) Å"
            }
            return String(format: "%g Å", (angstroms * 100).rounded() / 100)
        }
        if angstroms >= 0.1 { return String(format: "%.1f Å", angstroms) }
        return String(format: "%.2f Å", angstroms)
    }

    /// Which workspaces have data and should therefore show a tab.
    ///
    /// Canvas is always present — it is the shell, not a workspace you opt
    /// into. The others appear only when there is something in them, which is
    /// how §3's risk is managed: someone who just wants to spin a structure
    /// never sees a code panel.
    public static func availableWorkspaces(_ contents: SessionContents)
        -> [Workspace] {
        var out: [Workspace] = [.canvas]
        if contents.scriptStatementCount > 0 { out.append(.script) }
        if contents.frameCount > 1 { out.append(.timeline) }
        if contents.tableRowCount > 0 { out.append(.sheet) }
        return out
    }

    /// Whether a workspace can be entered. Used by the ⌘1–4 handler so a
    /// shortcut for an absent workspace does nothing rather than opening an
    /// empty panel.
    public static func canEnter(_ workspace: Workspace,
                                _ contents: SessionContents) -> Bool {
        availableWorkspaces(contents).contains(workspace)
    }

    /// §2's managed risk: "⌘K is never the only route to a feature." Every
    /// available workspace must also be reachable from a visible tab, so this
    /// is the invariant rather than a comment.
    public static func everyWorkspaceHasAVisibleRoute(
        _ contents: SessionContents) -> Bool {
        let available = availableWorkspaces(contents)
        return available.allSatisfy { canEnter($0, contents) }
            && available.contains(.canvas)
    }
}

// **`InspectorState` WAS HERE, AND IS GONE.** §2 asked for a "transient glass
// inspector, top right: appears on selection, follows what was picked, names
// the residues", and this modelled it from task 2.14: five tests, including
// one asserting that an empty selection took the same path as dismissing so
// it could never be open over nothing. Nothing drew it for twenty-odd builds.
//
// Drawn, it was a duplicate. `ContextBar.inspectorDetail` existed only to
// suppress whatever the bar had already said, and once `OverlayLine` named
// the selection above the command field the card's whole content was the two
// strings the line was already printing. It also carried the dead-viewport
// defect of builds 7 to 16 in its dismiss tap, which is why
// `HitTestingTests` exists.
//
// Deleted 2026-11-25, Marc's ruling. `OverlayLine.Level.selection` is the one
// surface that names a selection now, and §7.3's objection to a panel that
// can be pinned open is answered by there being no panel.

/// **The shortest legal phrase naming a set of residues.**
///
/// §1 allows no state change without a script line, so every gesture has to
/// produce a statement a user could have typed. A lasso selects an arbitrary
/// set, and the grammar accepts `residues 10 to 20` and `residues 10 and 12`,
/// so the set has to be compressed into those two forms.
///
/// Runs become ranges and singles are joined with `and`, because `residues 10
/// and 11 and 12 and 13` is a line nobody would write by hand and §1's
/// promise is that the script is readable, not merely replayable.
public enum SelectionPhrase {

    /// `numbers` are author numbers; `chain` is the author chain id.
    /// Returns nil for an empty set — there is no phrase for nothing, and
    /// `select nothing` is a different statement with a different meaning.
    public static func residues(_ numbers: [Int], chain: String) -> String? {
        let sorted = Array(Set(numbers)).sorted()
        guard let first = sorted.first else { return nil }
        if sorted.count == 1 {
            return "residue \(first) of chain \(chain)"
        }
        // **A RANGE IS A FILTER, AND `and` NEVER JOINS FILTERS.**
        //
        // §5.1 gives a range as `"from" int "to" int` — a filter-term —
        // and §5.2 keeps `and` off filters entirely. §5's `list` is flat
        // ids. So `residues 23 and 27 to 30 of chain A` is not a long
        // way of saying something legal; it is two different productions
        // spliced, and the parser refused it exactly as it should:
        //
        //     residues 23 and 27 to 30 of chain A
        //       → Expected end of statement, found "of"
        //     residues 23 to 30 and 40 of chain A
        //       → Filters intersect by juxtaposition
        //
        // **The lasso wrote that sentence.** Draw a loop round two
        // separated stretches and this is what it produced, so the one
        // gesture whose whole output is a residue list could not say
        // what it had picked. Marc, 2026-12-14: *"lasso not working,
        // 'Not understood…. Nested boolean logic is not part of the
        // grammar'"*.
        //
        // `and` DOES join noun phrases — §5, amended 2026-11-23 — and a
        // noun phrase carries its own filters. So each run becomes a
        // whole phrase with its own `of chain`, and the union is the
        // reading §5.2 forces rather than one this chose.
        var runs: [(low: Int, high: Int)] = []
        var runStart = first
        var previous = first
        for n in sorted.dropFirst() {
            if n == previous + 1 { previous = n; continue }
            runs.append((runStart, previous))
            runStart = n
            previous = n
        }
        runs.append((runStart, previous))

        // Runs of three or more are worth a range. Everything shorter
        // stays an id, and all the loose ids share ONE phrase — they are
        // a list, which is the production that does take `and`.
        var phrases: [String] = []
        var loose: [Int] = []
        for run in runs where run.high - run.low + 1 >= 3 {
            phrases.append(
                "residues from \(run.low) to \(run.high) of chain \(chain)")
        }
        for run in runs where run.high - run.low + 1 < 3 {
            for n in run.low...run.high { loose.append(n) }
        }
        if loose.count == 1 {
            phrases.append("residue \(loose[0]) of chain \(chain)")
        } else if loose.count > 1 {
            let ids = loose.sorted().map(String.init)
                .joined(separator: " and ")
            phrases.append("residues \(ids) of chain \(chain)")
        }
        return phrases.joined(separator: " and ")
    }
}



public extension Shell {
    /// **The viewer panel is the whole area; everything floats inside it.**
    ///
    /// Marc, 2026-11-22: "All status overlays should be on screen and main
    /// viewer panel should always stay the same full size", and again after
    /// seeing it: "I still see overlays outside of the viewer panel at the
    /// bottom … all overlays inside the main panel."
    ///
    /// The track ribbon and the command bar were SIBLINGS of the viewport in
    /// a vertical stack, so they did not overlap it — they took space from
    /// it. Making the ribbon's strip a constant height stopped the viewport
    /// CHANGING size, which was the first complaint, and left it permanently
    /// smaller than the panel, which was the second.
    ///
    /// They float over the bottom of the panel now. The height they claim is
    /// MEASURED by `BottomStripHeightKey` and handed to the legend and the
    /// scale bar, rather than computed here: the first version of this was a
    /// constant that added up the ribbon, the spacing and a guess at the
    /// command bar, and it was short enough to slice the last line off the
    /// legend.
    ///
    /// What remains here is the rule a test can hold: the figure's own
    /// furniture must clear the strip, whatever the strip measures.
    static func figureFurnitureClears(inset: Double,
                                      stripHeight: Double) -> Bool {
        inset >= stripHeight
    }
}

public extension Shell {
    /// **Which cards the status overlay keeps when it cannot show them all.**
    ///
    /// The overlay shows the last three, and the renderer narrates every
    /// statement it draws — so a script ending in `show … as cartoon` buries
    /// whatever came before it under three automatic notices. `compute the
    /// solvent accessible surface` therefore produced its answer, wrote it to
    /// a card, and the user never saw the number they had asked for.
    ///
    /// An ANSWER outranks a NOTICE. Both are true and only one was requested:
    /// the renderer's running commentary is there to be glanced at, and a
    /// figure's SASA is a number somebody asked a question to get.
    ///
    /// Recency decides within each group and SCRIPT ORDER is preserved in
    /// what comes back, so the panel still reads top to bottom the way the
    /// script ran. The full record is in the Script workspace either way;
    /// this is only about what a glance lands on.
    static func overlayCards<Card>(_ cards: [Card], limit: Int = 3,
                                   isNotice: (Card) -> Bool) -> [Card] {
        guard limit > 0 else { return [] }
        guard cards.count > limit else { return cards }
        var keep = Set<Int>()
        // Most recent answers first.
        for (i, c) in cards.enumerated().reversed() where !isNotice(c) {
            if keep.count == limit { break }
            keep.insert(i)
        }
        // Then fill any room left with the most recent notices.
        for (i, c) in cards.enumerated().reversed() where isNotice(c) {
            if keep.count == limit { break }
            keep.insert(i)
        }
        return cards.enumerated()
            .filter { keep.contains($0.offset) }
            .map(\.element)
    }
}
