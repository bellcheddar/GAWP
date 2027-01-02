import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// `rename` and `renumber` through the one dispatch both binaries use,
/// 2027-01-01.
@Suite("a renaming holds for the whole script, in the app and the tool alike")
struct RenamingDispatchTests {

    private func structure() throws -> Structure {
        try StructureFile.read(
            contentsOf: URL(fileURLWithPath: "fixtures/cif/1atp.cif"))
    }

    private func parse(_ lines: [String]) throws -> [Statement] {
        try lines.map { try Canon.parse($0) }
    }

    private func count(_ phrase: String, in s: Structure) throws -> Int {
        let st = try Canon.parse("select \(phrase)")
        return try SelectionEngine(structure: s)
            .resolve(try #require(st.object)).count
    }

    @Test("the statements are applied: the new name resolves and the old does not")
    func applied() throws {
        let s = try structure()
        let atoms = try count("chain I", in: s)
        #expect(atoms > 0)
        let out = MutationDispatch.apply(
            try parse(["rename chain I to chain P", "renumber chain P from 1"]),
            to: s)
        #expect(out.refusals.isEmpty, "\(out.refusals)")
        #expect(out.applied.count == 2, "\(out.applied)")
        #expect(out.changed)
        #expect(try count("chain P", in: out.structure) == atoms)
        #expect(try count("residue 1 of chain P", in: out.structure) > 0)
        #expect(out.structure.atomCount == s.atomCount)
    }

    @Test("the old name is answered with what it is called now")
    func oldNameSaysWhere() throws {
        let out = MutationDispatch.apply(
            try parse(["rename chain I to chain P"]), to: try structure())
        do {
            _ = try count("chain I", in: out.structure)
            Issue.record("chain I still resolves")
        } catch {
            let said = "\(error)"
            #expect(said.contains("chain P") && said.contains("whole script"),
                    "\(said)")
        }
    }

    /// The order a script is replayed in: a renaming written BELOW a
    /// mutation that uses the new name still comes first, because the
    /// tool renames at load and the app replays this list.
    @Test("renamings are replayed first, in the order said")
    func renamingsFirst() throws {
        let s = try structure()
        let script = try parse([
            "mutate residue 10 of chain P to alanine",
            "rename chain I to chain P",
            "colour chain P in red",
            "renumber chain P from 1",
        ])
        let kept = MutationDispatch.effective(script, loaded: []).kept
        #expect(kept.map { $0.render() } == [
            "rename chain I to chain P",
            "renumber chain P from 1",
            "mutate residue 10 of chain P to alanine",
        ])
        let out = MutationDispatch.apply(kept, to: s)
        #expect(out.refusals.isEmpty, "\(out.refusals)")
        #expect(MutationDispatch.renamings(in: script).count == 2)
    }

    @Test("what cannot be done is refused aloud and changes nothing", arguments: [
        ("rename chain E to chain I", "already a chain I"),
        ("rename chain Q to chain Z", "not in this structure"),
        ("rename residues 15 to 40 of chain E to chain Z", "whole chain"),
        ("rename the protein to chain Z", "2 chains"),
        ("renumber residues 15 to 40 of chain E from 41", "already has a residue"),
    ])
    func refused(line: String, why: String) throws {
        let s = try structure()
        let out = MutationDispatch.apply(try parse([line]), to: s)
        #expect(out.applied.isEmpty, "\(out.applied)")
        #expect(!out.changed)
        #expect(out.refusals.count == 1
                && out.refusals[0].contains("NOT APPLIED")
                && out.refusals[0].contains(why), "\(out.refusals)")
        #expect(out.structure.chains.map(\.authAsymID)
                == s.chains.map(\.authAsymID))
    }

    @Test("both verbs are in the one list of verbs that change the structure")
    func oneList() {
        #expect(MutationDispatch.verbs.contains(.rename))
        #expect(MutationDispatch.verbs.contains(.renumber))
        #expect(MutationDispatch.verbs.contains(.mutate))
        // Neither names atoms for the emptiness report: by the time it
        // asks, the old name is gone, which is the statement working.
        #expect(Verb.rename.objectIsNotAnAtomSelection)
        #expect(Verb.renumber.objectIsNotAnAtomSelection)
    }
}
