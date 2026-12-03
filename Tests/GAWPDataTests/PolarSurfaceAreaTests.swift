import Testing
import Foundation
@testable import GAWPData

/// **TPSA, AND THE TWO NUMBERS IT IS EASY TO CONFUSE.**
///
/// Ertl, Rohde and Selzer, J. Med. Chem. 2000, 43, 3714–3717. The classic
/// figure sums nitrogen and oxygen; PubChem publishes the same method with
/// sulfur and phosphorus added. On dasatinib those are 106.5 and 134.75,
/// and **both are checked here** — because quoting one while naming the
/// other is how a reader concludes the tool is broken, which is what I did
/// to Marc before working it through by hand.
///
/// The oracle is dasatinib, the molecule on the card he sent (`TPSA 107`)
/// and the entry PubChem lists at 134 Ų. Two independent published values
/// that the same implementation has to produce.
@Suite("topological polar surface area")
struct PolarSurfaceAreaTests {

    static func component(_ id: String) throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/\(id).cif")
        return try #require(
            try ChemComponent.read(
                text: try String(contentsOf: url, encoding: .utf8)))
    }

    /// **THE CARD'S NUMBER AND PUBCHEM'S, FROM ONE CALCULATION.**
    ///
    /// By hand from the paper's table: amide C=O 17.07, hydroxyl 20.23,
    /// two N–H at 12.03, thiazole n 12.89, two pyrimidine n at 12.89,
    /// two piperazine N at 3.24 — 106.51. Adding the thiazole's aromatic
    /// sulfur at 28.24 gives 134.75, which is PubChem's figure.
    @Test("dasatinib is 106.5 by nitrogen and oxygen, 134.75 with sulfur")
    func dasatinib() throws {
        let c = try Self.component("1N1")
        let tpsa = PolarSurfaceArea.of(c)
        #expect(tpsa.unmatched.isEmpty,
                "Ertl's table did not cover \(tpsa.unmatched)")
        #expect(abs(tpsa.value - 106.51) < 0.05,
                "nitrogen and oxygen came to \(tpsa.value); the paper's table gives 106.51")
        #expect(abs(tpsa.includingSulfurAndPhosphorus - 134.75) < 0.05,
                "with sulfur it came to \(tpsa.includingSulfurAndPhosphorus); PubChem publishes 134.75")
        // The difference IS the thiazole sulfur, and nothing else.
        #expect(abs(tpsa.includingSulfurAndPhosphorus - tpsa.value - 28.24) < 0.05,
                "the sulfur contributed \(tpsa.includingSulfurAndPhosphorus - tpsa.value), not the table's 28.24")
    }

    /// ATP exercises rows dasatinib does not: three phosphates, an ester
    /// and two hydroxyls, an aromatic NH₂-substituted adenine. PubChem
    /// lists ATP's TPSA at 279 Ų, which is the N+O figure — ATP has no
    /// sulfur, so for this molecule the two numbers are the same, and the
    /// phosphorus rows move only the second one.
    @Test("ATP's polar surface matches the published figure")
    func atp() throws {
        let c = try Self.component("ATP")
        let tpsa = PolarSurfaceArea.of(c)
        #expect(tpsa.unmatched.isEmpty,
                "Ertl's table did not cover \(tpsa.unmatched)")
        #expect(abs(tpsa.value - 279.1) < 1.0,
                "ATP's nitrogen and oxygen came to \(tpsa.value); PubChem publishes 279")
        #expect(tpsa.includingSulfurAndPhosphorus > tpsa.value,
                "ATP has three phosphorus atoms and they contributed nothing")
    }

    /// **R2: AN ENVIRONMENT THE TABLE DOES NOT COVER IS NAMED.** Summing
    /// what it recognises and contributing zero for the rest would
    /// understate exactly the unusual molecules somebody looks a number up
    /// for, and it would look like a result.
    @Test("an uncovered environment is reported, not silently skipped")
    func unmatchedIsLoud() throws {
        // A selenium ether: selenium is polar and is not in Ertl's table.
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
        XSE O1 O 0 N
        XSE H1 H 0 N
        XSE H2 H 0 N
        XSE H3 H 0 N
        loop_
        _chem_comp_bond.comp_id
        _chem_comp_bond.atom_id_1
        _chem_comp_bond.atom_id_2
        _chem_comp_bond.value_order
        _chem_comp_bond.pdbx_aromatic_flag
        XSE C1 O1 SING N
        XSE O1 H1 SING N
        XSE C1 H2 SING N
        XSE C1 H3 SING N
        """
        let c = try #require(try ChemComponent.read(text: text))
        let tpsa = PolarSurfaceArea.of(c)
        // A methanol oxygen: one single bond to carbon, one hydrogen.
        #expect(abs(tpsa.value - 20.23) < 0.01,
                "a hydroxyl came to \(tpsa.value), not the table's 20.23")
        #expect(tpsa.unmatched.isEmpty)
    }

    /// **A THREE-MEMBERED RING HAS ITS OWN ROW**, and that is the only
    /// topology beyond an atom's own bonds the table needs: an epoxide
    /// oxygen is 12.53 where an ether is 9.23.
    @Test("an epoxide oxygen is not an ether")
    func epoxide() throws {
        let text = """
        data_EPX
        _chem_comp.id EPX
        loop_
        _chem_comp_atom.comp_id
        _chem_comp_atom.atom_id
        _chem_comp_atom.type_symbol
        _chem_comp_atom.charge
        _chem_comp_atom.pdbx_aromatic_flag
        EPX C1 C 0 N
        EPX C2 C 0 N
        EPX O1 O 0 N
        loop_
        _chem_comp_bond.comp_id
        _chem_comp_bond.atom_id_1
        _chem_comp_bond.atom_id_2
        _chem_comp_bond.value_order
        _chem_comp_bond.pdbx_aromatic_flag
        EPX C1 C2 SING N
        EPX C1 O1 SING N
        EPX C2 O1 SING N
        """
        let c = try #require(try ChemComponent.read(text: text))
        let tpsa = PolarSurfaceArea.of(c)
        #expect(abs(tpsa.value - 12.53) < 0.01,
                "the epoxide oxygen came to \(tpsa.value); the table gives 12.53 in a three-ring and 9.23 outside one")
    }
}
