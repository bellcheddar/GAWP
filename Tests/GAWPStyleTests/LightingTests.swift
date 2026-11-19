import Testing
import Foundation
import simd
@testable import GAWPStyle

@Suite("STYLE.md §6 — lighting presets, named not sliders")
struct LightingTests {

    /// **Task 4.14 is "materials AND lighting presets".** I built the
    /// materials and missed the second half, and the suite could not tell me:
    /// `Lighting` had carried five presets since Phase 2 and nothing read it.
    ///
    /// The automated reachability inventory named it the first time it ran,
    /// which is the whole argument for having one.
    @Test("every §6 preset produces a distinct rig")
    func everyPresetIsDistinct() {
        var seen: [LightRig] = []
        for preset in Lighting.allCases {
            let rig = LightRig(preset)
            #expect(!seen.contains(rig),
                    "\(preset.rawValue) duplicates an earlier preset")
            seen.append(rig)
        }
        #expect(seen.count == 5, "\(seen.count)")
    }

    /// **Clamped at 1.** A rig whose intensities summed above one would blow
    /// out the lit side — and the colour would stop meaning the property it
    /// encodes, which is the one thing a scientific figure cannot afford.
    @Test("no rig can overexpose")
    func noRigOverexposes() {
        for preset in Lighting.allCases {
            let rig = LightRig(preset)
            // Sample the sphere of normals rather than one convenient
            // direction: the worst case is wherever the lights agree.
            for i in 0..<200 {
                let a = Float(i) * 0.31, b = Float(i) * 0.17
                let n = simd_normalize(SIMD3<Float>(cos(a) * sin(b),
                                                    sin(a) * sin(b), cos(b)))
                let v = rig.intensity(normal: n)
                #expect(v <= 1.0001, "\(preset.rawValue) reached \(v)")
                #expect(v >= 0, "\(preset.rawValue) went negative: \(v)")
            }
        }
    }

    /// `ambient only` has **no directional component at all**: shape comes
    /// entirely from occlusion. That is what makes `clay` legible, and it is
    /// the pairing §6 means by naming materials and lighting together.
    @Test("ambient only is genuinely ambient only")
    func ambientOnlyIsFlat() {
        let rig = LightRig(.ambientOnly)
        #expect(rig.keyIntensity == 0 && rig.fillIntensity == 0
                && rig.rimIntensity == 0, "a directional term survived")
        // Every normal gets the same light, so the image is uniform until
        // occlusion varies it.
        let a = rig.intensity(normal: SIMD3(0, 0, 1))
        let b = rig.intensity(normal: SIMD3(0, 1, 0))
        #expect(a == b, "\(a) vs \(b)")
    }

    /// **The key is offset from the eye**, for the reason task 4.14 found the
    /// hard way: a pure headlight puts the highlight dead centre on every
    /// curved surface, which reads as a flat disc rather than a sphere.
    @Test("the key light is not a headlight")
    func keyIsOffsetFromTheEye() {
        for preset in [Lighting.threePoint, .rim, .dramatic] {
            let rig = LightRig(preset)
            let headOn = SIMD3<Float>(0, 0, 1)
            let agreement = simd_dot(simd_normalize(rig.key), headOn)
            #expect(agreement < 0.95,
                    "\(preset.rawValue)'s key is \(agreement) of a headlight")
        }
    }

    /// `dramatic` earns its name: far more contrast between the lit and
    /// unlit sides than `three point`. Named presets are only useful if they
    /// differ in the direction their name promises.
    @Test("dramatic has more contrast than three point")
    func dramaticIsDramatic() {
        func contrast(_ p: Lighting) -> Float {
            let rig = LightRig(p)
            let lit = rig.intensity(normal: simd_normalize(rig.key))
            let away = rig.intensity(normal: -simd_normalize(rig.key))
            return lit - away
        }
        let d = contrast(.dramatic), t = contrast(.threePoint)
        #expect(d > t, "dramatic \(d) vs three point \(t)")
        // And `flat` has the least of all, which is what flat means.
        #expect(contrast(.flat) < t, "\(contrast(.flat)) vs \(t)")
    }
}
