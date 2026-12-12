// Declarative connectors and the one gate every fetch passes through
// (`DATASOURCES.md` §1.5, §1.2).
//
// 60+ sources exist and more arrive yearly, so a connector is data — base URL,
// rate limit, licence, egress classification — not bespoke Swift. Two things
// fall out of that: a user can add an internal source without a release, and
// the egress ledger gets its classification for free rather than from a comment
// someone forgot to update.
//
// `Fetcher` is the gate. Nothing in GAWP calls a Transport directly, so there
// is exactly one place where "did this leave the machine" is decided, logged
// and cached.

import Foundation

/// A declared endpoint on a source.
public struct Endpoint: Sendable, Codable, Equatable {
    public let id: String
    /// Path template, `{accession}` substituted. Kept as a template so the
    /// ledger can log the path without the connector building URLs by hand.
    public let path: String
    public let kind: String
    /// What this endpoint sends. Declared, not inferred.
    public let egress: EgressClass
    /// **WHETHER THIS HOST WANTS THE ACCESSION IN LOWER CASE.**
    ///
    /// GAWP normalises a PDB accession to upper case, because that is how
    /// everyone writes one and how RCSB serves it. PDBe's `entry-files`
    /// path does not: `1atp_validation.xml` is the file and
    /// `1ATP_validation.xml` is a 404. Declared here so the knowledge
    /// lives with the endpoint rather than at whichever call site found
    /// out the hard way.
    public let lowercaseAccession: Bool

    public init(id: String, path: String, kind: String,
                egress: EgressClass, lowercaseAccession: Bool = false) {
        self.id = id; self.path = path; self.kind = kind
        self.egress = egress
        self.lowercaseAccession = lowercaseAccession
    }
}

public struct ConnectorManifest: Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let host: String
    public let scheme: String
    public let endpoints: [Endpoint]
    /// Minimum seconds between requests, per the source's published policy.
    public let minRequestInterval: Double
    public let licence: String
    /// The source's current release, which becomes part of every cache key.
    public let version: String
    /// **WHAT THIS SOURCE GIVES GAWP, IN ONE LINE, FOR THE READER WHO IS
    /// NOT A STRUCTURAL BIOLOGIST.**
    ///
    /// It lives here because the marketing site's "Every claim carries its
    /// source" row is BUILT from `Connectors.all` rather than typed. Before
    /// 2026-12-05 that row was eight hand-written `<div>`s in
    /// `scripts/make-site.py` while GAWP shipped twelve connectors, so the
    /// site had been silently wrong about RCSB Model Server, PDBe
    /// validation, the Chemical Component Dictionary and the local
    /// filesystem for as long as they had existed. Nothing could have
    /// noticed: a hand-typed list cannot disagree with anything.
    ///
    /// **REQUIRED, with no default.** A connector that ships without its
    /// one line is a connector missing from the site, and the point of
    /// putting it here is that the compiler asks for it rather than a test
    /// discovering it later.
    public let summary: String
    /// True when a local tool can answer the same question. §1.2 says prefer
    /// local compute, so the resolver can refuse to go out when this is set.
    public let hasLocalEquivalent: Bool

    public init(id: String, name: String, host: String, scheme: String = "https",
                endpoints: [Endpoint], minRequestInterval: Double = 0.2,
                licence: String, version: String, summary: String,
                hasLocalEquivalent: Bool = false) {
        self.id = id; self.name = name; self.host = host; self.scheme = scheme
        self.endpoints = endpoints; self.minRequestInterval = minRequestInterval
        self.licence = licence; self.version = version; self.summary = summary
        self.hasLocalEquivalent = hasLocalEquivalent
    }

    public func endpoint(_ id: String) -> Endpoint? { endpoints.first { $0.id == id } }

    /// **A QUERY IS PART OF THE REQUEST AND PART OF THE RECORD.**
    ///
    /// KLIFS keys on a query string rather than a path segment —
    /// `?pdb-codes=1atp` — and before 2026-11-29 this builder could only
    /// substitute into a path. Added as a named parameter rather than by
    /// letting callers paste one into `path`, so the egress ledger still
    /// sees a structured request and `URLComponents` does the escaping.
    ///
    /// Sorted by name, so the URL for a given request is the same every
    /// time: the cache is keyed by accession, but a URL that varied between
    /// runs would make the ledger's record of what was sent unreproducible.
    public func url(_ endpoint: Endpoint, accession: String,
                    query: [String: String] = [:]) -> URL? {
        // The endpoint says whether its host wants lower case; see
        // `Endpoint.lowercaseAccession`, which exists because PDBe's
        // entry-files path 404s on the upper-case name GAWP normalises to.
        let asked = endpoint.lowercaseAccession
            ? accession.lowercased() : accession
        let path = endpoint.path.replacingOccurrences(
            of: "{accession}",
            with: asked.addingPercentEncoding(
                withAllowedCharacters: .urlPathAllowed) ?? asked)
        guard var parts = URLComponents(
            string: "\(scheme)://\(host)\(path)") else { return nil }
        if !query.isEmpty {
            parts.queryItems = query.keys.sorted().map {
                URLQueryItem(name: $0, value: query[$0])
            }
        }
        return parts.url
    }
}

