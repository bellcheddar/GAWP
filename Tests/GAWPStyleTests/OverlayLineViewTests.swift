// OverlayLineViewTests.swift — the verbs, once they left the popover.
import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **THESE CLAIMS OUTLIVED THE VIEW THEY WERE WRITTEN FOR.**
///
/// They were `SelectionPopoverTests`. The popover is gone — Marc's ruling of
/// 2026-11-25, on Fable's recommendation, which reverses Fable's own of five
/// days earlier — and its verbs moved onto the one line above the command
/// bar. Everything the popover had to be true about, the line has to be true
/// about too: every item writes a sentence, nothing reaches the scene, the
/// styles come from one catalogue, and every statement it can write parses.
///
/// Renamed rather than deleted, because deleting a test with the view it
/// covered is how a property quietly stops being guaranteed.
@Suite("the line's verbs write sentences and nothing else")
struct OverlayLineViewTests {

    static func view() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/OverlayLineView.swift")
    }
    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// §1 allows exactly one route to the scene. Every control on the line
    /// puts a line on `onStatement`, the same channel the menu bar, the
    /// context menu and the command bar use.
    @Test("every item submits a statement and nothing touches the scene")
    func writesSentences() throws {
        let src = try Self.view()
        for verb in ["show ", "colour ", "hide ", "look at "] {
            #expect(src.contains("onStatement(\"\(verb)"),
                    "no item writes `\(verb)…`")
        }
        #expect(!src.contains("scene."),
                "the line reaches into the scene")
        #expect(!src.contains("SceneRenderer"),
                "the line reaches into the renderer")
    }

    /// One catalogue, as the context menu and the deleted popover both used.
    /// A second hand-typed copy is how this project has advertised things it
    /// could not do, more than once.
    @Test("the styles and ramps come from the catalogue")
    func fromTheCatalogue() throws {
        let src = try Self.view()
        #expect(src.contains("MenuCatalogue.styles"),
                "the styles are a second copy")
        #expect(src.contains("MenuCatalogue.ramps"),
                "the ramps are a second copy")
        #expect(!src.contains("\"cartoon\""),
                "a style name is typed out in the view")
    }

    /// Every sentence the line can write must parse, or a click produces a
    /// refusal rather than a figure.
    @Test("every statement the line can write parses")
    func everyStatementParses() throws {
        let subject = "the protein"
        var lines: [String] = ["hide \(subject)", "look at \(subject)"]
        for style in MenuCatalogue.styles {
            lines.append("show \(subject) as \(style)")
        }
        for ramp in MenuCatalogue.ramps {
            lines.append("colour \(subject) \(ramp)")
        }
        for c in ContextBar.offeredContours {
            lines.append(String(format: "show the map at %.1f sigma", c))
        }
        for line in lines {
            #expect((try? Canon.parse(line)) != nil, "`\(line)` does not parse")
        }
    }

    /// **THE LINE IS PART OF THE CAPSULE, NOT A FIFTEENTH PANEL.**
    ///
    /// The complaint that started this was that there were too many
    /// surfaces. A readout that floated on its own glass would have been
    /// the answer to a different question.
    @Test("the line shares the command capsule's glass")
    func oneShape() throws {
        let app = try Self.app()
        // **STATED AS A RELATION, NOT AS A WINDOW.** Two earlier versions
        // of this measured the formatting: one read a fixed 1400 characters
        // after the line's construction, which the tray then pushed the
        // capsule's surface past, and one tried to bound the enclosing
        // block by its next doc comment, which ran 34,000 characters.
        //
        // The claim is a relation between three things, so it is asserted
        // as one: the echo, the line and the input appear in that order,
        // and NO glass surface appears between them. One rim around the
        // cluster is the point, and Fable's rule is that glass is never
        // stacked on glass.
        guard let echo = app.range(of: "EchoView(echo: pending"),
              let line = app.range(of: "OverlayLineView("),
              let bar = app.range(of: "CommandBar(utterance:") else {
            Issue.record("the capsule's three parts are not all there")
            return
        }
        #expect(echo.lowerBound < line.lowerBound,
                "the tray is below the line; §6 says it expands upward")
        #expect(line.lowerBound < bar.lowerBound,
                "the line is below the input it belongs to")
        let between = String(app[echo.lowerBound..<bar.lowerBound])
        let glasses = between.components(separatedBy: ".glassSurface(").count - 1
        #expect(glasses == 0,
                "\(glasses) glass surface(s) sit between the tray and the input; one rim around the cluster was the point")
    }

    /// Focus mode clears everything but the molecule, and the line is
    /// chrome. §2 is explicit that it is.
    @Test("focus mode hides the line")
    func focusHidesIt() throws {
        let app = try Self.app()
        #expect(app.contains("if let line = overlayLine, !focusMode {"),
                "the line survives focus mode")
    }
}
