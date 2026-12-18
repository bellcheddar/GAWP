import Testing
import Foundation
import GAWPGrammar
@testable import GAWPMigrate

/// **ChimeraX `.cxc` files, which the module has claimed to read since
/// Phase 3.**
///
/// `GAWPMigrate`'s doc comment said *"PyMOL (.pml) and ChimeraX (.cxc)
/// readers"* and only the PyMOL one existed. The App Store description
/// inherited the claim. A `.cxc` handed to the PyMOL reader does not fail —
/// it skips every line and returns an empty script, which reads like a file
/// full of unsupported commands rather than the wrong reader.
///
/// Found by auditing the published listing against the code.
@Suite("ChimeraX command files")
struct ChimeraXReaderTests {

    static func convert(_ s: String) throws -> ChimeraXReader.Result {
        try ChimeraXReader().convert(s)
    }

    /// **EVERY EMITTED LINE MUST PARSE AS GAWP.** A converter that emits
    /// invalid statements is worse than none: the user gets a script that
    /// fails line by line with no idea which half is at fault.
    @Test("everything it emits is canonical GAWP")
    func outputParses() throws {
        let r = try Self.convert("""
            open 1ubq
            hide solvent
            cartoon protein
            color protein bychain
            surface ligand
            """)
        #expect(r.statementCount == 5, "emitted \(r.statementCount)")
        for line in r.script.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            let parsed = try? Canon.parse(t)
            #expect(parsed != nil, "emitted a line that does not parse: \(t)")
            #expect(parsed?.render() == t,
                    "emitted a line that is not canonical: \(t)")
        }
    }

    @Test("the common commands translate")
    func commonCommands() throws {
        let r = try Self.convert("open 1ubq\nhide solvent\ncartoon protein")
        #expect(r.script.contains("load 1ubq"), "\(r.script)")
        #expect(r.script.contains("hide the water"), "\(r.script)")
        #expect(r.script.contains("show the protein as cartoon"), "\(r.script)")
    }

    /// **AN ATOM SPECIFIER IS SKIPPED, NOT WIDENED.** `color /A:44-50 red`
    /// became `colour everything in red` in my first version — the whole
    /// structure painted, the figure entirely plausible, and nothing to show
    /// that a specifier had been dropped. ChimeraX's specifier language is
    /// its own, and half-translating one selects the wrong atoms silently.
    @Test("an atom specifier is refused rather than widened")
    func specifierRefused() throws {
        let r = try Self.convert("open 1ubq\ncolor /A:44-50 red")
        #expect(!r.script.contains("everything"),
                "a specifier was widened to the whole structure: \(r.script)")
        #expect(r.skipped.contains(where: { $0.contains("/A:44-50") }),
                "the specifier was dropped without being named: \(r.skipped)")
    }

    /// Camera and session commands are named, not guessed at.
    @Test("commands with no equivalent are named")
    func skippedAreNamed() throws {
        let r = try Self.convert("open 1ubq\nturn y 90\nsave out.png")
        #expect(r.skipped.count == 2, "skipped \(r.skipped)")
        #expect(r.skipped.contains(where: { $0.hasPrefix("turn") }), "\(r.skipped)")
    }

    @Test("comments and blank lines are ignored")
    func comments() throws {
        let r = try Self.convert("# a session\n\nopen 1ubq\n")
        #expect(r.statementCount == 1, "emitted \(r.statementCount)")
        #expect(r.skipped.isEmpty, "a comment was reported as skipped: \(r.skipped)")
    }

    /// A property ramp is a ramp, not a colour named "bychain".
    @Test("colour by a property becomes a ramp")
    func propertyRamp() throws {
        let r = try Self.convert("open 1ubq\ncolor protein bfactor")
        #expect(r.script.contains("by B-factor"), "\(r.script)")
        #expect(!r.script.contains("in bfactor"), "\(r.script)")
    }

    /// THE READER IS CHOSEN BY EXTENSION. A `.cxc` through the PyMOL reader
    /// yields an empty script rather than an error, which is why the claim
    /// survived so long.
    @Test("the two readers declare different extensions")
    func extensionsDiffer() {
        #expect(ChimeraXReader.readableExtensions == ["cxc"],
                "\(ChimeraXReader.readableExtensions)")
        #expect(!PymolReader.readableExtensions.contains("cxc"),
                "the PyMOL reader claims .cxc")
    }
}
