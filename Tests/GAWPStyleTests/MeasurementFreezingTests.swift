import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("Frozen measurements · SYMMETRY_MAPS.md §3")
struct MeasurementFreezingTests {

    static func fixtureURL(_ rel: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif").appendingPathComponent(rel)
    }

    /// THE ACCEPTANCE CRITERION: "criteria appear in the frozen record."
    ///
    /// §3 decision ②'s justification is the point: "PyMOL, ChimeraX and PISA
    /// report different H-bond counts for the same structure BECAUSE THEIR
    /// CUTOFFS DIFFER, and none of them state it." A count without its
    /// criteria is the fourth unattributed opinion.
    @Test("a measurement's criteria reach the script")
    func criteriaReachTheScript() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let all = Selection.all(universe: s.atomCount)
        let result = Measure.hydrogenBonds(s, between: all, and: all)
        let statement = try Canon.parse(
            "measure hydrogen bonds between ATP and the site")

        // Before freezing, the statement carries no criteria.
        #expect(!MeasurementFreezing.carriesCriteria(statement),
                "an unfrozen measurement should not claim to carry criteria")

        let frozen = MeasurementFreezing.freeze(statement, with: result)
        #expect(MeasurementFreezing.carriesCriteria(frozen))

        let lines = MeasurementFreezing.scriptLines(statement, with: result)
        #expect(lines.count == 2, "\(lines)")
        #expect(lines[0] == "measure hydrogen bonds between ATP and the site",
                "\(lines[0])")
        // §3's own format: the count, then the criteria, then the stamp.
        #expect(lines[1].hasPrefix("  "), "the binding must be indented")
        #expect(lines[1].contains("3.5 Å"), "\(lines[1])")
        #expect(lines[1].contains("120"), "\(lines[1])")
    }

    /// §3's worked example reads `4 bonds · donor–acceptor ≤ 3.5 Å,
    /// D–H···A ≥ 120°`, and the record must read that way — a reviewer has to
    /// be able to see the cutoffs, not a reference to them.
    @Test("the frozen record states the cutoffs verbatim")
    func recordStatesCutoffs() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let all = Selection.all(universe: s.atomCount)
        let hb = Measure.hydrogenBonds(s, between: all, and: all)
        let record = hb.frozenRecord
        #expect(record.contains("·"), "\(record)")
        #expect(record.contains("bond"), "\(record)")
        #expect(record.contains("3.5"), "\(record)")
        #expect(record.contains("120"), "\(record)")
        // The count is first, as §3 writes it.
        #expect(record.hasPrefix("\(hb.count) bond"), "\(record)")
    }

    /// §3 decision ③: "Clashes use validation conventions — MolProbity-
    /// compatible overlap thresholds — so GAWP's number matches the wwPDB
    /// report rather than being a fourth opinion."
    @Test("the clash threshold is MolProbity's 0.4 Å overlap")
    func clashThresholdIsMolProbity() throws {
        #expect(Measure.clashOverlap == 0.4,
                "MolProbity's convention is a 0.4 Å overlap")
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let all = Selection.all(universe: s.atomCount)
        let clashes = Measure.clashes(s, between: all, and: all)
        // A 1.8 Å refined structure has a handful, not hundreds. The first
        // version of the clash code gave 386 for this structure because it
        // counted peptide bonds and H-bonds; the exclusions are the
        // measurement.
        #expect(clashes.count < 20,
                "\(clashes.count) clashes in a 1.8 Å structure")
        #expect(clashes.frozenRecord.contains("0.4")
                || clashes.criteria.contains("0.4"),
                "\(clashes.frozenRecord)")
    }

    /// A statement and its binding travel together or not at all — that is
    /// what "frozen" has to mean to be worth anything. `freeze` returns a new
    /// statement rather than mutating, so a caller cannot keep the statement
    /// and drop the binding.
    @Test("freezing returns a new statement rather than mutating")
    func freezeIsNotInPlace() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let all = Selection.all(universe: s.atomCount)
        let result = Measure.clashes(s, between: all, and: all)
        let original = try Canon.parse("measure clashes in the mutant")
        let frozen = MeasurementFreezing.freeze(original, with: result)
        #expect(original.bindings.isEmpty,
                "the original statement was mutated")
        #expect(frozen.bindings.count == 1)
        // The statement text itself is unchanged — freezing adds provenance,
        // it does not rewrite the instruction.
        #expect(frozen.render() == original.render())
    }

    /// A non-measurement statement is not expected to carry criteria, so the
    /// check must not fire on every line in a script.
    @Test("only measurements are held to the criteria requirement")
    func onlyMeasurementsNeedCriteria() throws {
        let show = try Canon.parse("show the protein as cartoon")
        #expect(MeasurementFreezing.carriesCriteria(show),
                "a show statement should not need measurement criteria")
    }

    /// The frozen line must survive a round trip through the script format, or
    /// "frozen" is an in-memory claim. `INTERFACE.md` §3: frozen bindings are
    /// "visible, indented under their own line… Provenance is never hidden."
    @Test("a frozen measurement round-trips through the .gawp format")
    func roundTripsThroughScript() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let all = Selection.all(universe: s.atomCount)
        let result = Measure.hydrogenBonds(s, between: all, and: all)
        let statement = try Canon.parse("measure hydrogen bonds between ATP and the site")
        let text = MeasurementFreezing.scriptLines(statement, with: result)
            .joined(separator: "\n")

        let script = try Script.parse(text)
        #expect(script.statements.count == 1)
        let back = try #require(script.statements.first)
        #expect(back.bindings.count == 1,
                "the frozen binding did not survive the file")
        #expect(back.bindings[0].render().contains("3.5"),
                "\(back.bindings[0].render())")
    }
}
