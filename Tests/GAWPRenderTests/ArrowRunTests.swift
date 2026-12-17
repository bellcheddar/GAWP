import Testing
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("One arrowhead per strand")
struct ArrowRunTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// An arrowhead starts wherever `arrowTail` crosses below 1 going
    /// forward, which is the sample `arrowProfile` first flares at. Counting
    /// those is counting the barbs the figure actually draws.
    static func arrowheads(_ geo: RibbonGeometry) -> Int {
        var n = 0
        for (i, s) in geo.samples.enumerated() where s.kind.isSheet {
            guard s.arrowIntoLoop, s.arrowTail < 1 else { continue }
            let previous = i > 0 ? geo.samples[i - 1] : nil
            let was = previous.map { $0.kind.isSheet && $0.arrowTail < 1 }
                ?? false
            if !was { n += 1 }
        }
        return n
    }

    /// **TWO ARROWHEADS A RESIDUE APART, IN THE MIDDLE OF ONE STRAND.**
    ///
    /// `markArrows` cut a run wherever the kind changed, and `E` and `B`
    /// are two kinds that `DSSP.assign` writes in two passes — a bridge
    /// lands exactly where a ladder stops. The `E` part then counted as
    /// running into a loop and grew a barb mid-strand.
    ///
    /// Marc, 2026-12-14: *"strands still look bad with double arrow
    /// heads"*. 1N8Z is the fixture that has them: 7 kind changes inside a
    /// contiguous sheet run, against 0 in the other five.
    @Test("a sheet run is not cut where DSSP changes its mind")
    func sheetRunsAreNotCutAtABridge() throws {
        let s = try ArrowRunTests.structure("1n8z")
        let geo = RibbonBuilder.build(s)

        // Every sheet run, counted from the sample kinds alone.
        var runs = 0
        var i = 0
        while i < geo.samples.count {
            guard geo.samples[i].kind.isSheet else { i += 1; continue }
            var k = i
            while k + 1 < geo.samples.count,
                  geo.samples[k + 1].kind.isSheet { k += 1 }
            runs += 1
            i = k + 1
        }
        let heads = ArrowRunTests.arrowheads(geo)

        // A run either runs into a loop and gets ONE barb, or ends the
        // chain and gets none. So barbs can never outnumber runs.
        #expect(runs > 50, "1N8Z should have many sheet runs, got \(runs)")
        let why = "\(heads) arrowheads for \(runs) sheet runs — a run grew more than one barb"
        #expect(heads <= runs, "\(why)")
    }

    /// Every maximal run of sheet samples, as index ranges.
    static func sheetRuns(_ geo: RibbonGeometry) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        var i = 0
        while i < geo.samples.count {
            guard geo.samples[i].kind.isSheet else { i += 1; continue }
            var k = i
            while k + 1 < geo.samples.count,
                  geo.samples[k + 1].kind.isSheet { k += 1 }
            out.append(i...k)
            i = k + 1
        }
        return out
    }

    static func residues(_ geo: RibbonGeometry, _ run: ClosedRange<Int>) -> Int {
        Set(geo.samples[run].map { $0.residueIndex }).count
    }

    static let fixtures = ["1n8z", "1ubq", "4cha", "9pap", "1hvr"]

    /// **AN ARROWHEAD WITH NO SHAFT IS A SPEARHEAD IN A LOOP.**
    ///
    /// The head is one residue long whatever the run's length, so on a
    /// run of ONE residue the head is the whole run: the ribbon flares
    /// from the loop's 0.20 Å half-width to 1.30 and tapers back to a
    /// point, with no plateau for the barb to step off. 62 of those
    /// across these five fixtures, every one of them an isolated
    /// β-bridge. Marc, 2026-12-15: *"strands still have bad looking
    /// double arrows"*, the fourth report.
    ///
    /// `ArrowRunTests.sheetRunsAreNotCutAtABridge` could not see them:
    /// it counts heads against runs, and each of these was one head on
    /// one run. The defect is not how MANY heads a run gets — it is
    /// whether the run is long enough to carry one.
    @Test("an arrowhead has a strand behind it",
          arguments: ArrowRunTests.fixtures)
    func everyHeadHasAShaft(_ name: String) throws {
        let s = try ArrowRunTests.structure(name)
        let geo = RibbonBuilder.build(s)
        var shaftless: [String] = []
        for run in ArrowRunTests.sheetRuns(geo) {
            guard geo.samples[run].contains(where: { $0.arrowTail < 1 })
            else { continue }
            let n = ArrowRunTests.residues(geo, run)
            guard n < 2 else { continue }
            let r = Int(geo.samples[run.lowerBound].residueIndex)
            let codes = DSSP.assign(s).codes
            shaftless.append("\(s.residues[r].label(chainID: s.chains[s.residues[r].chainIndex].authAsymID)) (\(codes[r].rawValue))")
        }
        let why = "\(name): \(shaftless.count) arrowheads on runs of one residue — \(shaftless.prefix(6).joined(separator: ", ")) — each a flare and a point inside one residue, with no shaft"
        #expect(shaftless.isEmpty, "\(why)")
    }

    /// **THE POSITIVE CONTROL.** If these fixtures had no one-residue
    /// sheet runs, the test above would pass on structures that could
    /// never have shown the defect — which is exactly how it survived
    /// three previous rounds. Measured: 34, 2, 16, 9 and 1.
    @Test("the fixtures really do have one-residue sheet runs",
          arguments: ArrowRunTests.fixtures)
    func theFixturesHaveLoneBridges(_ name: String) throws {
        let s = try ArrowRunTests.structure(name)
        let geo = RibbonBuilder.build(s)
        let lone = ArrowRunTests.sheetRuns(geo)
            .filter { ArrowRunTests.residues(geo, $0) < 2 }
        let why = "no one-residue sheet run in \(name), so it cannot show a shaftless arrowhead"
        #expect(!lone.isEmpty, "\(why)")
    }

    /// And the heads that remain are exactly the runs that can carry one,
    /// so nothing silently stopped marking arrows at all.
    @Test("every run of two residues or more still gets its arrowhead",
          arguments: ArrowRunTests.fixtures)
    func longRunsKeepTheirArrow(_ name: String) throws {
        let s = try ArrowRunTests.structure(name)
        let geo = RibbonBuilder.build(s)
        var missing = 0, found = 0
        for run in ArrowRunTests.sheetRuns(geo)
        where ArrowRunTests.residues(geo, run) >= 2
            && run.upperBound + 1 < geo.samples.count {
            if geo.samples[run].contains(where: { $0.arrowTail < 1 }) {
                found += 1
            } else {
                missing += 1
            }
        }
        let why = "\(name): \(missing) strands of two residues or more lost their arrowhead (\(found) kept theirs)"
        #expect(missing == 0, "\(why)")
        #expect(found > 0, "\(name) drew no arrowheads at all")
    }

    /// The positive control: the mixed-kind junctions this is about are
    /// really there, or the test above passes on a file that could never
    /// have shown the defect.
    @Test("1N8Z really does change kind inside a sheet run")
    func theFixtureHasMixedRuns() throws {
        let s = try ArrowRunTests.structure("1n8z")
        let codes = DSSP.assign(s).codes
        var changes = 0
        var i = 0
        while i < codes.count {
            guard codes[i].isSheet else { i += 1; continue }
            var k = i
            while k + 1 < codes.count, codes[k + 1].isSheet { k += 1 }
            for j in i..<k where codes[j] != codes[j + 1] { changes += 1 }
            i = k + 1
        }
        #expect(changes > 0,
                "no E/B junction in 1N8Z, so this fixture cannot show it")
    }
}
