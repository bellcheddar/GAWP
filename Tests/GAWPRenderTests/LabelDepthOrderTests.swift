import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// **THE DEPTH SORT HAD NO KEY ON THE FIGURES GAWP ACTUALLY MAKES.**
///
/// `ViewportLabels.place(residues:)` set `depth: Double(clip.w)` — the eye
/// distance — and every consumer sorts `$0.depth > $1.depth` so the nearest
/// label draws last. **An orthographic projection leaves `clip.w` at exactly
/// 1.** Read it off `Camera.unjitteredProjection`: the orthographic branch's
/// third column is `SIMD4(0, 0, -1/zr, 0)` and its fourth is
/// `SIMD4(0, 0, -near/zr, 1)`, so nothing in the matrix puts z into w and
/// `clip.w` is the constant 1 for every vertex.
///
/// And orthographic is not a corner: `ExecuteScript.swift` opens the script
/// render path with `var camera = Camera(isOrthographic: true)`, and
/// `GAWPApp` does the same. `Camera`'s own note calls orthographic "what
/// crystallographers" use. Measured on 1ATP through `nature-single`:
/// `orthographic=true`.
///
/// **WHY NOTHING CAUGHT IT.** `ViewportLabelTests.farToNear` asserts
/// `depths == depths.sorted(by: >)`, and a CONSTANT array satisfies that for
/// any comparator — the check cannot fail on the broken case. It also builds
/// its camera with a bare `Camera()`, whose `isOrthographic` defaults to
/// `false`, so the one projection the product never renders with is the only
/// one the test ever saw. Both halves of `gawp-lookalike-harness-flags` at
/// once: a trivially-true assertion exercised down a path the user does not
/// take.
///
/// `placeAnnotations`, in the same file, already used `Double(ndc.z)`. One
/// field named `depth`, two different quantities, one sort.
///
/// **WHICH OF THESE THE PRODUCT ACTUALLY CALLS — COUNTED, NOT ASSUMED.**
/// Four of the five tests below exercise `place(residues:)`, and that
/// function has **no callers in `Sources/` at all**; `placeAnnotations` has
/// six and was already correct. So the arithmetic those four pin down is
/// real, but it was dead when it was wrong:
///
/// | placer | callers in `Sources/` | depth held | live bug |
/// |---|---|---|---|
/// | `ViewportLabels.place(residues:)` | **0** | was `clip.w` | no — uncalled |
/// | `ViewportLabels.placeAnnotations` | 6 | `ndc.z` | no — already right |
/// | `MeasurementLines.place` | 5 | sorted on `clip.w` | **YES** |
/// | `LabelRenderer.place` | 2 | sets `clip.w`, **read by nothing** | no |
///
/// **The one that mattered is the measurement overlay**, whose sort really
/// did run on the constant 1 in every exported figure, so its lines
/// composited in arbitrary order. Measured: re-rendering 1ATP's 22 hydrogen
/// bonds moves **256 pixels** where two renders of one binary move 1.
/// `measurementLinesOrdered` below is the test that covers that path.
///
/// Two loose ends are recorded rather than quietly tidied:
/// `place(residues:)` is public, tested, and called by nothing, and
/// `LabelRenderer.Placed.depth` is set on every label and read nowhere — a
/// field is not a feature. Whether each is deleted or wired is a decision
/// with a user in it, not a thing to guess at.
@Suite("Label depth orders the figures the product renders")
struct LabelDepthOrderTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The camera the SCRIPT PATH builds, not the one the old test built.
    static func orthographic(for s: Structure) -> Camera {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in 0..<s.atomCount {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            lo = simd_min(lo, p); hi = simd_max(hi, p)
        }
        var c = Camera(isOrthographic: true)
        c.frame(centre: (lo + hi) / 2,
                radius: simd_length(hi - lo) / 2, padding: 0.05)
        return c
    }

    /// **THE DEFECT ITSELF.** Forty residues across ubiquitin are at forty
    /// different distances from the eye; under the projection the product
    /// renders with, the sort key must tell them apart.
    @Test("an orthographic figure's labels have distinguishable depths")
    func orthographicDepthsVary() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.place(residues: Array(0..<40), in: s,
                                          camera: Self.orthographic(for: s),
                                          aspect: 1.4)
        #expect(placed.count > 10, "only \(placed.count) placed")
        let unique = Set(placed.map { ($0.depth * 10_000).rounded() })
        #expect(unique.count > 1,
                "all \(placed.count) labels share one depth \(unique), so the sort has no key under an orthographic projection")
    }

    /// **THE GUARD THAT CANNOT FAIL, STATED AS ARITHMETIC.** This is why the
    /// suite stayed green: `farToNear`'s assertion is satisfied by any
    /// constant array, so it would have passed unchanged on the broken case.
    @Test("a constant array satisfies the old assertion")
    func constantArrayIsTriviallySorted() {
        let constant = [1.0, 1.0, 1.0, 1.0]
        #expect(constant == constant.sorted(by: >),
                "a constant array is sorted by any comparator, so an ordering assertion over one measures nothing")
    }

    /// Ordering is the point, not just variety: far must come before near.
    @Test("labels still sort far to near when orthographic")
    func sortedFarToNear() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.place(residues: Array(0..<40), in: s,
                                          camera: Self.orthographic(for: s),
                                          aspect: 1.4)
        let depths = placed.map(\.depth)
        #expect(depths == depths.sorted(by: >),
                "out of order: \(depths.prefix(6))")
        #expect(Set(depths).count > 1,
                "and they must not all be equal: \(Set(depths).count) distinct")
    }

    /// **ONE NAME, ONE QUANTITY.** `placeAnnotations` always used `ndc.z`;
    /// `place(residues:)` used `clip.w`. Two producers of one struct must not
    /// mean different things by the same field, because every consumer sorts
    /// them with the same comparator.
    @Test("both label placers put the same quantity in depth")
    func placersAgree() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.place(residues: Array(0..<40), in: s,
                                          camera: Self.orthographic(for: s),
                                          aspect: 1.4)
        // **THIS ONE PASSED BEFORE THE FIX TOO, AND THAT WAS A DEFECT IN THE
        // TEST.** A bound of [0, 1] admits the constant 1 that `clip.w`
        // returned, so the assertion ran green on exactly the case it was
        // written to catch. The set check is what gives it teeth: before the
        // fix every depth was 1.0 and the whole set was `[1.0]`.
        for p in placed {
            #expect(p.depth >= 0 && p.depth <= 1,
                    "\(p.text) has depth \(p.depth), outside the [0, 1] that normalised device depth lives in")
        }
        #expect(Set(placed.map(\.depth)) != [1.0],
                "every depth is exactly 1.0, which is what an orthographic clip.w returns — this is the eye distance, not a device depth")
    }

    /// The measurement overlay shares the bug and the fix.
    @Test("measurement lines order far to near when orthographic")
    func measurementLinesOrdered() throws {
        let s = try Self.ubiquitin()
        let camera = Self.orthographic(for: s)
        var pairs: [MeasuredPair] = []
        var i = 0
        while i + 40 < s.atomCount, pairs.count < 12 {
            pairs.append(MeasuredPair(a: i, b: i + 40, value: 0, usedHydrogen: false))
            i += 37
        }
        let placed = MeasurementLines.place(pairs, in: s, camera: camera,
                                            aspect: 1.4, unit: "Å")
        #expect(placed.count > 3, "only \(placed.count) lines placed")
        let depths = placed.map(\.ndcDepth)
        #expect(depths == depths.sorted(by: >),
                "out of order: \(depths.prefix(6))")
        #expect(Set(depths).count > 1,
                "all lines share one depth — no ordering at all")
    }
}
