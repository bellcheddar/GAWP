import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE RULER'S CONTEXT MENU WRITES SENTENCES GAWP ACCEPTS.**
///
/// Marc, 2026-12-25: *"Add more right click or hoverover functionality to
/// the ruler sequence, so we have pallete, show/hide, center and select
/// like we have on the legend rows."*
///
/// A menu button that writes a sentence the parser refuses is a dead
/// control that looks alive -- the same defect the legend rows had, where
/// `select the Protein kinase domain` was written by a row for two whole
/// builds and never parsed. Each verb is checked against the real parser
/// AND against a real structure, because parsing is not selecting.
@Suite struct RulerMenuTests {
    /// The same fixture path the other suites use, so this runs offline
    /// (`R7`) and against the structure they describe.
    static func structure() throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1atp.cif"))
    }

    /// Every verb the menu offers, on the phrase the handler builds.
    @Test func everyMenuVerbParses() throws {
        let s = try Self.structure()
        // **THE CHAIN COMES FROM THE STRUCTURE.** A hard-coded "chain A"
        // failed here because 1ATP has none, which would have been read
        // as the menu being broken rather than the test guessing.
        let r = s.residues[s.residues.count / 2]
        let chain = s.chains[r.chainIndex].authAsymID
        let phrase = "residue \(r.authSeqID ?? 0) of chain \(chain)"
        // **THE SHIPPED MAPPING, NOT A COPY OF IT.** This listed the five
        // sentences as literals, which proved only that strings I typed
        // twice parse. It asks `RibbonCommand` now, so changing what a
        // menu button writes is checked here whether or not I remember
        // to update the test.
        let verbs: [RibbonCommand] = [
            .colour("red"), .hide, .show, .look, .select,
        ]
        for verb in verbs {
            guard let line = verb.sentence(for: phrase) else {
                // Only `select` has no sentence, and only on purpose.
                #expect(verb == .select,
                        "\(verb) wrote no sentence; only select may do that")
                continue
            }
            #expect((try? Canon.parse(line)) != nil,
                    "the ruler menu writes `\(line)` and the parser refuses it")
        }
        // And the object actually resolves, which parsing does not prove.
        let st = try Canon.parse("select \(phrase)")
        let object = try #require(st.object)
        let hit = try SelectionEngine(structure: s).resolve(object)
        #expect(hit.count > 0,
                "`\(phrase)` parses but selects nothing in 1ATP")
    }

    /// A dragged range joins with `and`. Two residues must select MORE
    /// than one, or the join is decorative.
    @Test func aRangeSelectsEveryResidueInIt() throws {
        let s = try Self.structure()
        let engine = SelectionEngine(structure: s)
        func atoms(_ phrase: String) throws -> Int {
            let st = try Canon.parse("select \(phrase)")
            guard let object = st.object else { return -1 }
            return try engine.resolve(object).count
        }
        let a = s.residues[s.residues.count / 2]
        let b = s.residues[s.residues.count / 2 + 1]
        let ca = s.chains[a.chainIndex].authAsymID
        let cb = s.chains[b.chainIndex].authAsymID
        let first = "residue \(a.authSeqID ?? 0) of chain \(ca)"
        let second = "residue \(b.authSeqID ?? 0) of chain \(cb)"
        let one = try atoms(first)
        let two = try atoms("\(first) and \(second)")
        #expect(one > 0 && two > one,
                "one residue is \(one) atoms and two are \(two); the `and` the menu joins a dragged range with is not widening it")
    }
}
