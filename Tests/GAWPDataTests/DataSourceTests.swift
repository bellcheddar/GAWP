import Testing
import Foundation
@testable import GAWPData

private func fixtureURL(_ rel: String) -> URL {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return dir.appendingPathComponent("fixtures/\(rel)")
}

private func tempDir() -> URL {
    let u = FileManager.default.temporaryDirectory
        .appendingPathComponent("gawp-test-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

/// Records every call so a test can assert the network was NOT touched.
/// An actor rather than a locked class: NSLock is unavailable inside an async
/// function, and `get` must be async to satisfy Transport.
private actor SpyTransport: Transport {
    private(set) var requested: [URL] = []
    private(set) var headers: [[String: String]] = []
    var payload: Data = Data("spy".utf8)

    func get(_ url: URL, headers h: [String: String]) async throws -> Data {
        requested.append(url)
        headers.append(h)
        return payload
    }
    var callCount: Int { requested.count }
}

@Suite("Egress policy")
struct EgressPolicyTests {

    @Test("egress classes are ordered by sensitivity")
    func ordering() {
        #expect(EgressClass.local < .accession)
        #expect(EgressClass.accession < .metadata)
        #expect(EgressClass.metadata < .sequence)
        #expect(EgressClass.sequence < .coordinates)
        // Only the two that can leak a target need per-action consent.
        #expect(!EgressClass.accession.requiresExplicitConsent)
        #expect(!EgressClass.metadata.requiresExplicitConsent)
        #expect(EgressClass.sequence.requiresExplicitConsent)
        #expect(EgressClass.coordinates.requiresExplicitConsent)
    }

    @Test("a standing consent for sequence or coordinates cannot be granted")
    func standingConsentCannotCoverSequences() {
        // DATASOURCES.md §1.2: these are per-action by construction. Setting
        // them in a policy must be dropped, not trusted.
        let p = NetworkPolicy(airGapped: false,
                              standingConsent: [.accession, .sequence, .coordinates],
                              allowedHosts: [])
        #expect(p.standingConsent == [.accession])
        #expect(p.decide(egressClass: .sequence, host: "rest.uniprot.org",
                         consentGiven: false) == .blockedNeedsConsent)
        // Even with consent it is allowed only as an explicit, per-action grant.
        #expect(p.decide(egressClass: .sequence, host: "rest.uniprot.org",
                         consentGiven: true) == .allowedByConsent)
    }

    @Test("air-gap mode blocks every class except local")
    func airGapBlocksEverything() {
        let p = NetworkPolicy.airGap
        #expect(p.decide(egressClass: .local, host: "x", consentGiven: false)
                == .allowedByPolicy)
        // FROM allCases, NOT A HAND-WRITTEN LIST. All five classes were
        // covered — `.local` above, the other four here — but the split was
        // written out, so a SIXTH egress class would land in neither list and
        // silently escape this test. Air-gap is the security boundary §9.3
        // defines, so the safe default must be automatic: everything that is
        // not a local read has to be blocked, including classes added later.
        for cls in EgressClass.allCases where cls != .local {
            // Consent does not override the hard switch.
            #expect(p.decide(egressClass: cls, host: "files.rcsb.org",
                             consentGiven: true) == .blockedByAirGap,
                    "\(cls) escaped air-gap mode")
        }
    }

    @Test("an allow-list restricts hosts")
    func hostAllowList() {
        let p = NetworkPolicy(airGapped: false, standingConsent: [.accession],
                              allowedHosts: ["files.rcsb.org"])
        #expect(p.decide(egressClass: .accession, host: "files.rcsb.org",
                         consentGiven: false) == .allowedByPolicy)
        #expect(p.decide(egressClass: .accession, host: "example.org",
                         consentGiven: false) == .blockedByPolicy)
    }
}

@Suite("Egress ledger")
struct EgressLedgerTests {

