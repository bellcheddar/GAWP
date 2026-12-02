import Testing
import Foundation
#if canImport(Metal)
import Metal
#endif
@testable import GAWPRender

@Suite("§2's three render tiers")
struct RenderTierTests {

    /// §2 specifies three tiers with budgets and a dynamic resolution, and
    /// **nothing in the app ever switched between them.** Every frame rendered
    /// at full resolution whether or not the camera was moving — while §2
    /// calls dynamic resolution "most of how 120 Hz is held on a capsid".
    ///
    /// It went unnoticed because until today the app drew no frames at all,
    /// and before that there was no way to move the camera. A tier system has
    /// nothing to switch on when neither is true.
    @Test("dragging drops resolution, settling restores it")
    func tierChangesResolution() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let host = try MetalLayerHost(device: device)
        host.resize(width: 1000, height: 800, scale: 2)
        let full = host.drawableSize
        #expect(full.width == 2000, "\(full.width)")

        host.resolutionScale = 0.7
        let dragging = host.drawableSize
        #expect(dragging.width == 1400, "0.7x not applied: \(dragging.width)")

        host.resolutionScale = 1.0
        #expect(host.drawableSize.width == 2000,
                "full resolution not restored: \(host.drawableSize.width)")
    }

    /// A LAYOUT PASS MUST NOT UNDO THE TIER. `layout()` resizes from the
    /// view's own bounds and backing scale, so a scale applied only where the
    /// gesture fires would be silently undone by the next layout — and only
    /// when the window moved or resized mid-drag, which is the worst kind of
    /// intermittent bug.
    @Test("a resize keeps the current tier")
    func resizeKeepsTheTier() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let host = try MetalLayerHost(device: device)
        host.resolutionScale = 0.7
        host.resize(width: 1000, height: 800, scale: 2)
        #expect(host.drawableSize.width == 1400,
                "a layout pass undid the tier: \(host.drawableSize.width)")
    }

    /// The layer still occupies the same points on screen; the smaller
    /// drawable is upscaled into it. Scaling `contentsScale` too would shrink
    /// the viewport rather than render it coarsely.
    @Test("the viewport does not shrink, it coarsens")
    func viewportDoesNotShrink() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let host = try MetalLayerHost(device: device)
        host.resize(width: 1000, height: 800, scale: 2)
        host.resolutionScale = 0.7
        #expect(host.layer.contentsScale == 2,
                "contentsScale followed the tier: \(host.layer.contentsScale)")
    }

    /// §2's budgets, asserted so a later edit cannot quietly relax them.
    @Test("the tier budgets are what §2 says")
    func budgetsMatchTheSpec() {
        #expect(RenderTier.interactive.budgetMilliseconds == 8.3)
        #expect(RenderTier.settled.budgetMilliseconds == 250)
        #expect(RenderTier.publication.budgetMilliseconds == 1000)
        // Full resolution on every tier since 2026-12-02; see
        // `RenderTier.resolutionScale` for why §2 was reversed.
        #expect(RenderTier.interactive.resolutionScale == 1.0)
        #expect(RenderTier.settled.resolutionScale == 1.0)
    }
}
