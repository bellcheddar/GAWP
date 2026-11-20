import Testing
import Foundation
@testable import GAWPEval

/// THE GATES THE SPEC STATES ARE THE GATES THE SCORER APPLIES.
///
/// `LLM.md` §6 states seven thresholds. The scorer repeated them as literals
/// at the point each `Gate` was built, and they agreed — I checked row by row.
/// **Nothing asserted that they agreed.** Loosen `exact match` to 0.9 in code
/// and §6 still says ≥99%, with no test and no reader to notice.
///
/// That is the gap this project names in GRAMMAR.md's own log: *a decision log
/// records what was decided; it is not evidence of what was built.* A stated
/// threshold is the same kind of claim.
///
/// So `Eval.Threshold.gates` is now the single place the scorer reads, and
/// this parses §6's table and compares the two. A threshold can drift only by
/// changing both, which is a deliberate act rather than an oversight.
@Suite("§6's stated gates match the scorer's")
struct GateThresholdTests {

    static var specPath: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LLM.md")
    }

    /// Code gate name → the phrase §6's table uses for it.
    ///
    /// Mostly identical, but §6 calls the ask-rate gate "Ambiguity
    /// calibration", so the mapping is declared rather than guessed. It is
    /// asserted below to cover every gate, so a new gate cannot be added to
    /// the scorer without being given a row to match.
    static let rowPhrase: [String: String] = [
        "grammar validity":      "Grammar validity",
        "exact match":           "Exact match",
        "execution equivalence": "Execution equivalence",
        "held-out family":       "Held-out family",
        "silent wrong-residue":  "Silent wrong-residue",
        "ambiguity ask-rate":    "Ambiguity calibration",
        "adversarial":           "Adversarial",
    ]

    /// §6's table only — not the first row in the file that happens to
    /// mention the phrase.
    ///
    /// My first version searched the whole document and matched line 92,
    /// `| Held-out set | What it tests | Exact match |`, whose last cell is
    /// the words "Exact match" rather than a threshold. The test failed
    /// immediately and said `no percentage in  Exact match `, which is the
    /// cheapest kind of correction — but it is the second time today I have
    /// scoped a search too widely and read the wrong line because of it.
    static func sectionSix() throws -> [Substring] {
        let text = try String(contentsOf: Self.specPath, encoding: .utf8)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let start = try #require(
            lines.firstIndex { $0.hasPrefix("## 6. ") },
            "LLM.md has no `## 6.` section heading any more")
        let after = lines[(start + 1)...]
        let end = after.firstIndex { $0.hasPrefix("## ") } ?? lines.endIndex
        return Array(lines[start..<end])
    }

    /// The percentage §6 states for a row, with whether it is a floor.
    static func stated(_ phrase: String) throws -> (value: Double, floor: Bool) {
        let row = try #require(
            try Self.sectionSix().first {
                $0.hasPrefix("|") && $0.contains(phrase)
            },
            "LLM.md §6 has no table row for \(phrase)")
        // The gate cell is the last one; the metric cell may contain prose.
        let cell = String(row.split(separator: "|").last ?? "")
        let floor = cell.contains("≥")
        let m = try #require(
            cell.range(of: "[0-9]+(\\.[0-9]+)?%", options: .regularExpression),
            "no percentage in \(cell)")
        let pct = try #require(Double(cell[m].dropLast()),
                               "unparseable percentage in \(cell)")
        return (pct / 100.0, floor)
    }

    @Test("every scorer gate has a row in §6's table")
    func everyGateIsDocumented() throws {
        var missing: [String] = []
        for g in Eval.Threshold.gates where Self.rowPhrase[g.name] == nil {
            missing.append(g.name)
        }
        #expect(missing.isEmpty,
                "gates with no §6 row declared: \(missing)")
    }

    @Test("every threshold equals the one §6 states")
    func thresholdsMatchTheSpec() throws {
        var wrong: [String] = []
        for g in Eval.Threshold.gates {
            guard let phrase = Self.rowPhrase[g.name] else { continue }
            let s = try Self.stated(phrase)
            if abs(s.value - g.value) > 1e-9 {
                wrong.append("\(g.name): code \(g.value) vs §6 \(s.value)")
            }
            // A floor (`≥`) must score higher-is-better; §6's two ceilings —
            // 100% validity and 0% silent wrong-residue — are stated without
            // one, and `silent wrong-residue` is the only gate where lower is
            // better, which the direction below checks.
            if s.floor && !g.higherIsBetter {
                wrong.append("\(g.name): §6 states a floor, code compares ≤")
            }
        }
        #expect(wrong.isEmpty, "thresholds that disagree with LLM.md §6: \(wrong)")
    }

    /// §6 writes **0% · non-negotiable** for the silent wrong-residue rate,
    /// which is the one gate where a HIGHER number is worse. If its direction
    /// were flipped, the gate would pass at any rate — a gate that cannot
    /// fail, guarding the property §6 calls non-negotiable.
    @Test("silent wrong-residue is the only gate where lower is better")
    func onlyOneGateIsACeiling() {
        let ceilings = Eval.Threshold.gates.filter { !$0.higherIsBetter }
                                           .map(\.name)
        #expect(ceilings == ["silent wrong-residue"], "ceilings: \(ceilings)")
    }

    /// And the scorer refuses a gate nobody declared, rather than inventing a
    /// bar for it.
    @Test("the threshold table is the only source")
    func tableIsComplete() {
        #expect(Eval.Threshold.gates.count == 7,
                "§6 states seven gates; the table has \(Eval.Threshold.gates.count)")
    }
}
