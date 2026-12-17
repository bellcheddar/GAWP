import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("GRAMMAR.md §6 — a superlative ranks or refuses")
struct RankingTests {

    /// **`the top 5 residues by B-factor` selected all 134 residues of
    /// ubiquitin.**
    ///
    /// `CountSpec` has carried the superlative and the number since Phase 1,
    /// and the resolver never read it. A selection that returns **everything**
    /// when asked for five is the worst shape of the plausible-wrong-answer
    /// R2 forbids: the caller has no way to tell, and a figure built on it
    /// highlights the whole protein while the script says five residues.
    @Test("the top 5 is five")
    func topFiveIsFive() throws {
        let s = try RankingTests.structure("1ubq")
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = "B-factor"
        let sel = try engine.resolve(
            Canon.parse("select the top 5 residues by B-factor").object!)
        let residues = s.residueIndices(of: sel)
        #expect(residues.count == 5, "\(residues.count)")
    }

    /// And they are the RIGHT five. Checked against the mean B of every
    /// residue, computed independently.
    @Test("the five are the five highest")
    func theRightFive() throws {
        let s = try RankingTests.structure("1ubq")
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = "B-factor"
        let sel = try engine.resolve(
            Canon.parse("select the top 5 residues by B-factor").object!)

        var means: [(Int, Float)] = []
        for (i, r) in s.residues.enumerated() {
            let bs = r.atoms.map { s.atoms.bFactor[$0] }
            guard !bs.isEmpty else { continue }
            means.append((i, bs.reduce(0, +) / Float(bs.count)))
        }
        let expected = Set(means.sorted { $0.1 > $1.1 }.prefix(5).map(\.0))
        let got = Set(s.residueIndices(of: sel))
        #expect(got == expected,
                "ranked \(got.sorted()), expected \(expected.sorted())")
    }

    /// **Ranked on the residue's MEAN, not its maximum.** One loose atom
    /// should not carry a residue into the top five, and a reader comparing
    /// the figure against a B-factor column would find the maximum
    /// indefensible.
    @Test("ranking uses the mean, not the maximum")
    func ranksByMean() throws {
        let s = try RankingTests.structure("1ubq")
        let src = try RankingTests.code(
            "Sources/GAWPData/SelectionEngine.swift")
        #expect(src.contains("sum / Float($0.value.count)"),
                "the ranking is not a mean")
        _ = s
    }

    /// **Without a property it refuses.** §6 lists superlatives among the
    /// vague terms requiring resolvers, so "which five" is not something to
    /// guess at.
    @Test("a superlative with no ranking property refuses")
    func noPropertyRefuses() throws {
        let s = try RankingTests.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let object = try Canon.parse("select the top 5 residues").object!
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(object)
        }
    }

    /// **A property the structure does not carry refuses too.** §12.3 ranks
    /// `the top 5 predictions by ipTM`, which belongs to a prediction
    /// ensemble — ranking a crystal structure by it would be an invented
    /// answer.
    @Test("ipTM on a crystal structure refuses")
    func unknownPropertyRefuses() throws {
        let s = try RankingTests.structure("1ubq")
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = "ipTM"
        let object = try Canon.parse(
            "select the top 5 residues by ipTM").object!
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(object)
        }
    }

    /// A phrase with no count is unaffected: `residues` is still every
    /// residue.
    @Test("no count still selects everything")
    func noCountIsUnchanged() throws {
        let s = try RankingTests.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(Canon.parse("select residues").object!)
        #expect(s.residueIndices(of: sel).count == s.residueCount,
                "\(s.residueIndices(of: sel).count)")
    }

    static func structure(_ name: String) throws -> Structure {
        try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path),
                   encoding: .utf8)
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
