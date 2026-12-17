import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **A SENTENCE'S OWN CANONICAL FORM MUST SELECT THE SAME ATOMS.**
///
/// §1 makes the SCRIPT the state: what a figure is, is the lines saved in
/// its script. So a sentence that works, rendered to canonical GAWP and read
/// back, has to select exactly what it selected the first time — or the
/// figure cannot be reopened.
///
/// **NOTHING WAS CHECKING THIS, and it was already broken.** `select the
/// carbons` renders as `select atoms of element C`, which re-parsed gave an
/// `ofStructure` filter — "atoms of a structure called 'element C'" — and
/// resolved to nothing. The RENDER round-tripped perfectly, which is why
/// every existing test passed: it was the AST that differed, and only
/// resolution could see it. Found by `scripts/language-coverage.sh` from the
/// sentence `colour the carbons green`.
@Suite("a sentence and its canonical form select the same atoms")
struct CanonicalRoundTripTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    /// Sentences whose surface form differs from their canonical form, which
    /// is exactly where this can break. A sentence already in canonical form
    /// cannot fail this check, so testing those would prove nothing.
    static let paraphrases: [String] = [
        // Elements — the family the defect was in.
        "select the carbons", "select the nitrogens", "select the oxygens",
        "select sulfur atoms", "select the manganese",
        // Greek atom names.
        "select alpha carbons", "select beta carbons",
        // Residue names in English.
        "select all cysteines", "select every lysine", "select the aspartates",
        // Chemistry classes, including the multi-word adjectives.
        "select acidic residues", "select negatively charged residues",
        "select sulfur-containing residues", "select aliphatic residues",
        // Distance and contact words.
        "select residues near ATP", "select residues in contact with ATP",
        "select residues coordinating the metal",
        // The structural nouns.
        "select the disulfides", "select the N terminus",
        "select heteroatoms", "select the solvent", "select ions",
        "select the strands",
        // Ranges and negations.
        "select residues 40-50 of chain E", "select everything except water",
        // Determiners and the camera-adjacent rewrites that keep an object.
        "select any acidic residue", "show me all cysteines",
    ]

    @Test("every paraphrase resolves the same as the line it saves as")
    func paraphrasesRoundTrip() throws {
        let kinase = try cif("1atp.cif")
        let engine = SelectionEngine(structure: kinase)
        for said in Self.paraphrases {
            guard let first = try? Canon.parse(said) else {
                Issue.record("`\(said)` does not parse")
                continue
            }
            let canonical = first.render()
            guard let again = try? Canon.parse(canonical) else {
                Issue.record("`\(said)` saves as `\(canonical)`, which does not parse")
                continue
            }
            // The render must be stable, or the script grows on every save.
            #expect(again.render() == canonical,
                    "`\(canonical)` renders as `\(again.render())`")
            guard let o1 = first.object, let o2 = again.object else { continue }
            let a = try? engine.resolve(o1)
            let b = try? engine.resolve(o2)
            #expect(a?.count == b?.count,
                    "`\(said)` selects \(a?.count ?? -1) atoms, and its saved form `\(canonical)` selects \(b?.count ?? -1)")
        }
    }

    /// The one that was broken, stated on its own so a failure names it.
    @Test("an element selection survives being saved")
    func theElementCase() throws {
        let kinase = try cif("1atp.cif")
        let engine = SelectionEngine(structure: kinase)
        let said = try Canon.parse("select the carbons")
        #expect(said.render() == "select atoms of element C")
        let saved = try Canon.parse("select atoms of element C")
        let before = try engine.resolve(said.object!)
        let after = try engine.resolve(saved.object!)
        #expect(before.count == after.count && before.count > 1000,
                "\(before.count) carbons before saving, \(after.count) after")
        // And the filter is the same KIND, which is what actually differed:
        // the render matched while the AST did not.
        #expect(said.object?.nounPhrase?.postFilters.first?.kind
                == saved.object?.nounPhrase?.postFilters.first?.kind,
                "the saved line parses to a different filter kind")
    }
}
