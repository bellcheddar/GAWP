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
            .appendingPathComponent("fixtures/cif/\(name).cif"))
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