/// How bytes are actually fetched. A protocol so that tests never touch the
/// network (BUILD.md R7) and so an air-gapped build can be shipped with no
/// transport at all.
public protocol Transport: Sendable {
    func get(_ url: URL, headers: [String: String]) async throws -> Data
}

/// Refuses everything. The default, so that forgetting to install a transport
/// fails closed rather than open.
public struct NoTransport: Transport {
    public init() {}
    public func get(_ url: URL, headers: [String: String]) async throws -> Data {
        throw FetchError.noTransport
    }
}

public enum FetchError: Error, CustomStringConvertible, Equatable {
    case noTransport
    case blocked(EgressDecision, host: String)
    case unknownEndpoint(String)
    /// The endpoint declares `.local` egress, so there is nothing to fetch.
    ///
    /// Its own case rather than `.transport`, because `.transport`'s message
    /// begins "network error" — and reporting a REFUSAL TO USE THE NETWORK as
    /// a network error is the kind of small dishonesty that makes a user
    /// distrust every other message the tool prints.
    case notRemote(String)
    case badURL
    /// **AN HTTP STATUS IS A FACT, not a sentence.**
    ///
    /// It was folded into `.transport("HTTP 404 from …")`, so a caller that
    /// wanted to tell "this service has never heard of this protein" from
    /// "the network is down" had to parse English. GPCRdb answers 404 for a
    /// protein that is not a GPCR, which is a real finding; every other
    /// failure is not, and a panel that reported them alike would print
    /// "not a GPCR" under a receptor.
    ///
    /// The description is unchanged, so nothing a user reads moves.
    case httpStatus(Int, host: String)
    case transport(String)

    public var description: String {
        switch self {
        case .noTransport:
            "no network transport is installed; GAWP is running on cache and local compute only"
        case .httpStatus(let code, let host):
            "HTTP \(code) from \(host)"
        case .blocked(let d, let host):
            switch d {
            case .blockedByAirGap:
                "air-gap mode is on: nothing was sent to \(host)"
            case .blockedNeedsConsent:
                "this request would send data to \(host) and needs your explicit permission"
            case .blockedByPolicy:
                "\(host) is not in this session's allowed hosts"
            default: "request to \(host) was refused (\(d.rawValue))"
            }
        case .unknownEndpoint(let e): "no endpoint '\(e)' on this connector"
        case .notRemote(let what):
            "\(what) is declared local egress and has no remote source; "
            + "read the file directly instead"
        case .badURL: "the connector produced an unusable URL"
        case .transport(let m): "network error: \(m)"
        }
    }
}