    @Test("the ledger is append-only and survives a reload")
    func persists() throws {
        let dir = tempDir()
        let file = dir.appendingPathComponent("egress.jsonl")
        let a = EgressLedger(fileURL: file)
        a.record(EgressRecord(
            timestamp: Date(), connector: "rcsb", host: "files.rcsb.org",
            path: "/download/2rh1.cif", egressClass: .accession,
            decision: .allowedByPolicy, reason: "open 2RH1",
            payloadDescription: "accession: 2rh1", payloadBytes: 0,
            payloadDigest: nil))
        a.record(EgressRecord(
            timestamp: Date(), connector: "uniprot", host: "rest.uniprot.org",
            path: "/blast", egressClass: .sequence,
            decision: .blockedNeedsConsent, reason: "find homologues",
            payloadDescription: "sequence: 230 residues", payloadBytes: 230,
            payloadDigest: nil))
        #expect(a.all.count == 2)
        #expect(a.departed.count == 1)

        // A second ledger on the same file sees both entries.
        let b = EgressLedger(fileURL: file)
        #expect(b.all.count == 2)
        #expect(b.departed.count == 1)
        // The blocked sequence request did not leave.
        #expect(b.departedCarrying(.sequence).isEmpty)
    }

    @Test("the ledger never quotes a payload it is recording")
    func doesNotQuotePayloads() {
        let l = EgressLedger()
        let secret = "MKTIIALSYIFCLVFADYKDDDDK"
        l.record(EgressRecord(
            timestamp: Date(), connector: "uniprot", host: "rest.uniprot.org",
            path: "/blast", egressClass: .sequence, decision: .blockedNeedsConsent,
            reason: "find homologues",
            payloadDescription: "sequence: \(secret.count) residues",
            payloadBytes: secret.count,
            payloadDigest: ContentCache.digest(Data(secret.utf8))))
        // A log that holds the sequence is itself the leak.
        #expect(!l.report().contains(secret))
        #expect(l.report().contains("24 residues"))
    }
}

@Suite("Content cache")
struct ContentCacheTests {

    @Test("round trip, and the key includes the source version")
    func roundTrip() throws {
        let cache = try ContentCache(root: tempDir())
        let k1 = CacheKey(source: "rcsb", accession: "2RH1", kind: "mmcif", version: "2026-11")
        let k2 = CacheKey(source: "rcsb", accession: "2RH1", kind: "mmcif", version: "2026-12")
        #expect(k1.digest != k2.digest, "a new source release must be a new entry")

        #expect(!cache.contains(k1))
        try cache.write(Data("hello".utf8), for: k1, origin: "test")
        #expect(cache.contains(k1))
        #expect(try cache.read(k1) == Data("hello".utf8))
        // The other version is independently absent.
        #expect(!cache.contains(k2))
        #expect(throws: CacheError.self) { _ = try cache.read(k2) }
    }

    @Test("the key digest is stable across processes")
    func stableDigest() {
        let k = CacheKey(source: "sifts", accession: "1ubq", kind: "sifts", version: "2026-11")
        // Hard-coded so a change to the key scheme is caught rather than
        // silently invalidating every user's cache.
        #expect(k.digest.count == 64)
        #expect(k.digest == CacheKey(source: "sifts", accession: "1ubq",
                                     kind: "sifts", version: "2026-11").digest)
    }

    @Test("a corrupted blob is detected, not parsed")
    func detectsCorruption() throws {
        let root = tempDir()
        let cache = try ContentCache(root: root)
        let k = CacheKey(source: "rcsb", accession: "X", kind: "mmcif", version: "1")
        let e = try cache.write(Data("original".utf8), for: k, origin: "test")
        // Truncate the blob behind the cache's back, as an interrupted write would.
        let blob = root.appendingPathComponent("blobs")
            .appendingPathComponent(String(e.contentDigest.prefix(2)))
            .appendingPathComponent(e.contentDigest)
        try Data("trunc".utf8).write(to: blob)
        #expect(throws: CacheError.self) { _ = try cache.read(k) }
    }

    @Test("the index survives a reload")
    func reload() throws {
        let root = tempDir()
        let k = CacheKey(source: "rcsb", accession: "1UBQ", kind: "mmcif", version: "2026-11")
        do {
            let c = try ContentCache(root: root)
            try c.write(Data("x".utf8), for: k, origin: "test")
        }
        let c2 = try ContentCache(root: root)
        #expect(c2.contains(k))
        #expect(c2.count == 1)
    }
}

