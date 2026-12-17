import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

/// **`SYMMETRY_MAPS.md` §1.5 — WHAT SYMMETRY IS ACTUALLY FOR.**
///
/// > Not "show mates" as an end in itself. Two real daily questions: **is
/// > this interface real?** and **is my ligand on a special position or at
/// > a crystal contact?** … The useful selector is contact-driven, and the
/// > filter term `a crystal contact` (`ANNOTATION.md` §8) is exactly this.
///
/// The term parsed from the day the multi-word flags went in, and the
/// engine refused it: *"the filter 'a crystal contact' needs data GAWP has
/// not computed yet"* — true, and still true for the six days after
/// `SymmetryExpander` arrived and nothing asked it this question. That is
/// the "built but not wired" shape this project keeps finding, with the
/// refusal as its only symptom.
@Suite("residues at a crystal contact")
struct CrystalContactTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static func select(_ phrase: String, in name: String) throws -> Selection {
        let s = try structure(name)
        let st = try Canon.parse("select \(phrase)")
        return try SelectionEngine(structure: s)
            .resolve(try #require(st.object))
    }
}

extension CrystalContactTests {

    /// **A crystal has contacts, and they are a minority of the surface.**
    ///
    /// The number is not asserted exactly — it depends on the vdW radii and
    /// the 0.5 Å tolerance, which are `contacting`'s and may be tuned — but
    /// the SHAPE of the answer is the claim: some residues, not none, and
    /// nothing like all of them. An empty answer and a full one are the two
    /// ways this filter can be wrong while looking like it works.
    @Test("1ATP has crystal contacts, and most residues are not at one")
    func kinaseHasContacts() throws {
        let s = try Self.structure("1atp")
        let sel = try Self.select("residues a crystal contact", in: "1atp")
        let residues = Set(sel.atomIndices.map { s.atoms.residueIndex[$0] })
        #expect(!residues.isEmpty, "no residue touches a neighbouring copy")
        let fraction = Double(residues.count) / Double(s.residues.count)
        #expect(fraction < 0.5,
                "\(residues.count) of \(s.residues.count) residues are at a contact, which is not a crystal contact surface")
    }

    /// **1CRN is the fixture that catches a wrong cell.** It is monoclinic
    /// (β = 90.77°), so an orthorhombic-only assumption shows here and
    /// nowhere else in the committed set — the same reason `CrystalFrame`'s
    /// own tests lean on it.
    @Test("1CRN's contacts come out of its monoclinic cell")
    func crambinHasContacts() throws {
        let sel = try Self.select("residues a crystal contact", in: "1crn")
        #expect(!sel.atomIndices.isEmpty,
                "crambin packs tightly and this found no contact at all")
    }

    /// **THE ANSWER AGREES WITH WHAT THE VIEWER DRAWS.** The mates this
    /// filter tests against are `SymmetryExpander.mates`, which is what
    /// `show the symmetry mates` puts on screen — so a residue selected
    /// here is a residue the user can SEE touching a copy. Two different
    /// definitions would make the picture and the selection disagree,
    /// which is the defect this project calls two copies of one rule.
    /// **THE CLAIM IS PER RESIDUE, BECAUSE THE ANSWER IS PER RESIDUE.**
    ///
    /// Written first as "every selected ATOM is within reach of a mate",
    /// which failed on atom 18 at 7.27 Å — and the code was right. `residues
    /// a crystal contact` is residue-granular (GRAMMAR.md §5.2: a residue
    /// filter answers in residues), so one atom of a residue touching a
    /// copy selects the whole residue, and a lysine's Cα can sit 7 Å behind
    /// its NZ. Asserting the atom-level property measured a granularity the
    /// engine never claimed; this asserts the one it does.
    ///
    /// Kept rather than deleted because the useful half is the same: a
    /// residue with NO atom in reach is a false positive, and that is what
    /// a wrong transform or a wrong probe radius produces.
    @Test("every selected residue has an atom within reach of a mate")
    func contactsAreRealContacts() throws {
        let s = try Self.structure("1atp")
        let sel = try Self.select("residues a crystal contact", in: "1atp")
        let mates = try SymmetryExpander.mates(of: s, within: 5.0)
            .filter { !$0.isIdentity }
        #expect(!mates.isEmpty)
        // The loosest possible contact: the largest vdW pair plus the
        // tolerance. Every selected residue must have ONE heavy atom inside
        // that of some mate's heavy atom.
        let loosest = Element.widestRadius + Element.widestRadius + 0.5
        // The mates' heavy atoms, transformed once rather than per atom:
        // the first spelling of this test transformed them inside the inner
        // loop and took 1.2 s on one fixture.
        var mateX: [Float] = [], mateY: [Float] = [], mateZ: [Float] = []
        for m in mates {
            for t in 0..<s.atoms.count where s.atoms.elementZ[t] != 1 {
                let p = m.transform.apply(x: s.atoms.x[t],
                                          y: s.atoms.y[t],
                                          z: s.atoms.z[t])
                mateX.append(p.x); mateY.append(p.y); mateZ.append(p.z)
            }
        }
        var byResidue: [Int: [Int]] = [:]
        for a in sel.atomIndices where s.atoms.elementZ[a] != 1 {
            byResidue[Int(s.atoms.residueIndex[a]), default: []].append(a)
        }
        var offender = -1
        var worst: Float = 0
        for (r, atoms) in byResidue {
            var best: Float = .greatestFiniteMagnitude
            for a in atoms {
                for k in 0..<mateX.count {
                    let dx = mateX[k] - s.atoms.x[a]
                    let dy = mateY[k] - s.atoms.y[a]
                    let dz = mateZ[k] - s.atoms.z[a]
                    best = min(best, dx * dx + dy * dy + dz * dz)
                }
            }
            if best.squareRoot() > loosest { offender = r; worst = best }
            if offender >= 0 { break }
        }
        #expect(offender < 0,
                "residue \(offender) has no atom within \(loosest) Å of a mate — its nearest is \(worst.squareRoot()) Å")
    }

    /// **A FILE WITH NO CRYSTAL IS TOLD SO, NOT GIVEN AN EMPTY ANSWER.**
    ///
    /// An empty selection reads as "no residue is at a crystal contact",
    /// which is a statement about a crystal this file does not describe —
    /// and false of nearly every protein that has one. Predicted models are
    /// the common case and the dangerous one, because a user comparing a
    /// prediction with a structure would read the empty answer as a
    /// difference between them.
    @Test("a predicted model is refused by name")
    func predictedModelIsRefused() throws {
        let s = try Self.structure("synth-pred")
        let st = try Canon.parse("select residues a crystal contact")
        let engine = SelectionEngine(structure: s)
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(try #require(st.object))
        }
    }

    /// And the refusal says WHICH half is missing, because a file can have
    /// a cell and no group or a group and no cell, and the two are fixed
    /// differently.
    @Test("the refusal names what the file does not state")
    func refusalNamesTheGap() throws {
        let s = try Self.structure("synth-pred")
        let st = try Canon.parse("select residues a crystal contact")
        do {
            _ = try SelectionEngine(structure: s)
                .resolve(try #require(st.object))
            Issue.record("a predicted model answered a crystal question")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("unit cell") || said.contains("space group"),
                    "the refusal does not say what is missing: \(said)")
            #expect(said.contains("crystal"),
                    "the refusal does not name the crystal: \(said)")
        }
    }
}

