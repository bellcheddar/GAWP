import Testing
import Foundation
@testable import GAWPData

/// **Completions for `load`, and the rule that they are local first.**
///
/// `DATASOURCES.md` §1.1: "The app must open and work fully with the network
/// off, degrading only to what is cached." So the local half is never gated
/// on the remote half, and these tests check that by never giving the local
/// path a transport at all.
///
/// The response body below is the real one, recorded from
/// `search.rcsb.org/rcsbsearch/v2/query` on 2026-11-22 and trimmed. R7 says
/// no network in tests and fixtures are committed; this is that fixture.
@Suite("accession completions")
struct AccessionSuggesterTests {

    static let bundled = ["1ubq", "1bna", "1crn", "1atp", "1d3z", "1ejg",
                          "1hho", "2rh1", "6vxx"]

    static let recorded = Data("""
    {"query_id":"acc22032-757f-4ccc-8580-5c2a626d6d16","result_type":"entry",
     "total_count":204,
     "result_set":[{"identifier":"1UB0","score":1.0},
                   {"identifier":"1UB1","score":0.9},
                   {"identifier":"1UBQ","score":0.8},
                   {"identifier":"1UB3","score":0.7}]}
    """.utf8)

    struct StubTransport: Transport {
        let body: Data
        var calls = Counter()
        final class Counter: @unchecked Sendable { var n = 0 }
        func get(_ url: URL, headers: [String: String]) async throws -> Data {
            calls.n += 1
            return body
        }
    }
    struct FailingTransport: Transport {
        func get(_ url: URL, headers: [String: String]) async throws -> Data {
            throw FetchError.noTransport
        }
    }

    // MARK: local

    @Test("a prefix matches the bundled structures, with no network at all")
    func localPrefix() {
        let s = AccessionSuggester(bundled: Self.bundled)
        let hits = s.local(matching: "1u")
        #expect(hits.map(\.accession) == ["1UBQ"], "1u gave \(hits)")
        #expect(hits.first?.source == .bundled, "source: \(String(describing: hits.first?.source))")
    }

    /// EMPTY PREFIX OFFERS EVERYTHING LOCAL. Without this the twelve bundled
    /// structures are undiscoverable: nobody guesses `1ejg`.
    @Test("an empty prefix offers what is already here")
    func emptyPrefixListsLocal() {
        let s = AccessionSuggester(bundled: Self.bundled)
        #expect(s.local(matching: "").count == 8, "limit not applied")
        #expect(s.local(matching: "", limit: 99).count == Self.bundled.count,
                "an empty prefix did not list every bundled structure")
    }

    /// What the user fetched is what the user is working on.
    @Test("cached entries come before bundled ones")
    func cachedFirst() {
        let s = AccessionSuggester(bundled: ["1ubq"], cached: ["1UBB"])
        let hits = s.local(matching: "1ub")
        #expect(hits.map(\.accession) == ["1UBB", "1UBQ"], "order: \(hits)")
        #expect(hits.first?.source == .cached, "the cached hit was not marked cached")
    }

    @Test("a prefix that matches nothing local returns nothing")
    func noLocalMatch() {
        let s = AccessionSuggester(bundled: Self.bundled)
        #expect(s.local(matching: "9zz").isEmpty, "9zz matched something local")
    }

    // MARK: the query

    /// THE TRAILING STAR IS WHAT MAKES IT A PREFIX SEARCH. Measured against
    /// the live service: without it, `1ubq` is answered with `6L0L` first,
    /// because full text ranks by relevance rather than by identifier.
    @Test("the search URL asks for a prefix")
    func searchURLIsAPrefixQuery() throws {
        let url = try #require(AccessionSuggester.searchURL(prefix: "1ub"))
        let q = try #require(url.query?.removingPercentEncoding)
        #expect(q.contains("\"1UB*\""), "no prefix wildcard in: \(q)")
        #expect(q.contains("full_text"), "not a full-text query: \(q)")
        #expect(url.host == "search.rcsb.org", "host: \(String(describing: url.host))")
        #expect(AccessionSuggester.searchURL(prefix: "  ") == nil,
                "an empty prefix produced a request")
    }

    @Test("identifiers come out of the recorded response")
    func parsesRecordedResponse() {
        let ids = AccessionSuggester.identifiers(in: Self.recorded)
        #expect(ids == ["1UB0", "1UB1", "1UBQ", "1UB3"], "parsed: \(ids)")
    }

    /// A SEARCH THAT ANSWERS WITH AN ERROR PAGE MUST PRODUCE NO COMPLETIONS
    /// rather than throw: this runs while someone is typing.
    @Test("a body that is not a search response yields nothing")
    func tolerantOfRubbish() {
        #expect(AccessionSuggester.identifiers(in: Data("<html>503</html>".utf8)).isEmpty,
                "an error page produced completions")
        #expect(AccessionSuggester.identifiers(in: Data()).isEmpty,
                "an empty body produced completions")
    }

    // MARK: remote, and the ledger

    @Test("remote completions are marked remote and exclude what is local")
    func remoteCompletions() async {
        let s = AccessionSuggester(bundled: ["1ubq"])
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false, standingConsent: [.accession],
                                   allowedHosts: ["search.rcsb.org"])
        let hits = await s.remote(matching: "1ub", policy: policy, ledger: ledger,
                                  transport: StubTransport(body: Self.recorded))
        #expect(hits.map(\.accession) == ["1UB0", "1UB1", "1UB3"],
                "1UBQ is bundled and should not be offered twice: \(hits)")
        #expect(hits.allSatisfy { $0.source == .remote }, "sources: \(hits)")
        #expect(ledger.all.count == 1, "the request was not recorded")
        #expect(ledger.all.first?.decision.didLeaveMachine == true,
                "a request that was made was logged as blocked")
    }

    /// AIR-GAP BLOCKS IT, AND THE REFUSAL IS STILL RECORDED. §1.2's panel
    /// exists to show both: a blocked request is exactly as interesting to an
    /// auditor as one that was made.
    @Test("air-gap mode makes no request and says so in the ledger")
    func airGapBlocks() async {
        let s = AccessionSuggester(bundled: ["1ubq"])
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: true, standingConsent: [.accession],
                                   allowedHosts: ["search.rcsb.org"])
        let transport = StubTransport(body: Self.recorded)
        let hits = await s.remote(matching: "1ub", policy: policy, ledger: ledger,
                                  transport: transport)
        #expect(hits.isEmpty, "air-gapped and still produced completions: \(hits)")
        #expect(transport.calls.n == 0, "air-gapped and still called the transport")
        #expect(ledger.all.first?.decision == .blockedByAirGap,
                "decision: \(String(describing: ledger.all.first?.decision))")
    }

    /// POSITIVE CONTROL for the test above: the same suggester, the same
    /// stub, policy the only difference. Without this, "no completions" could
    /// mean the suggester never works.
    @Test("the only difference between those two cases is the policy")
    func controlForAirGap() async {
        let s = AccessionSuggester(bundled: ["1ubq"])
        let open = NetworkPolicy(airGapped: false, standingConsent: [.accession],
                                 allowedHosts: ["search.rcsb.org"])
        let hits = await s.remote(matching: "1ub", policy: open,
                                  ledger: EgressLedger(),
                                  transport: StubTransport(body: Self.recorded))
        #expect(!hits.isEmpty, "the open-policy control produced nothing either")
    }

    @Test("a transport that fails produces no completions and no crash")
    func transportFailure() async {
        let s = AccessionSuggester(bundled: ["1ubq"])
        let ledger = EgressLedger()
        let policy = NetworkPolicy(airGapped: false, standingConsent: [.accession],
                                   allowedHosts: ["search.rcsb.org"])
        let hits = await s.remote(matching: "1ub", policy: policy, ledger: ledger,
                                  transport: FailingTransport())
        #expect(hits.isEmpty, "a failing transport produced completions")
        #expect(ledger.all.count == 1, "the attempt was not recorded")
    }
}