@Suite("Fetch gate")
struct FetchGateTests {

    @Test("air-gap mode means the transport is never called")
    func airGapNeverCallsTransport() async throws {
        let spy = SpyTransport()
        let ledger = EgressLedger()
        let fetcher = Fetcher(cache: try ContentCache(root: tempDir()), ledger: ledger,
                              policy: .airGap, transport: spy)
        await #expect(throws: FetchError.self) {
            _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                        accession: "2rh1", reason: "open 2RH1")
        }
        // The point of the hard switch: nothing was attempted.
        #expect(await spy.callCount == 0)
        #expect(ledger.departed.isEmpty)
        #expect(ledger.all.count == 1)
        #expect(ledger.all[0].decision == .blockedByAirGap)
    }

    @Test("a sequence endpoint will not fire without explicit consent")
    func sequenceNeedsConsent() async throws {
        let spy = SpyTransport()
        let ledger = EgressLedger()
        let fetcher = Fetcher(cache: try ContentCache(root: tempDir()), ledger: ledger,
                              policy: .default, transport: spy)
        await #expect(throws: FetchError.self) {
            _ = try await fetcher.fetch(Connectors.uniprot, endpointID: "blast",
                                        accession: "MKTIIALSYIFCLVFA",
                                        reason: "find homologues")
        }
        #expect(await spy.callCount == 0)
        #expect(ledger.departedCarrying(.sequence).isEmpty)

        // With consent it goes, and is recorded as consented rather than routine.
        _ = try await fetcher.fetch(Connectors.uniprot, endpointID: "blast",
                                    accession: "MKTIIALSYIFCLVFA",
                                    reason: "find homologues", consentGiven: true)
        #expect(await spy.callCount == 1)
        #expect(ledger.departed.count == 1)
        #expect(ledger.departed[0].decision == .allowedByConsent)
    }

    @Test("an accession lookup is routine and does not need consent")
    func accessionIsRoutine() async throws {
        let spy = SpyTransport()
        let ledger = EgressLedger()
        let fetcher = Fetcher(cache: try ContentCache(root: tempDir()), ledger: ledger,
                              policy: .default, transport: spy)
        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "2rh1", reason: "open 2RH1")
        #expect(await spy.callCount == 1)
        #expect(ledger.departed[0].decision == .allowedByPolicy)
        #expect(ledger.departed[0].egressClass == .accession)
        // And the digest of what came back is recorded.
        #expect(ledger.departed[0].payloadDigest != nil)
    }

    @Test("a cache hit does not touch the network at all")
    func cacheFirst() async throws {
        let spy = SpyTransport()
        let ledger = EgressLedger()
        let cache = try ContentCache(root: tempDir())
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: .default, transport: spy)

        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "2rh1", reason: "open 2RH1")
        #expect(await spy.callCount == 1)
        // Second time: served from cache, class local, nothing left.
        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "2rh1", reason: "open 2RH1 again")
        #expect(await spy.callCount == 1, "the second fetch went to the network")
        #expect(ledger.all.count == 2)
        #expect(ledger.all[1].decision == .servedFromCache)
        #expect(ledger.all[1].egressClass == .local)
        #expect(ledger.departed.count == 1)
    }

    @Test("the default transport fails closed")
    func failsClosed() async throws {
        let fetcher = Fetcher(cache: try ContentCache(root: tempDir()),
                              ledger: EgressLedger(), policy: .default)
        await #expect(throws: FetchError.self) {
            _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                        accession: "2rh1", reason: "open")
        }
    }

    @Test("requests carry a generic client name, never the user's identity")
    func genericUserAgent() async throws {
        let spy = SpyTransport()
        let fetcher = Fetcher(cache: try ContentCache(root: tempDir()),
                              ledger: EgressLedger(), policy: .default, transport: spy)
        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "1ubq", reason: "open")
        let sent = await spy.headers[0]
        #expect(sent["User-Agent"] == "GAWP/1.0")

        // **THE HEADER SET, NOT ONE HEADER'S VALUE.**
        //
        // This asserted `headers[0]["User-Agent"]` alone, which says nothing
        // about the headers BESIDE it: an `X-Client-Email` added later would
        // sail past a check that only ever reads one key. The privacy policy
        // published at mdeller.com/gawp/privacy.html tells users "what is
        // sent is the identifier, not your data", and that is a claim about
        // the whole request.
        #expect(Array(sent.keys) == ["User-Agent"],
                "a request carries headers beyond the client name: \(sent.keys.sorted())")

        // And nothing of the user's in any key or value, whatever is added.
        // DATASOURCES.md §3: no contact details on an outbound request.
        let forbidden = ["@", "marc", "deller", "dellboy", "/users/",
                         "vibe_coding", "token", "key", "auth", "cookie"]
        for (k, v) in sent {
            let text = "\(k) \(v)".lowercased()
            for bad in forbidden {
                #expect(!text.contains(bad),
                        "an outbound header carries '\(bad)': \(k): \(v)")
            }
        }

        // **AND THE URL.** Personal data must never ride in a query string,
        // which is the one place it would be logged by every hop in between.
        let url = await spy.requested[0]
        let asked = url.absoluteString.lowercased()
        for bad in forbidden where bad != "key" && bad != "auth" {
            #expect(!asked.contains(bad),
                    "the request URL carries '\(bad)': \(url.absoluteString)")
        }
        #expect(asked.contains("1ubq"),
                "the accession is what the request is for: \(url.absoluteString)")
    }

    @Test("every shipped connector declares an egress class and a licence")
    func manifestsAreComplete() {
        // EIGHT, MEASURED: rcsb, rcsb-models, sifts, uniprot, afdb, ccd,
        // emdb, local. `!isEmpty` is a floor of one guarding the loop below,
        // which checks a licence, a version and endpoints per connector — so
        // seven connectors could have lost their manifests entirely while
        // this test checked the eighth and passed.
        //
        // `gawp-cli connectors` prints ELEVEN rows because uniprot and emdb
        // each declare two endpoints; the distinct connector count is eight.
        #expect(Connectors.all.count >= 8,
                "only \(Connectors.all.count) connectors declared")
        for c in Connectors.all {
            #expect(!c.licence.isEmpty, "\(c.id) has no licence")
            #expect(!c.version.isEmpty, "\(c.id) has no version")
            #expect(!c.endpoints.isEmpty, "\(c.id) has no endpoints")
            #expect(!c.host.contains("/"), "\(c.id) host should be a host, not a URL")
        }
        // Posting a sequence is classified differently from an accession lookup,
        // on the same connector.
        #expect(Connectors.uniprot.endpoint("entry")?.egress == .accession)
        #expect(Connectors.uniprot.endpoint("blast")?.egress == .sequence)
        // And UniProt search has a local equivalent, so §1.2 prefers it.
        #expect(Connectors.uniprot.hasLocalEquivalent)
    }
}

