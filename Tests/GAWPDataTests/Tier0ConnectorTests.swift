import Testing
import Foundation
@testable import GAWPData

/// Serves recorded files instead of the network.
///
/// `BUILD.md` R7 forbids a test from reaching the network, and 4.18's criterion
/// is that tier 0 "pass offline tests against recorded fixtures". The mapping
/// from request to file is derived FROM THE MANIFEST — connector id, endpoint
/// id, accession — rather than from a per-test table, so a manifest whose path
/// or id changed would stop resolving here instead of silently continuing to
/// pass against a stale mapping.
// `RecordedTransport` now lives in GAWPData, so the CLI's
// `--offline` and these tests use ONE transport — a fixture
// path only tests can reach is one nobody can trust.

@Suite("Tier 0 connectors · DATASOURCES.md §4 · BUILD.md 4.18")
struct Tier0ConnectorTests {

    static var recordedDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/recorded")
    }

    /// §4's v1 shipping set, verbatim: "RCSB · PDBe + SIFTS · AlphaFold DB ·
    /// CCD · EMDB · local filesystem".
    ///
    /// UniProt is deliberately ABSENT — §4 puts it in v1.1 — because the tier
    /// is the spec's shipping decision, not a list of everything implemented.
    /// A tier that quietly grew to include whatever existed would stop being a
    /// decision at all.
    @Test("tier 0 is §4's shipping set and nothing else")
    func tier0MatchesTheSpec() {
        let ids = Set(Connectors.tier0.map(\.id))
        #expect(ids.contains("rcsb"))
        #expect(ids.contains("sifts"), "PDBe + SIFTS")
        #expect(ids.contains("afdb"), "AlphaFold DB")
        #expect(ids.contains("ccd"))
        #expect(ids.contains("emdb"))
        #expect(ids.contains("local"), "local filesystem")
        #expect(!ids.contains("uniprot"),
                "UniProt is v1.1 in §4, not tier 0")
        // Every tier 0 entry is also in `all`, so the lists cannot diverge.
        for m in Connectors.tier0 {
            #expect(Connectors.named(m.id) != nil, "\(m.id) is not in `all`")
        }
    }

    /// Every manifest must be well formed, or a connector fails at the moment
    /// someone needs it rather than at build time.
    @Test("every tier 0 manifest is well formed")
    func manifestsAreWellFormed() {
        for m in Connectors.tier0 {
            #expect(!m.id.isEmpty)
            #expect(!m.name.isEmpty)
            #expect(!m.endpoints.isEmpty, "\(m.id) has no endpoints")
            #expect(!m.licence.isEmpty, "\(m.id) has no licence")
            #expect(!m.version.isEmpty, "\(m.id) has no version")
            for e in m.endpoints {
                #expect(!e.id.isEmpty, "\(m.id) has an unnamed endpoint")
                #expect(e.path.contains("{accession}") || m.id == "local",
                        "\(m.id)/\(e.id) takes no accession")
            }
        }
    }

    /// THE PRIVACY PROPERTY. Tier 0 exists to get structures on screen, and
    /// every one of its endpoints asks about a PUBLIC identifier — which
    /// reveals interest in a published entry and nothing about the user's own
    /// work. An endpoint here that sent a sequence or coordinates would make
    /// "tier 0 is safe" untrue.
    @Test("no tier 0 endpoint sends more than an accession")
    func tier0LeaksNothing() {
        for m in Connectors.tier0 {
            for e in m.endpoints {
                let why = "\(m.id)/\(e.id) is class \(e.egress.rawValue)"
                #expect(e.egress <= .accession, "\(why)")
            }
        }
        // By contrast UniProt's BLAST endpoint posts a sequence, and is
        // declared as such — which is why it is not in tier 0.
        let blast = Connectors.uniprot.endpoint("blast")
        #expect(blast?.egress == .sequence)
    }

    /// 4.18's criterion: "all pass offline tests against recorded fixtures;
    /// egress ledger populated."
    @Test("connectors resolve against recorded fixtures with the ledger populated")
    func offlineFetchPopulatesTheLedger() async throws {
        let transport = RecordedTransport(directory: Self.recordedDirectory)
        let ledger = EgressLedger()
        let policy = NetworkPolicy(
            airGapped: false, standingConsent: [.accession],
            allowedHosts: Set(Connectors.tier0.map(\.host)))
        let cache = try ContentCache(root: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("gawp-tier0-\(UUID().uuidString)"))
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: transport)

        let cases: [(ConnectorManifest, String, String)] = [
            (Connectors.rcsb, "mmcif", "1ubq"),
            (Connectors.sifts, "mappings", "2rh1"),
            (Connectors.alphafold, "prediction", "P00000"),
            (Connectors.ccd, "component", "GOL"),
            (Connectors.emdb, "header", "EMD-1234"),
        ]
        for (manifest, endpoint, accession) in cases {
            let data = try await fetcher.fetch(
                manifest, endpointID: endpoint, accession: accession,
                reason: "offline connector test")
            #expect(!data.isEmpty, "\(manifest.id) returned nothing")
        }

        // THE LEDGER IS THE POINT. §4: "Retrofitting an egress audit is far
        // harder than building it in, and it is the feature that passes a
        // pharma security review." So every fetch must appear.
        let records = ledger.all
        let counts = "\(records.count) ledger entries for "
                   + "\(cases.count) fetches"
        #expect(records.count >= cases.count, "\(counts)")
        for (manifest, _, _) in cases {
            #expect(records.contains { $0.connector == manifest.id },
                    "\(manifest.id) left no ledger entry")
        }
        // And every entry is accession-class or local — nothing leaked.
        for r in records {
            let why = "\(r.connector) recorded \(r.egressClass.rawValue)"
            #expect(r.egressClass <= .accession, "\(why)")
        }
    }

    /// A second fetch of the same thing must come from cache and be recorded as
    /// `.local` — "nothing left". That is what makes the ledger's own counts
    /// meaningful rather than an upper bound.
    @Test("a cached fetch is recorded as local, not as a second request")
    func cacheHitsAreLocal() async throws {
        let transport = RecordedTransport(directory: Self.recordedDirectory)
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false,
                                   standingConsent: [.accession],
                                   allowedHosts: [Connectors.rcsb.host])
        let cache = try ContentCache(root: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("gawp-cache-\(UUID().uuidString)"))
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: transport)

        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "1ubq", reason: "first")
        let afterFirst = transport.log.urls.count
        _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                    accession: "1ubq", reason: "second")
        #expect(transport.log.urls.count == afterFirst,
                "the second fetch went to the transport")
        #expect(ledger.all.last?.egressClass == .local,
                "a cache hit was not recorded as local")
    }

    /// The default must fail CLOSED. Forgetting to install a transport has to
    /// be an error, not a silent fallback to the network.
    @Test("with no transport installed, nothing is fetched")
    func failsClosed() async throws {
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false,
                                   standingConsent: [.accession],
                                   allowedHosts: [Connectors.rcsb.host])
        let cache = try ContentCache(root: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("gawp-closed-\(UUID().uuidString)"))
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy)
        await #expect(throws: (any Error).self) {
            _ = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                        accession: "1ubq", reason: "test")
        }
    }

    /// The local filesystem is a connector rather than a special case, so a
    /// local file goes through the same ledger and records `.local`. That is
    /// what makes the Network panel's silence TRUSTWORTHY — it is the absence
    /// of entries in a ledger that sees everything, not the absence of a code
    /// path nobody audited.
    @Test("the local filesystem is a connector with local egress")
    func localIsAConnector() throws {
        let local = Connectors.localFilesystem
        #expect(local.endpoints.count == 1)
        let file = try #require(local.endpoint("file"))
        #expect(file.egress == .local)
        #expect(local.host.isEmpty, "a local source has no host")
        #expect(local.hasLocalEquivalent)
    }

    /// CCD is tier 0 for a specific reason worth asserting: without the
    /// dictionary a three-letter code is an opaque label, and deciding whether
    /// `GOL` is a fragment or a cryoprotectant (`ANNOTATION.md` §7) needs it.
    @Test("the CCD fixture parses as a chemical component")
    func ccdFixtureParses() throws {
        let url = Self.recordedDirectory
            .appendingPathComponent("ccd.component.GOL.cif")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("_chem_comp.id"))
        #expect(text.contains("GLYCEROL"))
        // And it is the additive ANNOTATION.md §7 flags, which is the whole
        // reason the dictionary is tier 0.
        #expect(ModelHonesty.additives.contains("GOL"))
    }
}

