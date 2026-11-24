import Testing
import Foundation
@testable import GAWPStyle

/// **The App Store description is a claim surface, and nothing checked it.**
///
/// It lived only on Apple's servers, where no test could reach it, and it
/// accumulated two false claims:
///
/// - *"the PyMOL and ChimeraX command files you have already written"* —
///   ChimeraX was never built. `GAWPMigrate`'s own doc comment had promised
///   it since Phase 3.
/// - *"Ask for them on a cartoon and GAWP refuses"* — true until build 7,
///   false after, so the listing was telling users a capability did not
///   exist.
///
/// Both were found by reading. The text now lives in
/// `resources/appstore/description.txt`, is pushed from there on every
/// build, and each load-bearing claim is paired below with the code that
/// would make it false — the same shape as `DocumentedStateTests`, which
/// covers the repo's own documents.
///
/// **This cannot check Apple's copy**, only the repo's. What makes that
/// enough is that `listing.sh` pushes the repo's copy every build, so the
/// two cannot diverge for longer than one build.
@Suite("the store description matches the code")
struct ListingClaimsTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func read(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    /// Each phrase in the listing, and a token in the code that must exist
    /// for it to be true.
    static let claims: [(phrase: String, file: String, token: String)] = [
        ("ChimeraX command files",
         "Sources/GAWPMigrate/ChimeraXReader.swift", "struct ChimeraXReader"),
        ("PyMOL", "Sources/GAWPMigrate/PymolReader.swift", "struct PymolReader"),
        ("BinaryCIF", "Sources/GAWPData/BinaryCIF.swift", "BinaryCIF"),
        // Added when the reader was, not before: the description said
        // nothing about PDB while the app's empty state and the support
        // page both claimed it, which is how one false claim survives in
        // three places and is checked in none.
        ("legacy PDB", "Sources/GAWPData/PDBReader.swift", "enum PDBReader"),
        ("path traced", "Sources/GAWPRender/RayTracedTierC.swift", "func trace"),
        ("Air-Gap Mode", "Sources/GAWPApp/GAWPApp.swift", "airGapped"),
        ("ledger", "Sources/GAWPData/Egress.swift", "EgressLedger"),
    ]

    @Test("every claim in the description is backed by code")
    func claimsAreBacked() throws {
        let listing = try Self.read("resources/appstore/description.txt")
        #expect(!listing.isEmpty, "the description file is empty")
        var unbacked: [String] = []
        for c in Self.claims where listing.contains(c.phrase) {
            let code = (try? Self.read(c.file)) ?? ""
            if !code.contains(c.token) {
                unbacked.append("\(c.phrase) — \(c.file) has no \(c.token)")
            }
        }
        #expect(unbacked.isEmpty,
                "the listing claims things the code does not do: \(unbacked)")
    }

    /// **THE CARTOON-SHADOWS CLAIM, BY NAME.** It survived a build because
    /// it was prose nobody re-read, and it is the one most likely to come
    /// back if the refusal is ever restored.
    @Test("the listing does not say cartoons are refused shadows")
    func cartoonShadowsClaim() throws {
        let listing = try Self.read("resources/appstore/description.txt")
        let traced = try Self.read("Sources/GAWPRender/TracedFigure.swift")
        let cartoonsTrace = traced.contains("ribbon: state.ribbon")
        if cartoonsTrace {
            #expect(!listing.contains("on a cartoon and GAWP refuses"),
                    "cartoons are traced and the listing says they are refused")
        }
    }

    /// Length is checked HERE rather than by App Store Connect, which
    /// truncates some fields silently and refuses others — neither tells you
    /// which sentence was lost.
    @Test("every field is inside its limit")
    func lengths() throws {
        for (file, limit) in [("description.txt", 4000), ("keywords.txt", 100),
                              ("promotional.txt", 170)] {
            let text = (try? Self.read("resources/appstore/\(file)"))?
                .trimmingCharacters(in: .newlines) ?? ""
            #expect(text.count <= limit,
                    "\(file) is \(text.count) characters, over \(limit)")
        }
    }
}
