import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **The app had no way to produce an App Store screenshot, and the live
/// listing has none.**
///
/// A macOS app cannot pass review without one. `--screenshot` renders the
/// chrome with `ImageRenderer`, which cannot draw an `NSViewRepresentable`:
/// the Metal viewport and the command bar's text field come out as macOS's
/// yellow field with a red prohibition sign. Measured on a real render, 66%
/// of the frame was rgb(255,204,0) and 16% rgb(255,56,60) -- 83% of the image
/// was "could not render". `shot-check.sh` passed it every time, because it
/// measured the file's DIMENSIONS and never looked at the picture.
///
/// `--storeshot` renders a real figure offscreen with the same
/// `ImpostorRenderer` at the same sampling the export path uses, shows it
/// where the canvas would be, and draws the command line as text. Both halves
/// are the app's own output, so the result is a photograph of the app rather
/// than a drawing of one.
///
/// THE SCRIPT IS THE PART THAT CAN ROT. If a line stops parsing, the figure
/// silently becomes a different picture -- so the render refuses, and this
/// asserts the same thing where it is cheap to notice.
@Suite("the store screenshot's script")
struct StoreShotTests {

    /// Mirrors `GAWPApp.storeShotScript`. The app's own copy is asserted by
    /// source below, since `GAWPApp` is an executable target no test bundle
    /// can import.
    static let script = [
        "show the protein as cartoon",
        "colour the protein by rainbow",
        "hide water",
    ]

    @Test("every line of it parses")
    func parses() throws {
        for line in Self.script {
            #expect(throws: Never.self, "the store screenshot's script no longer parses: \(line)") {
                try Canon.parse(line)
            }
        }
    }

    /// **The waters are hidden BY TYPING, not by a default.**
    ///
    /// The load defaults leave ordered waters on, as spheres at full van der
    /// Waals radius, and that is deliberate: `GRAMMAR.md` §11's log says "a
    /// house style cannot quietly hide waters in every figure of a paper",
    /// and Marc's correction in `ANNOTATION.md` is that waters "are
    /// structural, so should not be stippled". Hiding them by default would
    /// be the silent substitution this project forbids, so the screenshot
    /// shows a user doing it in the open.
    @Test("it hides water explicitly rather than relying on a default")
    func hidesWaterByTyping() {
        #expect(Self.script.contains("hide water"),
                "the screenshot no longer shows water being hidden by a typed line")
    }

    /// The app's copy must match this one, or the test guards nothing.
    @Test("the app's script is the same script")
    func appMatches() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        for line in Self.script {
            #expect(src.contains("\"\(line)\""),
                    "GAWPApp's storeShotScript no longer contains: \(line)")
        }
    }

    /// The flag has to exist and has to render a figure first, or it is just
    /// `--screenshot` under a second name and the placeholder comes back.
    /// **NOTHING APPKIT-BACKED MAY BE LEFT FOR `ImageRenderer` TO FAIL ON.**
    ///
    /// A `Menu` is an AppKit popup button, and `ImageRenderer` rasterises it
    /// as the yellow "no entry" placeholder it already leaves for the Metal
    /// canvas and the `TextField`. The context bar has two, so every chrome
    /// render and every App Store screenshot carried two broken-looking
    /// blocks in the top right — in the images used to SELL the app.
    ///
    /// The snapshot draws the labels as text instead, which is the same
    /// trick `--storeshot`'s own header describes for the command line.
    @Test("the context bar's menus are drawn as text in a snapshot")
    func menusAreTextInSnapshots() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let app = try String(contentsOf: url, encoding: .utf8)
        guard let r = app.range(of: "ForEach(model.menus") else {
            Issue.record("the context bar no longer builds menus")
            return
        }
        let block = String(app[r.lowerBound...].prefix(1800))
        #expect(block.contains("GAWPApp.isRenderingSnapshot"),
                "the menus are rendered the same way in a snapshot, so a store screenshot shows two placeholders")
        #expect(block.contains("Menu(menu.label)"),
                "the live context bar no longer has real menus")
    }

    @Test("the flag renders a figure before the chrome")
    func rendersFigureFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        guard let figure = src.range(of: "snapshotFigure = try GAWPApp.storeFigure"),
              let chrome = src.range(of: "GAWPApp.renderChrome(to: path") else {
            Issue.record("the --storeshot path no longer renders a figure then the chrome")
            return
        }
        #expect(figure.lowerBound < chrome.lowerBound,
                "the chrome is rendered before the figure, so the canvas would still be a placeholder")
    }
}
