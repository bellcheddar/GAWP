import Testing
import Foundation
@testable import GAWPStyle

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
        try Self.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// Source with COMMENTS STRIPPED.
    ///
    /// The first version of these tests scanned the raw file and failed on
    /// their own documentation: `ToolIcons.swift` contains the words "SF
    /// Symbols" in a comment explaining why SF Symbols are not used, and the
    /// banned-string check matched it. A test that cannot tell a prohibition
    /// from its explanation is testing prose, not code — and the fix is not to
    /// stop writing the explanation.
    static func code(at relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent(relative),
                              encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                guard let i = line.range(of: "//") else { return String(line) }
                return String(line[line.startIndex..<i.lowerBound])
            }
            .joined(separator: "\n")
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

@Suite("The icon set · INTERFACE.md §7.1, tell 1")
struct ToolIconTests {

    /// §7.1: "One monoline set, 17px, stroke-width 1.6 throughout. **Drawn for
    /// this app. No borrowed toolkit glyphs.**"
    ///
    /// The rail shipped with single capital letters standing in for icons, and
    /// rendering the chrome to look at it showed what that produced:
    /// **S L M C S S M** — three S's and two M's, because select/sticks/surface
    /// and measure/map collide on their first letter. An ambiguous placeholder
    /// is worse than an obviously missing one.
    ///
    /// SF Symbols would have been the quick answer and is precisely what §7.1
    /// rules out: a toolkit set carries another app's drawing conventions and
    /// stroke weights.
    @Test("every tool has its own glyph and no two are the same")
    func glyphsAreDistinct() throws {
        let src = try Self.iconSource()
        // One case per tool, so adding a tool cannot silently inherit another's
        // glyph through a `default:`.
        for tool in Shell.Tool.allCases {
            #expect(src.contains("case .\(tool.rawValue):"),
                    "no glyph drawn for \(tool.rawValue)")
        }
        #expect(!src.contains("default:"),
                "a default case would give a new tool someone else's glyph")
    }

    /// No borrowed glyphs: the whole point of §7.1's last sentence.
    @Test("no toolkit glyph set is used")
    func noBorrowedGlyphs() throws {
        let src = try Self.iconSource()
        for borrowed in ["Image(systemName:", "systemSymbolName",
                         "NSImage(named:", "SF Symbols"] {
            #expect(!src.contains(borrowed),
                    "the rail borrows \(borrowed) — §7.1 forbids it")
        }
        // Drawn as paths, stroked once.
        #expect(src.contains("Path"))
        #expect(src.contains("StrokeStyle"))
    }

    /// One stroke weight and one size, both read from `IconMetrics` so the
    /// glyphs cannot drift away from the grid they are sized against.
    @Test("size and stroke come from the metrics, not from literals")
    func metricsAreTheSource() throws {
        let src = try Self.iconSource()
        #expect(src.contains("IconMetrics.size"))
        #expect(src.contains("IconMetrics.strokeWidth"))
        // A second lineWidth would be a second stroke weight.
        let strokes = src.components(separatedBy: "lineWidth:").count - 1
        #expect(strokes == 1, "\(strokes) stroke widths; §7.1 allows one")
    }

    static func iconSource() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/ToolIcons.swift")
    }
}

@Suite("BUILD.md R2 — no silent stubs in the app")
struct NoSilentStubsTests {

    /// R2: "**No silent stubs.** Anything unimplemented `throws`/`fatalError`s
    /// with a clear message. **Never return a plausible wrong answer.** A
    /// missing feature must be loud."
    ///
    /// THE VIOLATION THIS CAUGHT WAS MINE. `CanvasWorkspace` built a synthetic
    /// 2,000-atom cloud so the viewport had something to draw. A blob that
    /// looks like a protein when nothing is loaded is the most plausible wrong
    /// answer available to a protein viewer — a user would reasonably believe
    /// their file had opened. An empty viewport is loud by absence.
    @Test("the viewport draws nothing until a structure is loaded")
    func noSyntheticGeometry() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let why = "the app fabricates geometry — R2 forbids a plausible "
                + "wrong answer, and a fake protein is the most plausible one"
        #expect(!src.contains("syntheticAssembly"), "\(why)")
        #expect(!src.contains("syntheticShell"))
        // Geometry is allocated empty; atoms arrive through the command layer.
        #expect(src.contains("atomCount: 0"))
    }

    /// The v1.1 workspaces must say what they are rather than appear broken or
    /// empty — loud, per R2, and reachable only when their data exists, per §3.
    @Test("a v1.1 workspace names itself")
    func futureWorkspacesAreLabelled() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("v1.1"),
                "the deferred workspaces do not say they are deferred")
    }
}
