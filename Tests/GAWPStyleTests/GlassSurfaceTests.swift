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
