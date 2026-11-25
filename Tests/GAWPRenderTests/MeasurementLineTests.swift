// MeasurementLineTests.swift — INTERFACE.md open item 8.
import Testing
import simd
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("measurements are placed to be drawn")
struct MeasurementLineTests {

    static func fixture() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1crn.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// **A MEASUREMENT PRODUCED A NUMBER AND NOTHING IN THE FIGURE.** Two
    /// types already expected this and nothing consumed either.
    @Test("a pair becomes a line with both ends and a value")
    func pairBecomesALine() throws {
        let s = try Self.fixture()
        var c = Camera()
        c.frame(points: Camera.spheres(of: Array(0..<s.atomCount), in: s),
                aspect: 1.6)
        let pairs = [MeasuredPair(a: 0, b: 50, value: 12.345,
                                  usedHydrogen: false)]
        let placed = MeasurementLines.place(pairs, in: s, camera: c,
                                            aspect: 1.6)
        let line = try #require(placed.first, "no line was placed")
        #expect(line.text == "12.35 Å", "text: \(line.text)")
        // Both ends on screen, and not the same point.
        #expect(line.ax != line.bx || line.ay != line.by,
                "the line has no length")
        for v in [line.ax, line.ay, line.bx, line.by] {
            #expect(v > -1 && v < 2, "an end projected off to \(v)")
        }
    }

    /// **A PAIR BEHIND THE CAMERA IS DROPPED, NOT FLIPPED.** The
    /// perspective divide sends such a point to the opposite side, so the
    /// line would cross the viewport to somewhere it does not go — a drawn
    /// measurement that is simply wrong, which is worse than none.
    @Test("an atom behind the camera places no line")
    func behindTheCameraIsDropped() throws {
        let s = try Self.fixture()
        var c = Camera()
        c.target = .zero
        c.distance = 2          // inside the molecule, so much is behind
        let all = (0..<s.atomCount).map {
            MeasuredPair(a: 0, b: $0, value: 1, usedHydrogen: false)
        }
        let placed = MeasurementLines.place(all, in: s, camera: c, aspect: 1.6)
        #expect(placed.count < all.count,
                "nothing was dropped, so a point behind the camera was drawn")
    }

    /// Nearest last, so a close measurement lands on top of a far one —
    /// the rule the residue labels already follow.
    @Test("lines are ordered far to near")
    func farToNear() throws {
        let s = try Self.fixture()
        var c = Camera()
        c.frame(points: Camera.spheres(of: Array(0..<s.atomCount), in: s),
                aspect: 1.6)
        let pairs = (0..<20).map {
            MeasuredPair(a: $0, b: $0 + 40, value: Float($0),
                         usedHydrogen: false)
        }
        let placed = MeasurementLines.place(pairs, in: s, camera: c,
                                            aspect: 1.6)
        for (a, b) in zip(placed, placed.dropFirst()) {
            #expect(a.depth >= b.depth,
                    "out of order: \(a.depth) before \(b.depth)")
        }
    }

    /// The precision a crystallographer writes, not the precision a Float
    /// can hold. An angle is one decimal and carries its degree sign.
    @Test("a value is formatted for a figure")
    func formatting() {
        #expect(MeasurementLines.format(27.4719, unit: "Å") == "27.47 Å")
        #expect(MeasurementLines.format(109.4712, unit: "°") == "109.5°")
    }
}

@Suite("a measurement with no atom pair is still drawn")
struct CentroidMeasurementTests {

    /// **THE COMMONEST MEASUREMENT CARRIES NO ATOM PAIR.**
    ///
    /// `distance` works between CENTROIDS whenever either side is more
    /// than one atom, which is what "the distance between the ligand and
    /// the site" has to mean. Measured in the app: `measure the distance
    /// between residue 10 of chain A and residue 30 of chain A` reported
    /// one result with ZERO pairs — so the first version of the overlay,
    /// which took `pairs`, drew nothing for it.
    @Test("a centroid distance places a line from its endpoints")
    func centroidDistanceDraws() throws {
        let s = try MeasurementLineTests.fixture()
        var c = Camera()
        c.frame(points: Camera.spheres(of: Array(0..<s.atomCount), in: s),
                aspect: 1.6)
        let a = Selection(universe: s.atomCount, atoms: [0, 1, 2])
        let b = Selection(universe: s.atomCount, atoms: [60, 61, 62])
        let r = Measure.distance(s, from: a, to: b)
        #expect(r.pairs.isEmpty, "this case is supposed to have no pairs")
        #expect(r.endpoints.count == 2,
                "the two centroids were thrown away again")
        let placed = MeasurementLines.place([r], in: s, camera: c,
                                            aspect: 1.6)
        #expect(placed.count == 1, "placed \(placed.count) lines, wanted 1")
        let line = try #require(placed.first)
        #expect(line.text.hasSuffix(" Å"), "text: \(line.text)")
    }

    /// A measurement that is not between two places — a radius of
    /// gyration — has no endpoints and draws no line, rather than a line
    /// from the origin to somewhere.
    @Test("a scalar with no two places draws nothing")
    func scalarDrawsNothing() throws {
        let s = try MeasurementLineTests.fixture()
        var c = Camera()
        c.frame(points: Camera.spheres(of: Array(0..<s.atomCount), in: s),
                aspect: 1.6)
        let sel = Selection(universe: s.atomCount, atoms: 0..<40)
        let r = Measure.radiusOfGyration(s, of: sel)
        #expect(r.endpoints.isEmpty)
        #expect(MeasurementLines.place([r], in: s, camera: c,
                                       aspect: 1.6).isEmpty,
                "a radius of gyration was drawn as a line")
    }
}
