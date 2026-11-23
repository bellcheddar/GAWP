import Testing
import Foundation
@testable import GAWPData

/// **A PRIVACY POLICY THAT DRIFTS FROM THE CODE IS WORSE THAN A STORE
/// DESCRIPTION THAT DOES.** One oversells a feature; the other tells a
/// structural biologist their unpublished coordinates stay on their Mac when
/// they do not.
///
/// `resources/appstore/privacy-policy.md` makes specific, checkable claims:
/// which hosts GAWP can contact, that every request is a GET, that there is
/// no telemetry, that consent defaults to accessions only. Each is paired
/// below with the code that would make it false. The same shape as
/// `ListingClaimsTests`, held to a higher standard because the subject is
/// what leaves someone's machine.
@Suite("the privacy policy matches the code")
struct PrivacyPolicyTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func policy() throws -> String {
        try String(contentsOf: root.appendingPathComponent(
            "resources/appstore/privacy-policy.md"), encoding: .utf8)
    }

    static func source(_ rel: String) -> String {
        (try? String(contentsOf: root.appendingPathComponent(rel),
                     encoding: .utf8)) ?? ""
    }

    /// **Every host the connectors can reach must be named in the policy.**
    ///
    /// This is the claim most likely to rot: adding a connector is a normal
    /// day's work and updating a markdown file in `resources/` is not the
    /// first thing anyone thinks of. If a new host appears and the policy
    /// does not list it, the policy is silently wrong about where data goes.
    @Test("the policy names every host a connector can contact")
    func allHostsDeclared() throws {
        let text = try Self.policy()
        var missing: [String] = []
        for m in Connectors.all {
            // The local-filesystem connector has an EMPTY host: it reaches
            // nothing and belongs in no list of destinations. Skipping it is
            // not a loophole -- a connector that acquires a host later stops
            // being skipped and this test starts failing, which is the
            // behaviour wanted.
            guard !m.host.isEmpty else { continue }
            if !text.contains(m.host) { missing.append("\(m.id) → \(m.host)") }
        }
        #expect(missing.isEmpty,
                "these connectors can reach hosts the privacy policy does not mention: \(missing)")
    }

    /// And the reverse: a host the policy names that no connector uses is a
    /// claim about traffic that does not happen. Less harmful, still false.
    @Test("the policy does not name hosts nothing contacts")
    func noPhantomHosts() throws {
        let text = try Self.policy()
        let real = Set(Connectors.all.map(\.host))
        var phantom: [String] = []
        for host in ["files.rcsb.org", "models.rcsb.org", "search.rcsb.org",
                     "www.ebi.ac.uk", "rest.uniprot.org",
                     "alphafold.ebi.ac.uk"] where text.contains(host) {
            // search.rcsb.org is reached by AccessionSuggester rather than a
            // manifest, so it is allowed to be absent from `all`.
            if !real.contains(host), host != "search.rcsb.org" {
                phantom.append(host)
            }
        }
        #expect(phantom.isEmpty,
                "the policy names hosts no connector uses: \(phantom)")
    }

    /// **"makes no POST requests at all"** — the sentence that promises
    /// nothing is uploaded.
    @Test("the transport really only issues GET")
    func onlyGet() throws {
        let text = try Self.policy()
        guard text.contains("no `POST` requests") else { return }
        let transport = Self.source("Sources/GAWPData/URLSessionTransport.swift")
        #expect(!transport.contains("\"POST\""),
                "the policy says GAWP makes no POST requests and the transport now issues one")
        #expect(transport.contains("httpMethod = \"GET\""),
                "the transport no longer pins the method to GET")
    }

    /// **"no analytics, no crash reporting, no telemetry"** — checked by
    /// looking for the libraries that would provide them.
    @Test("no telemetry library is linked")
    func noTelemetry() throws {
        let text = try Self.policy()
        guard text.contains("no telemetry") else { return }
        let package = Self.source("Package.swift")
        for bad in ["Sentry", "Firebase", "Crashlytics", "Amplitude",
                    "Mixpanel", "GoogleAnalytics"] {
            #expect(!package.contains(bad),
                    "the policy promises no telemetry and Package.swift links \(bad)")
        }
    }

    /// **Consent defaults.** The policy says GAWP will send an accession or a
    /// search prefix without asking, and nothing more.
    @Test("standing consent really is accession-only")
    func consentDefaults() {
        let p = NetworkPolicy.default
        #expect(p.standingConsent == [.local, .accession],
                "standing consent is \(p.standingConsent), but the policy says accessions only")
        #expect(p.airGapped == false, "the standard policy is air-gapped by default")
        #expect(EgressClass.sequence.requiresExplicitConsent,
                "sequence egress no longer requires explicit consent, which the policy promises")
        #expect(EgressClass.coordinates.requiresExplicitConsent,
                "coordinate egress no longer requires explicit consent, which the policy promises")
    }

    /// **Air-Gap Mode blocks everything**, which the policy states outright.
    @Test("air-gap mode grants consent to nothing remote")
    func airGapBlocks() {
        let p = NetworkPolicy.airGap
        #expect(p.airGapped, "the air-gapped policy is not air-gapped")
        #expect(p.standingConsent == [.local],
                "air-gap still grants \(p.standingConsent)")
    }
}
