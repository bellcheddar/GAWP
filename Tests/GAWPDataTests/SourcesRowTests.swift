import Testing
import Foundation
@testable import GAWPData

/// **THE SITE'S SOURCES ROW IS A LIST OF PLACES DATA GOES, AND IT WAS
/// TYPED.**
///
/// `gawp.mdeller.com` says *"Every claim carries its source"* and then shows
/// the sources. Until 2026-12-05 that row was eight hand-written `<div>`s in
/// `scripts/make-site.py` while `Connectors.all` held twelve manifests, so
/// the published page had never mentioned RCSB Model Server, PDBe validation
/// or the Chemical Component Dictionary — three of the hosts the privacy
/// policy, generated from the same manifests, does list. **Nothing could
/// have noticed: a hand-typed list cannot disagree with anything.**
///
/// The row is now generated from `connectors --json`, which is what makes
/// this suite possible rather than redundant: the generator proves the page
/// matches the manifests on the day it runs, and these tests prove the
/// PUBLISHED page does — the file a reader actually fetches, which is
/// committed and can go stale on its own.
///
/// Sibling of `PrivacyPolicyTests`, and deliberately the same shape: the
/// claim on one side, the code that would falsify it on the other.
@Suite("the site's sources row matches the connectors")
struct SourcesRowTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func page() throws -> String {
        try String(contentsOf: root.appendingPathComponent(
            "resources/site/web/index.html"), encoding: .utf8)
    }

    /// Everything that can make a request. The local-filesystem connector is
    /// declared like the rest so the egress ledger sees it, and it asks
    /// nothing of anybody — the site's row is destinations, so it is not one.
    /// Filtered on the egress class rather than on the id, because
    /// `id != "local"` is a rule about a name.
    static var destinations: [ConnectorManifest] {
        Connectors.all.filter { m in m.endpoints.contains { $0.egress != .local } }
    }

    /// **The summary is required by the compiler and could still be blank.**
    /// `summary: ""` type-checks, publishes an empty chip, and reads as a
    /// source GAWP cannot describe. This is the check the required field
    /// cannot make for itself.
    @Test("every connector describes itself in one line")
    func summariesAreUsable() {
        for m in Connectors.all {
            #expect(!m.summary.trimmingCharacters(in: .whitespaces).isEmpty,
                    "connector \(m.id) ships with no summary, so its chip on the site would be blank")
            #expect(!m.summary.hasSuffix("."),
                    "connector \(m.id)'s summary ends in a full stop: the chips are fragments, not sentences — \(m.summary)")
            #expect(m.summary.count <= 60,
                    "connector \(m.id)'s summary is \(m.summary.count) characters and the chip is one line — \(m.summary)")
            let first = m.summary.first.map(String.init) ?? ""
            #expect(first == first.lowercased(),
                    "connector \(m.id)'s summary starts upper-case; the chips read as fragments after the source's name — \(m.summary)")
        }
    }

    /// Two chips saying the same thing is a reader asking what the difference
    /// is. RCSB PDB and RCSB Model Server serve the same entries in two
    /// formats, which is exactly the pair most likely to collide.
    @Test("no two connectors claim the same line")
    func summariesAreDistinct() {
        var seen: [String: String] = [:]
        for m in Connectors.all {
            if let other = seen[m.summary] {
                #expect(Bool(false),
                        "connectors \(other) and \(m.id) both describe themselves as \"\(m.summary)\"")
            }
            seen[m.summary] = m.id
        }
    }

    /// **The published page names every destination.** This is the failure
    /// that happened: a connector shipped, the site did not mention it, and
    /// the omission was invisible for as long as the row was typed.
    @Test("the published sources row names every connector that makes requests")
    func everyDestinationIsOnThePage() throws {
        let text = try Self.page()
        var missing: [String] = []
        for m in Self.destinations where !text.contains(m.name) {
            missing.append("\(m.id) → \(m.name)")
        }
        #expect(missing.isEmpty,
                "these connectors can make requests and the published site does not name them: \(missing) — run ./scripts/make-site.py")
    }

    /// And with the line the app itself would show, not a paraphrase. A chip
    /// that names the source and describes something else is the drift this
    /// row already had.
    @Test("the published row carries each connector's own summary")
    func summariesReachThePage() throws {
        let text = try Self.page()
        var missing: [String] = []
        for m in Self.destinations where !text.contains(m.summary) {
            missing.append("\(m.id): \(m.summary)")
        }
        #expect(missing.isEmpty,
                "the site names these sources but not what the manifest says they give: \(missing) — run ./scripts/make-site.py")
    }

    /// The reverse, and the reason the count is checked rather than only the
    /// membership: a chip left behind when a connector is removed is a claim
    /// about traffic that no longer happens.
    @Test("the row holds exactly as many chips as there are destinations")
    func noPhantomChips() throws {
        let text = try Self.page()
        let chips = text.components(separatedBy: "<div class=\"src\">").count - 1
        #expect(chips == Self.destinations.count,
                "the published row has \(chips) chips and \(Self.destinations.count) connectors can make requests — run ./scripts/make-site.py")
    }

    /// **CC-BY asks to be attributed; CC0 does not.** The row carries the
    /// licence exactly when the licence is a condition, which is a rule about
    /// the licence string and not a list of source names.
    @Test("every CC-BY source is attributed where it is named")
    func ccByIsAttributed() throws {
        let text = try Self.page()
        var unattributed: [String] = []
        for m in Self.destinations where m.licence.hasPrefix("CC-BY") {
            // The chip is `<b>name</b><span>summary &middot; licence</span>`,
            // so the licence has to sit in the same chip as the summary --
            // finding "CC-BY 4.0" anywhere on the page would pass for a
            // mention in unrelated prose.
            if !text.contains("\(m.summary) &middot; \(m.licence)") {
                unattributed.append("\(m.id) (\(m.licence))")
            }
        }
        #expect(unattributed.isEmpty,
                "these sources are licensed CC-BY and the site names them without the attribution: \(unattributed)")
    }

    /// The local filesystem is not a place anything is sent, and a row of
    /// destinations that includes it tells the reader the opposite.
    @Test("a connector that contacts nothing is not listed as a destination")
    func localIsNotADestination() throws {
        let text = try Self.page()
        let local = Connectors.all.first { m in
            m.endpoints.allSatisfy { $0.egress == .local }
        }
        guard let local else { return }   // no local connector: nothing to assert
        let chip = "<div class=\"src\"><b>\(local.name)</b>"
        #expect(!text.contains(chip),
                "\(local.id) reaches nothing and the site lists it among the sources data is sent to")
    }
}
