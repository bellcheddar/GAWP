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
        "hide the water",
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
        #expect(Self.script.contains("hide the water"),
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
    /// canvas and the `TextField`. The context bar had two, so every chrome
    /// render and every App Store screenshot carried two broken-looking
    /// blocks in the top right — in the images used to SELL the app.
    ///
    /// The snapshot draws the labels as text instead, which is the same
    /// trick `--storeshot`'s own header describes for the command line.
    ///
    /// **THIS TEST CHANGED SURFACE ON 2026-11-26 AND FOUND TWO THINGS.**
    /// It read the context bar; the bar was deleted; rather than being
    /// deleted with its subject the claim was asked of the surface that
    /// carries menus now, which is the one line. `OverlayLineView` had FOUR
    /// AppKit menus — `Sites (n)`, `Contour`, `Show as` and `Colour` — and
    /// no snapshot branch at all.
    ///
    /// **AND NO RENDER COULD HAVE SHOWN THAT, which is the second thing.**
    /// A snapshot pass never ran the load path, so `derivedSites` was empty
    /// and `scene.scene.selected` was nil in every chrome render: the line
    /// could only ever reach its STRUCTURE level, with no controls at all.
    /// So the surface that replaced five others appeared in no screenshot
    /// with any of its controls, and this rule had nothing to be true or
    /// false about. Both were fixed together — `shownSites` and
    /// `shownScene` in `GAWPApp.swift` — and only then could the defect be
    /// photographed: two yellow "no entry" blocks where `Show as` and
    /// `Colour` belong, 0.0014 of the image, against 0.00000 with the text
    /// branch. `ci.sh`'s store-shot gate now renders WITH a selection and
    /// refuses anything above 0.0002, having previously allowed 0.005.
    @Test("the line's menus are drawn as text in a snapshot")
    func menusAreTextInSnapshots() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/OverlayLineView.swift")
        let view = try String(contentsOf: url, encoding: .utf8)
        // ONE HELPER, NOT FOUR BRANCHES. Every menu goes through it, so the
        // fifth menu added to the line cannot be the one that forgets.
        #expect(view.contains("GAWPApp.isRenderingSnapshot"),
                "the line's menus render the same way in a snapshot, so a store screenshot shows a placeholder where a menu should be")
        #expect(view.contains("Menu(label, content: content)"),
                "the line no longer has real menus when it is not being rendered to an image")
        // AND NO MENU BYPASSES IT. `Menu(` appears exactly once, inside the
        // helper; anywhere else is a menu that draws as a yellow block.
        let direct = view.components(separatedBy: "Menu(").count - 1
        #expect(direct == 1,
                "`Menu(` appears \(direct) times: a menu outside the snapshot-aware helper rasterises as a placeholder")
    }

    /// **AND THE LINE IS IN THE PICTURE AT ALL**, which is the rule the one
    /// above could not have without this.
    ///
    /// A snapshot pass runs no `onAppear` and no load path, so every piece of
    /// state the load fills is empty in it. `shownStructure` and
    /// `shownRibbon` already had fallbacks for exactly that; the line's two
    /// inputs did not, so a chrome render showed the capsule with nothing
    /// above it and a store screenshot could not show a selection, a verb or
    /// a site. Asserted by source because the render that proves it lives in
    /// `ci.sh`, where it now runs with a selection in the script.
    @Test("a chrome render can show the line with its controls")
    func lineReachesSnapshots() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let app = try String(contentsOf: url, encoding: .utf8)
        #expect(app.contains("private var shownSites: [DerivedAnnotation]"),
                "the sites have no snapshot fallback, so no render can show the line's Sites menu")
        #expect(app.contains("siteCount: shownSites.count"),
                "the line counts the live sites, which are empty in every chrome render")
        #expect(app.contains("selection: shownScene.selected.map"),
                "the line reads the live scene, so no screenshot can show a selection or the verbs beside it")
    }

    @Test("the flag renders a figure before the chrome")
    func rendersFigureFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        // **THE LAST `renderChrome`, NOT THE FIRST — 2026-12-29.**
        //
        // `--splash` renders the chrome with no figure at all, and must:
        // the opening window is the one view with nothing loaded, and the
        // four doors are gated on there being no figure. Its call sits
        // ABOVE the figure block, so a test reading the first match
        // started comparing the figure against the exception and reported
        // the ordering as broken while it was intact.
        //
        // The exception is asserted rather than stepped around, so
        // deleting the `--splash` guard fails here too.
        guard let splash = src.range(of: "if args.contains(\"--splash\")"),
              let figure = src.range(
                  of: "snapshotFigure = try GAWPApp.storeFigure"),
              let chrome = src.range(of: "GAWPApp.renderChrome(to: path",
                                     options: .backwards) else {
            Issue.record("the --storeshot path no longer renders a figure then the chrome")
            return
        }
        #expect(splash.lowerBound < figure.lowerBound,
                "the --splash early return is no longer above the figure block, so it would composite a figure and the four doors, which are gated on there being none, would never draw")
        #expect(figure.lowerBound < chrome.lowerBound,
                "the chrome is rendered before the figure, so the canvas would still be a placeholder")
    }
}
