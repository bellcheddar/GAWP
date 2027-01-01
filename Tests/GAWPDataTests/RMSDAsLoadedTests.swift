import Testing
import simd
@testable import GAWPData

/// 2027-01-01. “Measure the RMSD without fitting” was answered with the
/// RMSD after the best fit, which for two files in different frames is a
/// different number by two orders of magnitude: 1D3Z against 1UBQ is
/// 0.52 Å fitted and 115 Å as loaded.
@Suite("a comparison also says how far apart the two are as loaded")
struct RMSDAsLoadedTests {

    /// A copy moved by (3, 4, 12) and not turned: every atom is 13 Å from
    /// where it was, so the RMSD as loaded is 13 and the fitted one is 0.
    @Test("a copy shifted 13 Å is 13 Å away as loaded, and 0 fitted")
    func shifted() throws {
        let original = try SuperpositionRotationTests.st("1ubq.cif")
        let moved = try SuperpositionRotationTests.transformed(
            original, by: Transform(rotation: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                                    translation: SIMD3(3, 4, 12)))
        let a = try Aligner.align(mobile: moved, to: original,
                                  frozen: "2027-01-01")
        #expect(abs(a.rmsdAsLoaded - 13) < 1e-3, "\(a.rmsdAsLoaded)")
        #expect(a.rmsd < 1e-3, "\(a.rmsd)")
        #expect(a.asLoadedClause == "as loaded, without fitting: 13.00 Å")
    }

    @Test("a structure against itself is 0 both ways")
    func itself() throws {
        let s = try SuperpositionRotationTests.st("1ubq.cif")
        let a = try Aligner.align(mobile: s, to: s, frozen: "2027-01-01")
        #expect(a.rmsdAsLoaded == 0 && a.rmsd < 1e-4)
    }

    /// The fit can only make it smaller.
    @Test("the fitted number is never the larger")
    func ordered() throws {
        let a = try Aligner.align(
            mobile: try SuperpositionRotationTests.st("1ubi.cif"),
            to: try SuperpositionRotationTests.st("1ubq.cif"),
            frozen: "2027-01-01")
        #expect(a.rmsd <= a.rmsdAsLoaded + 1e-4,
                "\(a.rmsd) fitted against \(a.rmsdAsLoaded) as loaded")
    }
}
