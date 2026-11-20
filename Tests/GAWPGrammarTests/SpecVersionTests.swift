import Testing
import Foundation
@testable import GAWPGrammar

/// THE VERSION THE SPEC DECLARES IS THE VERSION THE CODE STAMPS.
///
/// Eight specification documents open with `… — Specification v0.1`, and four
/// modules pin `specVersion` to the literal `"0.1"`. They agree. **Nothing
/// linked them**, so the version could move in code without the documents, or
/// in one document without the other seven.
///
/// That matters more than a version string usually would, because §7 makes the
/// stamp *part of the file format*: every figure GAWP exports carries
/// `spec 0.1`, and `gawp-cli` prints it in its banner. A mismatch means
/// figures stamped with a version the specification does not describe — and
/// the figure is the artefact that outlives the session, so the stamp is the
/// only thing a reader has to tell them which grammar produced it.
///
/// This is the same shape as `GateThresholdTests`: a documented claim with no
/// link to the code that implements it. Drift there needed only one number to
/// move; drift here needs nine files to be kept in step by hand.
@Suite("Every spec document declares the code's version")
struct SpecVersionTests {

    /// The eight §-numbered specifications. BENCHMARKS, BUILD, README,
    /// CLAUDE and RELEASE_REVIEW are not specifications and carry no version
    /// heading, so naming the eight explicitly is deliberate: a new
    /// specification has to be added here, which is the point at which
    /// someone should notice it needs a version too.
    static let specs = ["GRAMMAR.md", "STYLE.md", "RENDERER.md",
                        "ANNOTATION.md", "LLM.md", "INTERFACE.md",
                        "SYMMETRY_MAPS.md", "DATASOURCES.md"]

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// The version in a document's first line, as `Specification vX.Y`.
    static func declaredVersion(_ name: String) throws -> String {
        let text = try String(contentsOf: Self.root.appendingPathComponent(name),
                              encoding: .utf8)
        let first = try #require(text.split(separator: "\n").first,
                                 "\(name) is empty")
        let m = try #require(
            first.range(of: "Specification v[0-9]+\\.[0-9]+",
                        options: .regularExpression),
            "\(name) first line declares no version: \(first)")
        return String(first[m]).replacingOccurrences(
            of: "Specification v", with: "")
    }

    @Test("every specification declares the version the code pins")
    func documentsMatchTheCode() throws {
        var wrong: [String] = []
        for name in Self.specs {
            let declared = try Self.declaredVersion(name)
            if declared != GAWPGrammar.specVersion {
                wrong.append("\(name): v\(declared) vs code \(GAWPGrammar.specVersion)")
            }
        }
        #expect(wrong.isEmpty, "documents disagreeing with specVersion: \(wrong)")
    }

    /// And they agree with EACH OTHER, which is the likelier drift: one
    /// document bumped and the other seven left behind would otherwise only
    /// show up as seven failures above without naming the odd one out.
    @Test("the eight specifications agree with one another")
    func documentsAgreeWithEachOther() throws {
        var byVersion: [String: [String]] = [:]
        for name in Self.specs {
            byVersion[try Self.declaredVersion(name), default: []].append(name)
        }
        #expect(byVersion.count == 1,
                "specifications declare \(byVersion.count) versions: \(byVersion)")
    }

    /// The stamp a figure carries is that same version. §7 calls the stamp
    /// part of the file format, so this is the claim that actually reaches a
    /// reader six months later.
    @Test("the figure stamp uses the declared version")
    func stampMatches() throws {
        #expect(try Self.declaredVersion("GRAMMAR.md") == GAWPGrammar.specVersion,
                "GRAMMAR.md and the stamp disagree")
    }
}