/// The single gate. Cache first, then policy, then transport — and a ledger
/// entry either way.
public actor Fetcher {
    private let cache: ContentCache
    private let ledger: EgressLedger
    private var policy: NetworkPolicy
    private let transport: Transport
    private var lastRequest: [String: Date] = [:]

    /// A generic client name. `DATASOURCES.md` §3 is explicit that the user's
    /// identity must never ride along on a request, so there is no way to set
    /// this to an email address from outside.
    public static let userAgent = "GAWP/1.0"

    public init(cache: ContentCache, ledger: EgressLedger,
                policy: NetworkPolicy = .default, transport: Transport = NoTransport()) {
        self.cache = cache
        self.ledger = ledger
        self.policy = policy
        self.transport = transport
    }

    public func setPolicy(_ p: NetworkPolicy) { policy = p }
    public func currentPolicy() -> NetworkPolicy { policy }

    /// Fetches, preferring the cache. `consentGiven` must be the result of
    /// actually asking the user about this action, naming the destination.
    public func fetch(_ manifest: ConnectorManifest, endpointID: String,
                      accession: String, reason: String,
                      query: [String: String] = [:],
                      consentGiven: Bool = false) async throws -> Data {
        guard let endpoint = manifest.endpoint(endpointID) else {
            throw FetchError.unknownEndpoint(endpointID)
        }
        let key = CacheKey(source: manifest.id, accession: accession,
                           kind: endpoint.kind, version: manifest.version)

        // Cache first, always. A cached answer is class `.local`: nothing left.
        if cache.contains(key) {
            let data = try cache.read(key)
            ledger.record(EgressRecord(
                timestamp: Date(), connector: manifest.id, host: manifest.host,
                path: endpoint.path, egressClass: .local,
                decision: .servedFromCache, reason: reason,
                payloadDescription: "cache hit for \(accession)",
                payloadBytes: 0, payloadDigest: nil))
            return data
        }

        guard let url = manifest.url(endpoint, accession: accession,
                                     query: query) else {
            throw FetchError.badURL
        }

        let decision = policy.decide(egressClass: endpoint.egress,
                                     host: manifest.host,
                                     consentGiven: consentGiven)
        // What would be sent, described rather than quoted.
        let payload = "\(endpoint.egress.rawValue): \(accession)"
        func log(_ d: EgressDecision, bytes: Int = 0, digest: String? = nil) {
            ledger.record(EgressRecord(
                timestamp: Date(), connector: manifest.id, host: manifest.host,
                path: url.path, egressClass: endpoint.egress, decision: d,
                reason: reason, payloadDescription: payload,
                payloadBytes: bytes, payloadDigest: digest))
        }

        guard decision.didLeaveMachine else {
            log(decision)
            throw FetchError.blocked(decision, host: manifest.host)
        }

        // A `.local` endpoint must never reach a transport.
        //
        // `Connectors.localFilesystem` declares `egress: .local` — "no
        // outbound traffic at all" — and the whole argument for making the
        // filesystem a connector was that it then shares one audited code
        // path. But the path it shared went on to call the transport, so
        // `fetch local /etc/hosts` opened a network connection to an empty
        // host. The declaration said local and the code did not honour it,
        // which is worse than not having the declaration.
        //
        // Refused rather than quietly read from disk: this entry point is for
        // remote sources, and a local file belongs to the structure reader.
        // Making `fetch` silently do two different things would reintroduce
        // the ambiguity the egress class exists to remove.
        guard endpoint.egress != .local else {
            log(.blockedByPolicy)
            throw FetchError.notRemote("\(manifest.id)/\(endpoint.id)")
        }

        // Rate limit per the manifest's declared policy, not a global guess.
        if let last = lastRequest[manifest.id] {
            let wait = manifest.minRequestInterval - Date().timeIntervalSince(last)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
        }
        lastRequest[manifest.id] = Date()

        do {
            let data = try await transport.get(url, headers: ["User-Agent": Self.userAgent])
            log(decision, bytes: data.count, digest: ContentCache.digest(data))
            try cache.write(data, for: key, origin: url.absoluteString)
            return data
        } catch let e as FetchError {
            // Already a FetchError, so rewrapping it doubled the prefix:
            // "network error: network error: HTTP 404 from files.rcsb.org".
            log(.failed)
            throw e
        } catch {
            log(.failed)
            throw FetchError.transport(String(describing: error))
        }
    }

    /// Cache-only read, for the offline path. Never consults the policy because
    /// it cannot reach the network by construction.
    public func cached(_ manifest: ConnectorManifest, endpointID: String,
                       accession: String) throws -> Data {
        guard let endpoint = manifest.endpoint(endpointID) else {
            throw FetchError.unknownEndpoint(endpointID)
        }
        return try cache.read(CacheKey(source: manifest.id, accession: accession,
                                       kind: endpoint.kind, version: manifest.version))
    }
}

