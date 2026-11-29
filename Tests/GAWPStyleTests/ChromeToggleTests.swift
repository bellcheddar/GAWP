// ChromeToggleTests.swift — Fable steps 5 and 6.
import Testing
import Foundation
import GAWPStyle

@Suite("the chrome toggles, and the overlay budget")
struct ChromeToggleTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// **CHROME, SO NO SENTENCE.** Fable's rule 3 is the test: would the
    /// exported figure, or the session on reload, differ? Hiding the script
    /// does not change the figure, so none of these may write a script
    /// line. One that did would put "hide script" in a published figure's
    /// provenance, which is a claim about the science that is not one.
    @Test("hiding chrome writes no statement")
    func chromeWritesNothing() throws {
        let src = try Self.app()
        // **THE HANDLERS, NOT THE DECLARATIONS.** A fixed window after
        // `@Published var toggleScript` ran straight into the NEXT
        // property of the same type, which is `statementRequested` — so
        // the test read a neighbour's name and reported on it. What the
        // claim is about is what the shell DOES when a toggle arrives.
        for name in ["toggleScript", "toggleSequence", "toggleFocus"] {
            guard let r = src.range(of: ".onChange(of: requests.\(name))")
            else {
                Issue.record("\(name) is declared and nothing listens")
                continue
            }
            let after = src[r.upperBound...]
            let end = after.range(of: "\n        .onChange")?.lowerBound
                ?? after.endIndex
            let handler = String(after[..<end])
            #expect(!handler.contains("submit("),
                    "\(name) submits a sentence: \(handler.prefix(120))")
            #expect(!handler.contains("statementRequested"),
                    "\(name) asks for a sentence to be run")
            #expect(!handler.contains("scene.apply"),
                    "\(name) changes the scene")
        }
    }

    /// All three reach the menu bar with Fable's shortcuts. A toggle with
    /// no menu item is reachable only by a shortcut nobody can discover,
    /// which is the risk §2's sentence manages.
    @Test("each toggle has a menu item and its shortcut")
    func menuItems() throws {
        let src = try Self.app()
        for (title, key, mods) in [
            ("Show or Hide Script", "\"i\"", "[.command, .option]"),
            ("Show or Hide Sequence", "\"b\"", "[.command, .option]"),
            ("Focus Mode", "\"f\"", "[.command, .shift]"),
        ] {
            #expect(src.contains("Button(\"\(title)\")"),
                    "\(title) has no menu item")
            #expect(src.contains(".keyboardShortcut(\(key), modifiers: \(mods))"),
                    "\(title) has no shortcut, or not Fable's")
        }
    }

    /// **LEAVING FOCUS MODE RESTORES WHAT THE READER HAD.**
    ///
    /// Someone who had hidden the script before pressing ⇧⌘F should not
    /// find it back afterwards. Focus mode overrides the two toggles; it
    /// does not overwrite them.
    @Test("focus mode restores rather than resets")
    func focusRestores() throws {
        let src = try Self.app()
        #expect(src.contains("focusRestoreScript = showScript"),
                "focus mode does not remember what was showing")
        guard let r = src.range(of: "private func leaveFocusMode()") else {
            Issue.record("there is no way out of focus mode")
            return
        }
        let body = String(src[r.lowerBound...].prefix(250))
        #expect(body.contains("showScript = focusRestoreScript"),
                "leaving focus mode does not restore the script")
        #expect(body.contains("showSequence = focusRestoreSequence"),
                "leaving focus mode does not restore the sequence panel")
    }

    /// Every surface reads the DERIVED values, so focus mode cannot be
    /// half-applied by a view that forgot about it.
    @Test("the chrome reads the derived visibility, not the raw toggles")
    func derivedEverywhere() throws {
        let src = try Self.app()
        #expect(src.contains("workspace == .canvas, scriptVisible"),
                "the script column does not obey focus mode")
        // **MATCHED ON COLLAPSED WHITESPACE.** The condition was re-wrapped
        // when the colouring toggle went into the panel, and this failed —
        // on the wrap, not on the claim. A fixed-indentation needle
        // measures the formatting, which is a trap this suite has fallen
        // into more than once.
        let flat = src.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        #expect(flat.contains("workspace == .canvas, sequenceVisible"),
                "the sequence panel does not obey focus mode")
        // **THE CONTEXT BAR IS GONE**, Marc 2026-11-25, and `focusMode`
        // now hides the one line that replaced it. The claim is the same —
        // the chrome obeys focus mode — against the surface that exists.
        #expect(src.contains("if let line = overlayLine, !focusMode {"),
                "the one line does not obey focus mode")
        #expect(!src.contains("ContextBarView("),
                "the context bar is back")
        #expect(!src.contains("struct ContextBarView"),
                "`ContextBarView` is declared again: these two tests asserted only that nobody CONSTRUCTED it, which a dead 103-line view satisfied for four builds")
        // **AND THE TOOLBAR NEED NOT OBEY FOCUS MODE, BECAUSE THERE IS NO
        // TOOLBAR.** Marc had the row of workspace tabs and tool icons out
        // of the window on 2026-11-26, to make the app language-driven; the
        // viewport starts at the top of the window now, which is what focus
        // mode was hiding the row to achieve. What it carried is in the
        // Workspace and Tool menus — see `theRowIsGone`.
        #expect(!src.contains("ToolRail(theme: theme, active:"),
                "the tool rail is back in the window")
    }

    /// Fable's capsule was bottom-centre, 480 to 720 pt. **Marc replaced the
    /// maximum on 2026-11-29:** *"make the command and find bottom glass
    /// panel the same width as the sequence panel"*. Two glass surfaces
    /// directly above one another at two different widths is the
    /// "inconsistent border shapes and sizes" fable's own review counted, in
    /// the one place a reader cannot miss it.
    ///
    /// The numbers stay in the model rather than the view, which is what
    /// this test is really for: geometry only the view can see is geometry
    /// nothing checks, and a second copy of 720 is exactly what the command
    /// bar carried before any of this.
    @Test("the capsule's width is the model's, and only the model's")
    func capsuleWidth() throws {
        #expect(Shell.capsuleMinWidth == 480)
        #expect(Shell.capsuleMaxWidth == 720)
        let src = try Self.app()
        #expect(!src.contains(".frame(maxWidth: 720)"),
                "a hardcoded copy of the capsule width is back")
        #expect(!src.contains(".frame(minWidth: CGFloat(Shell.capsuleMinWidth)"),
                "the capsule demands a minimum again, which overhangs a window narrower than it")
    }
}
