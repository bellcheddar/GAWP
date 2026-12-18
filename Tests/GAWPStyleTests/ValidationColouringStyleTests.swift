// The colouring half of RSCC and RMSD — Marc's ruling of 2026-12-18,
// `props: build-four-drop-two`.
//
// **IT LIVES IN `GAWPStyleTests` AND NOT BESIDE THE REST, because
// `GAWPDataTests` DOES NOT LINK `GAWPStyle`.** Written there first, it
// compiled and failed at the LINKER — `MissingInput.reason` and
// `Ramps.default` undefined — which is the dependency graph saying that a
// data test must not reach for the renderer's vocabulary. The computation
// is tested next door, against fixtures; what is tested here is that the
// figure and its key agree.

import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData
@testable import GAWPStyle

@Suite("RSCC and RMSD — the two that need a second input")
struct ValidationColouringStyleTests {

    // MARK: both of them, as colourings

    @Test("both draw, and both refuse by naming the missing input")
    func theyDraw() throws {
        var s = try Self.structure("1crn")
        #expect(ColourScheme.indices(for: "rscc", in: s) == nil,
                "RSCC drew something on a structure with no map loaded")
        #expect(ColourScheme.indices(for: "rmsd", in: s) == nil,
                "RMSD drew something on a structure that was never aligned")

        let rsccWhy = MissingInput.reason(for: "rscc", in: s).lowercased()
        #expect(rsccWhy.contains("map"), "the RSCC refusal does not say a map is what is missing: \(rsccWhy)")
        let rmsdWhy = MissingInput.reason(for: "rmsd", in: s).lowercased()
        #expect(rmsdWhy.contains("align"), "the RMSD refusal does not say `align` is what is missing: \(rmsdWhy)")

        s.annotateRSCC(from: try Self.map(), named: "1crn_calc.ccp4")
        let drawn = ColourScheme.indices(for: "rscc", in: s)
        #expect(drawn != nil, "RSCC still refuses with the correlation sitting on the structure")
        let distinct = Set(drawn ?? [])
        #expect(distinct.count > 2, "RSCC painted \(distinct.count) distinct slots, which is not a ramp")
        // Unscored atoms keep slot 0, which is how a reader tells "no
        // evidence" from "badly supported".
        #expect(ColourScheme.supported.contains("rscc")
                && ColourScheme.supported.contains("rmsd"),
                "a colouring that draws is missing from the supported list, which is what a refusal prints")
        #expect(ColourProperty.names.contains("RSCC")
                && ColourProperty.names.contains("RMSD"),
                "the published property list omits a colouring GAWP has")
    }

    @Test("each has its own ramp, with its own meaning")
    func theirOwnRamps() {
        let rscc = Ramps.default(for: "rscc")
        let rmsd = Ramps.default(for: "rmsd")
        #expect(rscc?.domain?.max == 1, "RSCC's ramp does not end at 1, and a correlation that reads past 1 is not a correlation")
        #expect(rscc?.units == nil, "RSCC was given units; it is a correlation coefficient")
        #expect(rmsd?.units == "Å", "RMSD's ramp carries \(rmsd?.units ?? "no units"), and a deviation is a distance")
        #expect(rscc?.name != rmsd?.name, "the two share a ramp name, so one figure's key would describe the other")
    }

    // MARK: fixtures

    static func map() throws -> VolumeMap {
        try MapReader().read(contentsOf: root
            .appendingPathComponent("fixtures/maps/1crn_calc.ccp4"))
    }

    static func structure(_ name: String) throws -> Structure {
        try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
