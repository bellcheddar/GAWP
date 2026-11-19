import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("§5's list production, for residues too")
struct ResidueListTests {

    static func structure(_ n: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(n).cif"))
    }

    /// **§5 writes `list := id ("," id)* (("and" | "or") id)?` as part of
    /// `noun-phrase := [count] entity list? filter*`, with no restriction on
    /// which entity.** It was implemented for chains, models and frames only:
    ///
    ///     show residues 238 and 240  → "Nested boolean logic is not part of
    ///                                   the grammar"
    ///     show residues 238, 240     → "Expected a transparency percentage"
    ///
    /// The second is the worse of the two — a comma fell through to the
    /// transparency clause, so the error named a feature the statement never
    /// mentioned.
    @Test("a residue list selects exactly its residues")
    func listSelectsItsResidues() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        // 1UBQ's sequence begins MQIFVKTLTG KTITLEVEPS DTIENVKAKI, so
        // residue 10 is Gly (N CA C O), 20 is Ser (+CB OG) and 30 is Ile
        // (+CB CG1 CG2 CD1): 4, 6 and 8 atoms.
        let two = try engine.resolve(
            Canon.parse("select residues 10 and 20").object!)
        #expect(two.count == 10, "\(two.count) atoms for Gly10 + Ser20")
        let three = try engine.resolve(
            Canon.parse("select residues 10, 20 and 30").object!)
        #expect(three.count == 18, "\(three.count) atoms for Gly+Ser+Ile")
    }

    /// The RANGE form must survive unchanged — there is one representation of
    /// a residue range, and a list must not become a second.
    @Test("a range is still a range")
    func rangeIsUntouched() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        #expect(try Canon.parse("show residues 10 to 12").render()
                == "show residues from 10 to 12")
        let r = try engine.resolve(
            Canon.parse("select residues 10 to 12").object!)
        #expect(r.count > 10, "\(r.count)")
    }

    /// **A typo in a list must be LOUD.** Selecting the others quietly would
    /// leave a figure short of one sidechain with nothing said — and the
    /// author would never know which.
    @Test("a number not in the file is refused")
    func missingNumberRefused() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(
                Canon.parse("select residues 10 and 9999").object!)
        }
    }

    /// `or` over single residues is still a union: a residue cannot be two
    /// numbers at once, so an intersection would select nothing and read as
    /// a silent empty.
    @Test("or over residues is a union")
    func orIsUnion() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select residues 10 or 20").object!)
        #expect(sel.count == 10, "\(sel.count)")
    }
}
