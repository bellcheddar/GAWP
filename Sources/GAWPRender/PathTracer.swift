// Task 4.13 — tier C path tracer. `RENDERER.md` §1, §2, risk 2.
//
// §2: "Tier C is Tier B with more samples and a denoiser, over IDENTICAL SCENE
// DATA." §1 says what makes that possible: "Metal 3 ray tracing supports custom
// intersection functions, so the path tracer consumes the *same* analytic
// spheres. One geometry representation, two renderers. This is what makes §2
// possible."
//
// So the property to get right is not the integrator — it is that **tier C
// borrows tier B's scene unchanged**. If the path tracer needed its own
// geometry, every §2 claim would collapse: the WYSIWYG promise, the shared
// accumulation, and the "same scene data" guarantee all rest on one
// representation. A tessellated path tracer would be a *second* scene, and the
// exported figure would then differ from the one on screen in ways nobody could
// predict.
//
// §4's risk 2 is the reason that nuance matters:
//
//     "Custom intersection functions in Metal RT are far less battle-tested
//      than triangle paths → keep a tessellated path-tracer fallback behind a
//      flag."
//
// So a fallback exists — and it is behind a flag that announces what it costs,
// because silently tessellating would mean silently breaking the one-geometry
// guarantee. A fallback whose consequences are undocumented is worse than no
// fallback, since the figure changes and nobody is told.

import Foundation

/// How tier C intersects geometry.
public enum IntersectionStrategy: String, Sendable, Equatable, CaseIterable {
    /// §1's design: Metal RT custom intersection functions over the analytic
    /// spheres tier A and B already use. One geometry, two renderers.
    case analyticSpheres
    /// §4 risk 2's mitigation: tessellated triangles, behind a flag.
    case tessellatedFallback

    /// Whether this strategy shares tier B's geometry exactly.
    ///
    /// This is §2's "identical scene data" as a checkable property rather than
    /// a claim in prose.
    public var sharesSceneData: Bool { self == .analyticSpheres }

    /// What choosing this costs, in words a diagnostics panel can show.
    ///
    /// The fallback is not free and must not look free: tessellation
    /// reintroduces exactly the geometric LOD §1 says GAWP never has
    /// ("perfect spheres at any zoom, no tessellation, no geometric LOD,
    /// ever"), so a sphere's silhouette becomes resolution-dependent and the
    /// exported figure stops matching the screen.
    public var caveat: String? {
        switch self {
        case .analyticSpheres:
            nil
        case .tessellatedFallback:
            "tessellated: sphere silhouettes become resolution-dependent, so "
            + "the exported figure may differ from the settled image "
            + "(RENDERER.md §1, §4 risk 2)"
        }
    }
}

/// Tier C settings.
public struct PathTraceSettings: Sendable, Equatable {
    /// §2: tier C is tier B "with more samples".
    public var samplesPerPixel = 512
    /// Bounces. Molecular scenes are mostly convex and locally lit, so depth
    /// buys little past a few bounces — stated rather than tuned invisibly.
    public var maxBounces = 4
    public var strategy: IntersectionStrategy = .analyticSpheres
    /// §2: "+ ANE/MPS denoise".
    public var denoise = true

    public init() {}

    /// Whether these settings honour §2's "identical scene data".
    public var preservesSceneData: Bool { strategy.sharesSceneData }
}

public enum PathTracer {

    /// §2's budget for tier C.
    public static let budgetMilliseconds = RenderTier.publication.budgetMilliseconds

    /// Tier C's accumulator IS tier B's.
    ///
    /// Returned as the same type deliberately. §2 calls tier C "tier B with
    /// more samples", so sharing the accumulator is not an optimisation — it is
    /// the statement being implemented. A separate buffer would permit the two
    /// tiers to diverge, and the divergence would appear as an exported figure
    /// that does not match the screen.
    public static func accumulator(width: Int, height: Int)
        -> ProgressiveAccumulator {
        ProgressiveAccumulator(width: width, height: height)
    }

    /// Per-sample budget to meet §2's <1 s at a given sample count.
    ///
    /// Derived, like tier B's, so raising the sample count cannot silently
    /// break the budget — it makes the required per-sample time visibly
    /// impossible instead.
    public static func millisecondsPerSample(_ s: PathTraceSettings) -> Double {
        budgetMilliseconds / Double(max(s.samplesPerPixel, 1))
    }

    /// Whether a configuration can meet §2's budget on a given measured
    /// per-sample cost.
    ///
    /// Reported rather than enforced: a user exporting a publication figure may
    /// legitimately want more samples than a one-second budget allows, and the
    /// honest response is to say the budget will be exceeded rather than to
    /// quietly reduce quality. §2's <1 s is a design target for the default,
    /// not a cap on what the user may ask for.
    public static func meetsBudget(_ s: PathTraceSettings,
                                   measuredMillisecondsPerSample: Double)
        -> Bool {
        Double(s.samplesPerPixel) * measuredMillisecondsPerSample
            <= budgetMilliseconds
    }

    /// Samples that fit the budget at a measured per-sample cost.
    public static func samplesWithinBudget(
        measuredMillisecondsPerSample m: Double) -> Int {
        guard m > 0 else { return Int.max }
        return max(1, Int(budgetMilliseconds / m))
    }

    /// Everything a diagnostics panel needs to state what tier C actually did.
    ///
    /// §4 risk 1 asks for "a startup self-check reporting ACTUAL compute-unit
    /// placement, surfaced in diagnostics" because "ANE cannot be properly
    /// profiled and models degrade silently". The same reasoning applies to the
    /// intersection strategy: a fallback that engaged without saying so would
    /// degrade the figure silently, which is the failure that risk note is
    /// about.
    public struct Diagnostics: Sendable, Equatable {
        public let strategy: IntersectionStrategy
        public let samplesTaken: Int
        public let denoised: Bool
        public let elapsedMilliseconds: Double
        public let sharesSceneDataWithTierB: Bool
        public let caveat: String?

        public init(settings: PathTraceSettings, samplesTaken: Int,
                    elapsedMilliseconds: Double) {
            self.strategy = settings.strategy
            self.samplesTaken = samplesTaken
            self.denoised = settings.denoise
            self.elapsedMilliseconds = elapsedMilliseconds
            self.sharesSceneDataWithTierB = settings.preservesSceneData
            self.caveat = settings.strategy.caveat
        }

        public var withinBudget: Bool {
            elapsedMilliseconds <= PathTracer.budgetMilliseconds
        }

        public var report: String {
            var l = ["tier C · \(strategy.rawValue) · \(samplesTaken) spp"
                     + (denoised ? " · denoised" : "")]
            l.append(String(format: "%.0f ms (budget %.0f ms)%@",
                            elapsedMilliseconds, PathTracer.budgetMilliseconds,
                            withinBudget ? "" : " — EXCEEDED"))
            if !sharesSceneDataWithTierB {
                l.append("NOT the same geometry as the settled image")
            }
            if let c = caveat { l.append(c) }
            return l.joined(separator: "\n")
        }
    }
}
