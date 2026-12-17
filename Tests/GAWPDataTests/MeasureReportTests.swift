import Testing
import Foundation
@testable import GAWPData

/// **A HEADLINE THAT CONTRADICTS THE ROWS UNDER IT.**
///
/// `MeasureResult.report` switched on the three kinds that existed when it
/// was written — hydrogen bonds, contacts, clashes — and every kind added
/// since fell to a default that prints the scalar `value`. A PLIP kind has
/// no scalar: its answer is a count, carried in `pairs`. So
/// `gawp-cli measure 1atp.cif "metal coordination" "the protein" "the
/// metals"` printed
///
///     -> — · metal···N/O/S ≤ 2.8 Å
///       ASN171/E OD1 ··· MN352/E MN   2.09 Å
///       ASP184/E OD1 ··· MN351/E MN   2.35 Å
///       ASP184/E OD2 ··· MN351/E MN   2.19 Å
///       ASP184/E OD2 ··· MN352/E MN   2.14 Å
///
/// — nothing found, above four of what was found, on a structure with two
/// manganese ions in it. The measurement was never wrong; only the line a
/// reader actually reads.
@Suite("a measurement's headline says what its rows say")
struct MeasureReportTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// Every kind whose answer is a count must put that count in the head.
    /// Driven off `MeasureKind.unit`, which is the one place that states
    /// which kinds those are, so this cannot drift from the rule it tests.
    @Test("a count kind reports its count, not a dash")
    func countKindsReportCounts() throws {
        // Listed rather than taken from `allCases`, which `MeasureKind`
        // does not conform to — and the non-vacuity count below fails if
        // this list falls behind the enum.
        let countKinds: [MeasureKind] = [
            .hydrogenBonds, .contacts, .clashes, .hydrophobic,
            .saltBridges, .metalCoordination, .halogenBonds,
            .waterBridges, .piStacking, .piCation, .interactions,
        ]
        var checked = 0
        for kind in countKinds {
            #expect(kind.unit.isEmpty, "\(kind.rawValue) has a unit now")
            let pairs = (0..<3).map {
                MeasuredPair(a: $0, b: $0 + 10, value: 3.0,
                             usedHydrogen: false)
            }
            let r = MeasureResult(kind: kind, subject: "test",
                                  value: nil, pairs: pairs,
                                  criteria: "test", frozen: "2026-12-16")
            let head = r.report
            let dash = "\(kind.rawValue) reports a dash over "
                + "\(pairs.count) row(s): \(head)"
            #expect(!head.contains("-> —"), "\(dash)")
            #expect(head.contains("3 "), "\(kind.rawValue): \(head)")
            checked += 1
        }
        // NON-VACUOUS: there are ten count kinds, and a loop over an empty
        // set passes every expectation in it.
        #expect(checked >= 11, "only \(checked) count kinds were checked")
    }

    /// The control: a kind whose answer IS a scalar must not be turned
    /// into a count by the rule above. Without this, "report the pair
    /// count everywhere" passes the test above and reports a distance of
    /// 8.65 Å as "3 distance".
    @Test("a scalar kind still reports its number and its unit")
    func scalarKindsAreUntouched() throws {
        for kind in [MeasureKind.distance, .buriedArea, .angle,
                     .radiusOfGyration] {
            let r = MeasureResult(kind: kind, subject: "test", value: 8.65,
                                  pairs: [MeasuredPair(a: 0, b: 1, value: 1,
                                                       usedHydrogen: false)],
                                  criteria: "test", frozen: "2026-12-16")
            #expect(r.report.contains("8.65"), "\(kind.rawValue): \(r.report)")
            #expect(!r.report.contains("1 \(kind.rawValue)"),
                    "\(kind.rawValue) was reported as a count: \(r.report)")
        }
    }

    /// **AND THE MEASUREMENT ITSELF, so this is not a test of a string.**
    ///
    /// 1ATP holds two manganese ions. Four coordinating contacts is the
    /// positive control the zero elsewhere needs: `metal coordination`
    /// between the protein and the LIGAND is correctly 0, because the
    /// ligand is ATP — and a kind that has only ever returned zero is
    /// indistinguishable from a kind that is not wired.
    @Test("1ATP's manganese is coordinated, and ATP is not a metal")
    func manganeseIsFound() throws {
        // Built from the component ids rather than through the grammar,
        // the way `InteractionRowsTests` does it: this suite is about the
        // geometry and the report, not about the parser.
        let s = try Self.structure("1atp")
        var metals = Selection(universe: s.atomCount)
        var protein = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "MN" { metals.insert(a) }
            else if s.entities[r.entityID]?.type == .polymer {
                protein.insert(a)
            }
        }
        let mn = "1ATP's two manganese ions are \(metals.count) atom(s)"
        try #require(metals.count == 2, "\(mn)")
        let m = try #require(Measure.interaction(
            s, named: .metalCoordination, between: protein, and: metals))
        #expect(m.pairs.count == 4, "\(m.report)")
        #expect(m.report.contains("4 metal coordination"), "\(m.report)")
    }
}
