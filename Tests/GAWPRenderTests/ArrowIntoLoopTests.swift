// Marc, 2026-12-15, with a PyMOL screenshot: *"arrows should be crisp and
// clean like this pymol example attached, take a deep dive into pymol to
// learn how it does it"*.
//
// So this suite stopped being a description of what GAWP does and became a
// CONFORMANCE TEST against `layer1/Extrude.cpp`, `ExtrudeCGOSurfaceStrand`:
//
//     subN = I->N - sampling;
//     if (a == subN) scale3f(s0, 0.50F, s0);
//     s0[2] = s0[2] * ((1.5F * ((I->N - 1) - a)) / sampling);
//
// Three claims, and the numbers below are read off those three lines rather
// than off the implementation they are testing.
//
// **WHAT THIS SUITE USED TO SAY.** Until today it asserted that the tip IS
// the loop's cross-section, and that the half-width never falls below the
// loop's. That was the 2026-12-13 fix for a second arrowhead: the tip
// pinched to nothing, the next sample was the loop at full radius, and the
// flare between them read as a second, smaller head. Interpolating the head
// into the loop removed the flare and removed the arrow with it — a leaf,
// not an arrowhead, which is the softness Marc has now objected to four
// times. PyMOL has no such problem because it never joins the two: each
// secondary-structure run is its own extrusion. `RibbonMesh.build` breaks
// its strip at the tip for the same reason, and that is what lets these
// assertions be PyMOL's again.

import Testing
import simd
@testable import GAWPRender

@Suite("the arrowhead is PyMOL's")
struct ArrowIntoLoopTests {

    private let loop = RibbonProfile.dimensions(
        style: .cartoon, kind: .coil, nucleic: false)
    private let strand = RibbonProfile.dimensions(
        style: .cartoon, kind: .betaStrand, nucleic: false)
    private var strandExponent: Float {
        RibbonProfile.profileExponent(
            style: .cartoon, kind: .betaStrand, nucleic: false)
    }

    private func head(_ tail: Float, base: (Float, Float)? = nil)
        -> (halfWidth: Float, halfThickness: Float, exponent: Float) {
        RibbonProfile.arrowProfile(
            style: .cartoon, kind: .betaStrand, nucleic: false,
            tail: tail, base: base)
    }

