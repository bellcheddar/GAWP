import Testing
import Foundation

/// **THE APP HAD NO TIER 2, AND THE SEAM FOR ONE HAD BEEN THERE ALL ALONG.**
///
/// `CommandLayer.compile` takes a `translate:` closure. `gawp-cli` fills it
/// with a resident MLX process serving a 3.2 GB fused checkpoint. The app
/// passed nothing at any of its three call sites, so:
///
///     gawp-cli translate "make the protein look like a cartoon"
///         → show the protein as cartoon
///     the same words in the app's command bar
///         → refused
///
/// That was not an oversight. A sandboxed App Store build cannot spawn
/// Python and cannot ship 3.2 GB, so the seam had nothing to fill it with.
/// Foundation Models removes both obstacles: the model is already on the
/// machine, and an unpublished structure's vocabulary never leaves it.
///
/// **MEASURED BEFORE IT WAS WIRED.** Seven freeform requests through the
/// system model on this machine: five correct, and the two failures are
/// recorded in `OnDeviceTranslator`'s own comments because they shaped the
/// instructions. One of them — `colour everything by b factor` answered as
/// `colour the nucleic acid by B-factor` — PARSES, so no validator could
/// have caught it. That is why the answer is offered and never applied.
///
/// A source assertion, because `GAWPApp` is an executable no test bundle can
/// import and the model is not available on every machine.
@Suite("the app's translator is wired and gated")
struct OnDeviceTranslatorWiringTests {

    static func code(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("the command bar asks the model when nothing understood the line")
    func wiredAtTheCommandBar() throws {
        let src = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("OnDeviceTranslator.suggestion"),
                "the app no longer asks for a suggestion, so its command bar is canonical English only again")
        #expect(src.contains("case .notUnderstood = pending?.problem"),
                "the suggestion is no longer gated on the line failing to parse")
    }

    /// **GATED, NOT REQUIRED.** The package still builds and ships for
    /// macOS 14; a machine without the model simply never gets a suggestion.
    /// If this ever became a hard dependency, the app would stop launching
    /// for everyone who has not updated.
    @Test("the framework is imported conditionally and used behind availability")
    func gatedNotRequired() throws {
        let src = try Self.code("Sources/GAWPApp/OnDeviceTranslator.swift")
        #expect(src.contains("#if canImport(FoundationModels)"),
                "the import is unconditional, so the package will not build without the framework")
        #expect(src.contains("if #available(macOS 26, *)"),
                "the use is not behind an availability check")
        // **THE TARGET MOVED, AND THAT WAS A DECISION RATHER THAN A SIDE
        // EFFECT.**
        //
        // This pinned `.macOS(.v14)` to stop the translator quietly
        // dragging the deployment target up behind it. Marc then raised it
        // deliberately — "Osx 26 is allowed... Lets use glass and
        // foundations models" — so the guard now asserts what it was always
        // for: that whatever the target is, the reason is WRITTEN DOWN
        // beside it. A raise with no recorded reason still fails.
        let pkg = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Package.swift"), encoding: .utf8)
        #expect(pkg.contains("platforms: [.macOS(.v26)]"),
                "the deployment target moved again; record why beside it")
        #expect(pkg.contains("glass") && pkg.contains("FoundationModels"),
                "the reason for the deployment target is no longer written beside it")
    }

    /// **OFFERED, NEVER APPLIED.** §7 requires the canonical sentence to be
    /// shown before commit, and nothing in this path may write a script line.
    @Test("a suggestion is offered rather than run")
    func offeredNotApplied() throws {
        let src = try Self.code("Sources/GAWPApp/OnDeviceTranslator.swift")
        for forbidden in ["scene.apply", "CommandLayer.run", "submit("] {
            #expect(!src.contains(forbidden),
                    "the translator reaches \(forbidden); a suggestion must not change state")
        }
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("Did you mean"),
                "the suggestion is no longer presented as a question to accept")
    }

    /// The model's answer is rendered by the PARSER, so what a user is
    /// offered is exactly what would run — not the model's own words.
    @Test("the suggestion is validated through the parser")
    func validatedThroughTheParser() throws {
        let src = try Self.code("Sources/GAWPApp/OnDeviceTranslator.swift")
        #expect(src.contains("validate(line)"),
                "the model's text is offered without being parsed first")
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("(try? Canon.parse($0))?.render()"),
                "the validator no longer renders through the parser")
    }

    /// The vocabulary comes from the grammar at runtime, not a typed list —
    /// a hand-typed list is how this project has advertised things it could
    /// not do more than once.
    @Test("the grammar lists are taken from the vocabulary, not typed out")
    func vocabularyFromTheGrammar() throws {
        let app = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        for source in ["GrammarVocabulary.verbs", "GrammarVocabulary.entities",
                       "GrammarVocabulary.styles"] {
            #expect(app.contains(source),
                    "\(source) is no longer passed, so the model can drift from the grammar")
        }
    }
}
