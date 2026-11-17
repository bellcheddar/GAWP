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

    @Test("13 PyMOL lines collapse to 7 canonical statements")
    func collapses() throws {
        let r = try GAWPMigrate.fromPymol(Self.figure3Pml)
        #expect(r.statementCount == 7)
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
        ("show spheres, solvent", "show water as spheres"),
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
