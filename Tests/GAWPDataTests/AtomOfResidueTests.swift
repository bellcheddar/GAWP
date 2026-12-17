import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

/// **ONE ATOM OF ONE RESIDUE, WHICH COULD NOT BE SAID.**
///
/// Marc asked for the ligand depiction to be clickable, and §1 says nothing
/// changes the figure without a script line. So a click has to write a
/// sentence — and on 2026-12-08 there was no sentence for "the PG of this
/// ATP".
///
/// `select atoms named PG of residue 355 of chain E` parsed exactly right,
/// three filters deep, and then refused with *"nothing in this structure
/// is called 'residue 355'"* about a residue plainly in the file. `chain E`
/// resolved, by the same `of <kind> <id>` shape, because the resolver had a
/// branch for chains and none for residues.
///
/// The ways round it are both wrong rather than inconvenient:
/// `atoms named O of chain E` takes the backbone oxygen of every residue in
/// the chain, and the `and` form is a union — it returned all 31 atoms of
/// the ATP. Both would have made a click that selects the wrong thing and
/// looks like it worked.
@Suite("one atom of one residue")
struct AtomOfResidueTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static func count(_ phrase: String, in s: Structure) throws -> Int {
        let engine = SelectionEngine(structure: s)
        return try engine.resolve(Canon.parse("select \(phrase)").object!).count
    }

    /// The sentence a click on the ligand card writes.
    @Test("a named atom of a numbered residue is one atom")
    func oneAtom() throws {
        let s = try Self.structure("1atp")
        let whole = try Self.count("residue 355 of chain E", in: s)
        #expect(whole == 31, "1ATP's ATP has 31 atoms, this read \(whole)")
        for name in ["PG", "PA", "O1G", "N1"] {
            let n = try Self.count(
                "atoms named \(name) of residue 355 of chain E", in: s)
            #expect(n == 1, "atoms named \(name) of residue 355 of chain E selected \(n), not one atom")
        }
    }

    /// **AND IT IS THE RESIDUE THAT NARROWS IT, NOT THE CHAIN.** `CA` is in
    /// every amino acid, so this is the case the chain-qualified form gets
    /// wrong — and the one a click on a protein atom would hit.
    @Test("the residue is what makes it one")
    func theResidueNarrows() throws {
        let s = try Self.structure("1atp")
        let inChain = try Self.count("atoms named CA of chain E", in: s)
        let inResidue = try Self.count(
            "atoms named CA of residue 50 of chain E", in: s)
        #expect(inChain > 100, "chain E should have hundreds of CA, had \(inChain)")
        #expect(inResidue == 1, "residue 50's CA selected \(inResidue)")
    }

    /// `of` and `in` express the same relation, and the resolver reached
    /// this one through `ofStructure`; `inScope` had its own fallback. A
    /// branch that serves one preposition and not the other is the defect
    /// `OfEntityTests` was written for, found again a year later.
    @Test("of and in agree about a residue")
    func ofAndIn() throws {
        let s = try Self.structure("1atp")
        let a = try Self.count("atoms of residue 355 of chain E", in: s)
        let b = try Self.count("atoms in residue 355 of chain E", in: s)
        #expect(a == b, "of \(a) vs in \(b)")
        #expect(a == 31, "neither reached the ligand: \(a)")
    }

    /// **LOUD ON A NUMBER THE FILE HAS NOT GOT**, for the reason the
    /// bare-number branch is: a typo that selects nothing silently leaves
    /// the figure unchanged and says so nowhere.
    @Test("a residue that is not there refuses")
    func absentRefuses() throws {
        let s = try Self.structure("1atp")
        #expect(throws: (any Error).self) {
            _ = try Self.count("atoms named CA of residue 99999", in: s)
        }
        // **AND AN ATOM NAME THE RESIDUE HAS NOT GOT.** This is the half
        // that tells the two behaviours apart: the absent residue refuses
        // either way, because without the branch the phrase refuses for
        // the wrong reason and the test cannot see the difference.
        #expect(throws: (any Error).self) {
            _ = try Self.count("atoms named ZZ of residue 355 of chain E",
                               in: s)
        }
    }

    /// **A LIST OF RESIDUES IS NOT SAYABLE**, so the branch does not
    /// pretend to take one. The chain branch beside it loops and unions,
    /// which is what this was written as until the parser refused
    /// `residues 50 and 51` outright. Asserted so that the single-number
    /// read is a decision with a reason rather than a limitation nobody
    /// checked — if the grammar gains the form, this fails and says where
    /// to go.
    @Test("the parser refuses a list before the resolver sees one")
    func noListsYet() throws {
        let s = try Self.structure("1atp")
        #expect(throws: (any Error).self) {
            _ = try Self.count(
                "atoms named CA of residues 50 and 51 of chain E", in: s)
        }
    }
}
