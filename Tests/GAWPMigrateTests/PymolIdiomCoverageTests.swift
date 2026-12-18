import Foundation
import Testing
@testable import GAWPMigrate
import GAWPGrammar

/// **BUILD.md task 3.4's acceptance criterion, as amended on 2026-12-07.**
///
/// The criterion used to read "≥90% of scraped scripts convert cleanly". Nothing
/// scrapes: `PymolCorpus` SYNTHESISES its scripts from pools of idioms this
/// reader already handles and then converts those, so the 100% it reports is the
/// generator marking its own work. Marc's ruling was to amend the specs to
/// describe what the code does and to replace the acceptance with something
/// measurable offline — **every idiom the reader claims to convert, exercised** —
/// and this suite is that measurement.
///
/// A claim here means a `case` in `PymolReader.convert`, a name in its
/// representation map, a name in `PymolColours.map`, or a form
/// `PymolSelection.translate` answers. The last two tests read the source and
/// fail when a claim exists with no case below, because a translator's claims are
/// the one thing a behavioural test cannot enumerate for itself.
///
/// It found two defects on its first run, both of the project's commonest kind —
/// a claim reachable from nowhere:
///
///   - `case "solvent", "resn hoh"` could never see `resn hoh`; the generic
///     `resn` rule matched first, so `show spheres, resn HOH` emitted
///     `show hoh as spheres`.
///   - `and not name C+N+O` was applied by string replacement at ONE of five
///     call sites, and only when the noun began `residues `, so
///     `show sticks, polymer and not name C+N+O` silently dropped the backbone
///     exclusion and drew the whole protein.
@Suite("Task 3.4 · every idiom the .pml reader claims to convert")
struct PymolIdiomCoverageTests {

    /// Statement lines only — the stamp and comments are not translation output.
    static func statements(_ pml: String) throws -> [String] {
        let r = try GAWPMigrate.fromPymol(pml)
        return r.script.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    // MARK: commands

    /// Every `case` in `PymolReader.convert` that emits something, with the
    /// statement it must emit. `commandsExercised` below checks this list
    /// against the switch itself.
    static let commands: [(String, String, String)] = [
        ("fetch",             "fetch 1abc",                        "load 1abc"),
        ("load",              "load 1ubq.pdb",                     "load 1ubq.pdb"),
        ("hide",              "show cartoon, polymer\nhide solvent",
                                                                   "hide the water"),
        ("show",              "show cartoon, polymer",             "show the protein as cartoon"),
        ("color",             "show cartoon, polymer\ncolor red, polymer",
                                                "show the protein as cartoon in red"),
        ("colour",            "show cartoon, polymer\ncolour red, polymer",
                                                "show the protein as cartoon in red"),
        ("set",               "show cartoon, polymer\nset cartoon_transparency, 0.6",
                                       "show the protein as cartoon, 60% transparent"),
        ("select",            "select lig, resn ATP\nshow sticks, lig",
                                                                   "show ATP as sticks"),
        ("distance",          "distance d, resn ATP, chain A, 3.5",
                                      "measure the distance between ATP and chain A"),
        ("distance mode=2",   "distance hb, resn ATP, chain A, 3.5, mode=2",
                                      "measure hydrogen bonds between ATP and chain A"),
        ("orient",            "orient organic",                    "look at the ligand"),
        ("zoom",              "zoom organic",                      "look at the ligand"),
        ("center",            "center chain A",                    "look at chain A"),
        ("centre",            "centre chain A",                    "look at chain A"),
        ("ray",               "ray 1200, 900",                     "export at 1200x900"),
        ("png",               "png fig.png, dpi=300",              "export"),
        ("util.cbc",          "util.cbc",                  "colour the protein by chain"),
        ("util.color_chains", "util.color_chains",         "colour the protein by chain"),
    ]

    @Test("every emitting command converts to the statement it claims",
          arguments: commands)
    func command(_ name: String, _ pml: String, _ expected: String) throws {
        let s = try Self.statements(pml)
        #expect(s.last == expected,
                "\(name): converted to \(s.last ?? "nothing"), not \(expected)")
    }

    /// A bare axis command and a bare `ray` take the other branch of their case.
    @Test("a command with no argument still converts", arguments: [
        ("orient", "look at the protein"),
        ("zoom", "look at the protein"),
        ("ray", "export"),
    ])
    func bareCommand(_ pml: String, _ expected: String) throws {
        #expect(try Self.statements(pml).last == expected)
    }

