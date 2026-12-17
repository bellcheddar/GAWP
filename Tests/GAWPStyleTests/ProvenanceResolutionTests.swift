import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

/// **THE PROVENANCE LINE STATES THE RESOLUTION, which it never did.**
///
/// The line exists to say where a figure's molecule came from, and the one
/// number a structural biologist checks first was missing from it: nothing
/// in GAWP read `_refine.ls_d_res_high` until `PDBHeader` landed on
/// 2026-12-02, so `X-ray · 2 chains · 370 residues` was the line for a
/// 2.2 Å structure and for a 3.8 Å one alike.
///
/// Asserted against a committed fixture whose resolution is in the file, and
/// against one that states none — because the failure mode worth guarding
/// is not an absent number, it is an invented one.
@Suite("the provenance line carries the resolution")
struct ProvenanceResolutionTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    @Test("a crystal structure's line names its resolution")
    func crystal() throws {
        let s = try Self.structure("1atp")
        try #require(s.header?.resolution == 2.2,
                     "the fixture no longer states 2.2 Å, so this proves nothing")
        let line = ContextBar.provenance(s)
        #expect(line.contains("2.20 Å"),
                "the provenance line is `\(line)`")
        // Beside the method and before the chains, because it qualifies the
        // method: a reader scanning for it finds it in the same place.
        let method = try #require(line.range(of: "X-ray"))
        let res = try #require(line.range(of: "2.20 Å"))
        let chains = try #require(line.range(of: "chain"))
        #expect(method.upperBound < res.lowerBound
                && res.upperBound < chains.lowerBound,
                "the parts are in the wrong order: `\(line)`")
    }

    /// **R2: AN ABSENT NUMBER IS ABSENT, NOT ZERO.** A prediction has no
    /// resolution, and a line reporting `0.00 Å` of one would be a claim
    /// about an experiment that never happened.
    @Test("a structure that states no resolution says nothing about one")
    func predicted() throws {
        let s = try Self.structure("synth-pred")
        try #require(s.header?.resolution == nil,
                     "the prediction now states a resolution, so this proves nothing")
        let line = ContextBar.provenance(s)
        #expect(!line.contains("Å"),
                "a prediction's provenance line claims a resolution: `\(line)`")
    }
}
