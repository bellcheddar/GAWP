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
/// **WHICH OF THESE THE PRODUCT CALLS — COUNTED TWICE, BECAUSE THE FIRST
/// COUNT WAS WRONG.** On 2026-12-20 I reported `place(residues:)` as having
/// **0 callers** and put its deletion to Marc on that basis. He agreed, I
/// deleted it, and the build broke on `GAWPApp.swift:18008`, which calls it.
///
/// The grep said `place(residues:`, and the call site reads
///
///     let placed = ViewportLabels.place(
///         residues: residues, in: structure,
///
/// so `place(` and `residues:` are on DIFFERENT LINES and no line-based
/// pattern could ever match it. Re-counted by joining each file and
/// stripping comments first:
///
/// | placer | callers | called from | serves |
/// |---|---|---|---|
/// | `ViewportLabels.place(residues:)` | 1 | `GAWPApp` | the live viewport |
/// | `ViewportLabels.placeAnnotations` | 2 | `GAWPApp` | the live viewport |
/// | `MeasurementLines.place` | 3 | `ExecuteScript`, `GAWPApp` | both |
/// | `LabelRenderer.place` | 2 | `ExecuteScript` | exported figures |
///
/// **That is the whole explanation, and it is not a duplicate.**
/// `ViewportLabels` draws labels on screen in the app; `LabelRenderer` draws
/// them into exported figures. Two placers, two destinations. The pixel diff
/// that read **0 of 1,104,250** was taken on an EXPORTED figure, which never
/// touches `ViewportLabels` — so it measured the wrong surface and I read its
/// zero as "nothing calls this" rather than "exports do not". The depth fix
/// in `place(residues:)` is live, and it is the app's own on-screen residue
/// labels that it fixed.
///
/// **The one that mattered for exports is the measurement overlay**, whose
/// sort really did run on the constant 1 in every exported figure, so its
/// lines composited in arbitrary order. Measured: re-rendering 1ATP's 22
/// hydrogen bonds moves **256 pixels** where two renders of one binary move
/// 1. `measurementLinesOrdered` below covers that path.
///
/// **ONE LOOSE END IS CLOSED, THE OTHER WAS NOT A LOOSE END.** Marc ruled on
/// both on 2026-12-20. `LabelRenderer.Placed.depth` — set on every exported
/// label, read by no code, and identically 1 under the orthographic
/// projection — is **deleted**; the compiler confirmed nothing read it.
/// `place(residues:)` **stays**, because the evidence I gave for deleting it
/// was wrong, and a decision taken on wrong evidence is not a decision.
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

    /// **A LABEL AT A POINT LANDS WHERE A RESIDUE'S LABEL WOULD.** The
    /// app's overlay draws both kinds in one pass — a residue's name, and
    /// since 2026-12-30 an atom's element, a chain, or the author's own
    /// words (`LabelContent`). Two projections would put them in two
    /// coordinate systems. Given a residue's own anchor as the point,
    /// `place(points:)` has to return the place `place(residues:)` does.
    @Test("a label at a point is projected as a residue's label is")
    func pointsProjectAsResiduesDo() throws {
        let s = try Self.ubiquitin()
        let camera = Self.orthographic(for: s)
        let residues = [3, 17, 40]
        let byResidue = ViewportLabels.place(residues: residues, in: s,
                                             camera: camera, aspect: 1.6)
        #expect(byResidue.count == residues.count, "the control")
        let caID = ViewportLabels.alphaCarbonID(in: s)
        for r in residues {
            let anchor = try #require(
                ViewportLabels.anchor(of: r, in: s, caID: caID))
            let byPoint = ViewportLabels.place(
                points: [(anchor, "own words")], camera: camera, aspect: 1.6)
            let a = try #require(byPoint.first)
            let b = try #require(byResidue.first { $0.residue == r })
            #expect(abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9,
                    "residue \(r): \(a.x),\(a.y) against \(b.x),\(b.y)")
            #expect(abs(a.depth - b.depth) < 1e-9)
            #expect(a.text == "own words")
            // No residue has a negative index, so a view keyed on it
            // cannot mistake one kind for the other.
            #expect(a.residue < 0)
        }
        // Behind the camera is not drawn, and nothing is not an error.
        #expect(ViewportLabels.place(points: [], camera: camera,
                                     aspect: 1.6).isEmpty)
    }
}
