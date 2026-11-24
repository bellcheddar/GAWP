import Testing
import Foundation

/// **TWO PARITY CORPORA EXISTED AND NOTHING RAN THEM.**
///
/// `scripts/ci.sh` named three files by hand while `fixtures/scripts/` held
/// five. The two it did not name were `parity-wide.gawp` — the sweep of
/// every statement the specs use, written precisely because the narrow
/// corpus only contains what has ALREADY diverged — and `parity-pdb.gawp`,
/// written in the same session as the PDB reader and wired to nothing.
///
/// The wide corpus had four real divergences waiting in it. Running it for
/// the first time found: the CLI reporting its own out-loud refusals as
/// `applied` or `silent` for want of a `said`; the app journalling `use
/// <unknown sheet>` and `sharpen` with no map as applied; and both binaries'
/// locators unable to resolve a bare filename that already carried its
/// extension.
///
/// **THE FIX IS A LOOP, NOT THREE MORE LINES.** A list kept in a different
/// file from the files it lists goes stale in silence, and the person adding
/// the sixth corpus is exactly the person who will not think to edit the
/// list. This test exists because the loop itself could be replaced by a
/// list again.
@Suite("every parity corpus runs")
struct ParityCorpusTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("ci runs the corpora by glob, not by name")
    func ciGlobsTheCorpora() throws {
        let ci = try String(
            contentsOf: Self.root.appendingPathComponent("scripts/ci.sh"),
            encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        #expect(ci.contains("for corpus in fixtures/scripts/parity*.gawp"),
                "ci.sh no longer finds the corpora, so a new one will be orphaned the way parity-wide.gawp was")
    }

    /// Every corpus in the directory is reachable by that glob, which is the
    /// other half: the loop only helps if the files are named to match it.
    @Test("every corpus file matches the glob ci uses")
    func everyCorpusMatches() throws {
        let dir = Self.root.appendingPathComponent("fixtures/scripts")
        let all = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".gawp") && $0.contains("parity") }
        #expect(all.count >= 6, "corpora found: \(all.sorted())")
        let missed = all.filter { !$0.hasPrefix("parity") }
        #expect(missed.isEmpty,
                "these hold `parity` but do not start with it, so ci's glob misses them: \(missed)")
    }

    /// The PDB corpus loads by BUNDLE NAME. Its first version named a path
    /// into the checkout, which the CLI reads and the sandboxed app cannot —
    /// so the app reported no geometry and the harness said "only one binary
    /// reported its geometry" rather than comparing anything.
    @Test("the pdb corpus does not name a checkout path")
    func pdbCorpusLoadsByName() throws {
        // **THE STATEMENTS, NOT THE COMMENTARY.** The corpus explains in its
        // own header why it stopped naming `fixtures/pdb/1ubq.pdb`, and the
        // first version of this test read that explanation as the defect it
        // describes. Fourth time this session a guard has tripped on a
        // comment: whenever one reads a file for a forbidden string, it must
        // read the part of the file that executes.
        let text = try String(
            contentsOf: Self.root.appendingPathComponent(
                "fixtures/scripts/parity-pdb.gawp"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        #expect(!text.contains("fixtures/pdb/"),
                "the corpus names a path the sandboxed app cannot read, so only the CLI will report")
        #expect(text.contains("load 1ubq.pdb"),
                "the corpus no longer loads a PDB, so it is not a PDB corpus")
    }

    /// **EVERY VERB IN THE GRAMMAR APPEARS IN A CORPUS.**
    ///
    /// The other corpora are drawn from what the specs write and from what
    /// has already diverged, so a verb nobody wrote an example of could be
    /// implemented in one binary and missing from the other with no corpus
    /// to notice. `parity-verbs.gawp` is built from the verb list itself.
    /// This checks it has kept up with the list.
    @Test("the verb corpus covers every verb")
    func verbCorpusIsComplete() throws {
        let text = try String(
            contentsOf: Self.root.appendingPathComponent(
                "fixtures/scripts/parity-verbs.gawp"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
            .lowercased()
        // `lookAt` is written `look at`, and `reResolve` `re-resolve`.
        let spellings = ["load", "show", "hide", "colour", "select", "call",
                         "measure", "align", "unalign", "compare", "label",
                         "look at", "spin", "compute", "export", "re-resolve",
                         "sharpen", "slice", "use", "annotate"]
        let missing = spellings.filter { !text.contains($0) }
        #expect(missing.isEmpty,
                "verbs with no line in the verb corpus: \(missing)")
    }

    /// And the bundle ships what that corpus loads.
    @Test("the bundle ships the pdb fixture the corpus needs")
    func bundleShipsPDB() throws {
        let sh = try String(
            contentsOf: Self.root.appendingPathComponent("scripts/bundle.sh"),
            encoding: .utf8)
        #expect(sh.contains("cp -R fixtures/pdb"),
                "the app no longer ships a PDB, so `load 1ubq.pdb` cannot resolve in the sandbox")
    }
}
