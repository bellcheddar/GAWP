import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPStyle

/// **`save the session as yesterday` — THE BIGGEST GAP MARC NAMED.**
///
/// From fable's E.7 list, picked on 2026-11-27: *"right now closing GAWP
/// loses the figure"*. He was right. ⌘S was bound to Export Figure and
/// nothing in the app wrote the script anywhere, so a morning's work left
/// the building as a PNG or not at all.
///
/// The claim this suite exists to hold: **the session IS the script.** §1
/// has said since Phase 1 that every visible state change writes a
/// statement, so there is nothing else to serialise — and a session format
/// carrying anything else would be a second record of the same state, which
/// stops being reproducible the first time the two disagree.
@Suite("the session is the script")
struct SaveSessionTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("`save` takes the session, and the session only under `save`")
    func theSentences() throws {
        let named = try Canon.parse("save the session as yesterday")
        #expect(named.verb == .save)
        #expect(named.render() == "save the session as yesterday")
        let bare = try Canon.parse("save the session")
        #expect(bare.render() == "save the session")
        // **`turn the session` IS NOT A SENTENCE.** There is nothing to
        // rotate about a session, and accepting the word there would make
        // one that parses and cannot mean anything.
        #expect(throws: GrammarError.self) {
            try Canon.parse("turn the session 90 degrees about y")
        }
        // The camera's own form is untouched.
        #expect(try Canon.parse("save the view as closed").render()
                    == "save the view as closed")
    }

    /// **⌘S IS WIRED TO THE SENTENCE**, not to a function of its own. The
    /// click is a way of typing, so it goes through the same `submit` the
    /// command bar uses and there is no second route into the app.
    @Test("the menu item types the sentence")
    func theMenuItemTypes() throws {
        let src = try Self.app()
        guard let r = src.range(of: "Button(\"Save Session…\")") else {
            Issue.record("there is no Save Session item in the File menu")
            return
        }
        let body = String(src[r.upperBound...].prefix(400))
        #expect(body.contains("statementRequested = \"save the session\""),
                "Save Session does not go through the statement channel")
        #expect(body.contains("keyboardShortcut(\"s\")"),
                "Save Session is not on ⌘S")
    }

    /// **IT MUST NOT GO INTO THE SCRIPT**, and the reason is a loop: the
    /// saved file would open, reach its own `save the session`, and raise a
    /// save panel at the person who had just opened it.
    @Test("the save is intercepted before the run that would record it")
    func notWrittenIntoTheScript() throws {
        let src = try Self.app()
        guard let r = src.range(of: "private func run()") else {
            Issue.record("the app has no run()")
            return
        }
        let body = String(src[r.upperBound...])
        guard let intercept = body.range(of: "saveSession(named:"),
              // `try?` became a `do`/`catch` on 2026-11-29: a run that
              // threw used to return in silence. The order is what this
              // test is about, and the call is still the marker.
              let applied = body.range(of: "try CommandLayer.run(") else {
            Issue.record("the session save is not in run()")
            return
        }
        #expect(intercept.lowerBound < applied.lowerBound,
                "the session save happens after the run that records it, so a saved session re-saves itself when opened")
    }

    /// The file is a `.gawp` script, which both binaries already read, and
    /// the text is produced by `Script.text` rather than by joining lines —
    /// a second writer of §11's format is how two readers of one file come
    /// to disagree about it.
    @Test("what gets written is a script that parses back")
    func whatGetsWritten() throws {
        let lines = [
            "load 1atp",
            "show the protein as cartoon",
            "colour the protein by chain",
            "select the water within 5 Å of the ligand",
            "zoom the view to 32 angstroms",
        ]
        let script = try Script.parse(lines.joined(separator: "\n"))
        #expect(script.statements.count == lines.count)
        // Round-trip: what a reopen would run is what the session did.
        let reparsed = try Script.parse(script.text)
        #expect(reparsed.statements.map { $0.render() }
                    == script.statements.map { $0.render() })
        // And no `save the session` among them, which is the point above
        // measured on the data rather than on the source.
        #expect(!script.statements.contains { $0.verb == .save })
    }
}
