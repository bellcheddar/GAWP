import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("R2 — a missing feature must be loud")
struct UnrenderableStyleTests {

    /// **`as surface` was applying cleanly and leaving the spheres on
    /// screen.** The script said `surface`, the viewport showed van der Waals
    /// spheres, and nothing anywhere said the surface had not been drawn.
    ///
    /// Those are different claims about the molecule: a solvent-excluded
    /// surface says where water can reach, spheres say where atoms are.
    /// Believing the second is the first is precisely the plausible wrong
    /// answer R2 forbids — and the kind a reviewer could never catch from the
    /// figure alone.
    @Test("an undrawable style says so on the card")
    func undrawableStyleIsLoud() throws {
        var scene = JournalledScene()
        let echo = try CommandLayer.compile("show the protein as volume")
        let card = try CommandLayer.run(echo, on: &scene)
        let title = card.title
        #expect(title.contains("not drawn in v1"),
                "the card is silent about an undrawable style: \(title)")
        #expect(card.chips.contains { $0.detail.contains("volume") },
                "no chip marks the gap: \(card.chips)")
    }

    /// The statement is still APPLIED. The script must remain a true record of
    /// what was asked for, and will draw correctly when the renderer gains the
    /// style. What is loud is that the figure does not show it *yet* — not
    /// that the request was rejected.
    @Test("the statement still applies and stays in the script")
    func statementStillApplies() throws {
        var scene = JournalledScene()
        let echo = try CommandLayer.compile("show the protein as volume")
        _ = try CommandLayer.run(echo, on: &scene)
        #expect(scene.scene.styles["the protein"] == "volume",
                "the request was dropped: \(scene.scene.styles)")
        #expect(scene.scene.script.count == 1,
                "the script lost the line")
    }

    /// A drawable style must NOT be marked, or the warning becomes noise and
    /// stops being read — the failure mode of every warning that cries wolf.
    @Test("a drawable style is not marked")
    func drawableStyleIsQuiet() throws {
        for style in ["cartoon", "sticks", "spheres", "tube", "trace",
                      "surface"] {
            var scene = JournalledScene()
            let echo = try CommandLayer.compile("show the protein as \(style)")
            let card = try CommandLayer.run(echo, on: &scene)
            let title = card.title
            #expect(!title.contains("not drawn"),
                    "\(style) is drawable but was marked: \(title)")
        }
    }

    /// The flag must match what the renderer can really do. Tube, worm and
    /// trace are renderable because `RibbonMesh.build` takes a style and
    /// `RibbonProfile` has dimensions for all five — they were implemented and
    /// unreachable because the app passed `.cartoon` regardless.
    @Test("renderability matches the renderer")
    func flagMatchesReality() {
        for s in [Style.spheres, .sticks, .cartoon, .ribbon, .tube, .worm, .trace] {
            #expect(s.isRenderable, "\(s.rawValue) should be drawable")
        }
        // surface and mesh moved to drawable when surface nets landed. The
        // flag has to track the renderer or the warning lies in one direction
        // or the other — and a warning that fires on a feature that works is
        // how warnings stop being read.
        for s in [Style.surface, .mesh] {
            #expect(s.isRenderable, "\(s.rawValue) is drawable now")
        }
        // `lines`, `ball and stick` and `dots` moved to drawable on
        // 2026-11-19. All three were fully specified — `sphereRadiusScale`
        // and `bondRadius` carried their numbers since Phase 2 — and nothing
        // read either, so all three fell back to plain spheres: three of
        // §10's "all fourteen styles" were one picture under three names.
        for s in [Style.lines, .ballAndStick, .dots] {
            #expect(s.isRenderable, "\(s.rawValue) is drawable now")
        }
        for s in [Style.volume, .slice] {
            #expect(!s.isRenderable, "\(s.rawValue) has no renderer in v1")
        }
    }
}

