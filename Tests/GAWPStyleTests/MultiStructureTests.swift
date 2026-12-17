import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **More than one structure at a time — the largest unwired item the audit
/// found.**
///
/// `StructureSet`, `Alignment`, `PlacedStructure` and `Aligner` have been in
/// `GAWPData` since task 1.11, `SceneRenderer.build` has taken a `peers:`
/// parameter for as long, and `gawp-cli` has composed multi-structure figures
/// the whole time. **The app held one `structure`**, so a second `load`
/// replaced the first and `align`, `unalign` and `compare` were impossible —
/// three verbs of a closed list of twenty-one.
///
/// These test the set's behaviour, which is what the app now drives. The
/// app's own wiring is asserted by source in `AppSurfaceTests`, because
/// `GAWPApp` is an executable target no test bundle can import.
@Suite("more than one structure")
struct MultiStructureTests {

    static func fixture(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func twoMembers() throws -> StructureSet {
        var set = StructureSet()
        set.add(try fixture("1ubq.cif"), as: "1ubq")
        set.add(try fixture("1d3z.cif"), as: "1d3z")
        return set
    }

    @Test("a second load does not replace the first")
    func bothAreKept() throws {
        let set = try Self.twoMembers()
        #expect(set.names.count == 2, "names: \(set.names)")
        #expect(set.structure("1ubq") != nil, "1ubq was replaced")
        #expect(set.structure("1d3z") != nil, "1d3z is missing")
    }

    /// RMSD 0.52 Å over 76 atoms is what `gawp-cli` reported for this pair.
    /// If the app and the CLI ever disagree, two superpositions of the same
    /// two files print different numbers.
    @Test("align reproduces the CLI's RMSD")
    func alignMatchesTheCLI() throws {
        var set = try Self.twoMembers()
        let a = try set.align("1d3z", to: "1ubq")
        #expect(abs(a.rmsd - 0.52) < 0.05,
                "RMSD \(a.rmsd) Å, expected about 0.52")
        #expect(a.residuePairs.count == 76,
                "paired \(a.residuePairs.count) residues, expected 76")
    }

    /// **ALIGN THEN UNALIGN IS EXACT**, because `Aligner` records a transform
    /// and never moves a coordinate — so `unalign` is a DELETION rather than
    /// an inverse transform. Task 1.11's acceptance, true by construction
    /// instead of by careful arithmetic.
    @Test("unalign is exact, not an inverse")
    func unalignIsExact() throws {
        var set = try Self.twoMembers()
        let before = try #require(set.structure("1d3z")).structure
        _ = try set.align("1d3z", to: "1ubq")
        set.unalign("1d3z")
        let after = try #require(set.structure("1d3z")).structure
        #expect(before.atomCount == after.atomCount, "the atom count changed")
        // Every coordinate, bitwise.
        var drift: Float = 0
        for i in 0..<before.atomCount {
            drift = max(drift, abs(before.atoms.x[i] - after.atoms.x[i]))
            drift = max(drift, abs(before.atoms.y[i] - after.atoms.y[i]))
            drift = max(drift, abs(before.atoms.z[i] - after.atoms.z[i]))
        }
        #expect(drift == 0,
                "align then unalign moved a coordinate by \(drift) Å; it is meant to be a deletion, so this should be exactly zero")
    }

    /// Aligning onto something never loaded is a mistake worth stopping for.
    @Test("aligning to an unloaded member throws")
    func unknownMemberThrows() throws {
        var set = try Self.twoMembers()
        #expect(throws: (any Error).self) {
            _ = try set.align("1d3z", to: "nosuchthing")
        }
    }

    /// `show both` needs two members and SHOULD refuse with one: a user who
    /// loaded one thing and asked for two has made a mistake they want to
    /// hear about.
    @Test("both refuses with a single structure and resolves with two")
    func bothNeedsTwo() throws {
        let one = try Self.fixture("1ubq.cif")
        var single = StructureSet()
        single.add(one, as: "1ubq")
        let solo = SelectionEngine(structure: one, peers: single,
                                   selfName: "1ubq")
        let object = try #require(try Canon.parse("show both").object)
        #expect(throws: (any Error).self) { _ = try solo.resolve(object) }

        let set = try Self.twoMembers()
        let pair = SelectionEngine(structure: one, peers: set,
                                   selfName: "1ubq")
        #expect((try? pair.resolve(object)) != nil,
                "`show both` refused with two structures loaded")
    }
}
