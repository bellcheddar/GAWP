import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPData

/// **A MEASUREMENT OF THE ATOMS THAT ARE SELECTED — 2027-01-02.**
///
/// “Measure the angle between three atoms” is pick, then ask. Every
/// number here is compared with the sentence that names the atoms in
/// order, which has been measured since 2026-12-29: the selection has no
/// order, so what is under test is that the bonds give it the right one.
@MainActor
@Suite("A measurement of the selected atoms")
struct SelectedAtomsMeasureTests {

    static let s: Structure = try! MeasureDispatchTests.kinase()

    private func value(_ text: String, selected: String? = nil) throws -> Float? {
        LoadDefaults.evaluate(try Canon.parse(text), in: Self.s,
                              antecedent: selected)?.value
    }

    /// What a selection of these atoms is called once it is made: the
    /// canonical text of `select atoms named CA, C and O in residue 72`,
    /// which is what the scene hands on as the antecedent.
    private func at(_ names: [String]) -> String {
        names.map { "atoms named \($0) in residue 72" }
            .joined(separator: " and ")
    }

    @Test("three selected atoms: the angle at the one bonded to both",
          arguments: [["CA", "C", "O"], ["N", "CA", "C"], ["C", "CA", "CB"]])
    func angle(_ names: [String]) throws {
        let named = try #require(try value(
            "measure the angle between \(at([names[0]])), "
            + "\(at([names[1]])) and \(at([names[2]]))"))
        // Selected in every order a set can be written in: the same.
        for order in [names, names.reversed(), [names[1], names[0], names[2]]] {
            let got = try #require(
                try value("measure the angle of it", selected: at(order)),
                "\(order) was not measured")
            #expect(abs(got - named) < 0.01, "\(order): \(got) against \(named)")
        }
        // And it is not the angle at one of the ends.
        let wrong = try #require(try value(
            "measure the angle between \(at([names[1]])), "
            + "\(at([names[0]])) and \(at([names[2]]))"))
        #expect(abs(wrong - named) > 5,
                "the angle at an end is \(wrong), too close to \(named) to tell them apart")
    }

    @Test("naming nothing, with three atoms selected, is those atoms")
    func bare() throws {
        let sel = at(["CA", "C", "O"])
        let a = try #require(try value("measure the angle", selected: sel))
        let b = try #require(try value("measure the angle of it", selected: sel))
        let c = try #require(try value("measure the angle of the selection",
                                       selected: sel))
        #expect(a == b && b == c)
        // With nothing selected it is what it was: not measured.
        #expect(try value("measure the angle") == nil)
        #expect(try value("measure the dihedral") == nil)
    }

    @Test("four selected atoms: the dihedral along their bonds")
    func dihedral() throws {
        let named = try #require(try value(
            "measure the dihedral between \(at(["N"])), \(at(["CA"])), "
            + "\(at(["C"])) and \(at(["O"]))"))
        for order in [["N", "CA", "C", "O"], ["O", "C", "CA", "N"],
                      ["C", "N", "O", "CA"]] {
            let got = try #require(
                try value("measure the dihedral of it", selected: at(order)))
            #expect(abs(got - named) < 0.01, "\(order): \(got) against \(named)")
        }
        #expect(try #require(try value("measure the torsion",
                                       selected: at(["N", "CA", "C", "O"])))
                == (try value("measure the dihedral of it",
                              selected: at(["N", "CA", "C", "O"]))))
    }

    @Test("two selected atoms: the distance, named or not")
    func distance() throws {
        let named = try #require(try value(
            "measure the distance between \(at(["CA"])) and \(at(["O"]))"))
        let got = try #require(try value("measure the distance",
                                         selected: at(["CA", "O"])))
        #expect(abs(got - named) < 0.001)
    }

    /// Choosing a middle where the bonds give none would be inventing the
    /// question.
    @Test("atoms not bonded in a row are not measured")
    func unbonded() throws {
        // N and O are both two bonds from CB: nothing is bonded to both.
        #expect(try value("measure the angle of it",
                          selected: at(["N", "CB", "O"])) == nil)
        #expect(try value("measure the dihedral of it",
                          selected: at(["N", "CB", "O", "C"])) == nil)
        #expect(try value("measure the angle of it",
                          selected: "the ligand") == nil)
        #expect(try value("measure the angle of it",
                          selected: at(["CA", "C"])) == nil)
    }

    /// A glycine is four atoms. It is also a residue, and `measure the
    /// dihedral of residue 52` has meant its φ, ψ and ω since December.
    @Test("a four-atom residue keeps its backbone torsions")
    func glycine() throws {
        let sel = try SelectionEngine(structure: Self.s).resolve(
            try #require(try Canon.parse("show residue 52").object))
        try #require(sel.count == 4, "residue 52 is \(sel.count) atoms here, not the glycine this test is about")
        let r = try #require(LoadDefaults.evaluate(
            try Canon.parse("measure the dihedral of residue 52"),
            in: Self.s, antecedent: nil))
        #expect(r.criteria.contains("phi"), "\(r.criteria)")
        let viaIt = try #require(LoadDefaults.evaluate(
            try Canon.parse("measure the dihedral of it"),
            in: Self.s, antecedent: "residue 52"))
        #expect(viaIt.criteria.contains("phi"), "\(viaIt.criteria)")
    }

    @Test("the middle of three and the chain of four, from the bonds")
    func bonds() throws {
        func index(_ name: String) throws -> Int {
            let sel = try SelectionEngine(structure: Self.s).resolve(
                try #require(try Canon.parse("show \(at([name]))").object))
            try #require(sel.count == 1)
            return sel.atomIndices[0]
        }
        let n = try index("N"), ca = try index("CA"), c = try index("C"),
            o = try index("O"), cb = try index("CB")
        #expect(Measure.bondedMiddle(Self.s, [n, c, ca]) == ca)
        #expect(Measure.bondedMiddle(Self.s, [o, ca, c]) == c)
        #expect(Measure.bondedMiddle(Self.s, [n, cb, o]) == nil)
        #expect(Measure.bondedMiddle(Self.s, [n, ca]) == nil)
        #expect(Measure.bondedMiddle(Self.s, [n, n, ca]) == nil)
        let chain = try #require(Measure.bondedChain(Self.s, [o, n, c, ca]))
        #expect(chain == [n, ca, c, o] || chain == [o, c, ca, n])
        #expect(chain[0] < chain[3])
        // N, CA, CB, C: CA is bonded to all three and nothing is in a row.
        #expect(Measure.bondedChain(Self.s, [n, ca, cb, c]) == nil)
    }
}
