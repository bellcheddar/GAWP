// SelectionPopoverTests.swift — Fable step 3's replacement for the dropdowns.
import Testing
import Foundation
import GAWPGrammar
import GAWPStyle

@Suite("the selection popover")
struct SelectionPopoverTests {

    static func source() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/SelectionPopover.swift")
    }

    /// **IT WRITES SENTENCES AND NOTHING ELSE.** §1 allows no other route
    /// to the scene. A control that reached in directly would change the
    /// figure without the script recording it, which is the one invariant
    /// this whole application is built around.
    @Test("every item submits a statement and nothing touches the scene")
    func onlyStatements() throws {
        let src = try Self.source()
        for verb in ["show \\(subject) as", "colour \\(subject)",
                     "hide \\(subject)", "look at \\(subject)"] {
            #expect(src.contains("onStatement(\"\(verb)"),
                    "the popover no longer offers `\(verb)`")
        }
        #expect(!src.contains("scene."),
                "the popover reaches into the scene directly")
        #expect(!src.contains("SceneRenderer"),
                "the popover reaches the renderer directly")
    }

    /// **ONE LIST, NOT TWO.** The context menu typed its own six styles and
    /// this was about to type a second. Two copies drift, and a hand-typed
    /// list that outlived its feature is how this project has advertised
    /// things it could not do, more than once.
    @Test("the styles and ramps come from the catalogue")
    func oneList() throws {
        let src = try Self.source()
        #expect(src.contains("MenuCatalogue.styles"),
                "the popover types its own style list")
        #expect(src.contains("MenuCatalogue.ramps"),
                "the popover types its own ramp list")
        #expect(!src.contains("\"cartoon\""),
                "a second hand-typed copy of the styles is back")
        // And the catalogue's list is the one the context menu reads too.
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("ForEach(MenuCatalogue.styles"),
                "the context menu no longer shares the catalogue's list")
    }

    /// Every sentence it can produce must parse, or an item is a dead
    /// control the user can see and click to no effect.
    @Test("every statement the popover can write parses")
    func statementsParse() throws {
        let subject = "residues 10 to 20 of chain A"
        var lines = ["hide \(subject)", "look at \(subject)"]
        lines += MenuCatalogue.styles.map { "show \(subject) as \($0)" }
        lines += MenuCatalogue.ramps.map { "colour \(subject) \($0)" }
        for line in lines {
            #expect((try? Canon.parse(line)) != nil,
                    "the popover would write \"\(line)\", which does not parse")
        }
    }

    /// **ABSENT FROM AN EXPORTED FIGURE.** It is chrome, and a figure must
    /// not carry the controls that made it. A `Menu` is an AppKit popup
    /// besides, and rasterises as SwiftUI's yellow unsupported-view bar —
    /// which is exactly what a forced render of it shows.
    @Test("the popover is hidden while a snapshot is rasterised")
    func hiddenInSnapshots() throws {
        let src = try Self.source()
        #expect(src.contains("GAWPApp.isRenderingSnapshot"),
                "the popover would appear in an exported figure")
    }

    /// And the shell only builds it when there is somewhere to put it: an
    /// anchor needs the live camera, and one parked at a default position
    /// would point at nothing.
    @Test("the shell builds it only with a real anchor and no focus mode")
    func builtOnlyWhenAnchored() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("if let anchor = selectionAnchor,"),
                "the popover is built without an anchor")
        #expect(app.contains("!focusMode {\n                        GeometryReader")
                || app.contains("!focusMode"),
                "the popover survives focus mode")
    }
}
