import Testing
import Foundation
import simd
@testable import GAWPData

@Suite("RMSF over an NMR ensemble")
struct RMSFTests {

    static func structure(_ n: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(n).cif"))
    }

    /// **`colour by RMSF` refused for needing a trajectory**, and missed the
    /// case already in the repository: `Structure.modelNumbers` is documented
    /// as "many for NMR ensembles and for a trajectory read as models", and
    /// `1d3z.cif` — the ten-model solution-NMR ubiquitin — has been
    /// committed since Phase 1.
    @Test("the ensemble yields a fluctuation per residue")
    func ensembleMeasures() throws {
        let s = try Self.structure("1d3z")
        let r = try #require(RMSF.perResidue(s))
        #expect(r.modelCount == 10, "\(r.modelCount) models")
        #expect(r.measured >= 70, "\(r.measured) residues measured")
        let range = try #require(r.range)
        // Å, and an ensemble of one protein cannot fluctuate by nanometres.
        #expect(range.min >= 0, "\(range.min)")
        #expect(range.max < 20, "\(range.max) Å is not a fluctuation")
    }

    /// **UBIQUITIN'S C-TERMINAL TAIL IS THE FLEXIBLE PART.** Residues 72–76
    /// extend away from the β-grasp core and are the segment that reaches
    /// into the E1/E2 machinery; every NMR and MD study of ubiquitin shows
    /// them as the mobile region, and 1UBQ's own B-factors rise there too.
    ///
    /// This is the check that the numbers mean something, as opposed to being
    /// internally consistent: a computation that got the core and the tail
    /// the wrong way round would still produce a tidy per-residue array.
    @Test("the C-terminal tail fluctuates more than the core")
    func tailIsFlexible() throws {
        let s = try Self.structure("1d3z")
        let r = try #require(RMSF.perResidue(s))
        func mean(_ range: Range<Int>) -> Float {
            let v = range.compactMap { i -> Float? in
                i < r.perResidue.count ? r.perResidue[i] : nil
            }
            return v.reduce(0, +) / Float(max(1, v.count))
        }
        // Residue indices, 0-based: the β-grasp core against the last five.
        let core = mean(1..<60)
        let tail = mean(71..<76)
        let why = "core \(core) Å vs tail \(tail) Å"
        // Printed so the magnitudes are on the record: an NMR ensemble's
        // core sits at a few tenths of an Ångström and its flexible tail at
        // around one, which is what 1D3Z's own deposition describes.
        print("RMSF  \(why)")
        #expect(tail > core, "\(why)")
        // And by a real margin, not noise.
        #expect(tail > core * 1.5, "\(why)")
    }

    /// A single-model structure has nothing to fluctuate between, and must
    /// say nil rather than returning zeros — a figure coloured entirely at
    /// RMSF 0 would assert a rigid protein.
    @Test("one model is not an ensemble")
    func oneModelIsNil() throws {
        let s = try Self.structure("1ubq")
        #expect(RMSF.perResidue(s) == nil)
    }
}

@Suite("Is 1D3Z deposited superposed?")
struct EnsembleFrameTests {

    /// **A core RMSF of 1.07 Å is high for a well-defined NMR core**, which
    /// is usually 0.3–0.5 Å. Either ubiquitin's β-grasp really is that
    /// mobile — it is not — or the deposited models carry a residual
    /// rigid-body offset, and the fluctuation is measuring that too.
    ///
    /// This asks the file rather than assuming either way: if the models are
    /// already in a common frame, their CENTROIDS coincide.
    @Test("the models' centroids tell us")
    func centroidSpread() throws {
        let s = try RMSFTests.structure("1d3z")
        var byModel: [Int32: (SIMD3<Float>, Int)] = [:]
        for i in 0..<s.atomCount {
            let m = s.atoms.modelNumber[i]
            let p = SIMD3<Float>(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            let cur = byModel[m] ?? (SIMD3<Float>(repeating: 0), 0)
            byModel[m] = (cur.0 + p, cur.1 + 1)
        }
        let centroids = byModel.values.map { $0.0 / Float($0.1) }
        var mean = SIMD3<Float>(repeating: 0)
        for c in centroids { mean += c }
        mean /= Float(centroids.count)
        var worst: Float = 0
        for c in centroids { worst = max(worst, simd_length(c - mean)) }
        print("centroid spread \(worst) Å over \(centroids.count) models")
        // A deposited NMR ensemble is conventionally superposed, so the
        // centroids should sit within a fraction of an Ångström. If they do,
        // the 1.07 Å core is real conformational spread and superposing
        // again would change nothing worth changing.
        #expect(worst < 1.0, "centroids are \(worst) Å apart")
    }
}