@Suite("A local endpoint must never reach a transport")
struct LocalEgressTests {

    /// THE DECLARATION HAS TO BE HONOURED BY THE CODE.
    ///
    /// `Connectors.localFilesystem` declares `egress: .local` — "no outbound
    /// traffic at all" — and the argument for making the filesystem a
    /// connector at all was that it then shares one audited code path. But the
    /// path it shared went on to call the transport, so `fetch local
    /// /etc/hosts` opened a network connection to an empty host. A declaration
    /// the code does not honour is worse than no declaration, because the
    /// ledger and the Network panel both read from it.
    @Test("fetching a local endpoint is refused before any transport call")
    func localIsRefused() async throws {
        let transport = RecordedTransport(
            directory: Tier0ConnectorTests.recordedDirectory)
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false,
                                   standingConsent: [.accession, .local],
                                   allowedHosts: [""])
        let cache = try ContentCache(root: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("gawp-local-\(UUID().uuidString)"))
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: transport)

        await #expect(throws: FetchError.notRemote("local/file")) {
            _ = try await fetcher.fetch(Connectors.localFilesystem,
                                        endpointID: "file",
                                        accession: "/etc/hosts",
                                        reason: "test")
        }
        // The transport was never consulted — that is the whole property.
        #expect(transport.log.urls.isEmpty,
                "the transport saw \(transport.log.urls.count) request(s)")
    }

    /// Its own error case, not `.transport`, because `.transport`'s message
    /// begins "network error" — and reporting a refusal to USE the network as a
    /// network error is the kind of small dishonesty that makes a user distrust
    /// every other message the tool prints.
    @Test("the refusal does not describe itself as a network error")
    func refusalIsNotCalledANetworkError() {
        let text = "\(FetchError.notRemote("local/file"))"
        #expect(!text.lowercased().contains("network error"), "\(text)")
        #expect(text.contains("local egress"), "\(text)")
        #expect(text.contains("read the file directly"), "\(text)")
    }

    /// A remote endpoint still goes through, or the guard would have broken the
    /// thing it was protecting.
    @Test("a remote endpoint is unaffected")
    func remoteStillWorks() async throws {
        let transport = RecordedTransport(
            directory: Tier0ConnectorTests.recordedDirectory)
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false,
                                   standingConsent: [.accession],
                                   allowedHosts: [Connectors.rcsb.host])
        let cache = try ContentCache(root: FileManager.default
            .temporaryDirectory
            .appendingPathComponent("gawp-remote-\(UUID().uuidString)"))
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: transport)
        let data = try await fetcher.fetch(Connectors.rcsb, endpointID: "mmcif",
                                           accession: "1ubq", reason: "test")
        #expect(!data.isEmpty)
        #expect(transport.log.urls.count == 1)
    }
}

