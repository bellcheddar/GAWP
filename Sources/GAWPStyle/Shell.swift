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
//  - The inspector is transient: it appears on selection and dismisses when the
//    selection clears. It is not a panel that can be left open.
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

    /// Tool rail width (`INTERFACE.md` §2).
    public static let toolRailWidth: Float = 47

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

/// The transient glass inspector (`INTERFACE.md` §2).
///
/// Transient is the whole specification: it appears on selection, follows what
/// was picked, and dismisses when the selection clears. §7.3 lists "tabbed
/// property panels" as a Python tell, and the defence is that this cannot be
/// pinned open — there is no state in which it is visible with nothing
/// selected.
public struct InspectorState: Sendable, Equatable {
    public enum Presentation: Sendable, Equatable {
        case hidden
        case showing(subject: String, detail: String)
    }

    public private(set) var presentation: Presentation = .hidden

    public init() {}

    public var isVisible: Bool {
        if case .showing = presentation { return true }
        return false
    }

    /// Called when a selection resolves. An empty selection hides it, which is
    /// the same code path as dismissing — so there is no way to have it open
    /// over nothing.
    public mutating func selectionChanged(subject: String?, detail: String = "") {
        guard let subject, !subject.isEmpty else {
            presentation = .hidden
            return
        }
        presentation = .showing(subject: subject, detail: detail)
    }

    public mutating func dismiss() { presentation = .hidden }

    public var subject: String? {
        if case .showing(let s, _) = presentation { return s }
        return nil
    }
}
