import Testing
import Foundation
@testable import GAWPRender

@Suite("Tier C path tracer · RENDERER.md §1, §2, §4 risk 2")
struct PathTracerTests {

    /// THE PROPERTY THE WHOLE TIER RESTS ON. §2: "Tier C is Tier B with more
    /// samples and a denoiser, over IDENTICAL SCENE DATA." §1: "the path
    /// tracer consumes the *same* analytic spheres. One geometry
    /// representation, two renderers. This is what makes §2 possible."
    ///
    /// If tier C needed its own geometry, every §2 claim would collapse — the
    /// WYSIWYG promise, the shared accumulation, and the identical-scene-data
    /// guarantee all rest on one representation.
    @Test("the default strategy shares tier B's scene data")
    func defaultSharesSceneData() {
        let s = PathTraceSettings()
        #expect(s.strategy == .analyticSpheres)
        #expect(s.preservesSceneData)
        #expect(s.strategy.sharesSceneData)
        #expect(s.strategy.caveat == nil,
                "the design path should carry no caveat")
    }

    /// §4 risk 2: "Custom intersection functions in Metal RT are far less
    /// battle-tested than triangle paths → keep a tessellated path-tracer
    /// fallback behind a flag."
    ///
    /// The fallback must exist AND must not look free. Tessellation
    /// reintroduces exactly the geometric LOD §1 says GAWP never has —
    /// "perfect spheres at any zoom, no tessellation, no geometric LOD, ever" —
    /// so a sphere's silhouette becomes resolution-dependent and the exported
    /// figure stops matching the screen. A fallback whose consequences are
    /// undocumented is worse than none, because the figure changes and nobody
    /// is told.
    @Test("the tessellated fallback exists and declares what it costs")
    func fallbackDeclaresItsCost() throws {
        var s = PathTraceSettings()
        s.strategy = .tessellatedFallback
        #expect(!s.preservesSceneData,
                "the fallback must not claim to share scene data")
        let caveat = try #require(s.strategy.caveat)
        #expect(caveat.contains("resolution-dependent"), "\(caveat)")
        #expect(caveat.contains("may differ"), "\(caveat)")
        // Every strategy either shares scene data or says why it does not.
        for strategy in IntersectionStrategy.allCases {
            #expect(strategy.sharesSceneData == (strategy.caveat == nil),
                    "\(strategy.rawValue) is inconsistent about its cost")
        }
    }

    /// Tier C's accumulator IS tier B's type. §2 calls tier C "tier B with more
    /// samples", so sharing it is the statement being implemented rather than
    /// an optimisation — a separate buffer would let the tiers diverge, and the
    /// divergence would show up as an exported figure that does not match the
    /// screen.
    @Test("tier C accumulates into tier B's accumulator")
    func sharesTheAccumulator() {
        var acc = PathTracer.accumulator(width: 4, height: 4)
        #expect(acc.pixelCount == 16)
        // It behaves identically — a mean, valid at every sample count.
        acc.accumulate([Float](repeating: 1, count: 64))
        acc.accumulate([Float](repeating: 0, count: 64))
        for v in acc.mean { #expect(abs(v - 0.5) < 1e-5, "\(v)") }
        #expect(acc.sampleCount == 2)
        // And the same reset discipline applies.
        acc.reset(.sceneChanged)
        #expect(acc.sampleCount == 0)
    }

    /// §2's budget for tier C is <1 s, and it is the same number tier B's
    /// table gives — read from one place rather than duplicated.
    @Test("the budget comes from §2's tier table")
    func budget() {
        #expect(PathTracer.budgetMilliseconds == 1000)
        #expect(PathTracer.budgetMilliseconds
                == RenderTier.publication.budgetMilliseconds)
    }

    /// Derived like tier B's, so raising the sample count cannot silently
    /// break the budget — it makes the required per-sample time visibly
    /// impossible instead.
    @Test("the per-sample budget follows from the sample count")
    func perSampleBudget() {
        var s = PathTraceSettings()
        s.samplesPerPixel = 500
        #expect(abs(PathTracer.millisecondsPerSample(s) - 2.0) < 1e-9)
        s.samplesPerPixel = 1000
        #expect(abs(PathTracer.millisecondsPerSample(s) - 1.0) < 1e-9)
        // A degenerate count does not divide by zero.
        s.samplesPerPixel = 0
        #expect(PathTracer.millisecondsPerSample(s) == 1000)
    }

    /// The budget is REPORTED, not enforced.
    ///
    /// A user exporting a publication figure may legitimately want more
    /// samples than a one-second budget allows, and the honest response is to
    /// say the budget will be exceeded — not to quietly reduce quality. §2's
    /// <1 s is a design target for the default, not a cap on what the user may
    /// ask for.
    @Test("exceeding the budget is reported rather than silently prevented")
    func budgetIsReportedNotEnforced() {
        var s = PathTraceSettings()
        s.samplesPerPixel = 512
        // At 1 ms a sample, 512 samples fit.
        #expect(PathTracer.meetsBudget(s, measuredMillisecondsPerSample: 1))
        // At 4 ms a sample they do not — and the settings are unchanged.
        #expect(!PathTracer.meetsBudget(s, measuredMillisecondsPerSample: 4))
        #expect(s.samplesPerPixel == 512,
                "the settings were quietly reduced")
        // And the honest alternative is offered.
        #expect(PathTracer.samplesWithinBudget(
            measuredMillisecondsPerSample: 4) == 250)
    }

    /// §4 risk 1 asks for diagnostics because "ANE cannot be properly profiled
    /// and models degrade silently". The same reasoning covers the
    /// intersection strategy: a fallback that engaged without saying so would
    /// degrade the figure silently, which is the failure that risk note is
    /// about.
    @Test("diagnostics state the strategy, the budget and the caveat")
    func diagnosticsAreHonest() throws {
        var s = PathTraceSettings()
        s.samplesPerPixel = 256
        let good = PathTracer.Diagnostics(settings: s, samplesTaken: 256,
                                          elapsedMilliseconds: 800)
        #expect(good.withinBudget)
        #expect(good.sharesSceneDataWithTierB)
        #expect(good.report.contains("analyticSpheres"), "\(good.report)")
        #expect(good.report.contains("256 spp"), "\(good.report)")
        #expect(!good.report.contains("EXCEEDED"), "\(good.report)")

        // Over budget says so.
        let slow = PathTracer.Diagnostics(settings: s, samplesTaken: 256,
                                          elapsedMilliseconds: 2400)
        #expect(!slow.withinBudget)
        #expect(slow.report.contains("EXCEEDED"), "\(slow.report)")

        // The fallback announces that the geometry differs — the thing that
        // must never happen quietly.
        var fb = s
        fb.strategy = .tessellatedFallback
        let fallback = PathTracer.Diagnostics(settings: fb, samplesTaken: 256,
                                              elapsedMilliseconds: 900)
        #expect(!fallback.sharesSceneDataWithTierB)
        #expect(fallback.report.contains("NOT the same geometry"),
                "\(fallback.report)")
        #expect(try #require(fallback.caveat).contains("tessellated"))
    }

    /// §2: tier C is tier B "with more samples and a denoiser".
    @Test("tier C defaults to more samples than tier B and to denoising")
    func moreSamplesAndDenoise() {
        let s = PathTraceSettings()
        let tierB = TierScheduler(width: 1, height: 1)
        let why = "\(s.samplesPerPixel) is not more than tier B's "
                + "\(tierB.sampleTarget)"
        #expect(s.samplesPerPixel > tierB.sampleTarget, "\(why)")
        #expect(s.denoise, "§2 specifies ANE/MPS denoise for tier C")
    }
}