@Suite("What the recorded stand-ins are, and are not")
struct RecordedFixtureHonestyTests {

    static func recorded(_ name: String) throws -> Structure {
        try MMCIFReader().read(contentsOf:
            Tier0ConnectorTests.recordedDirectory
                .appendingPathComponent(name))
    }

    /// **`afdb.prediction.P00000.cif` is 1CRN — crambin, an X-ray crystal
    /// structure.** It stands in for the AlphaFold DB connector's response so
    /// 4.18's offline test can prove the connector resolves, records its
    /// egress class and parses.
    ///
    /// It is NOT a predicted model, and this test exists because I read the
    /// file's NAME and briefly took it for one. A future reader could use it
    /// to "verify" STYLE.md §5's predicted default and get a pass for the
    /// wrong reason — a file with an `exptl` block takes the measured path by
    /// definition.
    @Test("the AlphaFold stand-in is measured, not predicted")
    func alphafoldStandInIsMeasured() throws {
        let s = try Self.recorded("afdb.prediction.P00000.cif")
        // Hoisted: `#expect` takes a `Comment?`, so a `+` concatenation
        // does not compile. Interpolate once, always.
        let why = "the stand-in now looks predicted — if it was replaced with "
            + "a real prediction, say so in the README and move the "
            + "predicted-path check onto it"
        #expect(!s.method.isPredicted, "\(why)")
        #expect(s.method == .xray, "\(s.method)")
    }

    /// And the file that IS the predicted path carries no `exptl` block,
    /// which is the whole marker. Asserted here beside its opposite so the
    /// two cannot be confused by someone reading only one test.
    @Test("the synthetic predicted fixture is predicted")
    func syntheticIsPredicted() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/synthetic/synth-pred.cif"))
        #expect(s.method.isPredicted, "\(s.method)")
        // And it says what it is, in the file, where a reader will see it.
        let text = try String(contentsOf: root
            .appendingPathComponent("fixtures/synthetic/synth-pred.cif"),
            encoding: .utf8)
        #expect(text.contains("SYNTHETIC PREDICTED MODEL"),
                "the fixture no longer declares itself synthetic")
    }
}
