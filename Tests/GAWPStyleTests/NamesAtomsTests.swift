import Testing
import GAWPGrammar
@testable import GAWPStyle

/// **THE FIGURE'S FURNITURE IS NOT ATOMS** — 2027-01-02. The app drew a
/// legend and reported beside it "changed nothing: 'the legend' is not an
/// atom selection", because the only thing it asked was the verb.
@Suite("Whether a statement names atoms at all")
struct NamesAtomsTests {

    @Test("a statement that is drawn or set is not a selection", arguments: [
        "show the legend with red at -10, white at 0 and blue at 10",
        "show the unit cell",
        "show the scale bar",
        "set the background to white",
        "hide the legend",
    ])
    func furniture(_ line: String) throws {
        #expect(!UnappliedStatements.namesAtoms(try Canon.parse(line)),
                "`\(line)` was taken for an atom selection")
    }

    /// The control: if this said no to everything the app would stop
    /// reporting a line that selected nothing, which is Marc's ruling of
    /// 2026-11-26.
    @Test("a statement about atoms still is one", arguments: [
        "show residue 9999 as sticks",
        "hide the ligand",
        "colour chain A in red",
        "select the protein",
        "label residue 72",
    ])
    func atoms(_ line: String) throws {
        #expect(UnappliedStatements.namesAtoms(try Canon.parse(line)),
                "`\(line)` was not taken for an atom selection")
    }
}
