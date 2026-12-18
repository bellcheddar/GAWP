import Foundation
import Testing
@testable import GAWPMigrate
import GAWPGrammar

/// Task 1.12 — the `.pml` reader. Acceptance criterion: the PyMOL script in
/// GRAMMAR.md §12.1 converts to the canonical GAWP beside it.
@Suite("PyMOL migration")
struct PymolTests {

    static let figure3Pml = """
    # GRAMMAR.md §12.1 — the PyMOL original this must migrate from
    fetch 1abc
    hide everything
    show cartoon, polymer
    color grey80, polymer
    set cartoon_transparency, 0.6
    select lig, resn ATP
    show sticks, lig
    color yellow, lig and elem C
    select site, byres (polymer within 4.5 of lig)
    show sticks, site and not name C+N+O
    color cyan, site and elem C
    distance hb, lig, site, 3.5, mode=2
    orient lig
    ray 1200, 900
    """

    /// The §12.1 canonical statements. The `->` binding line is produced at
    /// execution time, not by translation, so it is not expected here.
    static let figure3Canonical = [
        "load 1abc",
        // **THE BLANKET HIDE, which this list pinned the ABSENCE of.**
        // The PyMOL original's second line is `hide everything`, and it was
        // dropped on the premise that "GAWP opens on an empty scene". It
        // does not: `load` applies a default presentation including the
        // water, so the translation drew a figure the source asked not to
        // draw. Rendered both ways 2026-12-17 — the waters are a scatter of
        // grey spheres in one and absent in the other.
        "hide atoms",
        "show the protein as cartoon in light grey, 60% transparent",
        "show ATP as sticks with yellow carbons",
        "show sidechains within 4.5 Å of ATP as sticks with cyan carbons",
        "measure hydrogen bonds between ATP and those sidechains",
        "look at ATP",
        "export at 1200x900",
    ]

    @Test("GRAMMAR.md §12.1 converts to its canonical GAWP exactly")
    func figure3() throws {
        let r = try GAWPMigrate.fromPymol(Self.figure3Pml)
        let statements = r.script.components(separatedBy: "\n").filter { !$0.hasPrefix("#") }
        #expect(statements == Self.figure3Canonical)
    }

    @Test("13 PyMOL lines collapse to 8 canonical statements")
    func collapses() throws {
        let r = try GAWPMigrate.fromPymol(Self.figure3Pml)
        #expect(r.statementCount == 8)
    }

    @Test("every emitted statement parses as canonical GAWP")
    func emitsValid() throws {
        let r = try GAWPMigrate.fromPymol(Self.figure3Pml)
        for line in r.script.components(separatedBy: "\n") where !line.hasPrefix("#") {
            _ = try Canon.statement(line)
        }
    }

    @Test("selection idioms translate", arguments: [
        ("show cartoon, polymer", "show the protein as cartoon"),
        ("show sticks, organic", "show the ligand as sticks"),
        ("show spheres, solvent", "show the water as spheres"),
        ("show lines, chain A", "show chain A as lines"),
        ("show sticks, resi 45-67", "show residues from 45 to 67 as sticks"),
        ("show sticks, resn ATP", "show ATP as sticks"),
    ])
    func selections(_ pml: String, _ expected: String) throws {
        let r = try GAWPMigrate.fromPymol(pml)
        #expect(r.script.components(separatedBy: "\n").last == expected)
    }

    @Test("legacy colours canonicalise to the systematic palette", arguments: [
        ("color grey80, polymer", "light grey"),
        ("color deepsalmon, polymer", "deep pink"),
        ("color slate, polymer", "light indigo"),
        ("color firebrick, polymer", "dark red"),
    ])
    func colours(_ pml: String, _ expected: String) throws {
        let r = try GAWPMigrate.fromPymol("show cartoon, polymer\n" + pml)
        #expect(r.script.contains(expected))
    }

    @Test("unsupported commands are reported, never silently dropped")
    func reportsSkipped() throws {
        let r = try GAWPMigrate.fromPymol("fetch 1abc\nset ray_trace_mode, 1\nmagic_wand 7")
        #expect(r.skipped.count == 2)
        #expect(r.skipped.contains { $0.contains("magic_wand") })
    }

    @Test("an untranslatable selection throws rather than guessing")
    func refusesToGuess() {
        #expect(throws: MigrateError.self) {
            _ = try GAWPMigrate.fromPymol("show sticks, flurble xyz")
        }
    }
}

@Suite("Real-world .pml idioms · the thinnest-tested target, now load-bearing")
struct PymolRealWorldTests {