// MARK: - the connectors Phase 1 ships

public enum Connectors {

    /// Structures. Accession-only: asking for a public entry reveals interest
    /// in a published structure and nothing else.
    public static let rcsb = ConnectorManifest(
        id: "rcsb", name: "RCSB PDB", host: "files.rcsb.org",
        endpoints: [
            Endpoint(id: "mmcif", path: "/download/{accession}.cif",
                     kind: "mmcif", egress: .accession),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "coordinates and entry records")

    public static let rcsbModels = ConnectorManifest(
        id: "rcsb-models", name: "RCSB Model Server", host: "models.rcsb.org",
        endpoints: [
            Endpoint(id: "bcif", path: "/{accession}.bcif",
                     kind: "bcif", egress: .accession),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "binary mmCIF, for the large entries")

    /// SIFTS — the keystone of the resolver (`DATASOURCES.md` §1.4).
    /// **PDBe's VALIDATION REPORT**, for the experimental half of Marc's
    /// matrix tab: real-space R-factor Z-score per residue, which is the
    /// wwPDB's own per-residue fit-to-density measure.
    ///
    /// Same host as SIFTS and Pfam, which GAWP already uses, and the same
    /// accession egress class: a four-character entry id carries none of
    /// the user's data.
    public static let pdbeValidation = ConnectorManifest(
        id: "pdbe-validation", name: "PDBe validation", host: "www.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "residue",
                     path: "/pdbe/api/validation/residuewise_outlier_summary/entry/{accession}",
                     kind: "json", egress: .accession),
            Endpoint(id: "summary",
                     path: "/pdbe/api/validation/summary_quality_scores/entry/{accession}",
                     kind: "json", egress: .accession),
            // **THE VALUES, NOT ONLY THE FLAGS.** The API above says WHICH
            // residues are RSRZ outliers and not what their RSRZ is, so a
            // plot built from it is a sparse set of ticks rather than the
            // curve Marc asked for. The wwPDB validation report carries
            // the number on every modelled residue.
            // **LOWERCASE, AND THE HOST MEANS IT.**
            //
            // `/pdbe/entry-files/download/1atp_validation.xml` is 162 kB
            // and `/…/1ATP_validation.xml` is a 404 — and GAWP normalises
            // a PDB accession to UPPERCASE everywhere else, so the first
            // version of the matrix tab asked for the uppercase name and
            // showed "no matrix: HTTP 404" for an entry whose report
            // exists. A 404 reads as "this entry has no validation
            // report", which is R2's plausible wrong answer: the reader
            // concludes something about the structure when the only fact
            // is that the question was spelled wrong.
            //
            // `lowercaseAccession` is declared on the endpoint rather
            // than applied at the one call site, so the next caller does
            // not rediscover this.
            Endpoint(id: "report",
                     path: "/pdbe/entry-files/download/{accession}_validation.xml",
                     kind: "xml", egress: .accession,
                     lowercaseAccession: true),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "per-residue fit to the density")

    /// **PDBe's PRECOMPUTED CRYSTALLOGRAPHIC MAPS**, which is what makes
    /// `show the electron density` a sentence that draws something.
    ///
    /// Marc, 2026-12-12: *"Maps will be pulled from common sources such as
    /// RCSB if available or calculated for older structures using
    /// gemmi/ctxb tools we already have installed."*
    ///
    /// **CALCULATING THEM IS BLOCKED, BOTH WAYS, so fetching is the route.**
    /// `StructureFactors` transforms reflections by DIRECT SUMMATION and
    /// says so in its own header — *"a real dataset needs an FFT; this
    /// path is for small maps and tests"* — and refuses past a size limit
    /// rather than taking hours. gemmi exists here only as a Python module
    /// under `/opt/anaconda3`, and GAWP ships sandboxed, so it cannot
    /// spawn it. An FFT and the `-sf.cif` structure factors are the
    /// fallback for entries PDBe has no map for; that is separate work.
    ///
    /// **NO NEW HOST AND NO NEW LICENCE.** `www.ebi.ac.uk` already serves
    /// SIFTS, Pfam and the validation report, at this same `.accession`
    /// egress class — a four-character entry id, carrying nothing of the
    /// user's. And the format is CCP4, which `MapReader` already reads for
    /// EMDB, so the map arrives in a path that is already exercised.
    ///
    /// Verified 2026-12-12: both files are 200 at 1.66 MB for 1ATP.
    /// Lowercase, like the validation report on the same host and for the
    /// same reason — `/pdbe/entry-files/1ATP.ccp4` is a 404, and a 404
    /// reads as "this entry has no map" when the only fact is that the
    /// question was spelled wrong.
    public static let pdbeMaps = ConnectorManifest(
        id: "pdbe-maps", name: "PDBe maps", host: "www.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "2fofc",
                     path: "/pdbe/entry-files/{accession}.ccp4",
                     kind: "ccp4", egress: .accession,
                     lowercaseAccession: true),
            // **`ccp4-diff`, NOT `ccp4`, AND THE DIFFERENCE IS THE CACHE.**
            //
            // `CacheKey` is (source, accession, kind, version). With both
            // endpoints spelled `ccp4` the two maps of an entry shared one
            // cache entry, so whichever was asked for second was served
            // the first one's bytes — under the caption of the map that
            // had been ASKED for. 1ATP showed "mFo-DFc map for 1ATP from
            // PDBe · σ 0.249" over 2mFo-DFc data; the difference map's own
            // σ is 0.102, and that number is the only thing on screen that
            // disagreed. A wrong map under a confident label is the worst
            // answer this fetch could give.
            Endpoint(id: "difference",
                     path: "/pdbe/entry-files/{accession}_diff.ccp4",
                     kind: "ccp4-diff", egress: .accession,
                     lowercaseAccession: true),
        ],
        licence: "CC0 1.0", version: "2026-12",
        summary: "2mFo-DFc and mFo-DFc maps, precomputed")

    public static let sifts = ConnectorManifest(
        id: "sifts", name: "PDBe SIFTS", host: "www.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "mappings", path: "/pdbe/api/mappings/uniprot/{accession}",
                     kind: "sifts", egress: .accession),
        ],
        licence: "CC-BY 4.0", version: "2026-11",
        summary: "residue numbering between frames")

    /// **PFAM, through InterPro.** Keyed by the UniProt accession SIFTS
    /// already gives, so nothing of the user's leaves: `{accession}` is the
    /// whole request. EMBL-EBI serves InterPro under CC0.
    public static let pfam = ConnectorManifest(
        id: "pfam", name: "Pfam (InterPro)", host: "www.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "entries",
                     path: "/interpro/api/entry/pfam/protein/uniprot/{accession}/",
                     kind: "pfam", egress: .accession),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "domain ranges")

    /// **KLIFS — the kinase pocket, keyed by PDB ID and answering in AUTHOR
    /// numbering.**
    ///
    /// Two endpoints because it takes two requests: the entry gives a
    /// `structure_ID` and the 85-position pocket mapping is keyed by that.
    /// Declared as two so the egress ledger records both, rather than one
    /// call pretending to be atomic.
    ///
    /// **It needs no SIFTS hop**, which is the opposite of every other
    /// source here: `Xray_position` is the number on the ruler already.
    /// Applying the hop to it would be a second translation of an
    /// already-translated number.
    ///
    /// KLIFS is CC-BY 4.0 (Kooistra et al., *Nucleic Acids Res.* 2016).
    public static let klifs = ConnectorManifest(
        id: "klifs", name: "KLIFS", host: "klifs.net",
        endpoints: [
            Endpoint(id: "structures", path: "/api/structures_pdb_list",
                     kind: "klifs", egress: .accession),
            Endpoint(id: "pocket", path: "/api/interactions_match_residues",
                     kind: "klifs", egress: .accession),
        ],
        licence: "CC-BY 4.0", version: "2026-11",
        summary: "the 85-position kinase pocket")

    /// **GPCRdb — generic (Ballesteros–Weinstein) numbering and the
    /// transmembrane segments.**
    ///
    /// Keyed by GPCRdb's own protein name, which is the UniProt ENTRY NAME
    /// lowercased — `ADRB2_HUMAN` becomes `adrb2_human` — and not the
    /// accession. Its `sequence_number` is a UniProt position, so this one
    /// does take the SIFTS hop.
    ///
    /// GPCRdb is CC-BY 4.0 (Kooistra et al., *Nucleic Acids Res.* 2021).
    public static let gpcrdb = ConnectorManifest(
        id: "gpcrdb", name: "GPCRdb", host: "gpcrdb.org",
        endpoints: [
            Endpoint(id: "residues", path: "/services/residues/{accession}/",
                     kind: "gpcrdb", egress: .accession),
        ],
        licence: "CC-BY 4.0", version: "2026-11",
        summary: "receptor segments and generic numbering")

    public static let uniprot = ConnectorManifest(
        id: "uniprot", name: "UniProt", host: "rest.uniprot.org",
        endpoints: [
            Endpoint(id: "entry", path: "/uniprotkb/{accession}.json",
                     kind: "uniprot", egress: .accession),
            // Posting a sequence to a search service is a different egress
            // class from asking about an accession, and is declared as such.
            Endpoint(id: "blast", path: "/blast", kind: "blast", egress: .sequence),
        ],
        licence: "CC-BY 4.0", version: "2026_05",
        summary: "sequence features and function",
        hasLocalEquivalent: true)      // bundle MMseqs2 instead

    /// **MEASURED 2026-11-22: AlphaFold DB serves `model_v6`.**
    ///
    /// This said `v4`, which is what the database served when the manifest
    /// was written. Checked against the live host while wiring fetch into the
    /// app: `AF-P69905-F1-model_v1` through `v5` all return 404 and `v6`
    /// returns 137,559 bytes. P69905 is human haemoglobin alpha and is
    /// certainly in the database, so this was not a missing entry — the path
    /// was stale, and AlphaFold fetching would have failed for EVERY
    /// accession the first time anyone used it.
    ///
    /// It will go stale again. The failure is therefore made explicit at the
    /// call site rather than reported as "not found", because "AlphaFold has
    /// no model for P69905" and "we are asking for a file version that no
    /// longer exists" are different problems and only one of them is the
    /// user's.
    public static let alphafold = ConnectorManifest(
        id: "afdb", name: "AlphaFold DB", host: "alphafold.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "prediction", path: "/files/AF-{accession}-F1-model_v6.cif",
                     kind: "mmcif", egress: .accession),
            // **THE PAE MATRIX, which the coordinate file does not carry.**
            //
            // `ColourScheme.MissingInput` has refused `colour by PAE` since
            // Phase 2 with "needs the pairwise PAE matrix, which AlphaFold
            // ships beside the model … v1 cannot read it yet". It ships it
            // here, under the same accession and the same egress class as
            // the model itself, so reading it closes that refusal as well
            // as drawing Marc's matrix tab.
            Endpoint(id: "pae",
                     path: "/files/AF-{accession}-F1-predicted_aligned_error_v6.json",
                     kind: "json", egress: .accession),
        ],
        licence: "CC-BY 4.0", version: "v6",
        summary: "predicted models and their PAE")

    /// The Chemical Component Dictionary — what a three-letter code means.
    ///
    /// Tier 0 because without it a ligand code is an opaque label: deciding
    /// whether `GOL` is a fragment or a cryoprotectant (`ANNOTATION.md` §7)
    /// needs the dictionary, and so does drawing a ligand with correct bond
    /// orders.
    public static let ccd = ConnectorManifest(
        id: "ccd", name: "Chemical Component Dictionary", host: "files.rcsb.org",
        endpoints: [
            Endpoint(id: "component", path: "/ligands/view/{accession}.cif",
                     kind: "ccd", egress: .accession),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "what a three-letter ligand code means")

    /// EMDB — cryo-EM maps.
    public static let emdb = ConnectorManifest(
        id: "emdb", name: "EMDB", host: "ftp.ebi.ac.uk",
        endpoints: [
            Endpoint(id: "map",
                     path: "/pub/databases/emdb/structures/{accession}/map/{accession}.map.gz",
                     kind: "ccp4", egress: .accession),
            Endpoint(id: "header",
                     path: "/pub/databases/emdb/structures/{accession}/header/{accession}.xml",
                     kind: "emdb-header", egress: .accession),
        ],
        licence: "CC0 1.0", version: "2026-11",
        summary: "cryo-EM density maps")

    /// The local filesystem, declared as a connector rather than special-cased.
    ///
    /// `DATASOURCES.md` §4 lists it in tier 0 beside the remote sources, and
    /// treating it as one keeps a single code path: a local file goes through
    /// the same egress ledger as a fetch, where it records `.none`. That is
    /// what makes the Network panel's silence TRUSTWORTHY — it is the absence
    /// of entries in a ledger that sees everything, not the absence of a code
    /// path that was never audited.
    public static let localFilesystem = ConnectorManifest(
        id: "local", name: "Local filesystem", host: "",
        endpoints: [
            // `.local` — the class Egress.swift already defines as "no
            // outbound traffic at all: local compute, or a cache hit".
            Endpoint(id: "file", path: "{accession}", kind: "any",
                     egress: .local),
        ],
        licence: "n/a", version: "1",
        summary: "your own files, with no request at all",
        hasLocalEquivalent: true)

    public static let all: [ConnectorManifest] =
        [rcsb, rcsbModels, sifts, pdbeValidation, pdbeMaps, uniprot, pfam,
         klifs, gpcrdb, alphafold, ccd, emdb,
         localFilesystem]

    /// `DATASOURCES.md` §4's v1 shipping set: "RCSB · PDBe + SIFTS ·
    /// AlphaFold DB · CCD · EMDB · local filesystem".
    ///
    /// UniProt is deliberately ABSENT — §4 places it in v1.1, and the list is
    /// the spec's rather than everything that happens to be implemented. A
    /// tier that quietly grew to include whatever existed would stop being a
    /// shipping decision.
    public static let tier0: [ConnectorManifest] =
        [rcsb, rcsbModels, sifts, alphafold, ccd, emdb, localFilesystem]

    public static func named(_ id: String) -> ConnectorManifest? {
        all.first { $0.id == id }
    }
}