    /// `s0[2] * (1.5 * ((N-1) - a) / sampling)` is zero at `a == N-1`.
    @Test("the tip is a point, not a cross-section")
    func tipIsAPoint() {
        let tip = head(0)
        #expect(tip.halfWidth == 0,
                "tip half-width \(tip.halfWidth), PyMOL's is exactly 0")
        let why = "tip half-thickness \(tip.halfThickness), the strand's is \(strand.halfThickness) and PyMOL never scales it"
        #expect(abs(tip.halfThickness - strand.halfThickness) < 1e-5,
                "\(why)")
        #expect(abs(tip.exponent - strandExponent) < 1e-5,
                "tip exponent \(tip.exponent), the strand's is \(strandExponent)")
    }

    /// **ONLY `s0[2]` IS TOUCHED.** `s0[1]` carries `cartoon_rect_width`,
    /// 0.40, and nothing in the arrow path multiplies it. A head that
    /// thinned as it narrowed would come to an edge rather than a point.
    @Test("the thickness is the strand's all the way to the tip")
    func thicknessNeverMoves() {
        for i in 0...99 {
            let t = Float(i) / 100
            let h = head(t)
            let why = "at tail \(t) the half-thickness is \(h.halfThickness), the strand's is \(strand.halfThickness)"
            #expect(abs(h.halfThickness - strand.halfThickness) < 1e-5,
                    "\(why)")
            #expect(abs(h.exponent - strandExponent) < 1e-5,
                    "at tail \(t) the exponent is \(h.exponent)")
        }
    }

    /// The whole silhouette, in PyMOL's own numbers at `sampling = 8`:
    /// shaft, waist, then eight head samples.
    @Test("the width profile is PyMOL's, sample for sample")
    func profileMatchesPyMOL() {
        let sampling = Float(RibbonBuilder.subdivisions)
        // a == subN is the waist; a > subN is the head.
        var expected: [(Float, Float)] = [(2, 1), (1, 0.5)]
        for step in 0..<Int(sampling) {
            let tail = Float(Int(sampling) - 1 - step) / sampling
            expected.append((tail, 1.5 * tail))
        }
        for (tail, factor) in expected {
            let got = head(tail).halfWidth / strand.halfWidth
            let why = "at tail \(tail) the width factor is \(got), PyMOL's is \(factor)"
            #expect(abs(got - factor) < 1e-4, "\(why)")
        }
    }

    /// **THE WAIST IS THE SHOULDER.** `if (a == subN) scale3f(s0, 0.50F,
    /// s0)` necks the shaft's last ring to half, in all three components,
    /// at the one sample where the head begins. The barb then steps from
    /// 0.5 to 1.3125 — a factor of 2.6 across one subdivision — and that
    /// step is what reads as a hard shoulder instead of a bulge.
    @Test("the shaft necks to half at the sample the head begins")
    func theWaist() {
        let waist = head(1)
        #expect(abs(waist.halfWidth - strand.halfWidth * 0.5) < 1e-5,
                "waist half-width \(waist.halfWidth)")
        #expect(abs(waist.halfThickness - strand.halfThickness * 0.5) < 1e-5,
                "waist half-thickness \(waist.halfThickness)")
        let shaft = head(2).halfWidth
        #expect(abs(shaft - strand.halfWidth) < 1e-5,
                "the shaft is not the strand's width: \(shaft)")
        let barb = head(1 - 1 / Float(RibbonBuilder.subdivisions)).halfWidth
        #expect(barb > waist.halfWidth * 2.5,
                "the barb \(barb) is not a step up from the waist \(waist.halfWidth)")
    }

    /// Monotone from the barb to the point: no bump, and nothing that
    /// could read as a second head.
    @Test("the head only ever narrows")
    func monotone() {
        var previous = Float.greatestFiniteMagnitude
        for i in stride(from: 99, through: 0, by: -1) {
            let w = head(Float(i) / 100).halfWidth
            #expect(w <= previous + 1e-5,
                    "half-width rose to \(w) at tail \(Float(i) / 100)")
            previous = w
        }
        #expect(head(0).halfWidth == 0)
    }

    // **`chainEndIsTheSame` WAS DELETED, NOT MOVED.** It read
    //
    //     #expect(head(t, intoLoop: false).halfWidth
    //             == head(t, intoLoop: true).halfWidth)
    //
    // and `arrowProfile` stopped reading `intoLoop` on 2026-12-15, when
    // `6ca4fd4` replaced the interpolation into the loop with PyMOL's own
    // behaviour. From that day it compared a function with itself, for
    // every tail from 0 to 1, and passed. The parameter is now gone.
    //
    // What it meant to say — that a strand ending a chain is drawn with
    // the same head as one running into a loop, and differs only in
    // getting no junction band — is asserted where it can fail:
    // `ArrowRunTests` reads `RibbonSample.arrowIntoLoop` on real
    // structures, and `RibbonMeshTests.builds` counts one band per tip
    // that has a loop after it and none for the tips that do not.

    /// **THE CONTROL FOR THE BUG THAT SHIPPED NOTHING.** The first version
    /// recomputed the base from the kind, and the caller overrode it on
    /// every sample: it compiled, it was dead, and the figure came out
    /// identical pixel for pixel. If `base:` is ignored this passes
    /// trivially, so it asserts the value MOVED.
    @Test("the caller's own size is what gets tapered")
    func baseIsHonoured() {
        let given = head(0.5, base: (4.0, 1.0))
        let own = head(0.5)
        #expect(abs(given.halfWidth - own.halfWidth) > 0.1,
                "base: changed nothing — \(given.halfWidth) against \(own.halfWidth)")
        #expect(abs(given.halfWidth - 4.0 * 1.5 * 0.5) < 1e-4,
                "got \(given.halfWidth), expected \(4.0 * 1.5 * 0.5)")
        #expect(abs(given.halfThickness - 1.0) < 1e-4,
                "the given thickness was not carried: \(given.halfThickness)")
    }

    @Test("arrows off restores the plain strand")
    func arrowsOff() {
        let off = RibbonProfile.arrowProfile(
            style: .cartoon, kind: .betaStrand, nucleic: false,
            tail: 0, arrows: false)
        #expect(abs(off.halfWidth - strand.halfWidth) < 1e-5)
        #expect(abs(off.halfThickness - strand.halfThickness) < 1e-5)
    }

    /// The loop is untouched by any of this, and it is the thing the tip
    /// sits beside rather than becomes.
    @Test("the loop is still a 0.2 Å tube")
    func loopUnchanged() {
        #expect(abs(loop.halfWidth - 0.2) < 1e-5)
        #expect(abs(loop.halfThickness - 0.2) < 1e-5)
    }
}
