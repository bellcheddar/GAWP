import Testing
import Foundation
import simd
import GAWPGrammar
@testable import GAWPData

@Suite("Task 4.6 — density support, against a real map")
struct DensitySupportWiringTests {

    /// The fixture is a CCP4 map **computed from 1CRN's own coordinates**,
    /// generated offline and committed (R7: no network in tests). Electron
    /// counts per element, so it looks like density rather than a uniform
    /// blob — the sulphurs in crambin's three disulphides are the strongest
    /// peaks, which is what makes it a usable positive control.
    @Test("the committed map reads")
    func mapReads() throws {
        let map = try DensitySupportWiringTests.map()
        #expect(map.columns == 36 && map.rows == 30 && map.sections == 36,
                "\(map.columns)×\(map.rows)×\(map.sections)")
        #expect(map.sigma > 0, "a map with no variance is not density")
    }

    /// **The positive control.** A map calculated from a structure must
    /// support that structure's own residues — if RSCC against its own
    /// density is not high, the sampling or the frame is wrong, and every
    /// later judgement built on it would be wrong quietly.
    @Test("a structure is well supported by its own density")
    func ownDensitySupports() throws {
        let s = try DensitySupportWiringTests.structure("1crn")
        let map = try DensitySupportWiringTests.map()
        let support = DensitySupport.perResidue(
            structure: s,
            observed: { map.value(at: $0) },
            calculated: { DensitySupportWiringTests.calculated(at: $0, in: s) })
        let reliable = support.filter { $0.isReliable }
        #expect(reliable.count > 30, "\(reliable.count) reliable residues")
        // `wellSupported` returns Bool? — nil for an unreliable residue,
        // because "too few samples to say" is not the same answer as "not
        // supported". Filtered to the ones it will commit to.
        let supported = reliable.filter {
            DensitySupport.wellSupported($0, DensitySupportCriteria()) == true
        }
        let fraction = Double(supported.count) / Double(reliable.count)
        let why = "only \(supported.count)/\(reliable.count) residues are "
                + "supported by density computed from their own coordinates"
        #expect(fraction > 0.9, "\(why)")
    }

    /// **The negative control, which is the one that matters.** A test that
    /// only ever sees agreement cannot tell a working correlation from a
    /// function that returns 1. Density sampled somewhere else must NOT
    /// support these residues.
    @Test("density from elsewhere does not support a residue")
    func wrongDensityDoesNotSupport() throws {
        let s = try DensitySupportWiringTests.structure("1crn")
        let map = try DensitySupportWiringTests.map()
        // Offset the sampling by 6 Å: far enough to be a different part of
        // the molecule, close enough to still be inside the map.
        let support = DensitySupport.perResidue(
            structure: s,
            observed: { map.value(at: $0 + SIMD3<Float>(6, 6, 6)) },
            calculated: { DensitySupportWiringTests.calculated(at: $0, in: s) })
        let reliable = support.filter { $0.isReliable }
        let supported = reliable.filter {
            DensitySupport.wellSupported($0, DensitySupportCriteria()) == true
        }
        let fraction = Double(supported.count) / Double(max(reliable.count, 1))
        let why = "\(supported.count)/\(reliable.count) residues were "
                + "'supported' by density taken 6 Å away — the correlation "
                + "is not discriminating"
        #expect(fraction < 0.5, "\(why)")
    }

    /// Calculated density from the structure itself, the same Gaussian form
    /// the fixture was generated with.
    static func calculated(at p: SIMD3<Float>, in s: Structure) -> Float? {
        var sum: Float = 0
        for i in 0..<s.atomCount {
            let d = SIMD3<Float>(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i]) - p
            let d2 = simd_length_squared(d)
            guard d2 < 12.25 else { continue }
            sum += 6.0 * exp(-d2 / 2.42)
        }
        return sum
    }

    static func map() throws -> VolumeMap {
        try MapReader().read(contentsOf: root
            .appendingPathComponent("fixtures/maps/1crn_calc.ccp4"))
    }

    static func structure(_ name: String) throws -> Structure {
        try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}

@Suite("Task 4.6 acceptance — the selection works")
struct DensitySelectionTests {

    /// **Task 4.6's acceptance verbatim: `select residues not well supported
    /// by density` works.**
    ///
    /// It parsed since Phase 1 and threw `unsupportedFilter` at resolution.
    /// The reason it could not work is worth naming: `VolumeMap` could be
    /// READ and not SAMPLED — `DensitySupport.perResidue` takes `observed:`
    /// as a closure and nothing could supply it, so a correlation function, a
    /// criteria struct and a map reader sat in the repository with no way to
    /// connect them.
    @Test("the filter selects against a real map")
    func filterSelects() throws {
        let s = try DensitySupportWiringTests.structure("1crn")
        let map = try DensitySupportWiringTests.map()
        var engine = SelectionEngine(structure: s)
        engine.densitySupport = DensitySupport.perResidue(
            structure: s,
            observed: { map.value(at: $0) },
            calculated: { DensitySupportWiringTests.calculated(at: $0, in: s) })

        let supported = try engine.resolve(
            Canon.parse("select residues well supported by density").object!)
        let not = try engine.resolve(
            Canon.parse("select residues not well supported by density").object!)

        #expect(supported.count > 0, "nothing is supported by its own density")
        // The two are disjoint, and neither contains the residues that had
        // too few samples to judge.
        #expect(supported.count + not.count <= s.atomCount,
                "\(supported.count) + \(not.count) > \(s.atomCount)")
        let why = "\(supported.count) supported vs \(not.count) not, against "
                + "a map computed from these very coordinates"
        #expect(supported.count > not.count, "\(why)")
    }

    /// **Without a map the filter REFUSES.** An empty selection would read as
    /// "every residue is well supported" — the most reassuring possible wrong
    /// answer, about the one thing a reviewer is checking.
    @Test("with no map loaded the filter is loud")
    func noMapIsLoud() throws {
        let s = try DensitySupportWiringTests.structure("1crn")
        let engine = SelectionEngine(structure: s)
        let object = try Canon.parse(
            "select residues not well supported by density").object!
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(object)
        }
        // And the message says to load a map rather than implying the feature
        // is missing — the two need different actions from the user.
        let text = "\(SelectionError.needsDensityMap("x"))"
        #expect(text.contains("needs a density map"), "\(text)")
    }
}