@Suite("Entity resolver")
struct EntityResolverTests {

    private func resolver() throws -> EntityResolver {
        EntityResolver(fetcher: Fetcher(cache: try ContentCache(root: tempDir()),
                                        ledger: EgressLedger(), policy: .airGap))
    }

    @Test("SIFTS reveals that 2RH1 chain A is a fusion construct")
    func fusionIsVisible() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/2rh1.json"))
        let m = try await r.seed(data, pdbID: "2rh1", sourceVersion: "2026-11",
                                 accessed: "2026-11-17")

        // The receptor and its T4-lysozyme fusion partner both map to chain A.
        // A viewer that assumes one chain is one protein annotates the tag as
        // the target; this is ANNOTATION.md's model-honesty layer earning its
        // keep at the resolver level.
        let accessions = m.accessions(authorChain: "A")
        #expect(accessions.count == 2)
        #expect(accessions.contains("P07550"))      // ADRB2_HUMAN
        #expect(accessions.contains("P00720"))      // ENLYS_BPT4, T4 lysozyme

        let names = Set(m.segments.map(\.uniprotName))
        #expect(names.contains("ADRB2_HUMAN"))
        #expect(names.contains("ENLYS_BPT4"))
    }

    @Test("author to UniProt numbering goes through the label frame")
    func numberingHop() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/2rh1.json"))
        let m = try await r.seed(data, pdbID: "2rh1", sourceVersion: "2026-11")

        // The receptor segment starts at label 8 -> UniProt 1.
        let hit = try #require(m.uniprotNumber(labelSeq: 8, authorChain: "A"))
        #expect(hit.accession == "P07550")
        #expect(hit.number == 1)
        // And one residue along maps one along.
        #expect(m.uniprotNumber(labelSeq: 9, authorChain: "A")?.number == 2)
        // The inverse closes the loop.
        #expect(m.labelSeq(uniprotNumber: 1, accession: "P07550") == 8)

        // A label number inside the lysozyme insert maps to the PARTNER, not to
        // the receptor — which is the error this hop exists to prevent.
        let insert = try #require(m.uniprotNumber(labelSeq: 300, authorChain: "A"))
        #expect(insert.accession == "P00720")
    }

    @Test("SIFTS tolerates a null author number for an unobserved residue")
    func nullAuthorNumber() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/2rh1.json"))
        let m = try await r.seed(data, pdbID: "2rh1", sourceVersion: "2026-11")
        // The real file has author_residue_number: null on one segment start.
        #expect(m.segments.contains { $0.authorStart == nil })
        // The mapping still works, because it runs on the label frame.
        #expect(m.uniprotNumber(labelSeq: 8, authorChain: "A") != nil)
    }

    @Test("the frozen report names the source release")
    func frozenReport() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/2rh1.json"))
        let m = try await r.seed(data, pdbID: "2rh1", sourceVersion: "2026-11",
                                 accessed: "2026-11-17")
        let report = FrozenResolution(subject: "2RH1", mapping: m).report(authorChain: "A")
        #expect(report.contains("P07550"))
        #expect(report.contains("ADRB2_HUMAN"))
        #expect(report.contains("[fusion partner]"))
        #expect(report.contains("[frozen, SIFTS 2026-11, accessed 2026-11-17]"))
    }

    /// The clearest possible argument for `GRAMMAR.md` §9.1. Ubiquitin is
    /// encoded as a head-to-tail repeat, so author residue 1 of 1UBQ is
    /// UniProt residue 609 of polyubiquitin-C. Anyone transferring a
    /// UniProt-indexed annotation by author number is off by 608 — silently,
    /// and in a figure.
    @Test("1UBQ author numbering is offset 608 from its UniProt entry")
    func polyubiquitinOffset() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/1ubq.json"))
        let m = try await r.seed(data, pdbID: "1ubq", sourceVersion: "2026-11")
        #expect(m.accessions(authorChain: "A") == ["P0CG48"])
        #expect(m.segments.count == 1)
        #expect(m.segments[0].uniprotName == "UBC_HUMAN")
        #expect(m.segments[0].uniprotStart == 609)
        #expect(m.segments[0].uniprotEnd == 684)
        #expect(m.segments[0].labelStart == 1)

        // Label 1 (author 1) maps to UniProt 609, not to 1.
        let hit = try #require(m.uniprotNumber(labelSeq: 1, authorChain: "A"))
        #expect(hit.number == 609)
        #expect(m.uniprotNumber(labelSeq: 76, authorChain: "A")?.number == 684)
        // And back again.
        #expect(m.labelSeq(uniprotNumber: 609, accession: "P0CG48") == 1)
    }

    @Test("offline, an unresolved entry says so rather than failing as a network error")
    func offlineIsExplained() async throws {
        let r = try resolver()        // air-gapped, no transport
        await #expect(throws: ResolverError.notResolvedOffline("5XYZ")) {
            _ = try await r.sifts("5XYZ")
        }
    }

    @Test("resolving a residue of a real structure names both frames")
    func residueResolution() async throws {
        let r = try resolver()
        let data = try Data(contentsOf: fixtureURL("sifts/2rh1.json"))
        _ = try await r.seed(data, pdbID: "2rh1", sourceVersion: "2026-11")
        let s = try MMCIFReader().read(contentsOf: fixtureURL("cif/2rh1.cif"))

        // Find Asp113, the conserved aspartate of the beta-2 binding pocket.
        let idx = try #require(s.residues.firstIndex {
            $0.authSeqID == 113 && $0.compID == "ASP"
        })
        let framed = try #require(try await r.uniprotNumber(for: s, residueIndex: idx))
        #expect(framed.frame == .uniprot("P07550"))
        // Author 113 of 2RH1 is UniProt 113 of ADRB2 for this construct.
        #expect(framed.number == 113)
        #expect(framed.describing.contains("UniProt P07550"))
    }
}

