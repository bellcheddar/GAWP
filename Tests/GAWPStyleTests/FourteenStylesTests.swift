import Testing
import Foundation
@testable import GAWPStyle

@Suite("STYLE.md §10 — all fourteen styles")
struct FourteenStylesTests {

    /// **Three of the fourteen rendered as plain spheres.**
    ///
    /// `lines`, `ball and stick` and `dots` were marked unrenderable, so all
    /// three fell back — three names for one picture — while §10's v1 list
    /// says "all fourteen styles". The tool said `NOT DRAWN in v1`, so it was
    /// loud rather than wrong, but it was still three styles short.
    ///
    /// Every number they need was already in `Style`: `sphereRadiusScale`
    /// gives ball-and-stick 0.28 and dots 0.06, `bondRadius` gives
    /// ball-and-stick 0.12 and lines 0.02. Nothing read either.
    @Test("every atomic style is renderable")
    func atomicStylesRenderable() {
        // `Style.group` already classifies these, so asking the enum is
        // both shorter and drift-proof: a new atomic style joins this test
        // the moment it is given its group.
        for style in Style.allCases.filter({ $0.group == .atomic }) {
            #expect(style.isRenderable, "\(style.rawValue) is not drawn")
        }
    }

    /// The three sphere-based styles differ in radius, and the difference is
    /// what distinguishes them: full van der Waals, a ball, a dot.
    @Test("the sphere styles have distinct radii")
    func sphereRadiiDiffer() {
        let scales = [Style.spheres, .ballAndStick, .dots]
            .compactMap(\.sphereRadiusScale)
        #expect(scales.count == 3, "\(scales)")
        #expect(Set(scales).count == 3, "two styles share a radius: \(scales)")
        #expect(scales == scales.sorted(by: >),
                "spheres should be largest, dots smallest: \(scales)")
    }

    /// And the three bond-drawing styles likewise: a line is a very thin
    /// cylinder, not a `GL_LINE`.
    @Test("the bond styles have distinct radii")
    func bondRadiiDiffer() {
        let radii = [Style.sticks, .ballAndStick, .lines]
            .compactMap(\.bondRadius)
        #expect(radii.count == 3, "\(radii)")
        #expect(Set(radii).count == 3, "two styles share a radius: \(radii)")
        #expect(radii == radii.sorted(by: >),
                "sticks should be thickest, lines thinnest: \(radii)")
    }

    /// `lines` draws bonds and NO spheres — that is the whole of what makes
    /// it lines rather than ball-and-stick.
    @Test("lines has bonds and no spheres")
    func linesHasNoSpheres() {
        #expect(Style.lines.bondRadius != nil, "lines draws no bonds")
        #expect(Style.lines.sphereRadiusScale == nil,
                "lines draws spheres, which makes it ball-and-stick")
    }

    /// `dots` draws spheres and NO bonds, for the same reason in reverse.
    @Test("dots has spheres and no bonds")
    func dotsHasNoBonds() {
        #expect(Style.dots.sphereRadiusScale != nil, "dots draws no spheres")
        #expect(Style.dots.bondRadius == nil,
                "dots draws bonds, which makes it ball-and-stick")
    }

    /// The two still undrawn say so rather than falling back silently — the
    /// volume path is v1.1 work.
    @Test("volume and slice still declare themselves undrawn")
    func volumeStillUndrawn() {
        #expect(!Style.volume.isRenderable)
        #expect(!Style.slice.isRenderable)
    }
}
