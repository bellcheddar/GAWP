import Testing
import Foundation
import simd
@testable import GAWPRender
import GAWPGrammar

/// **`look at` FRAMED TO THE WHOLE WINDOW WHILE THE PANELS COVERED A FIFTH
/// OF IT.**
///
/// `Engine.fitVisible` has framed the LOAD into the part of the viewport
/// the chrome does not cover since 1.60 — it passes the visible aspect and
/// the extra room as padding. `ViewStatements.apply` had no way to be told
/// either, so an explicit `look at` took the defaults and framed to the
/// full drawable.
///
/// Measured in the app on 1HHO at 1440x900, 2026-12-04: `load 1hho` +
/// `show the protein as cartoon` fitted with a margin and the scale bar
/// read 10 Å; the same two lines plus `look at the protein` came up clipped
/// on all four edges with the bar reading 5 Å.
@Suite("look at frames into the space the chrome leaves")
struct LookAtFramingTests {

    /// A ball of points, which is the case that showed the defect: a
    /// roughly spherical molecule fitted to a wide canvas overflows the
    /// short axis first.
    static func ball(radius: Float) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        for i in 0..<64 {
            let a = Float(i) * 0.9817
            let z = Float(i) / 63 * 2 - 1
            let r = radius * (1 - z * z).squareRoot()
            out.append(SIMD4(r * cos(a), r * sin(a), radius * z, 0.5))
        }
        return out
    }

    @Test("more padding stands the camera further back")
    func paddingMovesTheCamera() {
        let points = Self.ball(radius: 20)
        var tight = Camera(); tight.frame(points: points, aspect: 1.6,
                                          padding: 0.06)
        var roomy = Camera(); roomy.frame(points: points, aspect: 1.6,
                                          padding: 0.47)
        #expect(roomy.distance > tight.distance,
                "padding 0.47 gave \(roomy.distance), 0.06 gave \(tight.distance)")
        // And by about the ratio asked for, not some clamped amount: this
        // is the whole mechanism the app relies on to clear its chrome.
        let ratio = roomy.distance / tight.distance
        #expect(ratio > 1.25 && ratio < 1.45,
                "expected roughly 1.47/1.06 = 1.39, got \(ratio)")
    }

    /// **THE WALK PASSES IT ON.** A `padding` argument `apply` accepted and
    /// then dropped would look exactly like the defect it fixes.
    @Test("ViewStatements.apply hands look at the padding it was given")
    func applyForwardsPadding() {
        // The phrase is resolved by the caller, so the test supplies the
        // points directly — what is under test is the walk, not selection.
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { _ in
            Self.ball(radius: 20)
        }
        var tight = Camera()
        _ = ViewStatements.apply(["look at the protein"], to: &tight,
                                 aspect: 1.6, padding: 0.06, spheres: spheres)
        var roomy = Camera()
        _ = ViewStatements.apply(["look at the protein"], to: &roomy,
                                 aspect: 1.6, padding: 0.47, spheres: spheres)
        #expect(roomy.distance > tight.distance,
                "apply dropped the padding: \(roomy.distance) vs \(tight.distance)")
    }

    /// The default is the no-chrome case, which is what an exported figure
    /// is: `gawp-cli` has no panels over its page and must not gain a
    /// margin because the app needs one.
    @Test("the default padding is the old behaviour")
    func defaultIsUnchanged() {
        let spheres: (ObjectPhrase) -> [SIMD4<Float>]? = { _ in
            Self.ball(radius: 20)
        }
        var byDefault = Camera()
        _ = ViewStatements.apply(["look at the protein"], to: &byDefault,
                                 aspect: 1.6, spheres: spheres)
        var explicit = Camera()
        _ = ViewStatements.apply(["look at the protein"], to: &explicit,
                                 aspect: 1.6, padding: 0.06, spheres: spheres)
        #expect(abs(byDefault.distance - explicit.distance) < 0.001,
                "the default is no longer 0.06")
    }
}
