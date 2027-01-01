import Testing
import Foundation
import simd
@testable import GAWPData

private func fx(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

/// The volume inside a molecular surface, against numbers that do not
/// come from the code under test: a sphere's formula, the additivity of
/// two spheres too far apart to share a probe, and the volume per dalton
/// of a folded protein.
@Suite("the volume a molecular surface encloses")
struct MolecularVolumeTests {
    /// 4/3·π·1.7³, worked by hand: 1.7³ = 4.913; × 4.18879 = 20.580.
    static let carbon = 20.580

    @Test("a lone atom is its own sphere, and the probe adds nothing to it")
    func oneAtom() throws {
        let v = try #require(MolecularVolume.compute(
            positions: [SIMD3(0.13, -0.21, 0.07)], radii: [1.7]))
        #expect(abs(v.vanDerWaals - Self.carbon) / Self.carbon < 0.03,
                "van der Waals \(v.vanDerWaals) against \(Self.carbon)")
        #expect(abs(v.excluded - Self.carbon) / Self.carbon < 0.05,
                "excluded \(v.excluded) against \(Self.carbon)")
        #expect(v.spacing == 0.25, "the spacing asked for was not used: \(v.spacing)")
    }

    @Test("two atoms a probe can pass between are two spheres")
    func farApart() throws {
        // Centres 7.0 Å apart: 3.6 Å between the spheres, and the probe
        // is 2.8 Å across.
        let v = try #require(MolecularVolume.compute(
            positions: [SIMD3(0, 0, 0), SIMD3(7.0, 0, 0)], radii: [1.7, 1.7]))
        #expect(abs(v.excluded - 2 * Self.carbon) / (2 * Self.carbon) < 0.05,
                "\(v.excluded) against \(2 * Self.carbon)")
    }

    /// Two carbons 5.0 Å apart, 1.6 Å between the spheres: no water
    /// fits, so the surface bridges the gap.
    ///
    /// **42.85 Å³, AND NOT FROM THIS CODE.** Worked a different way in
    /// numpy on 2027-01-01: 400,000 Fibonacci points on each expanded
    /// sphere, kept where outside the other, as the probe centres; sample
    /// points every 0.04 Å tested against that cloud with a k-d tree.
    /// 42.905 at 0.06 Å and 42.823 at 0.04 Å, against two spheres'
    /// 41.159. The first figure written in this test was "8% more than
    /// two spheres", a guess, and the code was right where it was wrong.
    static let neck = 42.85

    @Test("two atoms a probe cannot pass between enclose the neck as well")
    func neck() throws {
        let v = try #require(MolecularVolume.compute(
            positions: [SIMD3(0, 0, 0), SIMD3(5.0, 0, 0)], radii: [1.7, 1.7]))
        #expect(abs(v.vanDerWaals - 2 * Self.carbon) / (2 * Self.carbon) < 0.03,
                "\(v.vanDerWaals)")
        #expect(abs(v.excluded - Self.neck) / Self.neck < 0.02,
                "\(v.excluded) against \(Self.neck)")
        #expect(v.excluded > 2 * Self.carbon * 1.025,
                "no neck: \(v.excluded) against two spheres' \(2 * Self.carbon)")
    }

    @Test("overlapping spheres are counted once")
    func overlap() throws {
        // The same atom twice is one atom.
        let v = try #require(MolecularVolume.compute(
            positions: [SIMD3(0, 0, 0), SIMD3(0, 0, 0)], radii: [1.7, 1.7]))
        #expect(abs(v.vanDerWaals - Self.carbon) / Self.carbon < 0.03,
                "\(v.vanDerWaals)")
    }

    /// Crambin is 4,730 Da. A folded protein's partial specific volume
    /// is about 0.73 cm³/g, which is 1.21 Å³ per dalton: 5,700 Å³. The
    /// solvent-excluded volume of a small protein sits within a fifth of
    /// that, and its van der Waals volume is smaller than either.
    @Test("crambin is about what its mass says, and more than its spheres")
    func crambin() throws {
        let s = try fx("1crn.cif")
        let v = try #require(MolecularVolume.compute(
            s, atoms: Array(0..<s.atomCount), spacing: 0.5))
        #expect((4_600...6_900).contains(v.excluded), "\(v.excluded) Å³")
        #expect(v.vanDerWaals < v.excluded * 0.95,
                "\(v.vanDerWaals) against \(v.excluded)")
        #expect(v.vanDerWaals > v.excluded * 0.6,
                "\(v.vanDerWaals) against \(v.excluded)")
    }

    @Test("a finer grid gives nearly the same answer")
    func converged() throws {
        // The first hundred atoms of crambin: enough crevices to matter,
        // few enough cells that a 0.25 Å grid is quick unoptimised.
        let s = try fx("1crn.cif")
        let atoms = Array(0..<100)
        let coarse = try #require(MolecularVolume.compute(s, atoms: atoms, spacing: 0.5))
        let fine = try #require(MolecularVolume.compute(s, atoms: atoms, spacing: 0.25))
        #expect(abs(coarse.excluded - fine.excluded) / fine.excluded < 0.03,
                "\(coarse.excluded) at 0.5 Å, \(fine.excluded) at 0.25 Å")
    }

    @Test("no atoms is no answer, not zero")
    func nothing() {
        #expect(MolecularVolume.compute(positions: [], radii: []) == nil)
        #expect(MolecularVolume.compute(positions: [SIMD3(0, 0, 0)],
                                        radii: []) == nil)
    }

    @Test("a grid too large for the budget is made coarser, and says so")
    func budget() throws {
        // Two atoms 400 Å apart, and a budget of two hundred thousand cells.
        let v = try #require(MolecularVolume.compute(
            positions: [SIMD3(0, 0, 0), SIMD3(400, 400, 400)],
            radii: [1.7, 1.7], budget: 200_000))
        #expect(v.spacing > 0.25, "\(v.spacing)")
    }
}
