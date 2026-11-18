import Testing
import Foundation

@Suite("The app's own surface · INTERFACE.md §7.3 tells 2 and 4")
struct AppSurfaceTests {

    /// §7.3 says "re-run this list against the real app". The app now exists
    /// and registers a window, but `screencapture` cannot produce an image in
    /// this session ("could not create image from display" — the
    /// screen-recording permission, or no attached display), so tells 2 and 4
    /// cannot be confirmed by looking.
    ///
    /// They are both about CONSTRUCTION rather than taste, though, so they can
    /// be checked in the source. That is weaker than looking and much stronger
    /// than an assurance: a gradient or a modal cannot creep back in without
    /// failing here, which is exactly what §7.3 warns about — "they creep back
    /// one control at a time".
    static func appSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
    }

    /// TELL 2 — "grey gradient panel headers with 1px bevels" → "translucent
    /// materials sampling the backdrop".
    @Test("no gradients and no bevels anywhere in the app")
    func noGradientsOrBevels() throws {
        let src = try Self.appSource()
        for banned in ["LinearGradient", "RadialGradient", "AngularGradient",
                       "EllipticalGradient", ".gradient", "shadow(",
                       "bevel", "innerShadow"] {
            #expect(!src.contains(banned),
                    "the app uses \(banned) — tell 2 has crept back")
        }
        // The chrome is a flat fill from the theme, which is the replacement
        // §7.1 names: "translucent materials sampling the backdrop".
        #expect(src.contains("theme.chromeGround"))
        #expect(src.contains("theme.glass"))
    }

    /// TELL 4 — "a modal dialog for every parameter" → "inline editing".
    ///
    /// The command bar is the only input surface in the app, which is §6's
    /// design: you say what you want and the echo shows what it compiled to.
    @Test("the app has no modal dialogs at all")
    func noModals() throws {
        let src = try Self.appSource()
        for banned in [".sheet(", ".alert(", ".confirmationDialog(",
                       ".popover(", "NSAlert", "NSOpenPanel", "NSSavePanel",
                       "runModal"] {
            #expect(!src.contains(banned),
                    "the app presents \(banned) — tell 4 has crept back")
        }
        // The one input is a text field, edited in place.
        #expect(src.contains("TextField"))
    }

    /// The app must hold no behaviour of its own — the rule the models earned
    /// with "checking it in a view means not checking it". A view that started
    /// deciding things would be a second place for the rules to live, and the
    /// tests reach the model, not the view.
    @Test("the app decides nothing the models already decide")
    func appHoldsNoBehaviour() throws {
        let src = try Self.appSource()
        // Every layout constant comes from the model.
        #expect(src.contains("IconMetrics.gridUnit"))
        #expect(src.contains("IconMetrics.size"))
        #expect(src.contains("TypeScale.size"))
        #expect(src.contains("Shell.availableWorkspaces"))
        #expect(src.contains("Shell.toolRailWidth"))
        #expect(src.contains("Theme.of"))
        // And the one mutation path goes through the command layer, with the
        // invariant asserted at the call site.
        #expect(src.contains("CommandLayer.compile"))
        #expect(src.contains("CommandLayer.run"))
        #expect(src.contains("invariantHolds"))
        // No hard-coded sizes where the grid should decide. A bare numeric
        // frame would be the 8pt grid quietly acquiring an exception.
        #expect(!src.contains("padding(12)"))
        #expect(!src.contains("padding(10)"))
        #expect(!src.contains("font(.system(size: 11"))
    }
}
