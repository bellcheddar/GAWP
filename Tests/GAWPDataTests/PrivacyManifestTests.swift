import Testing
import Foundation

/// **THE PRIVACY MANIFEST SAID THE APP HAD NO NETWORK, AND IT HAS.**
///
/// `resources/PrivacyInfo.xcprivacy` carried a comment explaining its
/// declarations: "the app has no URLSession, no Fetcher and no network
/// entitlement — anything remote belongs to the CLI's audited Fetcher path".
/// All three were false. `GAWPApp` builds a `Fetcher` over
/// `URLSessionTransport` in two places and `GAWP-appstore.entitlements`
/// grants `com.apple.security.network.client`. It was presumably true when
/// written; nothing compared it against the code afterwards.
///
/// A false sentence in the one document whose entire purpose is being
/// believed is worse than no sentence. The machine-readable keys were right
/// throughout — nothing IS collected or tracked — but the reasoning offered
/// for them had rotted, and a reviewer or a careful user checking the claim
/// would have found it wrong.
///
/// **APPLE SCANS THE BINARY, NOT THE REACHABLE PATHS.** The same sweep found
/// `ProcessInfo.processInfo.systemUptime` in `InteractionTest`, which is
/// `NSPrivacyAccessedAPICategorySystemBootTime` and was undeclared. It ships
/// inside `GAWPApp` and is referenced from it; `nm` and `otool` both find it
/// in the built binary. Only `--interactiontest` runs it, and that is not
/// the test Apple applies.
@Suite("the privacy manifest matches the code")
struct PrivacyManifestTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path),
                   encoding: .utf8)
    }

    /// Source with comments stripped, so this suite's own prose — which
    /// quotes every API it forbids going undeclared — cannot satisfy it.
    static func code(_ path: String) throws -> String {
        try text(path)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// Apple's required-reason APIs, as the call that uses one and the
    /// category that must then appear in the manifest.
    static let requiredReason: [(call: String, category: String)] = [
        ("systemUptime", "NSPrivacyAccessedAPICategorySystemBootTime"),
        ("mach_absolute_time", "NSPrivacyAccessedAPICategorySystemBootTime"),
        ("UserDefaults", "NSPrivacyAccessedAPICategoryUserDefaults"),
        ("@AppStorage", "NSPrivacyAccessedAPICategoryUserDefaults"),
        ("volumeAvailableCapacity", "NSPrivacyAccessedAPICategoryDiskSpace"),
        ("systemFreeSize", "NSPrivacyAccessedAPICategoryDiskSpace"),
        ("activeInputModes", "NSPrivacyAccessedAPICategoryActiveKeyboards"),
        ("contentModificationDate", "NSPrivacyAccessedAPICategoryFileTimestamp"),
        ("creationDate", "NSPrivacyAccessedAPICategoryFileTimestamp"),
    ]

    /// Every Swift file that ships inside the app bundle.
    static func appSources() throws -> [(name: String, code: String)] {
        let dir = root.appendingPathComponent("Sources/GAWPApp")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }
            .map { (name: $0,
                    code: try code("Sources/GAWPApp/\($0)")) }
    }

    @Test("every required-reason API the app calls is declared")
    func everyAPIDeclared() throws {
        let manifest = try Self.text("resources/PrivacyInfo.xcprivacy")
        var undeclared: [String] = []
        for file in try Self.appSources() {
            for api in Self.requiredReason
            where file.code.contains(api.call)
                && !manifest.contains(api.category) {
                undeclared.append("\(file.name) calls \(api.call) → \(api.category)")
            }
        }
        #expect(undeclared.isEmpty,
                "Apple scans the binary; these are called and not declared: \(undeclared)")
    }

    /// And the other direction: a category declared for an API nothing calls
    /// is an over-declaration, which is the same rot pointing the other way.
    @Test("no category is declared for an API nothing calls")
    func noStaleDeclaration() throws {
        let manifest = try Self.text("resources/PrivacyInfo.xcprivacy")
        let sources = try Self.appSources()
        var stale: [String] = []
        for category in Set(Self.requiredReason.map(\.category))
        where manifest.contains(category) {
            let calls = Self.requiredReason.filter { $0.category == category }
            let used = calls.contains { api in
                sources.contains { $0.code.contains(api.call) }
            }
            if !used { stale.append(category) }
        }
        #expect(stale.isEmpty,
                "declared, and nothing in the app calls them: \(stale)")
    }

    /// **THE CLAIM THAT ROTTED.** The manifest must not assert the app has
    /// no network while the entitlements grant it and the code uses it.
    @Test("the manifest does not deny a network the app has")
    func noFalseNetworkClaim() throws {
        let manifest = try Self.text("resources/PrivacyInfo.xcprivacy")
        let entitlements = try Self.text(
            "resources/GAWP-appstore.entitlements")
        let hasNetwork = entitlements.contains("com.apple.security.network.client")
        let appFetches = try Self.appSources()
            .contains { $0.code.contains("URLSessionTransport") }
        if hasNetwork || appFetches {
            for denial in ["no URLSession", "no Fetcher",
                           "no network entitlement",
                           "cannot phone home"] {
                #expect(!manifest.contains(denial),
                        "the manifest claims '\(denial)' while the app has a network (entitlement: \(hasNetwork), fetches: \(appFetches))")
            }
        }
    }

    /// The two keys a reviewer reads first, which were right all along and
    /// must stay right.
    @Test("nothing is collected and nothing is tracked")
    func collectsNothing() throws {
        let m = try Self.text("resources/PrivacyInfo.xcprivacy")
        #expect(m.contains("<key>NSPrivacyTracking</key>               <false/>")
                || m.contains("<key>NSPrivacyTracking</key>")
                && m.contains("<false/>"),
                "tracking is no longer declared false")
        #expect(m.contains("<key>NSPrivacyCollectedDataTypes</key>     <array/>"),
                "a collected data type has appeared; the published policy says nothing is collected")
    }
}
