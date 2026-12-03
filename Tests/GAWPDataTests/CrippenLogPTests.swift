import Testing
import Foundation
@testable import GAWPData

/// **cLogP AND TPSA, PINNED TO A REFERENCE IMPLEMENTATION.**
///
/// Wildman and Crippen, J. Chem. Inf. Comput. Sci. 1999, 39, 868–873, and
/// Ertl, Rohde and Selzer, J. Med. Chem. 2000, 43, 3714–3717. Marc asked
/// for the published methods, and his own card reads `cLogP 3.3 · TPSA
/// 107` for dasatinib.
///
/// **WHY A REFERENCE SET AND NOT A FEW HAND-PICKED NUMBERS.** A table of
/// atom types has one way to be right and sixty-eight ways to be subtly
/// wrong, and a wrong row still produces a number: the first version typed
/// every atom of dasatinib and summed to 3.584 against 3.314, refusing
/// nothing. One agreeing molecule proves little — a table carrying two
/// errors that cancel hits it and fails on the next one.
///
/// So `fixtures/ccd/ref` holds 37 molecules chosen to isolate one
/// environment each, written by `scripts/make-crippen-fixtures.py` in the
/// dictionary's own format, with the values beside them. R7 is satisfied:
/// no test here touches the network.
///
/// **AND TWO MOLECULES ARE HELD OUT.** ATP and dasatinib are not in the
/// reference set and are checked separately, because the set can only ever
/// prove the rows it exercises. Holding ATP out earned its keep twice: it
/// found the phosphate and ether rows, and then found that its anomeric
/// carbon is a METHINE on an aromatic nitrogen where the implementation
/// had only ever seen a methyl — 0.26, invisible from the number.
@Suite("Crippen logP and Ertl TPSA, against a reference set")
struct CrippenLogPTests {

    static let referenceDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("fixtures/ccd/ref")

    static func component(at url: URL) throws -> ChemComponent {
        try #require(try ChemComponent.read(
            text: try String(contentsOf: url, encoding: .utf8)))
    }

    static func component(_ id: String) throws -> ChemComponent {
        try component(at: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/\(id).cif"))
    }

    struct Expected: Decodable {
        let name: String
        let smiles: String
        let clogp: Double
        let tpsa: Double
    }

    static func expected() throws -> [String: Expected] {
        let data = try Data(contentsOf:
            referenceDirectory.appendingPathComponent("expected.json"))
        return try JSONDecoder().decode([String: Expected].self, from: data)
    }

    /// **EVERY MOLECULE IN THE SET, BOTH NUMBERS.** A tolerance of 0.005
    /// is tighter than the values are rounded to, so this is an equality
    /// check in all but name: a single row off by a hundredth fails.
    @Test("every reference molecule agrees on cLogP and on TPSA")
    func referenceSet() throws {
        let want = try Self.expected()
        #expect(want.count >= 35,
                "the reference set has shrunk to \(want.count) molecules")
        for (code, e) in want.sorted(by: { $0.key < $1.key }) {
            let c = try Self.component(at: Self.referenceDirectory
                .appendingPathComponent("\(code).cif"))
            let logp = CrippenLogP.of(c)
            #expect(logp.untyped.isEmpty,
                    "\(e.name) has atoms this cannot type: \(logp.untyped)")
            let got = try #require(logp.value,
                                   "\(e.name) produced no cLogP at all")
            #expect(abs(got - e.clogp) < 0.005,
                    "\(e.name) (\(e.smiles)) came to \(got); the reference is \(e.clogp)")
            let tpsa = PolarSurfaceArea.of(c)
            #expect(tpsa.unmatched.isEmpty,
                    "\(e.name) has atoms Ertl's table does not cover: \(tpsa.unmatched)")
            #expect(abs(tpsa.value - e.tpsa) < 0.05,
                    "\(e.name)'s TPSA came to \(tpsa.value); the reference is \(e.tpsa)")
        }
    }

    /// **DASATINIB, HELD OUT.** The molecule on Marc's card: `MW 488 ·
    /// cLogP 3.3 · TPSA 107`. It is not in the reference set, so agreeing
    /// here is evidence the rows generalise rather than that they were
    /// fitted.
    @Test("dasatinib, which is not in the reference set, agrees")
    func dasatinibHeldOut() throws {
        let c = try Self.component("1N1")
        let logp = try #require(CrippenLogP.of(c).value)
        #expect(abs(logp - 3.3135) < 0.005,
                "dasatinib came to \(logp); the reference is 3.3135 and the card says 3.3")
        let tpsa = PolarSurfaceArea.of(c)
        #expect(abs(tpsa.value - 106.51) < 0.05,
                "its TPSA came to \(tpsa.value); the card says 107")
        #expect(abs(tpsa.includingSulfurAndPhosphorus - 134.75) < 0.05,
                "with sulfur it came to \(tpsa.includingSulfurAndPhosphorus); PubChem publishes 134.75")
    }

    /// **ATP, HELD OUT, AND THE REASON THE SET GREW TWICE.** Phosphates,
    /// a ribose, a fused aromatic system and an anomeric carbon: four
    /// environments the first reference set never touched.
    @Test("ATP, which is not in the reference set, agrees")
    func atpHeldOut() throws {
        let c = try Self.component("ATP")
        let logp = try #require(CrippenLogP.of(c).value)
        #expect(abs(logp - (-1.629)) < 0.005,
                "ATP came to \(logp); the reference is -1.629")
        let tpsa = PolarSurfaceArea.of(c)
        #expect(abs(tpsa.value - 279.13) < 0.05,
                "ATP's TPSA came to \(tpsa.value); the reference is 279.13")
    }

    /// The table is pinned, so a figure is offered. This is the switch the
    /// card reads; see `CrippenLogP.isPinnedToReferenceValues`.
    @Test("a pinned table hands out a figure")
    func pinned() throws {
        #expect(CrippenLogP.isPinnedToReferenceValues,
                "the table is unpinned, so no card will show a cLogP")
        #expect(CrippenLogP.of(try Self.component("1N1")).absence == nil,
                "a pinned table still refused")
    }

    /// **AN ATOM IT CANNOT PLACE REFUSES, AND NAMES ITSELF.** Selenium has
    /// no row here, and a molecule containing one must not come back with
    /// a sum over everything else.
    @Test("an element with no row refuses by name")
    func refusesUnknownElement() throws {
        let text = """
        data_XSE
        _chem_comp.id XSE
        loop_
        _chem_comp_atom.comp_id
        _chem_comp_atom.atom_id
        _chem_comp_atom.type_symbol
        _chem_comp_atom.charge
        _chem_comp_atom.pdbx_aromatic_flag
        XSE C1 C 0 N
        XSE SE1 SE 0 N
        loop_
        _chem_comp_bond.comp_id
        _chem_comp_bond.atom_id_1
        _chem_comp_bond.atom_id_2
        _chem_comp_bond.value_order
        _chem_comp_bond.pdbx_aromatic_flag
        XSE C1 SE1 SING N
        """
        let c = try #require(try ChemComponent.read(text: text))
        let r = CrippenLogP.of(c)
        #expect(r.untyped == ["SE1"], "it refused \(r.untyped)")
        #expect(r.value == nil,
                "it summed over the atoms it recognised and ignored the selenium")
        #expect(r.absence?.contains("SE1") == true,
                "the card would say: \(r.absence ?? "nothing")")
    }
}
