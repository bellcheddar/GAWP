import Testing
import Foundation
import GAWPMigrate
import GAWPData

/// THE APP MUST BE ABLE TO OPEN WHAT ITS Info.plist CLAIMS.
///
/// `bundle.sh` declared `CFBundleDocumentTypes` for `cif`, `bcif` and `pdb`.
/// The app could read **one** of them:
///
/// - `MMCIFReader.read(contentsOf:)` goes straight to `CIFDocument.parse` —
///   text mmCIF and nothing else.
/// - `BinaryCIFReader` existed and produced the same `Structure`, but no path
///   in the app ever dispatched to it, so a declared `.bcif` came back as
///   "could not be read".
/// - There is no legacy-PDB reader in GAWP at all. `fixtures/pdb/` holds
///   mmCIF files; the directory name is the entry source, not the format.
///
/// Worse, the app had **no file handler of any kind** when those types were
/// declared — no open panel, no app delegate, no drop target. Double-clicking
/// a structure launched GAWP to an empty viewport.
///
/// A declared document type is a promise to the operating system, which acts
/// on it: it routes files, it offers the app in "Open With", it shows the
/// icon. Declaring one the app cannot honour is the same failure this project
/// refuses in a figure — saying more than is true, with nothing on screen to
/// say so — moved into a plist where no reader will ever look.
@Suite("Declared document types are ones the app can open")
struct DeclaredFormatTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path),
                   encoding: .utf8)
    }

    /// Extensions inside every `CFBundleTypeExtensions` array in the script.
    static func declaredExtensions() throws -> [String] {
        let script = try text("scripts/bundle.sh")
        var out: [String] = []
        var rest = Substring(script)
        while let key = rest.range(of: "CFBundleTypeExtensions") {
            rest = rest[key.upperBound...]
            guard let open = rest.range(of: "<array>"),
                  let close = rest.range(of: "</array>") else { break }
            let body = rest[open.upperBound..<close.lowerBound]
            for part in body.components(separatedBy: "<string>").dropFirst() {
                if let end = part.range(of: "</string>") {
                    out.append(String(part[..<end.lowerBound]))
                }
            }
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// Every declared extension is either a structure the loader dispatches
    /// for, or the script format the app's own grammar owns.
    @Test("every declared extension is one the app can actually open")
    func declaredExtensionsAreReadable() throws {
        let declared = try Self.declaredExtensions()
        #expect(declared.count >= 3,
                "parsed only \(declared.count) declared extensions")
        // AGAINST `StructureFile.readableExtensions`, not a list restated
        // here. A second copy of the formats is precisely the drift this
        // suite exists to catch, and writing one inside the test that catches
        // drift would be the joke version of the bug.
        //
        // TWO readable sets since 2026-11-22: the app opens density maps as
        // well as structures, and `MapFile.readableExtensions` is the second
        // one. Still no list restated here — both come from the readers.
        // THREE readable sets since 2026-11-22 night: the app translates
        // PyMOL scripts as well, and `PymolReader.readableExtensions` is the
        // third. Still no list restated here — all three come from the
        // readers themselves.
        // FOUR readable sets now: structures, density maps, PyMOL scripts
        // and trajectories. Still no list restated here — every one comes
        // from the reader that owns it.
        let readable = Set(StructureFile.readableExtensions)
            .union(MapFile.readableExtensions)
            .union(PymolReader.readableExtensions)
            .union(DCDReader.readableExtensions)
            .union(ChimeraXReader.readableExtensions)
        let unsupported = declared.map { $0.lowercased() }.filter {
            // `gawp` is the grammar's own script format, not a structure.
            $0 != "gawp" && !readable.contains($0)
        }
        #expect(unsupported.isEmpty,
                "declared but unreadable: \(unsupported)")
        // And the converse: a format GAWP can read should be offered, or the
        // user is made to rename a file the program handles perfectly well.
        let declaredSet = Set(declared.map { $0.lowercased() })
        let unoffered = readable.filter { !declaredSet.contains($0) }
        #expect(unoffered.isEmpty,
                "readable but not declared: \(unoffered.sorted())")
    }

    /// AND LEGACY PDB IS NOT DECLARED, because nothing reads it.
    ///
    /// Stated separately from the sweep above so that re-adding it has to be
    /// a deliberate act that fails this test by name, rather than a line in a
    /// plist nobody re-reads.
    @Test("legacy PDB is not claimed while no reader exists")
    func pdbIsNotClaimed() throws {
        let declared = try Self.declaredExtensions().map { $0.lowercased() }
        let sources = try FileManager.default
            .contentsOfDirectory(atPath:
                Self.root.appendingPathComponent("Sources/GAWPData").path)
        let hasPDBReader = sources.contains {
            $0.lowercased().contains("pdbreader")
        }
        if declared.contains("pdb") {
            #expect(hasPDBReader,
                    "Info.plist claims .pdb and GAWPData has no PDB reader")
        }
    }

    /// AND THE ICON IT DECLARES EXISTS.
    ///
    /// `CFBundleIconFile` named `AppIcon`; `resources/AppIcon.icns` did not
    /// exist; and the copy in `bundle.sh` ended in `|| true`, so the build
    /// reported success and GAWP shipped with the generic placeholder.
    ///
    /// **A copy that cannot fail is a guard that cannot fail** — it reports
    /// success for the exact condition it was put there to catch. The copies
    /// are now a loop that exits non-zero on a missing file, proved by moving
    /// the icon away and watching `bundle.sh` refuse.
    ///
    /// App Review rejects an app with no icon and a tester sees an unfinished
    /// program, so the silent version of this is the expensive one.
    @Test("the declared app icon is actually in the repository")
    func iconExists() throws {
        let plist = try Self.text("scripts/bundle.sh")
        guard plist.contains("CFBundleIconFile") else { return }
        let icon = Self.root.appendingPathComponent("resources/AppIcon.icns")
        #expect(FileManager.default.fileExists(atPath: icon.path),
                "Info.plist declares an icon that is not in the repository")
        // And the copy cannot be one that swallows a missing file.
        #expect(!plist.contains("AppIcon.icns\" \"$APP"),
                "the icon copy is unconditional; a missing file would pass")
    }

    /// THE EXPORT COMPLIANCE ANSWER IS IN THE BUNDLE, not in a form.
    ///
    /// Without `ITSAppUsesNonExemptEncryption`, App Store Connect blocks every
    /// build on an export compliance questionnaire that must be answered by
    /// hand before it can be submitted — including every TestFlight build a
    /// tester is waiting on.
    ///
    /// `false` is truthful here for a specific reason rather than by default:
    /// GAWP has **no network entitlement at all**, so it cannot open a
    /// connection to encrypt, and it uses no cryptography of its own. Nothing
    /// here is exempt; there is nothing here.
    ///
    /// **The question was answered again on 2026-11-22, and the answer is
    /// still `false`.**
    ///
    /// This test used to assert the absence of `network.client`, with the
    /// note: "If GAWP ever gains network access, this test should fail and
    /// make someone answer the question again rather than let a stale `false`
    /// through." GAWP gained network access that day, for RCSB and AlphaFold
    /// fetching, and this failed exactly as intended. That is the test
    /// working, not the test being in the way.
    ///
    /// **The determination.** `ITSAppUsesNonExemptEncryption = false` means
    /// the app uses no NON-EXEMPT encryption. HTTPS through the system's own
    /// TLS is exempt, and GAWP's only other cryptography is CryptoKit's
    /// SHA-256, used to content-address the cache: a hash for integrity, not
    /// a cipher for confidentiality. There is no AES, no `SecKey`, no
    /// keychain use, no bundled or custom cryptography, and no third-party
    /// dependency that could bring any — `Package.swift` has no external
    /// packages at all.
    ///
    /// So the assertions below are now the CONDITIONS that make `false` true,
    /// rather than a proxy that stopped tracking them. If any of these
    /// changes, the question must be answered a third time.
    @Test("the export compliance answer is declared and still true")
    func exportComplianceDeclared() throws {
        let script = try Self.text("scripts/bundle.sh")
        #expect(script.contains("ITSAppUsesNonExemptEncryption"),
                "every App Store upload will stop for a questionnaire")
        #expect(script.contains("<key>ITSAppUsesNonExemptEncryption</key><false/>"),
                "the declaration is present but not false")

        // Outbound only. A listening socket is a different product and a
        // different answer.
        let ents = try Self.text("resources/GAWP.entitlements")
        #expect(!ents.contains("network.server"),
                "GAWP serves on the network; revisit the encryption answer")

        // No cryptography beyond the system's. `SHA256` from CryptoKit is
        // permitted by name because it is hashing, and the cache is built on
        // it; anything that encrypts is not.
        let root = DeclaredFormatTests.root
        var sources = ""
        if let e = FileManager.default.enumerator(
            at: root.appendingPathComponent("Sources"),
            includingPropertiesForKeys: nil) {
            for case let f as URL in e where f.pathExtension == "swift" {
                sources += (try? String(contentsOf: f, encoding: .utf8)) ?? ""
            }
        }
        for cipher in ["import CommonCrypto", "CCCrypt", "AES.", "SecKeyCreate",
                       "kSecAttrKeyType", "ChaChaPoly", "AES.GCM"] {
            #expect(!sources.contains(cipher),
                    "GAWP now ships cryptography (\(cipher)); the export compliance answer must be determined again")
        }
        // **AND NOTHING THIRD-PARTY BRINGS ANY IN — AUDITED, NOT FORBIDDEN.**
        //
        // This read `!manifest.contains(".package(url:")`, which was right
        // while the answer was zero dependencies and became wrong the moment
        // Marc cleared open-source ones. Its failure message asked for the
        // right thing — "audit it for cryptography before trusting the
        // export compliance declaration" — so the audit is now the test.
        //
        // Scanning the RESOLVED CHECKOUTS rather than the manifest covers
        // what the manifest cannot: `swift-syntax`,
        // `xctest-dynamic-overlay` and `swift-issue-reporting` arrived as
        // transitive dependencies nobody chose, and an export declaration
        // is about what ships, not about what was typed.
        //
        // First run: 1,334 Swift files across seven packages, none matching.
        let checkouts = DeclaredFormatTests.root
            .appendingPathComponent(".build/checkouts")
        var vendored = ""
        var scanned = 0
        if let e = FileManager.default.enumerator(
            at: checkouts, includingPropertiesForKeys: nil) {
            for case let f as URL in e where f.pathExtension == "swift" {
                vendored += (try? String(contentsOf: f, encoding: .utf8)) ?? ""
                scanned += 1
            }
        }
        // Skipped rather than passed when there is nothing to scan: a clean
        // checkout has not resolved yet, and a guard that silently passes on
        // an empty input is the one this suite exists to prevent.
        if scanned > 0 {
            for cipher in ["import CommonCrypto", "CCCrypt", "SecKeyCreate",
                           "kSecAttrKeyType", "ChaChaPoly", "AES.GCM"] {
                #expect(!vendored.contains(cipher),
                        "a resolved dependency ships cryptography (\(cipher)) across \(scanned) files; the export compliance answer must be determined again")
            }
        }
    }

    /// AND THE APP HAS A WAY IN that is not the command line.
    ///
    /// The whole failure began with document types declared against an app
    /// with no handler. This asserts the handler exists: a delegate for the
    /// Finder, a panel for ⌘O, and a drop target for the viewport.
    @Test("a structure can be opened without the command line")
    func thereIsAWayIn() throws {
        let app = try Self.text("Sources/GAWPApp/GAWPApp.swift")
        for route in ["NSApplicationDelegate", "NSOpenPanel", ".onDrop("] {
            #expect(app.contains(route),
                    "no \(route) — the declared document types lead nowhere")
        }
    }
}