    /// Chosen because `GAWPMigrate` was both the least-tested target (a
    /// test:source ratio of 0.24) and newly load-bearing: generator ③, the
    /// mined `.pml` set, became 32% of the sealed split in r5's corpus, so the
    /// converter's quality now moves a gate.
    static let script = """
    load 1ubq.pdb
    hide everything
    show cartoon, polymer
    show sticks, organic
    color grey80, polymer
    color yellow, organic and elem C
    select pocket, byres (polymer within 4.5 of organic)
    show sticks, pocket
    set cartoon_transparency, 0.6
    set_view (1,0,0,0,1,0,0,0,1,0,0,-100,0,0,0,100,200,0)
    distance hb, organic, pocket, 3.5
    orient organic
    ray 1200, 900
    png fig.png, dpi=300
    """

    /// `Result` carries the whole script as text, so the statement lines are
    /// derived here — comments and blanks dropped, which is what generator ③'s
    /// cleanliness check looks at.
    static func statements(of r: PymolReader.Result) -> [String] {
        r.script.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// THE BUG THIS SUITE FOUND. `measure distance between …` is not canonical;
    /// `distance` is in `articledMeasureKinds` and takes the definite article.
    ///
    /// It cost generator ③ YIELD rather than correctness: `PymolCorpus` guards
    /// with `guard t.clean`, so an affected script was silently DROPPED from the
    /// corpus instead of entering it with a bad label. The guard did its job;
    /// the converter was quietly lowering task 3.4's "≥90% of scraped scripts
    /// convert cleanly", and nothing reported it because a dropped script looks
    /// identical to a script that was never scraped.
    @Test("an articled measurable keeps its article")
    func articledMeasurable() throws {
        let out = try PymolReader().convert(Self.script)
        let measure = try #require(Self.statements(of: out).first { $0.hasPrefix("measure") })
        #expect(measure.hasPrefix("measure the distance between"),
                "\(measure)")
        // And it really is canonical, by the parser rather than by inspection.
        #expect(try Canon.parse(measure).render() == measure)
    }

    /// The other half: a PLURAL measurable must NOT gain one. Per-kind English,
    /// from `SYMMETRY_MAPS.md` §3 — "measure hydrogen bonds between …" with no
    /// article. A blanket fix would have broken this.
    @Test("a plural measurable gains no article")
    func pluralMeasurable() throws {
        let out = try PymolReader().convert("""
        load 1ubq.pdb
        show sticks, organic
        distance hb, organic, polymer, 3.5, mode=2
        """)
        let measure = try #require(Self.statements(of: out).first { $0.hasPrefix("measure") })
        #expect(measure == "measure hydrogen bonds between the ligand and the protein",
                "\(measure)")
        #expect(try Canon.parse(measure).render() == measure)
    }

    /// Every line of a real-world script must be canonical, which is exactly
    /// what generator ③'s cleanliness guard requires of it.
    @Test("a real-world script converts entirely to canonical GAWP")
    func wholeScriptIsCanonical() throws {
        let out = try PymolReader().convert(Self.script)
        #expect(Self.statements(of: out).count >= 8, "\(Self.statements(of: out).count) statements")
        for line in Self.statements(of: out) {
            let canonical = try Canon.parse(line).render()
            #expect(canonical == line,
                    "not canonical: \"\(line)\" → \"\(canonical)\"")
        }
    }

    /// `set_view` carries a 16-float matrix GAWP has no statement for, so it
    /// must be REPORTED rather than dropped. §12's own rule: a migration that
    /// silently loses a command teaches the user to distrust the whole
    /// conversion.
    @Test("an untranslatable command is reported, not dropped")
    func untranslatableIsReported() throws {
        let out = try PymolReader().convert(Self.script)
        #expect(out.skipped.count == 1, "\(out.skipped)")
        let only = try #require(out.skipped.first)
        #expect(only.contains("set_view"), "\(only)")
        // And nothing it could not translate leaked into the output.
        #expect(!Self.statements(of: out).contains { $0.contains("set_view") })
    }

    /// A named selection used by a later command must resolve. PyMOL's
    /// `select pocket, …` then `show sticks, pocket` is the commonest two-step
    /// idiom there is.
    @Test("a named selection is usable by a later command")
    func namedSelectionResolves() throws {
        let out = try PymolReader().convert(Self.script)
        // The `show sticks, pocket` line became a real statement rather than
        // an unresolved name.
        let sticks = Self.statements(of: out).filter { $0.contains("as sticks") }
        #expect(sticks.count >= 2, "\(sticks)")
        #expect(!Self.statements(of: out).contains { $0.contains("pocket,") },
                "a raw PyMOL name leaked into the output")
    }

    /// `set cartoon_transparency, 0.6` has to become a modifier on the cartoon
    /// statement, not a statement of its own — GAWP has no standalone `set`.
    @Test("transparency becomes a modifier, not a statement")
    func transparencyIsAModifier() throws {
        let out = try PymolReader().convert(Self.script)
        let cartoon = try #require(Self.statements(of: out).first { $0.contains("cartoon") })
        #expect(cartoon.contains("60% transparent"), "\(cartoon)")
        #expect(!Self.statements(of: out).contains { $0.hasPrefix("set ") })
    }
}