extension CrystalContactTests {

    /// **HAEMOGLOBIN IS THE WHOLE POINT OF THE DISTINCTION.**
    ///
    /// 1HHO's assembly 1 is `oper_expression 1,2`, and operator 2 is
    /// labelled in the file itself as a *crystal symmetry operation*,
    /// `7_555` (`y,x,-z`): the α₂β₂ tetramer is generated by a
    /// crystallographic two-fold. A selector that sorted contacts by "did a
    /// symop make it" would call the most-taught interface in structural
    /// biology a packing artefact.
    @Test("1HHO's tetramer interface is biological, not a lattice contact")
    func haemoglobinTetramerIsBiological() throws {
        let s = try Self.structure("1hho")
        let engine = SelectionEngine(structure: s)
        let split = try engine.neighbourContacts()
        #expect(!split.biological.atomIndices.isEmpty,
                "the α₂β₂ interface came back as nothing at all")
        // The two sets are disjoint by construction; asserted because a
        // contact counted twice would inflate both answers.
        let both = split.biological.atomIndices.filter {
            split.crystal.contains($0)
        }
        #expect(both.isEmpty,
                "\(both.count) atoms are in both the biological and the crystal set")
    }

    /// And 1ATP, whose assembly is the deposited two chains under the
    /// identity, has no biological interface to find beyond them — every
    /// neighbour it touches is lattice.
    @Test("an assembly of one deposited copy makes every neighbour lattice")
    func identityAssemblyMeansAllCrystal() throws {
        let s = try Self.structure("1atp")
        let split = try SelectionEngine(structure: s).neighbourContacts()
        #expect(split.biological.atomIndices.isEmpty,
                "1ATP's assembly is the identity and something was called biological")
        #expect(!split.crystal.atomIndices.isEmpty,
                "a P2₁2₁2₁ crystal with no contacts at all")
    }
}

extension CrystalContactTests {

    /// **THE NUMBER GAWP PRINTS AND THE NUMBER THE FILE USES ARE DIFFERENT
    /// NUMBERS FOR THE SAME OPERATION.**
    ///
    /// 1HHO's `pdbx_struct_oper_list` names the assembly's second operator
    /// `7_555`, triplet `y,x,-z`. GAWP's own index for that operation is 8,
    /// because `Symop.operators(ofSpaceGroup:)` orders P4₁2₁2 its own way —
    /// so `copies 8 lattice, 1 in the assembly (symop 8)` invited a reader
    /// to look up operator 8 of this space group and find a different
    /// operation. The index is frozen into figure records (`GRAMMAR.md` §6)
    /// and cannot be renumbered; the triplet is added beside it instead.
    ///
    /// This asserts the TRIPLET, not the index: the index may change if the
    /// table's order ever does, and `y,x,-z` is the claim the CIF makes.
    @Test("the printed operator spells itself out, not just its index")
    func mateNamesItsOperator() throws {
        let s = try Self.structure("1hho")
        let split = try SelectionEngine(structure: s).neighbourContacts()
        let named = split.biologicalMates.map {
            SymmetryExpander.spelled($0, of: s)
        }
        #expect(named.count == 1,
                "1HHO's assembly generates one mate, not \(named.count)")
        let one = try #require(named.first)
        #expect(one.contains("(y,x,-z)"),
                "the assembly's operator is 7_555 y,x,-z in the file; GAWP printed \(one)")
    }

    /// A provenance GAWP cannot spell comes back unchanged rather than
    /// mangled: a file with no space group has no operator table to index,
    /// and a label is better than a wrong label.
    @Test("an unspellable provenance is returned as it came")
    func unspellableIsUntouched() throws {
        let s = try Self.structure("synth-pred")
        #expect(SymmetryExpander.spelled("symop 3", of: s) == "symop 3")
        let real = try Self.structure("1hho")
        #expect(SymmetryExpander.spelled("symop 9999", of: real) == "symop 9999",
                "an index past the end of the table must not be invented")
    }
}
