import Testing
import Foundation
@testable import GAWPData

/// **THE ONE SUBSTANTIVE CLAIM ABOUT THE MAP FIXTURE, CHECKED — 2026-12-20.**
///
/// `BENCHMARKS.md` says of `fixtures/maps/1crn_calc.ccp4`: *"computed from
/// 1CRN's own coordinates with per-element electron counts, so the three
/// disulphide sulphurs are the strongest peaks and it behaves like density
/// rather than a uniform blob."* Every number downstream — the RSCC over 46
/// residues, the >90% positive and <50% negative controls — rests on that
/// sentence, and nothing asserted it. `MapFileTests` checks the sample count
/// matches the grid, which a substituted map of any size would also satisfy.
///
/// **This fixture cannot be regenerated.** There is no `make-*-fixture.py`
/// for it, and the prose does not pin the Gaussian width, so a generator
/// written from the description would produce a DIFFERENT map and silently
/// invalidate those recorded numbers. What can be done is to make the
/// committed bytes answer for the description, so a substitution fails here
/// rather than quietly changing what the controls mean.
@Suite("The map fixture is the one the record describes")
struct MapFixtureProvenanceTests {

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/maps/\(name)")
    }

    static func crambin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1crn.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The shape the record states, so a map of another size cannot stand in.
    @Test("the grid and cell are the ones on record")
    func gridAndCell() throws {
        let m = try MapReader().read(contentsOf: Self.fixture("1crn_calc.ccp4"))
        #expect(m.columns == 36 && m.rows == 30 && m.sections == 36,
                "grid is \(m.columns)×\(m.rows)×\(m.sections), record says 36×30×36")
        #expect(abs(m.cellLengths.a - 36) < 0.01
                && abs(m.cellLengths.b - 30) < 0.01
                && abs(m.cellLengths.c - 36) < 0.01,
                "cell is \(m.cellLengths), record says 36×30×36 Å")
        #expect(abs(m.cellAngles.alpha - 90) < 0.01,
                "the record describes an orthogonal cell")
    }

    /// **THE CLAIM ITSELF.** The strongest point in the map must sit on a
    /// SULPHUR. Measured: 0.79 Å from the SG of Cys 40, whose partner Cys 3
    /// is the next-nearest atom at 2.06 Å — one of crambin's three
    /// disulphide bridges.
    @Test("the strongest peak is a disulphide sulphur")
    func strongestPeakIsSulphur() throws {
        let m = try MapReader().read(contentsOf: Self.fixture("1crn_calc.ccp4"))
        let s = try Self.crambin()
        guard let peak = m.samples.indices.max(by: {
            m.samples[$0] < m.samples[$1]
        }) else { Issue.record("the map has no samples"); return }
        let point = Self.cartesian(of: peak, in: m)

        var nearest = (element: Int32(0), distance: Float.greatestFiniteMagnitude)
        for i in 0..<s.atoms.x.count {
            let dx = s.atoms.x[i] - point.0
            let dy = s.atoms.y[i] - point.1
            let dz = s.atoms.z[i] - point.2
            let d = (dx * dx + dy * dy + dz * dz).squareRoot()
            if d < nearest.distance {
                nearest = (Int32(s.atoms.elementZ[i]), d)
            }
        }
        #expect(nearest.element == 16,
                "the nearest atom to the peak is element \(nearest.element), not sulphur")
        #expect(nearest.distance < 1.5,
                "the peak is \(nearest.distance) Å from any atom")
    }

    /// **AND THE CONTROL THAT MAKES IT MEAN SOMETHING.** "Behaves like
    /// density rather than a uniform blob" is only a claim if a blob would
    /// fail it.
    ///
    /// **THE FIRST THRESHOLD HERE WAS INVENTED AND IT FAILED.** Sulphur
    /// carries 16 electrons to carbon's 6, so 1.5× looked conservative; the
    /// measured ratio is **1.233**, and the test was right to reject my
    /// guess. The density at an atom's centre is the SUM of every nearby
    /// atom's contribution, not that atom's alone — a backbone α-carbon has
    /// N, C, O and CB around it — so peak height was never going to track Z
    /// on its own. The number now comes from the map.
    ///
    /// Measured over 1CRN: sulphur mean **18.55** (n=6, 14.77–21.07),
    /// α-carbon mean **15.04** (n=46, 10.11–17.50), every other atom
    /// **12.41** (n=275). A uniform map gives one value for all three and a
    /// ratio of exactly 1.000.
    ///
    /// Note what is NOT asserted: every sulphur above every α-carbon is
    /// FALSE here — the weakest sulphur reads 14.77 against the strongest
    /// α-carbon's 17.50 — because environment outweighs element atom by
    /// atom. The ordering holds in the means, and that is the claim.
    @Test("sulphur outweighs carbon, as electron counts require")
    func sulphurOutweighsCarbon() throws {
        let m = try MapReader().read(contentsOf: Self.fixture("1crn_calc.ccp4"))
        let s = try Self.crambin()
        var sulphur: [Float] = [], alpha: [Float] = [], rest: [Float] = []
        for i in 0..<s.atoms.x.count {
            let v = Self.sample(m, atX: s.atoms.x[i],
                                y: s.atoms.y[i], z: s.atoms.z[i])
            // **A NAME IS A LOOKUP, NOT AN INDEX** — `atomNames[i]` asks
            // "what is the i-th distinct name", which `StructureFactsTests`
            // records as having given two tests a plausible wrong answer.
            let name = s.atomNames[Int(s.atoms.nameID[i])]
                .trimmingCharacters(in: .whitespaces)
            if s.atoms.elementZ[i] == 16 { sulphur.append(v) }
            else if name == "CA" { alpha.append(v) }
            else { rest.append(v) }
        }
        #expect(sulphur.count == 6,
                "crambin has six cysteine sulphurs, found \(sulphur.count)")
        #expect(alpha.count == 46,
                "crambin has 46 residues, found \(alpha.count) α-carbons")
        let sMean = sulphur.reduce(0, +) / Float(sulphur.count)
        let cMean = alpha.reduce(0, +) / Float(alpha.count)
        let rMean = rest.reduce(0, +) / Float(rest.count)
        #expect(sMean > cMean * 1.15,
                "sulphur \(sMean) vs α-carbon \(cMean) — ratio under 1.15")
        #expect(cMean > rMean,
                "α-carbon \(cMean) is not above the rest \(rMean)")
    }

    // MARK: - grid arithmetic, for an orthogonal cell only

    static func cartesian(of index: Int, in m: VolumeMap)
        -> (Float, Float, Float) {
        let col = index % m.columns
        let row = (index / m.columns) % m.rows
        let sec = index / (m.columns * m.rows)
        return (Float(col + m.origin.col) * m.cellLengths.a
                    / Float(m.gridSampling.x),
                Float(row + m.origin.row) * m.cellLengths.b
                    / Float(m.gridSampling.y),
                Float(sec + m.origin.sec) * m.cellLengths.c
                    / Float(m.gridSampling.z))
    }

    static func sample(_ m: VolumeMap, atX x: Float, y: Float, z: Float)
        -> Float {
        let c = Int((x * Float(m.gridSampling.x) / m.cellLengths.a).rounded())
            - m.origin.col
        let r = Int((y * Float(m.gridSampling.y) / m.cellLengths.b).rounded())
            - m.origin.row
        let s = Int((z * Float(m.gridSampling.z) / m.cellLengths.c).rounded())
            - m.origin.sec
        guard c >= 0, c < m.columns, r >= 0, r < m.rows,
              s >= 0, s < m.sections else { return 0 }
        return m.samples[(s * m.rows + r) * m.columns + c]
    }
}
