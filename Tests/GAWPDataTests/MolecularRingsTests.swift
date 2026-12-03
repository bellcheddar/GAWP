import Testing
import Foundation
@testable import GAWPData

/// **THE RINGS A DEPICTION HAS TO PLACE.**
///
/// `Rings` beside this finds planar five- and six-membered rings in a
/// loaded structure from coordinates, for the π-stacking test. A layout
/// needs every cycle of the graph, whatever its size and whether or not it
/// is flat — and it needs the SMALLEST set, because naphthalene's
/// ten-membered perimeter is a real cycle that nobody draws.
///
/// Checked against the reference components, whose ring counts are facts
/// about the molecules rather than about this code.
@Suite("the rings of a connection table")
struct MolecularRingsTests {

    static func reference(_ code: String) throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/ref/\(code).cif")
        return try #require(try ChemComponent.read(
            text: try String(contentsOf: url, encoding: .utf8)))
    }

    static func component(_ code: String) throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/\(code).cif")
        return try #require(try ChemComponent.read(
            text: try String(contentsOf: url, encoding: .utf8)))
    }

    @Test("a benzene is one ring of six")
    func benzene() throws {
        let rings = MolecularRings.smallest(in: try Self.reference("BNZ"))
        #expect(rings.count == 1, "benzene gave \(rings.count) rings")
        #expect(rings.first?.count == 6, "its ring has \(rings.first?.count ?? 0) atoms")
    }

    @Test("five-membered heterocycles are found whole")
    func fiveRings() throws {
        for code in ["THP", "PRL", "FUR", "IMI", "THF"] {
            let c = try Self.reference(code)
            let rings = MolecularRings.smallest(in: c)
            #expect(rings.count == 1, "\(code) gave \(rings.count) rings")
            #expect(rings.first?.count == 5,
                    "\(code)'s ring has \(rings.first?.count ?? 0) atoms")
        }
    }

    @Test("an acyclic molecule has no rings")
    func acyclic() throws {
        for code in ["HEX", "ETL", "AAC", "DEE", "MPH"] {
            let rings = MolecularRings.smallest(in: try Self.reference(code))
            #expect(rings.isEmpty, "\(code) gave \(rings.count) rings")
        }
    }

    /// **THE PERIMETER IS NOT A RING.** Caffeine is a fused pair — a six
    /// and a five sharing a bond — and its perimeter is a nine-membered
    /// cycle that is real and that nobody draws. A layout that placed it
    /// would draw it over the two rings it is made of.
    @Test("a fused pair is two rings, not three")
    func fused() throws {
        let c = try Self.component("ATP")
        let rings = MolecularRings.smallest(in: c)
        // Adenine's fused pair plus the ribose: three rings.
        #expect(rings.count == 3, "ATP gave \(rings.count) rings: \(rings.map(\.count))")
        #expect(rings.map(\.count).sorted() == [5, 5, 6],
                "ATP's rings are \(rings.map(\.count).sorted()); adenine is a 6 and a 5, the ribose a 5")
        let caffeine = try Self.reference("CFF")
        let cRings = MolecularRings.smallest(in: caffeine)
        #expect(cRings.count == 2, "caffeine gave \(cRings.count) rings")
        #expect(cRings.map(\.count).sorted() == [5, 6],
                "caffeine's rings are \(cRings.map(\.count).sorted())")
    }

    /// Dasatinib: a thiazole, a pyrimidine, a benzene and a piperazine.
    @Test("dasatinib's four rings are found")
    func dasatinib() throws {
        let rings = MolecularRings.smallest(in: try Self.component("1N1"))
        #expect(rings.count == 4, "dasatinib gave \(rings.count) rings")
        #expect(rings.map(\.count).sorted() == [5, 6, 6, 6],
                "its rings are \(rings.map(\.count).sorted())")
    }

    /// **RINGS SHARING A BOND ARE ONE SYSTEM; SHARING AN ATOM IS NOT.**
    /// A layout places a fused system as one rigid body and a spiro centre
    /// as a hinge, so the grouping decides the shape of the drawing.
    @Test("fused rings group and separate rings do not")
    func systems() throws {
        let atp = MolecularRings.smallest(in: try Self.component("ATP"))
        let atpSystems = MolecularRings.systems(atp)
        #expect(atpSystems.count == 2,
                "ATP gave \(atpSystems.count) ring systems; adenine is one and the ribose another")
        #expect(atpSystems.map(\.count).sorted() == [1, 2],
                "its systems hold \(atpSystems.map(\.count).sorted()) rings")
        let dasatinib = MolecularRings.smallest(in: try Self.component("1N1"))
        #expect(MolecularRings.systems(dasatinib).count == 4,
                "dasatinib's four rings share no bonds and should be four systems")
    }

    /// Every cycle returned is a real walk of the graph: consecutive atoms
    /// bonded, and the last bonded back to the first.
    @Test("every ring is a closed walk of bonded atoms")
    func wellFormed() throws {
        for code in ["ATP", "1N1"] {
            let c = try Self.component(code)
            var bonded = Set<Int64>()
            for b in c.bonds {
                bonded.insert(Int64(min(b.a, b.b)) << 32 | Int64(max(b.a, b.b)))
            }
            for ring in MolecularRings.smallest(in: c) {
                #expect(Set(ring).count == ring.count,
                        "\(code) has a ring visiting an atom twice: \(ring)")
                for i in ring.indices {
                    let a = ring[i], b = ring[(i + 1) % ring.count]
                    #expect(bonded.contains(Int64(min(a, b)) << 32 | Int64(max(a, b))),
                            "\(code)'s ring \(ring) steps between unbonded \(a) and \(b)")
                }
            }
        }
    }
}
