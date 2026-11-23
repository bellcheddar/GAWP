import Testing
import Foundation
@testable import GAWPStyle

/// **A document that says a feature is missing, when it works, is a defect.**
///
/// The usual failure in this project is the opposite — a feature claimed and
/// not wired — and the suite is built to catch that. This is the inverse, and
/// it was found by reading the specs rather than by any check:
///
/// - `TESTING.md` told a tester the lasso and measure tools on the rail were
///   "not built. They say so when clicked rather than looking armed." Both
///   have worked since the v1.2 interface pass.
/// - `TESTING.md` said tier C "traces **spheres only**" and that a cartoon
///   asking for shadows is refused. Cartoons trace, and so does a cartoon
///   with sphere-drawn atoms beside it.
/// - `RELEASE_REVIEW.md` listed CVD simulation and style sheets as "not
///   built — out of scope for v1". Both are wired.
///
/// A release signer reads `RELEASE_REVIEW.md` first and a tester reads
/// `TESTING.md` first. A stale "not built" costs exactly what a stale "built"
/// costs: somebody stops trying.
@Suite("the documents do not deny features that exist")
struct DocumentedStateTests {

    static func read(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(name),
                          encoding: .utf8)
    }

    static func source(_ relative: String) throws -> String {
        try read(relative)
    }

    /// Each pair is a claim a document could make and the code that would
    /// make it false. Adding a feature means removing its denial.
    static let denials: [(doc: String, phrase: String,
                          provenFalseBy: (file: String, token: String))] = [
        ("TESTING.md", "not built. They say so when clicked",
         ("Sources/GAWPApp/GAWPApp.swift", "finishLasso")),
        ("TESTING.md", "traces **spheres only**",
         ("Sources/GAWPRender/RayTracedTierC.swift", "ribbonTriangles")),
        ("RELEASE_REVIEW.md", "| CVD simulation | **not built**",
         ("Sources/GAWPApp/GAWPApp.swift", "colourVision")),
        ("RELEASE_REVIEW.md", "| style sheets | **not built**",
         ("Sources/GAWPApp/GAWPApp.swift", "applyStyleSheets")),
    ]

    @Test("no document denies a feature the code implements")
    func noStaleDenials() throws {
        for d in Self.denials {
            let doc = try Self.read(d.doc)
            let code = try Self.source(d.provenFalseBy.file)
            let implemented = code.contains(d.provenFalseBy.token)
            let denied = doc.contains(d.phrase)
            #expect(!(implemented && denied),
                    "\(d.doc) still says \"\(d.phrase)\" while \(d.provenFalseBy.file) contains \(d.provenFalseBy.token)")
        }
    }

    /// POSITIVE CONTROL. If the tokens stopped existing this suite would
    /// pass by checking nothing, which is the failure mode it exists to
    /// prevent elsewhere.
    @Test("the implementations the denials refer to are present")
    func tokensExist() throws {
        for d in Self.denials {
            let code = try Self.source(d.provenFalseBy.file)
            #expect(code.contains(d.provenFalseBy.token),
                    "\(d.provenFalseBy.token) is gone from \(d.provenFalseBy.file), so this suite is checking nothing")
        }
    }
}
