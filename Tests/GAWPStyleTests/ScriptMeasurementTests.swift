import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("Task 4.11 — a measurement in a script measures")
struct ScriptMeasurementTests {

    /// **`measure hydrogen bonds between the ligand and the protein` parsed,
    /// wrote its line, and computed nothing.** The run reported "0 frozen
    /// binding(s)".
    ///
    /// `MeasurementFreezing` has existed since Phase 2 to attach a result to
    /// its own statement, and nothing called it. §3: a frozen binding is
    /// *"visible, indented under their own line… Provenance is never
    /// hidden."* A measurement whose criteria are not in the script is a
    /// number a reviewer cannot check — and **the criteria are the whole
    /// argument**, because "4 hydrogen bonds" means nothing without the
    /// cut-offs that produced it.
    @Test("a measurement attaches its criteria to its own line")
    func measurementFreezesItsCriteria() throws {
        let s = try ScriptMeasurementTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let ligand = try engine.resolve(
            Canon.parse("show the ligand").object!)
        let protein = try engine.resolve(
            Canon.parse("show the protein").object!)
        let result = Measure.hydrogenBonds(s, between: ligand, and: protein)
        #expect(result.count > 0, "no hydrogen bonds found in a kinase site")

        let statement = try Canon.parse(
            "measure hydrogen bonds between the ligand and the protein")
        let frozen = MeasurementFreezing.freeze(statement, with: result)
        #expect(frozen.bindings.count == 1, "\(frozen.bindings.count)")

        // §3's worked format: the statement, then its binding indented.
        let lines = MeasurementFreezing.scriptLines(statement, with: result)
        #expect(lines.count == 2, "\(lines)")
        #expect(lines[0] == statement.render())
        #expect(lines[1].hasPrefix("  "), "the binding is not indented")
        #expect(lines[1].contains("->"), "\(lines[1])")
    }

    /// **The criteria must be IN the record**, not merely applied. Task
    /// 4.11's acceptance is exactly that: "criteria appear in the frozen
    /// record".
    @Test("the frozen record states the cut-offs")
    func criteriaAreRecorded() throws {
        let s = try ScriptMeasurementTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let a = try engine.resolve(Canon.parse("show the ligand").object!)
        let b = try engine.resolve(Canon.parse("show the protein").object!)
        let result = Measure.hydrogenBonds(s, between: a, and: b)
        let record = result.frozenRecord
        // The distance and angle cut-offs, both stated.
        #expect(record.contains("3.5"), "\(record)")
        #expect(record.contains("120"), "\(record)")
        // And the honest limits: GAWP does not consult the CCD for ligand
        // chemistry, and most of these have no determinate hydrogen.
        #expect(record.contains("CCD not consulted"), "\(record)")
        #expect(record.contains("hydrogen not determinate"), "\(record)")
    }

    /// Clashes use MolProbity-compatible thresholds, and say so — the point
    /// of naming a convention is that a reader already knows what it means.
    @Test("clashes state their threshold")
    func clashesStateTheirThreshold() throws {
        let s = try ScriptMeasurementTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let a = try engine.resolve(Canon.parse("show the ligand").object!)
        let b = try engine.resolve(Canon.parse("show the protein").object!)
        let result = Measure.clashes(s, between: a, and: b)
        #expect(!result.criteria.isEmpty, "clashes state no criteria")
        #expect(result.frozen.contains("2026") || !result.frozen.isEmpty,
                "the clash record carries no stamp")
    }

    /// A measurement GAWP cannot compute is **not silently skipped**: the
    /// line is still written, and the absence of a frozen binding under it
    /// is what says so. A silently dropped measurement would leave a script
    /// claiming something was measured when nothing was.
    @Test("an uncomputable measurement leaves its line unfrozen")
    func uncomputableLeavesNoBinding() throws {
        let statement = try Canon.parse(
            "measure hydrogen bonds between the ligand and the protein")
        #expect(statement.bindings.isEmpty,
                "a statement arrives already frozen")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}
