import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("The script can be edited")
struct ScriptEditTests {

    /// `INTERFACE.md` §3: "Every line can be **disabled, edited in place, or
    /// dragged to reorder**; the view re-renders."
    ///
    /// All four verbs existed on `ScriptWorkspace`, all tested, and the view
    /// took `let workspace: ScriptWorkspace` — a VALUE — and rendered
    /// read-only cards. **None of them could be reached from the interface.**
    /// The ninth gap today of exactly that shape.
    @Test("the view can reach every verb §3 requires")
    func verbsAreReachable() throws {
        let src = try ScriptEditTests.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("@Binding var workspace: ScriptWorkspace"),
                "the workspace is a value; no edit can propagate")
        #expect(src.contains("workspace.setEnabled("), "cannot disable a line")
        #expect(src.contains("workspace.edit("), "cannot edit a line")
        #expect(src.contains("workspace.move("), "cannot reorder")
        #expect(src.contains("workspace.delete("), "cannot delete a line")
    }

    /// §3's "the view re-renders" means the FIGURE follows, not just the card.
    /// A script you can edit that does not change the image is the write-only
    /// log §3 exists in order not to be.
    @Test("an edit rebuilds the scene from the whole script")
    func editRebuildsTheScene() throws {
        let src = try ScriptEditTests.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("func rebuildFromScript"),
                "nothing rebuilds the scene after an edit")
        #expect(src.contains("onChange: rebuildFromScript"),
                "the workspace never notifies the shell")
        // From a FRESH SceneState: disabling line 3 can change what line 7
        // means, so an incremental patch is not sound.
        #expect(src.contains("var fresh = JournalledScene()"),
                "the scene is patched incrementally rather than replayed")
    }

    /// Replay skips disabled lines and KEEPS them, per §3: "a disabled line
    /// stays in the file as a comment so the script remains a complete
    /// record."
    @Test("disabling a line removes its effect but not the line")
    func disablingKeepsTheLine() throws {
        var w = ScriptWorkspace()
        let hide = try Canon.parse("hide water")
        let colour = try Canon.parse("colour the protein in red")
        let hideID = w.append(hide)
        _ = w.append(colour)
        try w.setEnabled(hideID, false)

        #expect(w.cards.count == 2, "the disabled line was removed")
        #expect(w.cards.first { $0.id == hideID }?.enabled == false)

        // Replaying only the enabled lines is what the shell does.
        var scene = SceneState()
        for card in w.cards where card.enabled { _ = scene.apply(card.statement) }
        #expect(!scene.hidden.contains("water"),
                "a disabled line still took effect: \(scene.hidden)")
        #expect(scene.colours["the protein"] == "red",
                "the enabled line was lost: \(scene.colours)")
    }

    /// A REJECTED EDIT LEAVES THE LINE ALONE. Swallowing the error would put
    /// the card and the scene out of step — the script saying one thing and
    /// the figure showing another, the single failure this workspace exists
    /// to prevent.
    @Test("an ungrammatical edit is refused and changes nothing")
    func badEditIsRefused() throws {
        var w = ScriptWorkspace()
        let id = w.append(try Canon.parse("hide water"))
        let before = w.cards[0].line
        #expect(throws: (any Error).self) {
            try w.edit(id, to: "flurble the wibble")
        }
        #expect(w.cards[0].line == before,
                "a refused edit changed the line anyway")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
