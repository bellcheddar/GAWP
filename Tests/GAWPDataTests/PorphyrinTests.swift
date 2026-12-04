import Testing
import Foundation
@testable import GAWPData

/// **HAEM IS DRAWN, AND DRAWN AS A PORPHYRIN.**
///
/// Marc, 2026-12-03: *"do the porphyrin work"*. Haem — HEM, in thousands
/// of PDB entries — was refused by the depiction with eight crossing
/// bonds. The refusal was honest and the right call about the graph it
/// was given; the graph was wrong.
///
/// The CCD lists the iron as singly bonded to all four pyrrole nitrogens,
/// so the ring finder reported four SIX-membered rings through the iron
/// on top of the four real pyrroles. The layout then tried to place one
/// iron inside four different hexagons at once. A metal's coordination is
/// not a ring bond, and with it excluded the molecule is what a chemist
/// draws: four pyrroles, four methine bridges, an iron in the middle.
///
/// **ZERO CROSSINGS IS NOT ENOUGH TO CHECK.** Four pyrroles strung out in
/// a line also have no crossings and would be a wrong picture with
/// nothing on it to say so — the R2 failure this suite exists to stop. So
/// the arrangement itself is measured.
@Suite("haem lays out as a porphyrin")
struct PorphyrinTests {

    static func hem() throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/HEM.cif")
        return try #require(try ChemComponent.read(
            text: try String(contentsOf: url, encoding: .utf8)))
    }

    /// **THE IRON IS NOT IN A RING.** This is the defect itself: four
    /// phantom six-rings through the metal.
    @Test("no ring runs through the iron")
    func metalIsNotInARing() throws {
        let c = try Self.hem()
        let rings = MolecularRings.smallest(in: c)
        // **FIVE RINGS, which is haem's real SSSR**: four pyrroles and
        // the sixteen-membered macrocycle they are fused into. Five
        // independent cycles for five rings.
        //
        // Not the four phantom six-rings through the iron that this
        // reported before — those made six cycles, one of them
        // impossible to draw.
        #expect(rings.count == 5,
                "haem's SSSR is four pyrroles and a macrocycle, this found \(rings.count) rings")
        let sizes = rings.map(\.count).sorted()
        #expect(sizes == [5, 5, 5, 5, 16],
                "haem's ring sizes came out \(sizes)")
        for ring in rings {
            for atom in ring {
                #expect(!Element.isCoordinatingMetal(c.atoms[atom].elementZ),
                        "a ring runs through haem's iron")
            }
        }
    }

    /// And it is drawn at all, which it was not.
    @Test("haem is laid out rather than refused")
    func isDrawn() throws {
        let layout = LigandDepiction.place(try Self.hem())
        #expect(layout.refusal == nil,
                "haem was refused: \(layout.refusal ?? "")")
        let crossings = LigandDepiction.countCrossings(layout.atoms,
                                                       layout.bonds)
        #expect(crossings == 0, "\(crossings) bonds cross")
    }

    /// **THE IRON SITS IN THE MIDDLE OF ITS FOUR NITROGENS.**
    ///
    /// A drawing with the metal off to one side would have no crossings
    /// and would still be wrong about what a haem looks like.
    @Test("the iron is centred on its four nitrogens")
    func ironIsCentred() throws {
        let c = try Self.hem()
        let layout = LigandDepiction.place(c)
        var at: [Int: (x: Double, y: Double)] = [:]
        for p in layout.atoms { at[p.atom] = (p.x, p.y) }
        let iron = try #require(
            c.heavyAtoms.first {
                Element.isCoordinatingMetal(c.atoms[$0].elementZ)
            }, "haem has no metal")
        let fe = try #require(at[iron], "the iron was not placed")
        var neighbours: [(x: Double, y: Double)] = []
        for b in c.bonds {
            if b.a == iron, let p = at[b.b] { neighbours.append(p) }
            if b.b == iron, let p = at[b.a] { neighbours.append(p) }
        }
        #expect(neighbours.count == 4,
                "the iron has \(neighbours.count) placed neighbours")
        let cx = neighbours.map(\.x).reduce(0, +) / Double(neighbours.count)
        let cy = neighbours.map(\.y).reduce(0, +) / Double(neighbours.count)
        let off = ((fe.x - cx) * (fe.x - cx) + (fe.y - cy) * (fe.y - cy))
            .squareRoot()
        // The drawing is normalised to the unit square, so a bond is
        // roughly 0.06 long. A tenth of the picture is generous and still
        // excludes an iron parked outside the macrocycle.
        #expect(off < 0.1,
                "the iron sits \(off) from the centre of its nitrogens")
    }

    /// **AND THE FOUR NITROGENS SURROUND IT**, rather than lying along
    /// one side. Measured as the angular gaps about the iron: four
    /// nitrogens round a macrocycle are near 90° apart, and four strung
    /// out in a line are not.
    @Test("the four nitrogens are spread around the iron")
    func nitrogensSurroundTheIron() throws {
        let c = try Self.hem()
        let layout = LigandDepiction.place(c)
        var at: [Int: (x: Double, y: Double)] = [:]
        for p in layout.atoms { at[p.atom] = (p.x, p.y) }
        let iron = try #require(c.heavyAtoms.first {
            Element.isCoordinatingMetal(c.atoms[$0].elementZ)
        })
        let fe = try #require(at[iron])
        var angles: [Double] = []
        for b in c.bonds {
            let other = b.a == iron ? b.b : (b.b == iron ? b.a : nil)
            guard let other, let p = at[other] else { continue }
            angles.append(atan2(p.y - fe.y, p.x - fe.x))
        }
        #expect(angles.count == 4)
        angles.sort()
        var gaps: [Double] = []
        for i in 0..<angles.count {
            let next = angles[(i + 1) % angles.count]
            var g = next - angles[i]
            if g < 0 { g += 2 * .pi }
            gaps.append(g * 180 / .pi)
        }
        let smallest = gaps.min() ?? 0
        // Four equally spaced would be 90° apart. 40° is loose enough for
        // a layout that is not a perfect square and tight enough that
        // four nitrogens down one side — which is what a chain would give
        // — cannot pass.
        #expect(smallest > 40,
                "the closest two nitrogens are \(smallest)° apart, so they do not surround the iron")
    }
}
