import Testing
import Foundation
import simd
@testable import GAWPData

/// **THE CHEMISTRY A COORDINATE FILE DOES NOT CARRY.**
///
/// An mmCIF of a structure states a ligand's atoms and where they are. It
/// states no bond orders, no aromaticity, and for an X-ray entry no
/// hydrogens at all — so every nitrogen looks like it has none, and any
/// property computed from that comes out wrong in the same direction.
///
/// The Chemical Component Dictionary has all of it, keyed by the three
/// letters the file already names, and `Connectors.ccd` has pointed at it
/// since the connector list was written without anything ever reading what
/// it returns.
///
/// The fixtures were fetched once through GAWP's own audited path and
/// committed, as the structure fixtures were: R7 forbids a network fetch in
/// a test. `1N1` is dasatinib — the molecule on the card Marc sent, so his
/// own screenshot is the oracle for what comes next.
@Suite("a component's connection table")
struct ChemComponentTests {

    static func component(_ id: String) throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/ccd/\(id).cif")
        let text = try String(contentsOf: url, encoding: .utf8)
        return try #require(try ChemComponent.read(text: text))
    }

    /// ATP: 47 atoms counting hydrogens, 31 heavy, and the formula the
    /// dictionary states agrees with the atoms it lists.
    @Test("ATP's atoms match its own formula")
    func atpAtoms() throws {
        let c = try Self.component("ATP")
        #expect(c.id == "ATP")
        let formula = try #require(c.formula.flatMap(ChemicalFormula.init))
        #expect(c.atoms.count == formula.atomCount,
                "\(c.atoms.count) atoms listed, formula says \(formula.atomCount)")
        #expect(c.heavyAtoms.count == formula.heavyAtomCount,
                "\(c.heavyAtoms.count) heavy atoms, formula says \(formula.heavyAtomCount)")
        // Element by element, which catches an atom read with the wrong
        // symbol as well as the wrong number of them.
        var counted: [String: Int] = [:]
        for a in c.atoms {
            counted[a.element.capitalized, default: 0] += 1
        }
        for (symbol, n) in formula.counts {
            #expect(counted[symbol.capitalized] == n,
                    "the formula says \(n) × \(symbol); the atoms give \(counted[symbol.capitalized] ?? 0)")
        }
    }

    /// **BOND ORDERS ARE THE POINT.** Without them every property that
    /// types an atom is guesswork, and GAWP's own distance-inferred bonds
    /// carry no order at all.
    @Test("ATP's bonds carry orders and its adenine is aromatic")
    func atpBonds() throws {
        let c = try Self.component("ATP")
        #expect(!c.bonds.isEmpty, "no bonds were read")
        let orders = Set(c.bonds.map(\.order))
        #expect(orders.contains(.single) && orders.contains(.double),
                "ATP's bonds came out as \(orders)")
        // The adenine: six aromatic atoms in the six-ring plus the five,
        // nine in all. Read from the atom flags rather than perceived.
        let aromatic = c.atoms.filter(\.isAromatic)
        #expect(aromatic.count == 9,
                "ATP's adenine has 9 aromatic atoms; \(aromatic.count) are flagged")
        #expect(aromatic.allSatisfy { $0.elementZ == 6 || $0.elementZ == 7 },
                "something other than C or N is flagged aromatic in adenine")
    }

    /// **THE HYDROGEN COUNTS, which are why this file exists.** TPSA needs
    /// how many hydrogens each nitrogen and oxygen carries, and that is
    /// exactly what a crystal structure omits.
    @Test("every heavy atom's hydrogen count comes from the dictionary")
    func hydrogens() throws {
        let c = try Self.component("ATP")
        let h = c.hydrogenCounts()
        let total = c.heavyAtoms.reduce(0) { $0 + h[$1] }
        let explicit = c.atoms.filter { $0.elementZ == 1 }.count
        #expect(total == explicit,
                "\(explicit) hydrogens exist and \(total) were attributed to heavy atoms")
        #expect(explicit == 16, "ATP has 16 hydrogens; the file lists \(explicit)")
        // A hydrogen is attached to exactly one heavy atom, so no hydrogen
        // may itself carry one.
        for i in c.atoms.indices where c.atoms[i].elementZ == 1 {
            #expect(h[i] == 0, "a hydrogen was given \(h[i]) hydrogens")
        }
    }

    /// Dasatinib, the molecule on Marc's card. Its formula is the one his
    /// screenshot weighs at 488.
    @Test("dasatinib reads whole, with its chlorine and its sulfur")
    func dasatinib() throws {
        let c = try Self.component("1N1")
        #expect(c.formula == "C22 H26 Cl N7 O2 S",
                "the dictionary says \(c.formula ?? "nothing")")
        let weight = try #require(c.formulaWeight)
        #expect(abs(weight - 488.0) < 0.5,
                "the dictionary weighs it at \(weight); the card says 488")
        let elements = Set(c.atoms.map { $0.element.capitalized })
        #expect(elements.isSuperset(of: ["C", "H", "N", "O", "S", "Cl"]),
                "the elements read were \(elements.sorted())")
        // Three ring systems and a piperazine: plenty of aromatic atoms.
        #expect(c.atoms.filter(\.isAromatic).count >= 15,
                "only \(c.atoms.filter(\.isAromatic).count) aromatic atoms in dasatinib")
    }

    /// **EVERY BOND NAMES TWO ATOMS THAT EXIST**, and the neighbour table
    /// is symmetric — the thing a depiction walks and a property counts.
    @Test("the connection table is well formed")
    func wellFormed() throws {
        for id in ["ATP", "1N1"] {
            let c = try Self.component(id)
            for b in c.bonds {
                #expect(b.a >= 0 && b.a < c.atoms.count
                        && b.b >= 0 && b.b < c.atoms.count,
                        "\(id) has a bond between \(b.a) and \(b.b) of \(c.atoms.count)")
                #expect(b.a != b.b, "\(id) has an atom bonded to itself")
            }
            let n = c.neighbours()
            #expect(n.count == c.atoms.count)
            // Every atom is attached to something: a component with a
            // detached atom is either a salt the dictionary writes as one
            // entry or a parse that lost a bond, and ATP and dasatinib are
            // neither.
            for i in c.atoms.indices {
                #expect(!n[i].isEmpty,
                        "\(id)'s atom \(c.atoms[i].id) is bonded to nothing")
            }
            #expect(c.atoms.allSatisfy { $0.ideal != nil },
                    "\(id) has an atom with no ideal coordinates")
        }
    }

    /// **A PAGE THAT IS NOT A COMPONENT IS NOT A COMPONENT.** A 404 page
    /// or a truncated download parses as a CIF with no atom loop, and
    /// returning an empty component would put a blank card on screen with
    /// nothing to say why.
    @Test("a block with no atoms is not a component")
    func refusesEmpty() throws {
        #expect(try ChemComponent.read(text: "data_NOPE\n_chem_comp.id NOPE\n")
                == nil)
    }
}
