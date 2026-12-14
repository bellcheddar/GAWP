// Marc, 2026-12-13: *"we still have ugly looking second arrows at the end
// of strands"*, *"arrow ends should lead directly into a cylindrical
// loop"*.
//
// The head's half-width went to ZERO at the tip while its half-thickness
// stayed at the strand's and its profile stayed rectangular; the next
// sample was the loop at full radius. So the ribbon pinched to a blade and
// flared back out over one segment, and that flare read as a second,
// smaller arrowhead sitting on the tip of the first.

import Testing
import simd
@testable import GAWPRender

@Suite("an arrowhead leads into the loop it runs into")
struct ArrowIntoLoopTests {

    private let loop = RibbonProfile.dimensions(
        style: .cartoon, kind: .coil, nucleic: false)
    private let strand = RibbonProfile.dimensions(
        style: .cartoon, kind: .betaStrand, nucleic: false)

    private func head(_ tail: Float, intoLoop: Bool = true,
                      base: (Float, Float)? = nil)
        -> (halfWidth: Float, halfThickness: Float, exponent: Float) {
        RibbonProfile.arrowProfile(
            style: .cartoon, kind: .betaStrand, nucleic: false,
            tail: tail, intoLoop: intoLoop, base: base)
    }

    @Test("the tip IS the loop's cross-section")
    func tipMatchesLoop() {
        let tip = head(0)
        #expect(abs(tip.halfWidth - loop.halfWidth) < 1e-5,
                "tip half-width \(tip.halfWidth), loop \(loop.halfWidth)")
        #expect(abs(tip.halfThickness - loop.halfThickness) < 1e-5,
                "tip half-thickness \(tip.halfThickness)")
        let le = RibbonProfile.profileExponent(
            style: .cartoon, kind: .coil, nucleic: false)
        #expect(abs(tip.exponent - le) < 1e-5,
                "tip exponent \(tip.exponent), loop \(le)")
    }

    /// **THE PINCH IS WHAT MADE THE SECOND ARROW.** Zero width then a loop
    /// at full radius is a flare, and a flare on the end of a taper is an
    /// arrowhead whether it was meant as one or not.
    @Test("and it never pinches to nothing on the way")
    func noPinch() {
        // From 0.99, not 1: the barb at the head's base is a STEP UP from
        // the shaft, and it is meant to be. `barbSurvives` asserts it.
        var previous = Float.greatestFiniteMagnitude
        for i in stride(from: 99, through: 0, by: -1) {
            let w = head(Float(i) / 100).halfWidth
            #expect(w >= loop.halfWidth - 1e-5,
                    "half-width fell to \(w) at tail \(Float(i) / 100), below the loop's \(loop.halfWidth)")
            #expect(w <= previous + 1e-5,
                    "half-width rose to \(w) at tail \(Float(i) / 100)")
            previous = w
        }
    }

    /// **THE BARBS ARE STILL A STEP.** An arrowhead is wider than its
    /// shaft, and smoothing that away is how the arrow stops reading.
    @Test("the barb is still one and a half times the shaft")
    func barbSurvives() {
        let barb = head(0.999).halfWidth
        let shaft = head(1).halfWidth
        #expect(abs(shaft - strand.halfWidth) < 1e-5,
                "the shaft is not the strand's width: \(shaft)")
        #expect(barb > shaft * 1.4,
                "the barb \(barb) is no wider than the shaft \(shaft)")
    }

    /// Nothing to lead into: a strand that ends the chain keeps its point.
    @Test("a strand that ends the chain still comes to a point")
    func chainEndKeepsItsPoint() {
        #expect(head(0, intoLoop: false).halfWidth < 1e-5)
    }

    /// **THE CONTROL FOR THE BUG THAT SHIPPED NOTHING.** The first version
    /// recomputed the base from the kind, and the caller overrode it on
    /// every sample: it compiled, it was dead, and the figure came out
    /// identical pixel for pixel. If `base:` is ignored this passes
    /// trivially, so it asserts the value MOVED.
    @Test("the caller's own smoothed size is what gets tapered")
    func baseIsHonoured() {
        let given = head(0.5, base: (4.0, 1.0))
        let own = head(0.5)
        #expect(abs(given.halfWidth - own.halfWidth) > 0.1,
                "base: changed nothing — \(given.halfWidth) against \(own.halfWidth)")
        let expected = loop.halfWidth + (4.0 * 1.5 - loop.halfWidth) * 0.5
        #expect(abs(given.halfWidth - expected) < 1e-4,
                "got \(given.halfWidth), expected \(expected)")
    }

    @Test("arrows off restores the plain strand")
    func arrowsOff() {
        let off = RibbonProfile.arrowProfile(
            style: .cartoon, kind: .betaStrand, nucleic: false,
            tail: 0, intoLoop: true, arrows: false)
        #expect(abs(off.halfWidth - strand.halfWidth) < 1e-5)
    }
}
