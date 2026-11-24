// AccessionSuggester.swift — completions for `load`, local first.
//
// Marc, 2026-11-22: "make it so the accession ID autocomplete so only valid
// entries can be fetched".
//
// `Accession.classify` answers whether a string is SHAPED like an accession,
// offline and instantly. This file answers which real entries a prefix
// matches, which is a different question with a different cost:
//
//   LOCAL    the bundled fixtures and everything already in the cache.
//            Instant, offline, no egress, always available.
//   REMOTE   RCSB's search API. One round trip, recorded in the egress
//            ledger, refused outright when air-gapped.
//
// DATASOURCES.md §1.1 is the rule that shapes this: "The app must open and
// work fully with the network off, degrading only to what is cached." So the
// local half is never gated on the remote half, and a user with no network
// still gets completions for everything they already have.
//
// THE REMOTE QUERY IS A PREFIX SEARCH, NOT AN EXISTENCE CHECK. Measured
// 2026-11-22 against the live service: `exact_match` on `rcsb_id` returns a
// hit for any well-formed id you give it, so it cannot tell you whether an
// entry exists. A `full_text` query for `1UB*` returns 1UB0, 1UB1, 1UB2 …,
// which are real ids, in order. Completions therefore come from a search that
// can return nothing, and "no completions" is a meaningful answer.
import Foundation

public struct AccessionSuggester: Sendable {

    public struct Suggestion: Sendable, Equatable, Hashable {
        public let accession: String
        public let source: Source
        public init(accession: String, source: Source) {
            self.accession = accession
            self.source = source
        }
    }

    /// Where a completion came from, because "this is on your disk" and "this
    /// exists somewhere on the internet" are different promises and the user
    /// is entitled to see which one they are being offered.
    public enum Source: String, Sendable, Equatable, Hashable {
        case bundled, cached, remote
    }

    /// Accessions that ship inside the app.
    public let bundled: [String]
    /// Accessions already fetched, which cost nothing to open again.
    public let cached: [String]

    public init(bundled: [String], cached: [String] = []) {
        self.bundled = bundled.map { $0.uppercased() }.sorted()
        self.cached = cached.map { $0.uppercased() }.sorted()
    }

    /// **Offline, instant, safe on every keystroke.**
    ///
    /// Cached before bundled: if a user has fetched something, that is the
    /// thing they were working on. An empty prefix offers everything local,
    /// which is what makes the field useful before anyone has typed — the
    /// twelve bundled structures are otherwise undiscoverable.
    public func local(matching prefix: String, limit: Int = 8) -> [Suggestion] {
        let p = prefix.trimmingCharacters(in: .whitespaces).uppercased()
        var seen = Set<String>()
        var out: [Suggestion] = []
        for (list, source) in [(cached, Source.cached), (bundled, .bundled)] {
            for id in list where p.isEmpty || id.hasPrefix(p) {
                guard seen.insert(id).inserted else { continue }
                out.append(Suggestion(accession: id, source: source))
                if out.count == limit { return out }
            }
        }
        return out
    }

    /// The RCSB search request for a prefix, as a URL.
    ///
    /// Built here rather than in the caller so the exact query is one thing
    /// that can be tested. A trailing `*` is what makes it a prefix search;
    /// without it the service ranks by relevance and answers `1ubq` with
    /// `6L0L` first, measured.
    /// **THE ONE PLACE THIS HOST IS WRITTEN.**
    ///
    /// It appeared twice — in the URL and again in the ledger entry — so the
    /// record of where a request went could have drifted from where it
    /// actually went, which is the one thing a ledger exists to be right
    /// about. It is also what `OutboundHeaderTests` checks the published
    /// privacy policy's host table against.
    public static let searchHost = "search.rcsb.org"

    public static func searchURL(prefix: String, limit: Int = 8) -> URL? {
        let p = prefix.trimmingCharacters(in: .whitespaces).uppercased()
        guard !p.isEmpty else { return nil }
        let json = """
        {"query":{"type":"terminal","service":"full_text",\
        "parameters":{"value":"\(p)*"}},"return_type":"entry",\
        "request_options":{"paginate":{"start":0,"rows":\(limit)}}}
        """
        var c = URLComponents(string: "https://search.rcsb.org/rcsbsearch/v2/query")
        c?.queryItems = [URLQueryItem(name: "json", value: json)]
        return c?.url
    }

    /// Identifiers out of a search response.
    ///
    /// Tolerant of a body that is not what was expected: a search that
    /// answers with an error page must produce NO completions rather than
    /// throw, because this runs while someone is typing and an exception
    /// there is an interruption they did not ask for.
    public static func identifiers(in data: Data) -> [String] {
        struct Response: Decodable {
            struct Hit: Decodable { let identifier: String }
            let result_set: [Hit]?
        }
        guard let r = try? JSONDecoder().decode(Response.self, from: data)
        else { return [] }
        return (r.result_set ?? []).map(\.identifier)
    }

    /// **Completions from RCSB, if the policy allows it.**
    ///
    /// Every call is written to the ledger, including the refusals: a request
    /// that was blocked is exactly as interesting to an auditor as one that
    /// was made, and §1.2's panel exists to show both.
    public func remote(matching prefix: String, limit: Int = 8,
                       policy: NetworkPolicy, ledger: EgressLedger,
                       transport: any Transport) async -> [Suggestion] {
        guard let url = Self.searchURL(prefix: prefix, limit: limit) else {
            return []
        }
        let host = "search.rcsb.org"
        let decision = policy.decide(egressClass: .accession, host: host,
                                     consentGiven: false)
        func log(_ d: EgressDecision, bytes: Int) {
            ledger.record(EgressRecord(
                timestamp: Date(), connector: "rcsb-search", host: host,
                path: "/rcsbsearch/v2/query", egressClass: .accession,
                decision: d,
                reason: "complete the accession '\(prefix)'",
                payloadDescription: "prefix: \(prefix)",
                payloadBytes: bytes, payloadDigest: nil))
        }
        // `didLeaveMachine` rather than a comparison: the enum has three
        // allowing cases and four refusing ones, and a check written as
        // `== .allowedByPolicy` would silently refuse a request the user
        // had explicitly consented to.
        guard decision.didLeaveMachine else {
            log(decision, bytes: 0)
            return []
        }
        // A FAILED COMPLETION IS NOT AN ERROR THE USER SHOULD SEE. They are
        // mid-word. The ledger still records that the attempt was made.
        // **THE SAME GENERIC CLIENT NAME THE FETCHER SENDS.**
        //
        // This passed `[:]`, and an empty header set does not mean no
        // User-Agent: URLSession SUPPLIES ITS OWN, of the form
        // `<app>/<version> CFNetwork/<build> Darwin/<kernel>`. So the one
        // request carrying WHAT THE USER IS TYPING was the one request that
        // told the host the OS build — more identifying than `GAWP/1.0`, by
        // omission rather than by anyone deciding it.
        //
        // The air-gap check and the ledger above were already right here;
        // this was the only thing this path did differently from `Fetcher`.
        guard let data = try? await transport.get(
            url, headers: ["User-Agent": Fetcher.userAgent]) else {
            log(decision, bytes: 0)
            return []
        }
        log(decision, bytes: data.count)
        let local = Set(local(matching: prefix, limit: 64).map(\.accession))
        return Self.identifiers(in: data)
            .filter { !local.contains($0.uppercased()) }
            .map { Suggestion(accession: $0.uppercased(), source: .remote) }
    }
}
