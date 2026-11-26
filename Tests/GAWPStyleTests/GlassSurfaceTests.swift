// GlassSurfaceTests.swift — glass is the material, not a colour named glass.
import Testing
import Foundation

@Suite("the chrome uses the system's glass")
struct GlassSurfaceTests {

    static func code(_ rel: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(rel)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **`theme.glass` WAS A FLAT COLOUR CALLED GLASS.**
    ///
    /// Six surfaces painted it as a background — the inspector, the cards,
    /// the echo, the completions. The name said glass and the pixels said a
    /// solid fill, while `INTERFACE.md` §7.1 asked for "translucent
    /// inspectors that sample what sits behind them", which a solid fill
    /// cannot do by definition. It was the honest approximation available at
    /// the macOS 14 target, and the target moved on 2026-11-24 for this.
    ///
    /// If a seventh surface is added, it goes through `glassSurface` too.
    @Test("no surface paints the glass colour directly")
    func noFlatGlass() throws {
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(!app.contains(".background(swiftUIColour(theme.glass)"),
                "a surface paints theme.glass as a flat fill again; use glassSurface")
        #expect(app.contains(".glassSurface(theme"),
                "nothing uses glassSurface, so the chrome is not glass")
    }

    /// The fallback is the whole reason the modifier exists rather than a
    /// bare `.glassEffect` at six call sites.
    @Test("the snapshot falls back to something ImageRenderer can draw")
    func snapshotFallsBack() throws {
        let m = try Self.code("Sources/GAWPApp/GlassSurface.swift")
        #expect(m.contains("GAWPApp.isRenderingSnapshot"),
                "glassSurface no longer checks whether a snapshot is being drawn")
        #expect(m.contains(".glassEffect("),
                "glassSurface stopped using glass, so it is a colour again")
        // Both branches must exist: one that draws glass, one that does not.
        #expect(m.contains("swiftUIColour(theme.glass)"),
                "the fallback is gone, so a store screenshot shows placeholders")
    }

    /// **`glassEffect` LOSES EVERYTHING INSIDE IT WHEN `ImageRenderer`
    /// RASTERISES A STORE SHOT.** Not just the material — the content.
    ///
    /// The margin carried `.glassEffect(snapshot ? .clear : .regular, …)`,
    /// which seemed careful and was not: under `--storeshot` the column
    /// drew its background and not one line of text. A hardcoded
    /// three-line script vanished the same way, so it was never the data,
    /// and `Text` rendered elsewhere in the same image, so it was not
    /// `Text`. `.clear` is not enough; the modifier must not be applied at
    /// all.
    ///
    /// This is the severe kind of regression: nothing fails, no test goes
    /// red, and the App Store screenshots quietly lose the feature the
    /// build exists to show.
    @Test("the margin applies no glass at all while a snapshot is drawn")
    func marginDropsGlassEntirely() throws {
        let view = try Self.code("Sources/GAWPApp/MarginView.swift")
        #expect(!view.contains("snapshot ? .clear"),
                "the margin is back to `.clear` glass in snapshots, which loses its own text")
        // **THE MARGIN TAKES NO GLASS AT ALL SINCE 2026-11-24.** It
        // passed `glass: !snapshot`; Marc ruled for a stable background
        // on Fable's argument that "Liquid Glass is the control layer;
        // text content needs a stable background", so it passes `false`.
        //
        // The claim this guard protects is unchanged and is now stronger:
        // whatever happens, the column must not apply `glassEffect` while
        // a snapshot is being rasterised, because that erased ALL of its
        // content and not merely its background. `false` satisfies that
        // for every path; `!snapshot` satisfied it only for one.
        #expect(view.contains("glass: false"),
                "the margin no longer chooses between glass and a flat fill by whether it is being rasterised")
    }

    /// A store screenshot whose words contradict its picture is worse than
    /// one with no words. `storeFigure` renders `storeShotScript`, so that
    /// is what the margin beside it must show — not whatever `--script` the
    /// invocation happened to carry.
    @Test("a store shot's margin shows the script that made its figure")
    func storeMarginMatchesFigure() throws {
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("GAWPApp.snapshotScript = Self.storeShotScript"),
                "the store shot's margin shows some other script than the one its figure was built from")
    }

    /// And the flag is actually SET, or every surface falls back always and
    /// nobody ever sees glass.
    @Test("the snapshot flag is set by the snapshot paths")
    func flagIsSet() throws {
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("GAWPApp.isRenderingSnapshot = true"),
                "nothing sets isRenderingSnapshot, so snapshots draw real glass as placeholders")
        // Default false: a user must never get the fallback.
        #expect(app.contains("static var isRenderingSnapshot = false"),
                "isRenderingSnapshot no longer defaults to false, so the app may ship the fallback")
    }
}

@Suite("the viewport carries no commentary")
struct OverlayBudgetTests {

    static func app() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **FABLE'S OVERLAY BUDGET.** At most three persistent things sit on
    /// the viewport, none in the top half: the legend bottom-left, the
    /// command capsule bottom-centre, an optional scale bar bottom-right.
    ///
    /// Up to three "Renderer" and "Applied" cards used to stack in the top
    /// LEFT — a debug log in the most valuable part of the window, named
    /// after a subsystem and written in implementation vocabulary. They are
    /// duplication now as well as clutter: the margin carries every
    /// statement, and the renderer's consequences sit under the line that
    /// caused them.
    @Test("renderer notices and receipts are not drawn over the figure")
    func noCommentaryOnTheViewport() throws {
        let app = try Self.app()
        // **NOTHING FILTERS THEM NOW, BECAUSE NOTHING DRAWS THEM.** The
        // filter lived in `StatusOverlay`, which is gone — Marc,
        // 2026-11-25. Asserting the filter's text would be asserting the
        // existence of the thing it protected against, so the claim is made
        // the stronger way: no card stack is drawn over the viewport at all.
        #expect(!app.contains("struct StatusOverlay: View"),
                "the card stack is back on the viewport")
        #expect(!app.contains("ResultCard(card: card, theme: theme)"),
                "cards are being drawn over the figure again")
        // A notice goes to the margin instead, attached to its cause.
        #expect(app.contains("onRendererNotice: recordNotices"),
                "renderer notices no longer reach the margin")
        #expect(app.contains("rendererNotices[at] = all"),
                "notices are not recorded against the line that caused them")
    }

    /// The same consequence arrived twice — the scene applies more than once
    /// per statement, and composing peers drains the notices again — so the
    /// margin printed each one twice.
    @Test("a repeated notice is recorded once")
    func noticesAreDeduplicated() throws {
        let app = try Self.app()
        guard let r = app.range(of: "private func recordNotices") else {
            Issue.record("the notice recorder is gone")
            return
        }
        let body = String(app[r.lowerBound...].prefix(900))
        #expect(body.contains("where !all.contains(line)"),
                "a notice can be recorded twice, so the margin prints it twice")
    }
}
