import Testing
import Foundation
@testable import GAWPStyle

/// **The two binaries must settle an export the same way.**
///
/// `gawp-cli` has settled 20 jittered samples since Phase 4 and **the app
/// used 1**, so the same script written by the same person produced an
/// anti-aliased figure from one binary and an aliased one from the other.
/// For a tool whose output goes to journals that is the difference between a
/// figure and a draft, and nothing noticed because both wrote a file and
/// both reported success.
///
/// Found by auditing the twelve export presets: every one produced the right
/// pixel dimensions, and the question "is the FIGURE the same?" had not been
/// asked.
@Suite("an export settles the same way in both binaries")
struct ExportSamplingTests {

    /// ONE CONSTANT, READ BY BOTH. Two literals is how the previous
    /// divergence happened — the app exported matte while the CLI exported
    /// glossy, from the same scene.
    @Test("the settle count is shared, not restated")
    func sharedConstant() throws {
        #expect(ExportSampling.settle > 1,
                "an export that settles one sample is not anti-aliased")
        #expect(ExportSampling.traced >= ExportSampling.settle,
                "a traced export converges more slowly and needs at least as many")

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let app = try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        let cli = try String(contentsOf: root.appendingPathComponent(
            "Sources/gawp-cli/ExecuteScript.swift"), encoding: .utf8)

        #expect(app.contains("samples: ExportSampling.settle"),
                "the app no longer reads the shared settle count")
        #expect(cli.contains("ExportSampling.settle"),
                "the CLI no longer reads the shared settle count")
        // AND NEITHER HOLDS A LITERAL. A `samples: 1` anywhere in an export
        // path is the defect returning.
        #expect(!app.contains("samples: 1, provenance:"),
                "the app's vector export is back to a single sample")
    }

    /// A VIEWPORT FRAME IS NOT AN EXPORT. §2 budgets 8.3 ms for an
    /// interactive frame; tier B accumulates progressively while the camera
    /// is still. Settling 20 samples per live frame would miss that budget
    /// by two orders of magnitude.
    @Test("the live path is not settled this way")
    func liveIsDifferent() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let app = try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        // The live draw takes its sample index from the accumulator, not a
        // settle count.
        #expect(app.contains("sampleIndex: engine.accumulation?.samples ?? 0"),
                "the live path no longer accumulates progressively")
    }
}
