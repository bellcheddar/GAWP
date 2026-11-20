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
        let echo = CommandLayer.compile("show the protein as volume")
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
        let echo = CommandLayer.compile("show the protein as volume")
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
            let echo = CommandLayer.compile("show the protein as \(style)")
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
    /// EVERY STYLE, FROM `allCases` — not a hand-written list.
    ///
    /// This enumerated the styles by hand in three groups. All fourteen
    /// happened to be named, so it passed and was complete — but **nothing
    /// asserted that it was complete.** Add a fifteenth style and the test
    /// would go on passing while saying nothing about it, which is the defect
    /// `EnumCaseReachabilityTests` records in its own comment: *a guard with
    /// its own copy of the thing it guards drifts the moment the thing
    /// changes.* That guard was rewritten to read `allCases` for exactly this
    /// reason; this one had not been.
    ///
    /// Now a new style forces a decision: either it renders, or it is named
    /// in `noRenderer` below.
    @Test("every style is classified, and the classification matches the renderer")
    func everyStyleIsClassified() {
        // v1 ships no renderer for these two. §6's volume and slice are
        // map-only presentations and RENDERER.md does not claim them.
        let noRenderer: Set<Style> = [.volume, .slice]
        for s in Style.allCases {
            let expected = !noRenderer.contains(s)
            #expect(s.isRenderable == expected,
                    "\(s.rawValue): isRenderable is \(s.isRenderable)")
        }
        // AND THE EXCEPTION LIST CANNOT OUTLIVE ITS REASON. If `volume` or
        // `slice` gains a renderer, this fails and says to drop it from the
        // set above, rather than leaving a stale exception that would excuse
        // a real regression later.
        for s in noRenderer {
            #expect(!s.isRenderable,
                    "\(s.rawValue) renders now — remove it from noRenderer")
        }
        // The count is asserted so a shrinking enum cannot quietly reduce
        // what this test covers.
        #expect(Style.allCases.count == 14,
                "the style surface changed: \(Style.allCases.count) cases")
    }
}

