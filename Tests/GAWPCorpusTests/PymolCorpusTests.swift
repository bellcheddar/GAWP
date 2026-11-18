import Testing
import Foundation
import GAWPGrammar
@testable import GAWPMigrate
@testable import GAWPCorpus

@Suite("Generator ③ · PyMOL migration")
struct PymolCorpusTests {

    /// Task 3.4's acceptance criterion is ≥90% clean. "Clean" means every
    /// emitted line PARSES AND IS CANONICAL, not merely that the reader
    /// produced output.
    @Test("the translation rate clears the ≥90% bar")
    func cleanRate() {
        var c = PymolCorpus()
        let (pairs, report) = c.generate(scripts: 600)
        #expect(report.cleanRate >= 0.90,
                "clean rate \(report.cleanRate); problems: \(report.problems)")
        #expect(!pairs.isEmpty)
        // Every pair's target must be canonical GAWP, checked again here
        // against the parser rather than trusted from the report.
        for p in pairs.prefix(150) {
            for line in p.target.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard !t.isEmpty, !t.hasPrefix("#") else { continue }
                let rendered = try? Canon.parse(t).render()
                #expect(rendered == t, "\(t) is not canonical GAWP")
            }
        }
    }

    /// `without hydrogens` is named verbatim in GRAMMAR.md §5.4 as a legal
    /// unary negation ("`not buried`, `without hydrogens`") and did not parse
    /// until task 3.4 drove the translator hard enough to notice: `sidechain
    /// and not hydro` was the commonest PyMOL idiom it could not render, 316 of
    /// the first 3,000 scripts and the only failure left after the colour map
    /// and the coloured-decoration clause were fixed.
    @Test("without hydrogens parses, as the grammar always said it did")
    func withoutHydrogens() throws {
        for s in ["show sidechains without hydrogens as sticks",
                  "select sidechains without hydrogens",
                  "select atoms without water",
                  "show the protein without hydrogens as sticks"] {
            #expect(try Canon.parse(s).render() == s, "\(s) did not round-trip")
        }
        // It is already a negation, so `not without` is not a form.
        #expect(throws: (any Error).self) {
            _ = try Canon.parse("select sidechains not without hydrogens")
        }
        // And the thing after it has to be an entity.
        #expect(throws: (any Error).self) {
            _ = try Canon.parse("select sidechains without bananas")
        }
    }

    /// The other gap task 3.4 surfaced: `with <colour> carbons` accepted only a
    /// BARE hue, so every stepped colour failed. I hit this in task 3.2 and
    /// worked around it by restricting the generator's slot to bare hues, which
    /// hid it; the translator then produced `grey80` → "light grey" and
    /// surfaced it properly.
    @Test("a stepped colour works in the carbons decoration")
    func steppedCarbons() throws {
        for s in ["show ATP as sticks with yellow carbons",
                  "show ATP as sticks with light green carbons",
                  "show ATP as sticks with pale cyan carbons",
                  "show ATP as sticks with light grey carbons",
                  "show ATP as sticks with dark red carbons",
                  // GRAMMAR.md §12's own example.
                  "show sidechains within 4.5 Å of ATP as sticks with cyan carbons"] {
            #expect(try Canon.parse(s).render() == s, "\(s) did not round-trip")
        }
        // An uncoloured decoration still works.
        #expect(try Canon.parse("show the protein as cartoon with outlines")
                .render() == "show the protein as cartoon with outlines")
    }

    @Test("the hydro idiom translates rather than being refused")
    func hydroIdiom() throws {
        let r = try PymolReader().convert("""
            fetch 1ubq, async=0
            hide everything
            show sticks, sidechain and not hydro
            """)
        #expect(r.script.contains("without hydrogens"), "\(r.script)")
        for line in r.script.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            #expect((try? Canon.parse(t).render()) == t, "\(t) is not canonical")
        }
    }

    /// PyMOL's default palette, mapped to the systematic one. An UNMAPPED name
    /// is passed through verbatim and then emits invalid GAWP, which is how
    /// `forest` was found.
    @Test("PyMOL colour names map to the systematic palette")
    func colourMap() throws {
        let cases = ["grey80": "light grey", "gray70": "light grey",
                     "salmon": "light pink", "slate": "light indigo",
                     "firebrick": "dark red", "wheat": "pale orange",
                     "palecyan": "pale cyan", "forest": "dark green",
                     "purple": "violet", "marine": "deep blue"]
        for (pml, gawp) in cases {
            let r = try PymolReader().convert("""
                fetch 1ubq, async=0
                show cartoon, polymer
                color \(pml), polymer
                """)
            #expect(r.script.contains(gawp),
                    "\(pml) should map to \(gawp): \(r.script)")
        }
        // Every mapped value must itself be a colour the grammar accepts.
        for (name, mapped) in PymolColours.map {
            let s = "colour the protein in \(mapped)"
            #expect((try? Canon.parse(s).render()) == s,
                    "\(name) maps to \"\(mapped)\", which is not a GAWP colour")
        }
    }

    /// A command with no GAWP equivalent is REPORTED, never silently dropped
    /// (BUILD.md R2). A silent drop would make a translated script quietly
    /// different from the original.
    @Test("untranslatable commands are reported, not dropped")
    func skippedReported() throws {
        let r = try PymolReader().convert("""
            fetch 1ubq, async=0
            bg_color white
            show cartoon, polymer
            dss
            """)
        #expect(r.skipped.contains { $0.contains("bg_color") })
        #expect(r.skipped.contains { $0.contains("dss") })
    }

    /// A TRAINING TARGET MUST NEVER CONTAIN A PROVENANCE STAMP.
    ///
    /// The reader emits a complete `.gawp` file, header included, which is
    /// correct for file conversion. As a training label it taught the model to
    /// emit `# gawp 0.1 · locale en-GB` as part of its output — and a stamp
    /// with no `authored with` is a POSITIVE claim of deterministic replay
    /// (LLM.md §7), so a model-authored script carrying it inverts the exact
    /// distinction the stamp exists to make. Found by measuring the token
    /// length distribution of the exported training data, not by reading the
    /// generator.
    @Test("no training target carries a provenance stamp")
    func targetsCarryNoStamp() {
        var c = PymolCorpus()
        let (pairs, _) = c.generate(scripts: 400)
        #expect(!pairs.isEmpty)
        for p in pairs {
            for line in p.target.components(separatedBy: "\n") {
                #expect(ScriptStamp.parse(line) == nil,
                        "a stamp reached a training target: \(line)")
            }
            #expect(!p.target.contains("# gawp"), "\(p.target)")
        }
    }

    /// The reader itself still stamps, because a `.pml` conversion really is
    /// deterministic and the converted FILE should say so.
    @Test("the reader still stamps the file it converts")
    func readerStillStampsFiles() throws {
        let r = try PymolReader().convert("""
            fetch 1ubq, async=0
            show cartoon, polymer
            """)
        let first = r.script.components(separatedBy: "\n")[0]
        let stamp = try #require(ScriptStamp.parse(first),
                                 "the converted file lost its stamp")
        // No model named: a deterministic conversion claims Tier 1 replay.
        #expect(stamp.isDeterministicReplay)
    }

    /// The report's problem counts group by KIND, which needs word boundaries:
    /// plain substring replacement turned "translate" into "tran<COL>" because
    /// "slate" is a substring of it, making the failure report misleading.
    @Test("problem messages generalise on word boundaries")
    func generalisesOnWordBoundaries() {
        let s = PymolCorpus.generalise("Cannot translate selection for 1ubq in slate")
        #expect(s.contains("translate"), "\(s)")
        #expect(s.contains("<ACC>"), "\(s)")
        #expect(s.contains("<COL>"), "\(s)")
    }
}
