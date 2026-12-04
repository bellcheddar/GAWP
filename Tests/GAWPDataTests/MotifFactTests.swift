import Testing
import Foundation
@testable import GAWPData

/// **THE CHAT COULD COLOUR BY MOTIF AND NOT NAME ONE.**
///
/// Asked *"what motifs does this kinase have"* on 1ATP, the router matched
/// `kinase` and answered `PKACa` — a different question answered
/// correctly, with its source printed, which is the failure `FactRouter`
/// is designed to degrade into.
///
/// That is only acceptable while the right answer does not exist. By
/// 2026-12-04 GAWP held nineteen KLIFS motifs for that entry, painted the
/// figure in them and printed a key listing all nineteen — and still had
/// no fact to answer with.
@Suite("the motifs are a fact the chat can cite")
struct MotifFactTests {

    static func kinaseWithMotifs() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        var s = try StructureFile.read(contentsOf: url)
        s.motifs = MotifGrouping.map(
            klifs: [KlifsPosition(label: "I.1", residue: 47),
                    KlifsPosition(label: "g.l.4", residue: 50),
                    KlifsPosition(label: "αC.28", residue: 84),
                    KlifsPosition(label: "DFG.81", residue: 184)],
            in: s, chain: "E")
        s.motifSource = "KLIFS"
        return s
    }

    @Test("asking about motifs answers with motifs, not the kinase name")
    func motifsAreAnswerable() throws {
        let s = try Self.kinaseWithMotifs()
        let klifs = KlifsStructure(structureID: 5902, kinase: "PKACa",
                                   chain: "E", dfg: "in",
                                   alphaCHelix: "in", ligand: "ATP")
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         klifs: klifs)
        let answer = try #require(facts.answer("what motifs does this have"),
                                  "the chat still cannot name a motif")
        #expect(answer.fact.value.contains("β1")
                    || answer.fact.value.contains("β3"),
                "the answer does not name a motif: \(answer.fact.value)")
        // **AND IT CITES KLIFS**, which is where the assignment came from.
        // `label` is what a reader is shown; interpolating the enum
        // gives `klifs(5902)`, which is the Swift case and not the
        // citation.
        #expect(answer.fact.source.label.contains("KLIFS"),
                "the motif answer cites \(answer.fact.source.label)")
    }

    /// **NO MOTIFS, NO FACT.** A structure KLIFS has no assignment for must
    /// not gain a motif answer out of nowhere — the refusal is the right
    /// reply and R2 is why.
    @Test("a structure with no assignment has no motif fact")
    func noAssignmentNoFact() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try StructureFile.read(contentsOf: url)
        let facts = StructureFacts.build(structure: s, header: s.header)
        let keys = facts.facts.map(\.key)
        #expect(!keys.contains("motifs"),
                "a ubiquitin was given a motif fact")
    }
}
