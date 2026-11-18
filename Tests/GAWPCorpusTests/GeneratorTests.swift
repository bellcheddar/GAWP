import Testing
import Foundation
import GAWPGrammar
@testable import GAWPCorpus

@Suite("Generator ①")
struct GeneratorTests {

    /// Target-first means an invalid label is impossible by construction. This
    /// asserts it against the real parser rather than a re-description of it.
    @Test("every template produces a canonical target")
    func templatesAreValid() {
        var g = Generator()
        let failures = g.checkTemplates(attempts: 4)
        #expect(failures.isEmpty, """
            \(failures.count) template(s) failed:
            \(failures.map { "\($0.template): \($0.target) — \($0.reason)" }
                      .joined(separator: "\n"))
            """)
    }

    /// Not merely parseable — CANONICAL. A label the canonicaliser would
    /// rewrite teaches the model a form it should never emit.
    @Test("targets are canonical, not just parseable")
    func targetsAreCanonical() throws {
        var g = Generator()
        let pairs = try g.generate(count: 400)
        #expect(pairs.count == 400)
        for p in pairs.prefix(200) {
            let parsed = try Canon.parse(p.target).render()
            #expect(parsed == p.target,
                    "\(p.target) canonicalises to \(parsed)")
        }
    }

    /// THE GATE G1 FIX, as a test rather than a comment.
    ///
    /// Round 1's corpus had 32 templates, and `hide water more than {d} from
    /// the ligand` was the only one in which "the ligand" appeared as the
    /// object of a `from` clause. Holding that template out therefore deleted
    /// every example of `lig` → `the ligand` from training, and all 12 of the
    /// sealed evaluation's failures came from that single gap — the eval
    /// measured vocabulary coverage while appearing to measure composition.
    @Test("no vocabulary item lives in only one template")
    func g1Guard() {
        let orphans = Templates.singleTemplateWords()
        #expect(orphans.isEmpty, """
            \(orphans.count) word(s) appear in only one template, so holding \
            that template out would remove them from training entirely: \
            \(orphans.joined(separator: ", "))
            """)
    }

    @Test("the diversity report measures what task 3.2 asks for")
    func diversityReport() throws {
        var g = Generator()
        let pairs = try g.generate(count: 900)
        let r = DiversityReport.of(pairs)
        #expect(r.pairCount == 900)
        // Every input is distinct: a corpus of repeats teaches nothing.
        #expect(r.uniqueInputs == 900)
        // Many distinct targets, not a handful repeated.
        #expect(r.uniqueTargets > 300, "only \(r.uniqueTargets) unique targets")
        // Nearly every template contributes.
        // A small sample will not reach every template; the full run in
        // `gawp-cli generate` uses 97 of 98.
        #expect(r.templatesUsed > 40,
                "\(r.templatesUsed)/\(r.templatesAvailable) templates used")
        #expect(r.featureCoverage.count > 20)
        #expect(r.singleTemplateWords.isEmpty)
        // A spread of lengths, not all one shape.
        #expect(r.targetLengthHistogram.count > 4)
        #expect(r.text.contains("G1 guard: pass"))
    }

    /// The paraphraser has to produce the shorthand people actually type, or
    /// the model only ever sees canonical input and learns nothing.
    @Test("paraphrases cover abbreviation, spelling and unit shorthand")
    func paraphrases() {
        let p = Generator.paraphrases(of: "hide water more than 5 Å from the ligand")
        #expect(p.contains { $0.contains("wat") })
        #expect(p.contains { $0.contains("lig") })
        // The `>N of` idiom, and bare-A units.
        #expect(p.contains { $0.contains(">5 of") })
        #expect(p.contains { $0.contains("5A from") })
        #expect(p.contains { $0.contains("angstroms") })
        // en-US spelling.
        let c = Generator.paraphrases(of: "colour the protein in grey 80%")
        #expect(c.contains { $0.contains("color") && $0.contains("gray") })
        // Legacy style names, accepted on input (STYLE.md §2).
        let w = Generator.paraphrases(of: "show the protein as worm")
        #expect(w.contains { $0.contains("putty") })
        // And a paraphrase is never identical to its target.
        #expect(!p.contains("hide water more than 5 Å from the ligand"))
    }

    /// A dropped target hides a broken template. The generator must refuse the
    /// whole corpus instead.
    @Test("an invalid template is refused, not filtered out")
    func refusesBadTemplates() {
        var g = Generator(templates: [
            Template(id: "broken", pattern: "show the protein as nonsense-style")
        ])
        #expect(throws: GeneratorError.self) { _ = try g.generate(count: 10) }
    }

    /// Identifiers must be real so the model never learns to invent residue
    /// numbering (`LLM.md` §4②).
    @Test("identifiers come from grounded pools")
    func groundedIdentifiers() throws {
        var g = Generator()
        let pairs = try g.generate(count: 600)
        let accessions = Set(Pools.default.accessions)
        for p in pairs where p.templateID.hasPrefix("load") {
            let words = p.target.split(separator: " ").map(String.init)
            // The argument of `load` is always a real accession.
            if words.count >= 2, words[0] == "load" {
                #expect(accessions.contains(words[1]),
                        "\(words[1]) is not a known accession")
            }
        }
        let ligands = Set(Pools.default.ligands)
        for p in pairs where p.templateID == "show.ligand.named" {
            let words = p.target.split(separator: " ").map(String.init)
            #expect(ligands.contains(words[1]), "\(words[1]) is not a ligand")
        }
    }

    @Test("the template id travels with every pair, for the leakage check")
    func templateProvenance() throws {
        var g = Generator()
        let pairs = try g.generate(count: 400)
        let known = Set(Templates.all.map(\.id))
        for p in pairs {
            #expect(known.contains(p.templateID), "unknown template \(p.templateID)")
        }
        // Task 3.6's split needs to partition BY template, which is only
        // possible because the id is recorded here.
        #expect(Set(pairs.map(\.templateID)).count > 20)
    }
}
