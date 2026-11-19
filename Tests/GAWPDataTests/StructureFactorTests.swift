import Testing
import Foundation
import simd
@testable import GAWPData

@Suite("Task 4.4 — MTZ to map")
struct StructureFactorTests {

    /// **The round trip that proves the transform, not just that it runs.**
    ///
    /// A single reflection (1,0,0) with phase 0 must produce a cosine wave
    /// along x with exactly one period across the cell, and flat along y and
    /// z. If the transform has h and l swapped, or degrees taken as radians,
    /// or the sign of the phase wrong, this fails — and none of those would
    /// be visible in a map of real data, which looks plausible however it is
    /// wrong.
    @Test("one reflection is one cosine wave")
    func singleReflectionIsACosine() throws {
        let map = try StructureFactors.transform(
            reflections: [(h: 1, k: 0, l: 0, amplitude: 100, phase: 0)],
            cell: (10, 10, 10), sampling: (x: 20, y: 20, z: 20))

        func at(_ i: Int, _ j: Int, _ k: Int) -> Float {
            map.samples[(k * 20 + j) * 20 + i]
        }
        // One period along x: maximum at x=0, minimum at x=½.
        #expect(at(0, 0, 0) > 0, "\(at(0, 0, 0))")
        #expect(at(10, 0, 0) < 0, "\(at(10, 0, 0))")
        #expect(abs(at(5, 0, 0)) < abs(at(0, 0, 0)) * 0.01,
                "a quarter period should be ~0, got \(at(5, 0, 0))")
        // Flat along y and z: the wave is in x alone.
        #expect(abs(at(0, 7, 13) - at(0, 0, 0)) < 1e-4,
                "\(at(0, 7, 13)) vs \(at(0, 0, 0))")
    }

    /// **The phase is in DEGREES, as an MTZ stores it.** A phase of 180°
    /// inverts the wave; taking degrees as radians would leave it almost
    /// unmoved, which on real data looks like density.
    @Test("a 180 degree phase inverts the wave")
    func phaseIsDegrees() throws {
        func peak(_ phase: Float) throws -> Float {
            let m = try StructureFactors.transform(
                reflections: [(h: 1, k: 0, l: 0, amplitude: 100,
                               phase: phase)],
                cell: (10, 10, 10), sampling: (x: 20, y: 20, z: 20))
            return m.samples[0]
        }
        let zero = try peak(0), half = try peak(180)
        #expect(zero > 0 && half < 0, "\(zero) then \(half)")
        #expect(abs(zero + half) < abs(zero) * 0.01,
                "180° should negate exactly: \(zero) vs \(half)")
    }

    /// **It refuses rather than appearing to hang.** This is a direct
    /// summation, O(reflections × voxels), where an FFT is O(n log n). An
    /// ordinary 1.5 Å dataset on a 200³ grid is 1.6 × 10¹² terms — hours. A
    /// function that silently takes four hours is worse than one that says it
    /// cannot.
    @Test("a real-sized problem is refused, with the reason")
    func refusesRealSizedProblems() {
        let many = (0..<200_000).map {
            (h: $0 % 50, k: $0 / 50 % 50, l: $0 / 2500,
             amplitude: Float(10), phase: Float(0))
        }
        #expect(throws: StructureFactors.Failure.self) {
            _ = try StructureFactors.transform(
                reflections: many, cell: (100, 100, 100),
                sampling: (x: 200, y: 200, z: 200))
        }
        let text = "\(StructureFactors.Failure.tooLarge(terms: 10, limit: 5))"
        #expect(text.contains("DIRECT summation"), "\(text)")
        #expect(text.contains("needs an FFT"), "\(text)")
    }

    /// The whole chain, from the committed MTZ: read → detect → transform →
    /// a map that can be sampled. Each link existed; none of them met.
    @Test("an MTZ becomes a samplable map")
    func mtzBecomesAMap() throws {
        let data = try MTZReaderTests.data()
        let file = try MTZReader().read(data)
        let rows = try MTZReader().reflections(
            data, columns: file.columns.count, count: file.reflectionCount)
        let pairing = try MTZColumnDetector.detect(in: file, wanting: .twoFoFc)
        let reflections = StructureFactors.reflections(
            from: rows, columns: file.columns, pairing: pairing)
        #expect(reflections.count > 1000, "\(reflections.count)")

        let map = try StructureFactors.transform(
            reflections: reflections,
            cell: file.cellLengths,
            sampling: (x: 30, y: 16, z: 18))
        #expect(map.sigma > 0, "a transformed map with no variance")
        // And it samples, which is what 4.6 needs of it.
        let v = map.value(at: SIMD3<Float>(5, 5, 5))
        #expect(v != nil, "the transformed map cannot be sampled")
    }

    /// A missing amplitude is **not** a zero one. MTZ writes absent values as
    /// NaN, and treating them as zero puts a hole in the map where there is
    /// simply no measurement.
    @Test("absent reflections are dropped, not zeroed")
    func absentAreDropped() {
        let columns = [MTZColumn(label: "H", type: "H"),
                       MTZColumn(label: "K", type: "H"),
                       MTZColumn(label: "L", type: "H"),
                       MTZColumn(label: "FWT", type: "F"),
                       MTZColumn(label: "PHWT", type: "P")]
        let rows: [[Float]] = [[1, 0, 0, 100, 0],
                               [2, 0, 0, .nan, 0],
                               [3, 0, 0, 0, 0]]
        let pairing = ColumnPairing(amplitude: "FWT", phase: "PHWT",
                                    kind: .twoFoFc, convention: "test")
        let out = StructureFactors.reflections(from: rows, columns: columns,
                                               pairing: pairing)
        #expect(out.count == 1, "\(out.count) — NaN or zero was kept")
        #expect(out[0].h == 1, "\(out[0].h)")
    }
}
