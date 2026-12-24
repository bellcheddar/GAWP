import Testing
import Foundation
@testable import GAWPStyle
import GAWPData
import GAWPGrammar

/// **THE REPORT DID NOT KNOW SOMETHING THE RUN DID — THE THIRD TIME.**
///
/// `gawp-cli run` reports what resolved to nothing, and it built its engine
/// from a freshly read structure. Two earlier fixes to that engine are
/// recorded at the call site: the PRONOUN, because it answered *nothing in
/// this structure is called 'it'* for a sentence GAWP had itself composed,
/// and BOUND NAMES on 2026-12-18, because it said *nothing is called 'the
/// site'* beside a `colour` line that had just coloured 31 atoms.
///
/// Same shape again. `select residues not well supported by density`
/// reported **'needs a density map, and none is loaded'** for a script whose
/// second line loads one, because a fresh structure's `rsccByResidue` is
/// nil.
///
/// The verdict was not wrong — against 1CRN's own CALCULATED map every
/// residue is well supported, so the selection really is empty — but the
/// reason was, and it sent the author to load a map they had already loaded.
@Suite("the density report knows what the script loaded")
struct DensityReportTests {

    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func crambin() throws -> Structure {
        try MMCIFReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/cif/1crn.cif"))
    }

    static func calculatedMap() throws -> VolumeMap {
        try MapReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/maps/1crn_calc.ccp4"))
    }

    private func reason(annotated: Bool) throws -> String {
        var s = try Self.crambin()
        if annotated {
            s.annotateRSCC(from: try Self.calculatedMap(),
                           named: "1crn_calc.ccp4")
        }
        let statements = try ["load 1crn",
                              "show residues not well supported by density "
                              + "as sticks"].map { try Canon.parse($0) }
        let engine = SelectionEngine(structure: s)
        let notices = UnappliedStatements.forEmptyResolution(
            statements: statements,
            resolve: { _, object, _ in
                do { return .count(try engine.resolve(object).count) }
                catch let e as SelectionError { return .refused(e.description) }
                catch { return .count(1) }
            })
        return notices.map(\.reason).joined(separator: " | ")
    }

    /// **WITH THE MAP, THE TRUE REASON.** Every residue is well supported by
    /// the map calculated from it, so the selection is empty and the report
    /// says so — rather than blaming a missing map.
    @Test("a loaded map gives the honest reason")
    func loadedMapGivesHonestReason() throws {
        let got = try reason(annotated: true)
        #expect(got.contains("selects no atoms"), "\(got)")
        #expect(!got.contains("none is loaded"),
                "the report blamed a map the script had loaded: \(got)")
    }

    /// **AND WITHOUT ONE, THE WARNING MUST STAY.** This is the control: the
    /// fix must not silence the case the message was written for. An empty
    /// selection here would read as *every residue is well supported*, which
    /// `SelectionEngine` calls "a reassuring wrong answer about the one
    /// thing a reviewer is checking".
    @Test("no map still says so")
    func noMapStillSaysSo() throws {
        let got = try reason(annotated: false)
        #expect(got.contains("needs a density map"), "\(got)")
    }

    /// The correlation really was computed, so the honest reason above is
    /// not an empty engine wearing a different hat.
    @Test("the map annotates every residue it covers")
    func theMapAnnotates() throws {
        var s = try Self.crambin()
        let n = s.annotateRSCC(from: try Self.calculatedMap(),
                               named: "1crn_calc.ccp4")
        #expect(n > 0, "no residue was scored, so the reason above is vacuous")
        #expect(s.rsccByResidue?.isEmpty == false, "nothing was recorded")
    }
}
