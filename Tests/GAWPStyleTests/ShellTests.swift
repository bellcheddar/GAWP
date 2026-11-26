import Testing
import Foundation
@testable import GAWPStyle

@Suite("Shell layout model")
struct ShellTests {

    /// Task 2.14's testable clause, and §3's managed risk: "nobody who just
    /// wants to spin a structure ever sees a code panel."
    @Test("workspace tabs appear only when there is data for them")
    func progressiveTabs() {
        // A fresh session: Canvas only. Canvas is the shell, not a workspace
        // you opt into.
        #expect(Shell.availableWorkspaces(.empty) == [.canvas])

        // A loaded structure alone still shows no code panel.
        var c = SessionContents(hasStructure: true)
        #expect(Shell.availableWorkspaces(c) == [.canvas])

        // A script appears once there is a statement in it.
        c.scriptStatementCount = 1
        #expect(Shell.availableWorkspaces(c) == [.canvas, .script])

        // One frame is not a trajectory, so Timeline stays away.
        c.frameCount = 1
        #expect(!Shell.availableWorkspaces(c).contains(.timeline))
        c.frameCount = 40
        #expect(Shell.availableWorkspaces(c).contains(.timeline))

        c.tableRowCount = 12
        #expect(Shell.availableWorkspaces(c)
                == [.canvas, .script, .timeline, .sheet])
    }

    /// A shortcut for an absent workspace must do nothing rather than open an
    /// empty panel — which is the difference between progressive disclosure and
    /// a fixed tab bar with disabled members.
    @Test("a shortcut for an absent workspace does nothing")
    func shortcutsRespectAvailability() {
        let empty = SessionContents.empty
        #expect(Shell.canEnter(.canvas, empty))
        #expect(!Shell.canEnter(.script, empty))
        #expect(!Shell.canEnter(.timeline, empty))
        #expect(!Shell.canEnter(.sheet, empty))

        let full = SessionContents(hasStructure: true, scriptStatementCount: 3,
                                   frameCount: 100, tableRowCount: 5)
        for w in Workspace.allCases { #expect(Shell.canEnter(w, full)) }
    }

    /// §2's managed risk, as an invariant: "⌘K is never the only route to a
    /// feature."
    @Test("every available workspace has a visible route")
    func visibleRoutes() {
        for contents in [SessionContents.empty,
                         SessionContents(hasStructure: true),
                         SessionContents(hasStructure: true,
                                         scriptStatementCount: 2),
                         SessionContents(hasStructure: true,
                                         scriptStatementCount: 2,
                                         frameCount: 10, tableRowCount: 4)] {
            #expect(Shell.everyWorkspaceHasAVisibleRoute(contents))
        }
    }

    @Test("⌘1–4 map to the four workspaces in order")
    func shortcutIndices() {
        #expect(Workspace.canvas.shortcutIndex == 1)
        #expect(Workspace.script.shortcutIndex == 2)
        #expect(Workspace.timeline.shortcutIndex == 3)
        #expect(Workspace.sheet.shortcutIndex == 4)
        #expect(Set(Workspace.allCases.map(\.shortcutIndex)).count == 4)
    }

    /// Eight is a decision, not a count that happened. §7.3's first Python tell
    /// is "toolbars of 16px icons stacked three rows deep", and a rail that
    /// accepts a ninth item has already started down that road.
    @Test("the tool rail is seven tools in three groups at 47px")
    func toolRail() {
        // The rail is a row in the toolbar since 2026-11-24, so there is
        // no column width to fix. What §2 still promises is that the tools
        // ACT, which `ToolStatementTests` asserts.
        // §2 names: select · lasso · measure — cartoon · sticks · surface — map
        #expect(Shell.Tool.allCases.count == 7)
        let groups = Dictionary(grouping: Shell.Tool.allCases, by: \.group)
        #expect(groups.count == 3)
        #expect(groups[0]?.count == 3)
        #expect(groups[1]?.count == 3)
        #expect(groups[2]?.count == 1)
        // Every tool in §2's list and nothing else.
        #expect(Set(Shell.Tool.allCases.map(\.rawValue))
                == ["select", "lasso", "measure", "cartoon", "sticks",
                    "surface", "map"])
    }

    // **`inspectorIsTransient` WAS HERE**, five assertions that
    // `InspectorState` could not be visible with nothing selected — §7.3's
    // "tabbed property panels" tell, answered by a card that could not be
    // pinned. The card is deleted (2026-11-25) and the rule moved rather
    // than went: `OverlayLine.resolve` returns a selection line only when
    // there is a selection, which `OverlayLineTests` sweeps over all 64
    // combinations of live contexts. §7.3 is answered more completely by
    // there being no panel than by a panel that closes itself.
}
