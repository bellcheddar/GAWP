import Testing
import Foundation
@testable import GAWPData

/// **EVERY OUTBOUND REQUEST CARRIES THE SAME GENERIC CLIENT NAME, AND
/// NOTHING ELSE.**
///
/// The privacy policy published at `mdeller.com/gawp/privacy.html` tells
/// users "GAWP sends no custom `User-Agent` identifying you" and "what is
/// sent is the identifier, not your data". Those are claims about the whole
/// request, on every path, and they were guarded on one path by one test
/// reading one header's value.
///
/// **AN EMPTY HEADER SET IS NOT THE SAME AS NO USER-AGENT.**
/// `AccessionSuggester` passed `[:]`, and URLSession then supplies its own,
/// of the form `<app>/<version> CFNetwork/<build> Darwin/<kernel>`. So the
/// one request carrying WHAT THE USER IS TYPING was the one that told the
/// host which OS build they were on — more identifying than `GAWP/1.0`, and
/// nobody decided it. Its air-gap check and its ledger entries were already
/// correct; this was the only thing it did differently from `Fetcher`.
///
/// This is a SOURCE assertion because the invariant is about call sites: a
/// behavioural test can only check the paths someone thought to exercise,
/// and the defect was a path nobody had.
@Suite("outbound requests carry nothing of the user's")
struct OutboundHeaderTests {

    static var sources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
    }

    /// Code with comment lines removed — the usual precaution, since this
    /// file's own prose quotes the defect it forbids.
    static func code(at path: String) throws -> String {
        try String(contentsOf: sources.appendingPathComponent(path),
                   encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    static let filesThatFetch = [
        "GAWPData/AccessionSuggester.swift",
        "GAWPData/Connector.swift",
    ]

    @Test("no call site sends an empty header set")
    func noEmptyHeaders() throws {
        var bare: [String] = []
        for file in Self.filesThatFetch where
            try Self.code(at: file).contains("headers: [:]") {
            bare.append(file)
        }
        #expect(bare.isEmpty,
                "these fetch with no User-Agent, so URLSession supplies one carrying the OS build: \(bare)")
    }

    @Test("every fetching call site names the shared client string")
    func everySiteUsesTheConstant() throws {
        var missing: [String] = []
        for file in Self.filesThatFetch {
            let src = try Self.code(at: file)
            guard src.contains("transport.get") else { continue }
            if !src.contains("userAgent") { missing.append(file) }
        }
        #expect(missing.isEmpty,
                "these fetch without referencing the one User-Agent constant: \(missing)")
    }

    /// The list above is only as good as its completeness, so this checks
    /// that no OTHER file has learned to fetch without being added to it.
    @Test("no file fetches outside the list this suite checks")
    func listIsComplete() throws {
        let fm = FileManager.default
        var fetchers: [String] = []
        let all = fm.enumerator(at: Self.sources, includingPropertiesForKeys: nil)
        while let item = all?.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let rel = item.path.replacingOccurrences(
                of: Self.sources.path + "/", with: "")
            // The transport itself is what performs the request; it is the
            // one file allowed to mention this without being a call site.
            if rel.hasSuffix("URLSessionTransport.swift") { continue }
            let src = try String(contentsOf: item, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            if src.contains("transport.get(") { fetchers.append(rel) }
        }
        let unknown = fetchers.filter { !Self.filesThatFetch.contains($0) }
        #expect(unknown.isEmpty,
                "these fetch and are not checked above: \(unknown)")
    }

    /// And the constant itself still carries nothing of the user's.
    @Test("the shared client string is generic")
    func constantIsGeneric() {
        let ua = Fetcher.userAgent.lowercased()
        for bad in ["@", "marc", "deller", "dellboy", "darwin", "cfnetwork",
                    "/users/", "macbook", "imac", "studio"] {
            #expect(!ua.contains(bad),
                    "the client name carries '\(bad)': \(Fetcher.userAgent)")
        }
    }
}

/// **THE PUBLISHED POLICY MUST NAME THE STRING THE CODE ACTUALLY SENDS.**
///
/// The policy is live at `mdeller.com/gawp/privacy.html` and is the most
/// consequential claim GAWP makes. It read "sends no custom `User-Agent`
/// identifying you" — true, but a reader could take it as "sends no
/// User-Agent", which is a different and weaker promise, and it was the
/// weaker reading that the completions path accidentally implemented. It now
/// names the exact string, which makes it checkable: this test fails if the
/// constant changes and the page does not.
@Suite("the privacy policy matches the code")
struct PolicyMatchesCodeTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("the policy quotes the client name the code sends")
    func policyQuotesTheConstant() throws {
        for page in ["resources/appstore/privacy-policy.md",
                     "resources/appstore/web/privacy.html"] {
            let text = try String(
                contentsOf: Self.root.appendingPathComponent(page),
                encoding: .utf8)
            #expect(text.contains(Fetcher.userAgent),
                    "\(page) does not name \(Fetcher.userAgent), which is what every request carries")
        }
    }

    /// The POST claim, which is the other half of that sentence and the one
    /// a reader is most likely to rely on.
    @Test("no product code performs a POST")
    func noPostAnywhere() throws {
        let fm = FileManager.default
        var offenders: [String] = []
        let all = fm.enumerator(at: OutboundHeaderTests.sources,
                                includingPropertiesForKeys: nil)
        while let item = all?.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let src = try String(contentsOf: item, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            if src.contains("httpMethod = \"POST\"")
                || src.contains("httpMethod=\"POST\"") {
                offenders.append(item.lastPathComponent)
            }
        }
        #expect(offenders.isEmpty,
                "the policy says GAWP makes no POST requests at all: \(offenders)")
    }
}