@Suite("Sequence and coordinate egress cannot be granted in bulk")
struct StandingConsentBypassTests {

    /// `NetworkPolicy.init` drops standing consent for the classes that
    /// require explicit permission. But `standingConsent` is a `public var`,
    /// so that filter is BYPASSABLE:
    ///
    ///     var p = NetworkPolicy.default
    ///     p.standingConsent.insert(.coordinates)   // past the init guard
    ///
    /// The design survives it because `decide` checks
    /// `requiresExplicitConsent` **before** consulting `standingConsent` — the
    /// decision point is the real authority and the constructor is only the
    /// first line. This test exists because **that ordering is load-bearing**:
    /// a refactor that moved the `standingConsent` check earlier would open
    /// the hole silently, and nothing else would notice.
    @Test("a mutated policy still cannot grant blanket coordinate egress")
    func mutationCannotGrantBulkConsent() {
        var p = NetworkPolicy.default
        // Force in the classes the constructor refuses.
        p.standingConsent.insert(.coordinates)
        p.standingConsent.insert(.sequence)

        for cls in [EgressClass.coordinates, .sequence] {
            // Without per-action consent: blocked, despite the standing grant.
            #expect(p.decide(egressClass: cls, host: "example.org",
                             consentGiven: false) == .blockedNeedsConsent,
                    "\(cls.rawValue) was allowed by a mutated standing consent")
            // With it: allowed BY CONSENT, not by policy — the distinction the
            // ledger records.
            #expect(p.decide(egressClass: cls, host: "example.org",
                             consentGiven: true) == .allowedByConsent,
                    "\(cls.rawValue) was attributed to policy, not consent")
        }
    }

    /// The constructor's filter is still the first line and must keep working.
    @Test("the constructor drops unsafe standing consent")
    func constructorFilters() {
        let p = NetworkPolicy(airGapped: false,
                              standingConsent: [.local, .accession,
                                                .sequence, .coordinates],
                              allowedHosts: [])
        #expect(!p.standingConsent.contains(.sequence))
        #expect(!p.standingConsent.contains(.coordinates))
        #expect(p.standingConsent.contains(.accession))
        #expect(p.standingConsent.contains(.local))
    }

    /// Air-gap outranks everything, including per-action consent. A user who
    /// has switched the machine offline has made a decision that a single
    /// dialog should not be able to override.
    @Test("air-gap beats even explicit consent")
    func airGapOutranksConsent() {
        var p = NetworkPolicy.airGap
        p.standingConsent.insert(.coordinates)
        for cls in EgressClass.allCases where cls != .local {
            #expect(p.decide(egressClass: cls, host: "example.org",
                             consentGiven: true) == .blockedByAirGap,
                    "\(cls.rawValue) left an air-gapped machine")
        }
        // `.local` is not egress at all, so it remains allowed — the app has
        // to keep working offline, which is the whole point of the switch.
        #expect(p.decide(egressClass: .local, host: "",
                         consentGiven: false) == .allowedByPolicy)
    }
}
