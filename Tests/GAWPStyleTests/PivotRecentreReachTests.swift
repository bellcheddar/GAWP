import Testing
import Foundation

/// **WHETHER THE DOUBLE-TAP REACHES ANYTHING.**
///
/// `PivotRecentreTests` holds the sentence and `PivotRecentreCameraTests`
/// holds the camera; neither says the gesture is connected to either. The
/// commonest defect in this repository is a correct value reachable from one
/// path and dead everywhere else, and the screen has been locked since
/// 2026-12-16, so there is no running window to double-tap. These are source
/// assertions, and they are the only check this wiring gets.
@Suite("whether a double-tap reaches the camera")
struct PivotRecentreReachTests {

    /// The file with its comment lines removed.
    ///
    /// **BECAUSE THE FIRST VERSION OF `selectSurvives` MATCHED ITS OWN
    /// EXPLANATION.** It asserted the source contains no `clickCount == 1`,
    /// and `mouseUp`'s comment says *"AppKit sends `mouseUp` with
    /// `clickCount == 1` and then again with `clickCount == 2`"* — so the
    /// test failed on the sentence that documents why it passes. A guard
    /// that reads comments measures the prose, not the code, which is a
    /// defect this repository has shipped four times.
    static func code(_ name: String) throws -> String {
        try read(name).split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces)
                .hasPrefix("//") }
            .joined(separator: "\n")
    }

    static func read(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // GAWPStyleTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // GAWP
        return try String(contentsOf: root.appending(path: name),
                          encoding: .utf8)
    }

    /// **THE VIEW HAS TO ASK THE HOST.** `MetalLayerHost.onDoubleClick` is a
    /// property like any other: set and never read, it is a handler the app
    /// installs on every load that answers nothing.
    @Test("mouseUp calls the host's handler on the second click")
    func mouseUpCalls() throws {
        let src = try Self.read("Sources/GAWPRender/MetalLayerHost.swift")
        #expect(src.contains("event.clickCount == 2"),
                "nothing in the view distinguishes a double-click")
        #expect(src.contains("host?.onDoubleClick?(px, py)"),
                "the second click does not call the host's handler")
        // In PIXELS, like `onClick` beside it — the pick buffer is in
        // backing pixels and a point-valued click misses by the scale
        // factor on every Retina display, which is all of them.
        let scaled = "the double-click is not scaled to backing pixels, so "
            + "it picks the wrong atom on a Retina display"
        #expect(src.contains("let px = Int((p.x * scale).rounded())"),
                "\(scaled)")
    }

    /// **AND THE FIRST CLICK STILL SELECTS.** AppKit sends `mouseUp` with
    /// `clickCount == 1` and then again with `2`; suppressing the select
    /// would mean waiting out the double-click interval on every single
    /// click to find out whether a second was coming, which makes the one
    /// gesture people make most feel broken.
    @Test("the double-click does not swallow the select")
    func selectSurvives() throws {
        let src = try Self.code("Sources/GAWPRender/MetalLayerHost.swift")
        let i = try #require(src.range(of: "event.clickCount == 2"))
        let before = String(src[src.startIndex..<i.lowerBound])
        let onClick = "onClick(px, py, event.modifierFlags.contains(.command))"
        #expect(before.contains(onClick),
                "the select no longer runs before the re-centre")
        let gated = "the select is now gated on the click count, which "
            + "means waiting out the double-click interval on every click"
        let code = try Self.code("Sources/GAWPRender/MetalLayerHost.swift")
        #expect(!code.contains("clickCount == 1"), "\(gated)")
    }

    /// **INSTALLED WHERE IT CANNOT BE MISSED.** One install at launch covers
    /// a file opened from the splash screen; one on `structureRevision`
    /// covers every file opened after, and refreshes the `onStatement` the
    /// handler writes through.
    @Test("the app installs the handler on both lifecycle paths")
    func installedBothWays() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        let calls = src.components(separatedBy: "installHostGestures(on: engine)")
            .count - 1
        #expect(calls == 2,
                "the handler is installed at \(calls) sites, not 2")
        #expect(src.contains("engine.host.onDoubleClick = {"),
                "nothing assigns the host's handler")
        // **AND ⌥-SCROLL RIDES THE SAME INSTALLER**, so the two cannot
        // fall out of step. A second pair of install sites is how a
        // gesture ends up live on one path and dead on the other.
        #expect(src.contains("engine.host.onSlab = {"),
                "the slab scroll is not installed anywhere")
    }

    /// **THE ENGINE'S STRUCTURE, NOT A CAPTURED ONE.** This file has already
    /// been bitten: a closure stored in `.onAppear` captures `structure` as
    /// it was then, which on launch is before any file has loaded. See
    /// `InteractionTest.residueOfAtom`.
    @Test("it resolves the structure from the engine")
    func noCapturedStructure() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        let i = try #require(src.range(of: "static func recentreSentence("))
        let j = try #require(src.range(of: "\n    }\n", range:
            i.upperBound..<src.endIndex))
        let body = String(src[i.upperBound..<j.lowerBound])
        #expect(body.contains("engine.lastStructure"),
                "the re-centre does not read the engine's own structure")
        // `static`, so there is no view to capture a structure FROM.
        let capturable = "`recentreSentence` is no longer static, so it "
            + "can capture a stale structure again"
        #expect(src.contains("static func recentreSentence("),
                "\(capturable)")
    }

    /// **THE SENTENCE, AND THE LABEL'S OWN ANCHOR.** A re-centre that
    /// computed its own point would drift from the label naming the residue;
    /// one that set `camera.target` directly would be undone by the next
    /// line typed, because §1 rebuilds the camera from the script.
    @Test("it goes through the label's anchor and writes a sentence")
    func throughTheAnchorAndTheGrammar() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        let i = try #require(src.range(of: "static func recentreSentence("))
        let j = try #require(src.range(of: "\n    }\n", range:
            i.upperBound..<src.endIndex))
        let body = String(src[i.upperBound..<j.lowerBound])
        #expect(body.contains("ViewportLabels.anchor("),
                "the pivot does not use the point the label points at")
        #expect(body.contains("PivotRecentre.sentence("),
                "the re-centre does not write the shared sentence")
        let direct = "the re-centre sets the camera directly, which §1 "
            + "forbids and the next statement would undo"
        #expect(!body.contains("camera.target ="), "\(direct)")
        #expect(!body.contains("camera.distance ="), "\(direct)")
    }

    /// **AND IT WRITES THROUGH THE SAME DOOR EVERY OTHER STATEMENT USES.**
    /// A line that bypassed `onStatement` would not reach the journal, the
    /// cards, the undo stack or the margin — all four of which are fed from
    /// it, and each of which has been found empty once already.
    @Test("the handler submits through onStatement")
    func throughOnStatement() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        let i = try #require(src.range(of: "private func installHostGestures("))
        let j = try #require(src.range(of: "\n    }\n", range:
            i.upperBound..<src.endIndex))
        let body = String(src[i.upperBound..<j.lowerBound])
        let bypassed = "the re-centre does not go through `onStatement`, "
            + "so the journal, the cards and undo never see it"
        #expect(body.contains("onStatement(line)"), "\(bypassed)")
    }
}