    /// **THIS TEST PINNED A DEFECT, and its own sentence was the evidence.**
    ///
    /// It read: *"`hide everything` is the one command that is CLAIMED and
    /// emits nothing: GAWP opens on an empty scene, so a blanket hide has
    /// nothing to hide."* GAWP does NOT open on an empty scene — `load`
    /// applies a default presentation, including the water — so a PyMOL
    /// script whose second line clears the scene was translated into one
    /// that keeps every water the author asked to remove. The translation
    /// parsed, read plausibly, and drew a different figure.
    ///
    /// A command that is claimed and emits nothing is the worst of the
    /// three outcomes, which is the same thing the axis clause was doing on
    /// the same day: `skipped.isEmpty` means the reader did not even report
    /// it as unsupported, so nothing anywhere said the line had been lost.
    ///
    /// Rendered both ways on 1UBQ, 2026-12-17: a scatter of grey water
    /// spheres over the whole figure in one, and absent in the other.
    @Test("a blanket hide is emitted, because load is not an empty scene")
    func blanketHide() throws {
        let r = try GAWPMigrate.fromPymol("hide everything\nhide all")
        #expect(r.statementCount == 2,
                "both spellings must emit, not \(r.statementCount)")
        let lines = r.script.components(separatedBy: "\n")
            .filter { !$0.hasPrefix("#") }
        #expect(lines == ["hide atoms", "hide atoms"],
                "both must translate to the whole-universe hide: \(lines)")
        #expect(r.skipped.isEmpty,
                "and neither is unsupported — they are supported now")
    }

    // MARK: representations

    /// `pymolRep`'s whole table. A name missing here emitted itself verbatim,
    /// which is how `putty` reached the grammar before it was mapped to `worm`.
    static let reps: [(String, String)] = [
        ("cartoon", "cartoon"), ("ribbon", "ribbon"),
        ("sticks", "sticks"), ("stick", "sticks"),
        ("spheres", "spheres"), ("sphere", "spheres"), ("nb_spheres", "spheres"),
        ("lines", "lines"), ("wire", "lines"), ("nonbonded", "lines"),
        ("surface", "surface"), ("mesh", "mesh"), ("isomesh", "mesh"),
        ("dots", "dots"), ("putty", "worm"),
    ]

    @Test("every representation name maps to a style GAWP draws", arguments: reps)
    func representation(_ pymol: String, _ gawp: String) throws {
        let line = try Self.statements("show \(pymol), polymer").last
        #expect(line == "show the protein as \(gawp)")
        _ = try Canon.statement(#require(line))
    }

    // MARK: selections

    /// Every form `PymolSelection.translate` answers. `selectionsExercised`
    /// checks the bare-word forms against the switch at the foot of that
    /// function.
    static let selections: [(String, String)] = [
        ("polymer",          "the protein"),
        ("polymer.protein",  "the protein"),
        ("organic",          "the ligand"),
        ("solvent",          "the water"),
        ("hydro",            "hydrogens"),
        ("elem h",           "hydrogens"),
        ("metals",           "metals"),
        ("sidechain",        "sidechains"),
        ("backbone",         "the backbone"),
        ("all",              "atoms"),
        ("everything",       "atoms"),
        ("resn ATP",         "ATP"),
        ("resn HOH",         "the water"),
        ("resn hoh",         "the water"),
        ("resn WAT",         "the water"),
        ("resn H2O",         "the water"),
        ("resi 45-67",       "residues from 45 to 67"),
        ("resi 50",          "residue 50"),
        ("chain B",          "chain B"),
        ("elem N",           "atoms of element N"),
        ("elem S",           "atoms of element S"),
        ("polymer and not hydro",     "the protein without hydrogens"),
        ("polymer and not elem h",    "the protein without hydrogens"),
        ("polymer and not hydrogens", "the protein without hydrogens"),
        ("polymer and not name C+N+O", "sidechains"),
        ("chain A and not name C+N+O", "sidechains in chain A"),
        ("chain A within 5 of organic", "chain A within 5 Å of the ligand"),
        ("byres (polymer within 4.5 of organic)",
                             "residues within 4.5 Å of the ligand"),
        ("br. (polymer within 4.5 of organic)",
                             "residues within 4.5 Å of the ligand"),
        ("byres (polymer within 4.5 of organic) and not name C+N+O",
                             "sidechains within 4.5 Å of the ligand"),
    ]

    @Test("every selection idiom translates to the noun it claims",
          arguments: selections)
    func selection(_ pymol: String, _ noun: String) throws {
        let line = try Self.statements("show sticks, \(pymol)").last
        #expect(line == "show \(noun) as sticks",
                "\(pymol): got \(line ?? "nothing")")
        _ = try Canon.statement(#require(line))
    }

    /// The sidechain restriction must survive EVERY verb, not just `show`. It
    /// travelled at one call site of five until `resolvedNoun` was introduced.
    @Test("the backbone exclusion reaches hide, colour and measure")
    func sidechainsTravel() throws {
        let hide = try Self.statements(
            "show cartoon, polymer\nhide chain A and not name C+N+O")
        #expect(hide.last == "hide sidechains in chain A")

        let colour = try Self.statements(
            "show cartoon, polymer\ncolor red, chain B and not name C+N+O")
        #expect(colour.last == "colour sidechains in chain B in red")

        let measure = try Self.statements(
            "distance d, resn ATP, chain A and not name C+N+O, 3.5")
        #expect(measure.last
                == "measure the distance between ATP and sidechains in chain A")
    }

    // MARK: colours

    /// **Every name in the table, not a sample of four.** An unmapped name is
    /// passed through verbatim and then emits invalid GAWP — `forest` did, at
    /// 3,000 scripts — and a name mapped to a spelling the palette does not have
    /// fails the same way while LOOKING translated.
    @Test("every colour the reader maps parses as canonical GAWP")
    func everyColourParses() throws {
        var bad: [String] = []
        for (pymol, gawp) in PymolColours.map.sorted(by: { $0.key < $1.key }) {
            let line = try? Self.statements(
                "show cartoon, polymer\ncolor \(pymol), polymer").last
            if line != "show the protein as cartoon in \(gawp)" {
                bad.append("\(pymol) → \(line ?? "nothing"), wanted \(gawp)")
            }
        }
        let detail = bad.prefix(8).joined(separator: "; ")
        #expect(bad.isEmpty,
                "\(bad.count) of \(PymolColours.map.count) colours wrong: \(detail)")
    }

    @Test("the colour table is not empty, so the sweep above means something")
    func colourTableIsPopulated() {
        #expect(PymolColours.map.count > 60)
    }

    // MARK: commands with no GAWP equivalent

    /// The reader's other claim: a command it cannot translate is REPORTED.
    @Test("every named no-op is reported rather than dropped", arguments: [
        "dss", "rebuild", "sort", "delete sel", "deselect",
        "bg_color white", "viewport 800,600",
    ])
    func noOpIsReported(_ line: String) throws {
        let r = try GAWPMigrate.fromPymol(line)
        #expect(r.skipped == [line])
        #expect(r.statementCount == 0)
    }

    // MARK: the claims themselves

    static var migrateSource: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPMigrate")
    }

    /// Comments are stripped before any source scan: `ReachabilityTests`'
    /// first version was satisfied by the doc comment EXPLAINING why a symbol
    /// must be called, so deleting the call left it green.
    static func body(of file: String, from: String, to: String) throws -> String {
        let text = try String(contentsOf: migrateSource.appendingPathComponent(file),
                              encoding: .utf8)
        let code = text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        guard let a = code.range(of: from), let b = code.range(of: to, range: a.upperBound..<code.endIndex)
        else { throw CoverageError.boundaryMissing(file, from, to) }
        return String(code[a.upperBound..<b.lowerBound])
    }

    enum CoverageError: Error { case boundaryMissing(String, String, String) }

    /// The quoted strings in each case LABEL — everything up to the colon that
    /// ends it. Taking the whole line instead collected the case BODY's strings
    /// too, so `case "solvent": out.noun = "water"` claimed `water` as an idiom
    /// and the guard asked for a test of the answer rather than the question.
    static func caseStrings(in body: String) -> Set<String> {
        var found: Set<String> = []
        for line in body.components(separatedBy: "\n")
        where line.trimmingCharacters(in: .whitespaces).hasPrefix("case ") {
            var label = ""
            var inQuotes = false
            for ch in line {
                if ch == "\"" { inQuotes.toggle() }
                if ch == ":", !inQuotes { break }
                label.append(ch)
            }
            var rest = Substring(label)
            while let open = rest.firstIndex(of: "\""),
                  let close = rest[rest.index(after: open)...].firstIndex(of: "\"") {
                found.insert(String(rest[rest.index(after: open)..<close]))
                rest = rest[rest.index(after: close)...]
            }
        }
        return found
    }

    @Test("no command case in PymolReader.convert is left unexercised")
    func commandsExercised() throws {
        // The boundary is CODE, not the `// MARK: helpers` comment: comments are
        // stripped before the scan, so a comment boundary is never found.
        let body = try Self.body(of: "PymolReader.swift",
                                 from: "public func convert",
                                 to: "private func key(")
        let claimed = Self.caseStrings(in: body)
        let exercised = Set(Self.commands.map { $0.0.components(separatedBy: " ")[0] })
            .union(["hide", "orient", "zoom", "ray"])
            .union(["dss", "rebuild", "sort", "delete", "deselect",
                    "bg_color", "viewport"])
            .union(["everything", "all"])   // the blanket-hide branch
        let missing = claimed.subtracting(exercised).sorted()
        let names = missing.joined(separator: ", ")
        #expect(missing.isEmpty,
                "PymolReader.convert handles \(names) and nothing here converts it; task 3.4's acceptance is that every idiom the reader claims is exercised")
    }

    @Test("no bare-word selection in PymolSelection is left unexercised")
    func selectionsExercised() throws {
        let body = try Self.body(of: "PymolSelection.swift",
                                 from: "switch s.lowercased()", to: "default: break")
        let claimed = Self.caseStrings(in: body)
        let exercised = Set(Self.selections.map { $0.0.lowercased() })
        let missing = claimed.subtracting(exercised).sorted()
        let names = missing.joined(separator: ", ")
        #expect(missing.isEmpty,
                "PymolSelection.translate answers \(names) and nothing here exercises it")
    }
}