/// The cache has to be able to say what it holds, or §1.1's "work fully with
/// the network off" is a promise the completion list cannot keep.
@Suite("the cache lists its accessions")
struct CacheListingTests {
    @Test("accessions are unique and sorted, whatever the endpoint")
    func listsAccessions() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("gawp-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = try ContentCache(root: dir)
        #expect(cache.accessions.isEmpty, "a new cache claimed to hold things")

        // The same accession from two endpoints must appear once.
        for (source, kind) in [("rcsb", "mmcif"), ("rcsb-models", "bcif")] {
            _ = try cache.write(Data("x".utf8),
                                for: CacheKey(source: source, accession: "1UBQ",
                                              kind: kind, version: "1"),
                                origin: "test")
        }
        _ = try cache.write(Data("y".utf8),
                            for: CacheKey(source: "afdb", accession: "P69905",
                                          kind: "mmcif", version: "v6"),
                            origin: "test")
        #expect(cache.accessions == ["1UBQ", "P69905"],
                "listed: \(cache.accessions)")
    }
}

/// **Which utterances get a completion list, and which are left alone.**
///
/// The rule lives in the app because it is about the command bar, but the
/// behaviour is worth stating: completions appear for `load` and for nothing
/// else. A list under the cursor while someone types `colour the protein by
/// B-factor` is the "helpful" autocomplete everyone turns off.
///
/// This suite documents the cases the app's `loadPrefix` has to get right;
/// the app's own copy is asserted by source in `AppSurfaceTests`, since
/// `GAWPApp` is an executable target no test bundle can import.
@Suite("what gets completed")
struct LoadPrefixRules {
    /// Mirrors `GAWPApp.loadPrefix`. Kept here so the rule has a home a test
    /// can reach; if the two drift, the source assertion in AppSurfaceTests
    /// is what notices.
    static func loadPrefix(_ utterance: String) -> String? {
        let t = utterance.trimmingCharacters(in: .whitespaces)
        guard t.lowercased().hasPrefix("load") else { return nil }
        let rest = t.dropFirst(4).trimmingCharacters(in: .whitespaces)
        guard !rest.contains("/"), !rest.contains("\"") else { return nil }
        return rest
    }

    @Test("load offers completions, other verbs do not")
    func onlyLoad() {
        #expect(Self.loadPrefix("load 1ub") == "1ub",
                "load 1ub gave \(String(describing: Self.loadPrefix("load 1ub")))")
        #expect(Self.loadPrefix("  LOAD  1ub  ") == "1ub",
                "case and padding were not handled")
        #expect(Self.loadPrefix("load") == "", "bare load should offer everything local")
        #expect(Self.loadPrefix("colour the protein by B-factor") == nil,
                "a colour statement was offered accession completions")
        #expect(Self.loadPrefix("show the protein as cartoon") == nil,
                "a show statement was offered accession completions")
    }

    /// A PATH IS NOT AN ACCESSION. `load "/Users/…/x.cif"` is a legal and
    /// common statement, and completing it against RCSB would be nonsense.
    @Test("a path is not completed")
    func pathsAreLeftAlone() {
        #expect(Self.loadPrefix("load /Users/someone/x.cif") == nil, "a path was completed")
        #expect(Self.loadPrefix("load \"1ubq.cif\"") == nil, "a quoted name was completed")
    }
}
