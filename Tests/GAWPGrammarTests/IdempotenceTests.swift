import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Canonicalisation is idempotent · task 1.6, at scale")
struct IdempotenceTests {

    /// Task 1.6's criterion is `canon(canon(x)) == canon(x)` **for the whole
    /// corpus**, and the existing coverage checked it on already-canonical
    /// statements — which only tests the fixed points. A canonicaliser can be
    /// perfectly idempotent on its own output and still oscillate on
    /// non-canonical input, which is the case that matters: everything a user
    /// types is non-canonical.
    ///
    /// So these inputs are deliberately *not* canonical: abbreviations, US
    /// spellings, plurals, spelled-out units, redundant articles, odd spacing.
    static let nonCanonical = [
        "h wat >5 of lig",
        "hide waters",
        "color the protein in gray",
        "colour the proteins in grey",
        "select residues within 5 angstroms of ATP",
        "show the protein as cartoon,  60%  transparent",
        "SHOW THE PROTEIN AS CARTOON",
        "show  sidechains   as sticks",
        "measure distance between ATP and chain A",
        "select residues from 10 to 40 in chain a",
        "show atoms as ball and stick",
        "hide hydrogens",
        "colour atoms by b-factor from 0 to 35",
        "show metals as spheres",
        "look at the ligand",
        "select organic within 8 A of chain H",
        "show water as surface 60% transparent",
        "align the mutant to wild type by their CA atoms",
    ]

    /// THE PROPERTY. One pass must reach a fixed point — a second pass may not
    /// change anything. If it did, a script would not round-trip through
    /// save/load (task 1.8's "byte-identical save/load/save") and a frozen
    /// figure could drift on reopening.
    @Test("one pass reaches a fixed point")
    func onePassIsEnough() throws {
        var checked = 0
        for input in Self.nonCanonical {
            guard let once = try? Canon.parse(input).render() else { continue }
            let twice = try Canon.parse(once).render()
            #expect(once == twice,
                    "\"\(input)\" → \"\(once)\" → \"\(twice)\"")
            checked += 1
        }
        #expect(checked >= 12, "only \(checked) inputs parsed")
    }

    /// And at scale, over the real corpus rather than a handwritten list.
    ///
    /// Reads the committed `.gawp` fixtures ALWAYS, and the training split in
    /// addition when it is present.
    ///
    /// The corpus half is git-ignored, so a first version of this test did
    /// nothing at all in a clean checkout — it returned early and PASSED,
    /// which is the weakest possible outcome: a green test that checked
    /// nothing. The fixtures are committed, so there is always real data to
    /// work on, and the corpus only deepens it when a working tree has one.
    @Test("idempotent over the fixtures, and the corpus when present")
    func idempotentAtScale() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()

        var checked = 0, drifted: [String] = []

        // The committed fixtures: always available, so this test can never
        // pass by doing nothing.
        let fixtureDir = root.appendingPathComponent("fixtures")
        let fixtures = (try? FileManager.default
            .contentsOfDirectory(atPath: fixtureDir.path)) ?? []
        for name in fixtures.sorted() where name.hasSuffix(".gawp") {
            let url = fixtureDir.appendingPathComponent(name)
            guard let script = try? String(contentsOf: url, encoding: .utf8)
            else { continue }
            for line in script.split(separator: "\n") {
                let s = line.trimmingCharacters(in: .whitespaces)
                guard !s.isEmpty, !s.hasPrefix("#"), !s.hasPrefix("->"),
                      let once = try? Canon.parse(s).render(),
                      let twice = try? Canon.parse(once).render()
                else { continue }
                checked += 1
                if once != twice {
                    drifted.append("\(name): \(s) → \(once) → \(twice)")
                }
            }
        }
        #expect(checked > 20,
                "only \(checked) fixture statements — the fixtures moved")

        let split = root.appendingPathComponent("ml/data/phase3/valid.jsonl")
        guard let text = try? String(contentsOf: split, encoding: .utf8) else {
            // No corpus in this working tree. The fixture pass above has
            // already done real work, so there is nothing to skip.
            #expect(drifted.isEmpty, "\(drifted)")
            return
        }
        for row in text.split(separator: "\n").prefix(4000) {
            guard let data = row.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data)
                            as? [String: Any],
                  let completion = obj["completion"] as? String
            else { continue }
            for line in completion.split(separator: "\n") {
                let s = line.trimmingCharacters(in: .whitespaces)
                guard !s.isEmpty, !s.hasPrefix("#"), !s.hasPrefix("->"),
                      !s.lowercased().hasPrefix("ask:"),
                      !s.lowercased().hasPrefix("refuse:")
                else { continue }
                guard let once = try? Canon.parse(s).render(),
                      let twice = try? Canon.parse(once).render()
                else { continue }
                checked += 1
                if once != twice { drifted.append("\(s) → \(once) → \(twice)") }
            }
        }
        let report = "\(drifted.count) statements drifted: "
                   + "\(drifted.prefix(3).joined(separator: " | "))"
        #expect(drifted.isEmpty, "\(report)")
        #expect(checked > 500, "only \(checked) statements checked")
    }

    /// A THIRD pass too, because a two-cycle would pass the test above: if
    /// `canon` alternated between two forms, `once != twice` would catch it,
    /// but a longer cycle would not. Cheap insurance against a subtle one.
    @Test("a third pass changes nothing either")
    func thirdPassIsStable() throws {
        for input in Self.nonCanonical {
            guard let a = try? Canon.parse(input).render() else { continue }
            let b = try Canon.parse(a).render()
            let c = try Canon.parse(b).render()
            #expect(b == c, "\"\(input)\": \(a) / \(b) / \(c)")
        }
    }
}
