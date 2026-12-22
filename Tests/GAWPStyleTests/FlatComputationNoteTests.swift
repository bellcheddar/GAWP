// FlatComputationNoteTests.swift — a refusal that denied holding its own data.
//
// `MissingInput.constantColumn` has caught a flat B-factor or occupancy since
// it was written: "every atom in this entry has B-factor 20.00, so there is no
// range to ramp". It reads STORED columns, so a property GAWP CALCULATES could
// not reach that branch however flat its answer was, and fell through to a
// reason about missing input.
//
// Found on 2026-12-22 by wiring `load X with Y.dcd`, which made the run print
// two lines that contradicted each other:
//
//     load   1ubq · 1980 atoms · 3 models, all drawn
//     colour by RMSF NOT DRAWN in v1 — needs at least two models to fluctuate
//            between, and this file has one
//
// for a structure with three. `RMSF.perResidue` had succeeded; the committed
// trajectory displaces every atom identically, so every residue fluctuates by
// the same amount, the ramp had no range, and `indices` returned nil. The
// input was not missing at all — which is the `rmsf` reason's own recorded
// lesson, that a refusal is a claim about the tool and ages like one.
import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("a computed property that came out flat")
struct FlatComputationNoteTests {

    static func fixture(_ name: String) throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
    }

    /// The committed trajectory, whose frames displace every atom by the
    /// same amount — which is why `colour by RMSF` over it has no range and
    /// why this suite exists.
    static func committedTrajectory() throws -> DCDReader.Trajectory {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        let url = dir.appendingPathComponent("fixtures/traj/1ubq-3frames.dcd")
        return try DCDReader.read(Data(contentsOf: url))
    }

    @Test("a flat RMSF says it is flat, not that the models are missing")
    func flatRMSFSaysSo() throws {
        let one = try Self.fixture("1ubq.cif")
        let many = try TrajectoryAttachment.apply(
            Self.committedTrajectory(), to: one)
        #expect(many.modelNumbers.count == 3,
                "the combined structure has \(many.modelNumbers.count) models, so nothing below is measuring a trajectory")
        let note = MissingInput.note(for: "RMSF", in: many)
        #expect(note.prefix == "NOT DRAWN",
                "the prefix still blames the version for data that is present: \(note.prefix)")
        #expect(note.reason.contains("came out the same everywhere"),
                "the reason does not say the computation succeeded: \(note.reason)")
        #expect(!note.reason.contains("this file has one"),
                "the reason still claims one model for a three-model structure: \(note.reason)")
    }

    /// **THE CONTROL that matters most.** A genuinely single-model structure
    /// must still get the original refusal — a rule that called everything
    /// flat would pass the test above and tell a crystallographer their
    /// crystal structure has a uniform fluctuation.
    @Test("one model still gets the missing-models refusal")
    func oneModelUnchanged() throws {
        let one = try Self.fixture("1ubq.cif")
        let note = MissingInput.note(for: "RMSF", in: one)
        #expect(note.prefix == "NOT DRAWN in v1",
                "a single-model structure no longer blames the version: \(note.prefix)")
        #expect(note.reason.contains("at least two models"),
                "the single-model reason changed: \(note.reason)")
    }

    /// And a real ensemble is not described by either: it RAMPS, so no note
    /// should ever be reached for it.
    @Test("a real ensemble ramps rather than being noted")
    func ensembleRamps() throws {
        let ens = try Self.fixture("1d3z.cif")
        #expect(ens.modelNumbers.count > 2,
                "1d3z no longer has its ten models: \(ens.modelNumbers.count)")
        let indices = ColourScheme.indices(for: "RMSF", in: ens)
        #expect(indices != nil,
                "a ten-model NMR ensemble no longer ramps by RMSF, so the flat-computation branch is swallowing a real range")
        #expect(ColourScheme.flatComputation("RMSF", in: ens) == nil,
                "1d3z's RMSF was called flat, which would refuse a figure that has a range")
    }

    /// A property that is neither computed nor flat must not be claimed by
    /// the new branch at all.
    @Test("the branch claims nothing it was not written for")
    func onlyRMSF() throws {
        let one = try Self.fixture("1ubq.cif")
        for property in ["B-factor", "chain", "element", "electrostatics",
                         "occupancy", "RMSD"] {
            #expect(ColourScheme.flatComputation(property, in: one) == nil,
                    "`\(property)` was answered by the flat-computation branch, which only knows RMSF")
        }
    }
}
