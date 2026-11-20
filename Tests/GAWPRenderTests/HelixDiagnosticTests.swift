import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// A HELIX RIBBON TURNS SMOOTHLY, OR IT IS NOT A HELIX.
///
/// Marc called the helices a mess three times before this test existed, and
/// each time I changed something by eye and declared it fixed. The thing that
/// actually found the defect was a measurement:
///
/// ```
/// turns 12° 11° 14° 17° 15° 14° 23° 34°  ← repeating, period 8
/// ```
///
/// `subdivisions = 8`, so the frame kicked **once per residue**, by up to 34°
/// where an ideal α-helix turns a steady 12.5° per sample. The cause was
/// taking the ribbon's face from `tangent − previousTangent`, the spline's
/// CURVATURE: Catmull-Rom is C¹, so position and tangent are continuous at a
/// knot and curvature is not. The target was discontinuous by construction,
/// and neither damping nor smoothing could have fixed it — I tried both
/// first, and both made it worse.
///
/// The face now comes from the bisector `Cα(i) − midpoint(Cα(i−1), Cα(i+1))`,
/// which is built from positions and is therefore as smooth as they are.
///
/// This suite is the instrument, kept. A picture cannot tell 34° from 12°,
/// which is why three rounds of looking at renders did not find it.
@Suite("A helix ribbon turns smoothly")
struct HelixFrameTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The helix of 1UBQ, residues 23–34 by index.
    static func helixSamples() throws -> [RibbonSample] {
        RibbonBuilder.build(try ubiquitin(), residues: Set(22..<34)).samples
    }

    /// Degrees between consecutive sample normals.
    static func frameTurns(_ samples: [RibbonSample]) -> [Float] {
        var out: [Float] = []
        for i in 1..<samples.count {
            let a = simd_normalize(samples[i - 1].normal)
            let b = simd_normalize(samples[i].normal)
            out.append(acos(max(-1, min(1, simd_dot(a, b)))) * 180 / .pi)
        }
        return out
    }

    /// NO SAMPLE KICKS THE FRAME MORE THAN TWICE THE IDEAL STEP.
    ///
    /// An α-helix turns 100° per residue over `subdivisions` samples, so the
    /// ideal is 12.5°. The curvature-derived face gave a **74°** maximum; the
    /// bisector gives 27°, and the remainder is Catmull-Rom's non-uniform
    /// parameter speed rather than a kink. 40° is the line between "uneven
    /// spacing" and "the ribbon folded over".
    @Test("the frame never kicks by more than 40° in one sample")
    func noKinks() throws {
        let turns = Self.frameTurns(try Self.helixSamples())
        #expect(turns.count > 40, "only \(turns.count) samples")
        let worst = turns.max() ?? 0
        #expect(worst <= 40,
                "the frame kicks \(worst)° in one sample — the ribbon folds")
    }

    /// AND THE AVERAGE MATCHES AN α-HELIX, which is what says it is one.
    ///
    /// A frame that rotated too slowly would be a flat untwisted band; too
    /// fast, a drill bit. Both have been shipped here.
    @Test("the frame turns at an α-helix's rate")
    func turnsLikeAHelix() throws {
        let turns = Self.frameTurns(try Self.helixSamples())
        let mean = turns.reduce(0, +) / Float(turns.count)
        // 100° per residue ÷ 8 subdivisions = 12.5°, ±40% for the ends of
        // the run where the bisector is unavailable.
        #expect(mean > 7.5 && mean < 17.5,
                "the frame turns \(mean)° per sample; an α-helix turns 12.5°")
    }

    /// AND THE PATH IS STILL A HELIX, which smoothing would have destroyed.
    ///
    /// Measured at 0.4 smoothing the radius collapsed and the ribbon became a
    /// thin twisted strip. An α-helix's Cα sit 2.3 Å from the axis; this
    /// asserts the guide path has not been pulled in toward it.
    @Test("the guide path keeps an α-helix's radius")
    func keepsItsRadius() throws {
        let pts = try Self.helixSamples().map(\.position)
        var axis = SIMD3<Float>(repeating: 0)
        for i in 1..<pts.count { axis += pts[i] - pts[i - 1] }
        axis = simd_normalize(axis)
        let centre = pts.reduce(SIMD3<Float>(repeating: 0), +)
            / Float(pts.count)
        let radii = pts.map { p -> Float in
            let d = p - centre
            return simd_length(d - axis * simd_dot(d, axis))
        }
        let mean = radii.reduce(0, +) / Float(radii.count)
        #expect(mean > 1.6 && mean < 3.0,
                "the helix radius is \(mean) Å; an α-helix's Cα sit at 2.3")
    }
}
