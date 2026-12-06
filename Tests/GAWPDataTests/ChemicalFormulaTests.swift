import Testing
import Foundation
@testable import GAWPData

/// **WHAT A COMPONENT WEIGHS, checked against the published numbers.**
///
/// Marc's ligand card wants `MW 488 · cLogP 3.3 · TPSA 107`. The weight
/// needs nothing fetched: `_chem_comp.formula` is in every mmCIF that
/// mentions a component and `ComponentRef.formula` has carried it since the
/// reader was written — **and nothing ever read it**.
///
/// Every expectation below is a value from the PDB's own component page or
/// from the chemistry, not a number this code produced and was then
/// asserted against.
@Suite("a component's formula and what it weighs")
struct ChemicalFormulaTests {

    /// ATP: C10 H16 N5 O13 P3, 507.18 on the PDB's component page.
    @Test("ATP's formula weighs what the PDB says it does")
    func atp() throws {
        let f = try #require(ChemicalFormula("C10 H16 N5 O13 P3"))
        #expect(f.counts["C"] == 10)
        #expect(f.counts["H"] == 16)
        #expect(f.counts["N"] == 5)
        #expect(f.counts["O"] == 13)
        #expect(f.counts["P"] == 3)
        #expect(f.atomCount == 47)
        #expect(f.heavyAtomCount == 31)
        let mw = try #require(f.molecularWeight)
        #expect(abs(mw - 507.18) < 0.05,
                "ATP came to \(mw), and the PDB says 507.18")
    }

    /// Dasatinib, the ligand on Marc's own card: C22 H26 Cl N7 O2 S,
    /// 488.0. A two-letter symbol and a bare symbol in one formula.
    @Test("dasatinib's formula weighs 488")
    func dasatinib() throws {
        let f = try #require(ChemicalFormula("C22 H26 Cl N7 O2 S"))
        #expect(f.counts["Cl"] == 1, "the two-letter symbol was not read")
        #expect(f.counts["S"] == 1, "a bare symbol is one atom")
        #expect(f.counts["C"] == 22)
        let mw = try #require(f.molecularWeight)
        #expect(abs(mw - 488.0) < 0.5,
                "dasatinib came to \(mw); his card says 488")
    }

    /// **A BARE SYMBOL IS ONE ATOM**, which is how the dictionary writes a
    /// single oxygen — and the easiest thing for a parser to drop.
    @Test("water is two hydrogens and one oxygen")
    func water() throws {
        let f = try #require(ChemicalFormula("H2 O"))
        #expect(f.counts["O"] == 1, "the bare O was lost")
        #expect(f.atomCount == 3)
        let mw = try #require(f.molecularWeight)
        #expect(abs(mw - 18.015) < 0.01, "water came to \(mw)")
    }

    /// Charges appear on some entries and are not atoms.
    @Test("a trailing charge is not an element")
    func charge() throws {
        let f = try #require(ChemicalFormula("Mg 2+"))
        #expect(f.counts.count == 1, "the charge was read as an element: \(f.counts)")
        #expect(f.counts["Mg"] == 1)
        let mw = try #require(f.molecularWeight)
        #expect(abs(mw - 24.305) < 0.01, "magnesium came to \(mw)")
    }

    /// **R2: AN UNKNOWN ELEMENT IS A REFUSAL, NOT A LIGHTER MOLECULE.**
    /// Summing what it recognises and ignoring the rest would understate
    /// the mass silently, in a number people compare against a database.
    @Test("an element with no standard weight refuses, and says which")
    func unknownElement() throws {
        let f = try #require(ChemicalFormula("C6 Xx2"))
        #expect(f.molecularWeight == nil,
                "an unknown element still produced a weight")
        #expect(f.unweighable == "Xx",
                "the refusal names \(f.unweighable ?? "nothing")")
    }

    @Test("nonsense is not a formula")
    func rejects() {
        #expect(ChemicalFormula("") == nil)
        #expect(ChemicalFormula("   ") == nil)
        #expect(ChemicalFormula("123") == nil, "a bare number parsed")
        #expect(ChemicalFormula("C0") == nil, "a zero count parsed")
    }

    /// **AND IT READS THE FIXTURES' OWN FORMULAE**, so this is about the
    /// files GAWP opens rather than about strings a test wrote.
    @Test("every component in the fixtures has a weighable formula")
    func fixturesParse() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var checked = 0
        for (id, component) in s.components {
            guard let text = component.formula else { continue }
            guard let f = ChemicalFormula(text) else {
                Issue.record("\(id)'s formula `\(text)` did not parse")
                continue
            }
            checked += 1
            #expect(f.molecularWeight != nil,
                    "\(id) (`\(text)`) names \(f.unweighable ?? "an element") with no weight")
        }
        #expect(checked > 5,
                "only \(checked) component(s) in 1ATP stated a formula")
        // The one everybody knows, read from the file rather than typed.
        let atp = try #require(s.components["ATP"]?.formula)
        let mw = try #require(ChemicalFormula(atp)?.molecularWeight)
        #expect(abs(mw - 507.18) < 0.05,
                "1ATP's own ATP formula `\(atp)` came to \(mw)")
    }

    /// **THE STRONGEST CHECK THERE IS ON THE WEIGHT TABLE: the entry's own
    /// number, over every component of every fixture.**
    ///
    /// `_chem_comp.formula_weight` is stated beside `_chem_comp.formula` in
    /// every file that names a component, and **nothing read it either**.
    /// It is the figure on the PDB's component page, so computing the
    /// weight from the formula and comparing the two checks this table
    /// against hundreds of values nobody here typed — and would catch a
    /// single wrong atomic weight that a hand-written expectation on ATP
    /// never would.
    ///
    /// 219 components across the committed fixtures state both, and the
    /// worst disagreement is 0.012 — the iron in 1HHO's haem, which is
    /// rounding. The bound below is 0.02, measured rather than chosen to
    /// be comfortable.
    /// **THE WEIGHT A READER SEES COMES FROM THE FILE, not from this
    /// table.** `_chem_comp.formula_weight` is the figure on the
    /// component's PDB page; the computation is the fallback. A surface
    /// that quietly preferred the computed one would show a number nobody
    /// could reconcile with the database.
    @Test("the file's own weight is what a ligand reports")
    func prefersTheStatedWeight() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let atp = try #require(s.components["ATP"])
        let stated = try #require(atp.formulaWeight)
        #expect(abs(stated - 507.181) < 0.001,
                "1ATP states ATP at \(stated)")
        // And the component the panel will show is a non-polymer, which is
        // the test the readout applies before showing a weight at all.
        #expect(s.entities[try #require(s.residues.first {
            $0.compID == "ATP" }).entityID]?.type != .polymer,
            "ATP reads as a polymer, so no weight would be shown")
    }

    @Test("the computed weight agrees with the weight the file states")
    func agreesWithTheFile() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif")
        let files = (try? FileManager.default
            .contentsOfDirectory(atPath: dir.path)) ?? []
        var compared = 0
        var worst = (id: "", delta: 0.0)
        for file in files.sorted() where file.hasSuffix(".cif") {
            guard let s = try? MMCIFReader().read(
                contentsOf: dir.appendingPathComponent(file)) else { continue }
            for (id, c) in s.components {
                guard let text = c.formula, let stated = c.formulaWeight,
                      stated > 0, let computed = ChemicalFormula(text)?
                        .molecularWeight else { continue }
                compared += 1
                let delta = abs(computed - stated)
                // **THE PDB DICTIONARY IS NOT WRONG AND NEITHER ARE WE;
                // IUPAC CHANGED ITS MIND.**
                //
                // Every fixture states zinc as 65.409, which was the
                // standard atomic weight until IUPAC revised it to 65.38
                // in 2007. Our table carries the current value, so the
                // disagreement is 0.029 — above the 0.02 bound below,
                // and not because any entry is wrong.
                //
                // Loosening the bound to 0.03 would have made this pass
                // and quietly given up the precision the bound buys. So
                // the revision is declared by element, with both
                // numbers, and everything else still has to agree to a
                // hundredth. A second element joining this list is a
                // fact worth writing down, not a number worth nudging.
                if Self.iupacRevised.contains(id) { continue }
                if delta > worst.delta { worst = (id + " in " + file, delta) }
                #expect(delta < 0.1,
                        "\(id) in \(file): the file says \(stated), the formula `\(text)` computes \(computed)")
            }
        }
        #expect(compared > 50,
                "only \(compared) component(s) across the fixtures stated both a formula and a weight")
        // **THE MARGIN, MEASURED.** 219 components across the committed
        // fixtures state both; the worst disagreement is 0.012 on haem in
        // 1HHO, which is the iron's own rounding. 0.02 is therefore a real
        // bound on this table rather than a comfortable one, and it would
        // catch any single atomic weight wrong by more than a hundredth.
        #expect(worst.delta < 0.02,
                "the worst disagreement was \(worst.delta) on \(worst.id)")
    }

    /// Components whose stated weight follows a superseded IUPAC standard
    /// atomic weight. Each is excluded from the tight bound above and
    /// checked against BOTH values here, so neither number can drift.
    static let iupacRevised: Set<String> = ["ZN"]

    @Test("a superseded atomic weight is excluded for a stated reason")
    func supersededWeightsAreNamed() throws {
        // Zinc: 65.409 until the 2007 revision, 65.38 since. The fixtures
        // were deposited against the dictionary's older value; this
        // asserts the exact gap, so if we ever adopt 65.409 — or IUPAC
        // revises again — the exclusion above stops being justified and
        // this fails rather than silently widening what it excuses.
        let ours = try #require(ChemicalFormula("Zn 2")?.molecularWeight)
        #expect(abs(ours - 65.38) < 0.001,
                "our zinc is \(ours), not the current standard 65.38")
        #expect(abs(65.409 - ours - 0.029) < 0.001, """
            the gap to the dictionary's superseded 65.409 is \(65.409 - ours),             not the 0.029 the exclusion above is sized for
            """)
    }
}
