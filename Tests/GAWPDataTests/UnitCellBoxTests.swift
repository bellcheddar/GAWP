import Testing
import Foundation
import simd
@testable import GAWPData

/// **THE CELL AS TWELVE EDGES.**
///
/// `show the unit cell` was one of three dead ends `language-coverage.sh`
/// found: it parsed, was understood, and drew nothing, refusing with a
/// sentence that printed the cell's six numbers back to the reader while
/// declining to use them.
@Suite("a cell is twelve edges from six numbers")
struct UnitCellBoxTests {
    @Test("eight corners and twelve edges, each corner on three")
    func shape() {
        let c = UnitCell(a: 10, b: 20, c: 30,
                         alpha: 90, beta: 90, gamma: 90)
        #expect(c.corners.count == 8)
        #expect(UnitCell.edges.count == 12)
        // A BOX, NOT AN ARBITRARY GRAPH: every corner meets exactly three
        // edges, which is what makes the twelve pairs a cell and not a
        // list of numbers that happens to be the right length.
        var touches = [Int](repeating: 0, count: 8)
        for (a, b) in UnitCell.edges { touches[a] += 1; touches[b] += 1 }
        #expect(touches.allSatisfy { $0 == 3 }, "\(touches)")
        // And no edge joins a corner to itself or repeats.
        let pairs = Set(UnitCell.edges.map { [$0.0, $0.1].sorted() })
        #expect(pairs.count == 12)
        #expect(!UnitCell.edges.contains { $0.0 == $0.1 })
    }

    @Test("an orthorhombic cell is the box its lengths describe")
    func orthorhombic() {
        let c = UnitCell(a: 10, b: 20, c: 30,
                         alpha: 90, beta: 90, gamma: 90)
        let xs = c.corners.map(\.x), ys = c.corners.map(\.y)
        let zs = c.corners.map(\.z)
        #expect(abs((xs.max()! - xs.min()!) - 10) < 0.01)
        #expect(abs((ys.max()! - ys.min()!) - 20) < 0.01)
        #expect(abs((zs.max()! - zs.min()!) - 30) < 0.01)
        // The box starts at the origin, where the crystal frame puts it.
        #expect(abs(xs.min()!) < 0.001 && abs(ys.min()!) < 0.001)
    }

    /// **THE POSITIVE CONTROL.** An orthorhombic box is also what a wrong
    /// triclinic formula produces, so a test that only checks 90° angles
    /// cannot tell the two apart. 1CRN is monoclinic (β = 90.77°), and its
    /// volume must come out at the crystallographic value.
    @Test("a triclinic cell has the volume the formula gives")
    func triclinicVolume() {
        let c = UnitCell(a: 40.96, b: 18.65, c: 22.52,
                         alpha: 90, beta: 90.77, gamma: 90)
        // Volume from the three edge vectors meeting at the origin.
        let o = c.corners[0]
        let va = c.corners[1] - o, vb = c.corners[2] - o
        let vc = c.corners[4] - o
        let boxed = abs(simd_dot(simd_cross(va, vb), vc))
        func rad(_ d: Double) -> Double { d * .pi / 180 }
        let ca = cos(rad(90)), cb = cos(rad(90.77)), cg = cos(rad(90))
        let expected = 40.96 * 18.65 * 22.52
            * (1 - ca * ca - cb * cb - cg * cg + 2 * ca * cb * cg).squareRoot()
        #expect(abs(Double(boxed) - expected) / expected < 0.001,
                "\(boxed) against \(expected)")
        // AND IT IS NOT THE ORTHORHOMBIC ANSWER, which is the whole point
        // of measuring a monoclinic cell: β off 90° must cost volume.
        #expect(Double(boxed) < 40.96 * 18.65 * 22.52)
    }
}
