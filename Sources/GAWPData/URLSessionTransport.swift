// The real transport. Until now the only one was `NoTransport`, so the audited
// fetch path had never actually fetched anything — the connectors, the policy
// and the ledger were all exercised against recorded fixtures only
// (`BUILD.md` R7 requires that of TESTS, but it left production with no
// implementation at all).
//
// Everything that makes a request auditable lives in `Fetcher`, not here:
// cache lookup, policy decision, ledger entry. This type's whole job is bytes
// over HTTP, and keeping it that small is what stops a second, unaudited path
// from growing.
//
// `GAWP/1.0` is the User-Agent, fixed in `Fetcher.userAgent` with no setter.
// That is deliberate and worth restating where someone adding a header will
// read it: the user's name, email, project and file names must NEVER appear in
// an outbound request. A service that wants a contact address gets a generic
// client name, or the user is asked first.

import Foundation

public struct URLSessionTransport: Transport {

    /// How long a single request may take.
    ///
    /// Bounded rather than left to the system default, because a connector
    /// that hangs looks to the user like the application has frozen, and the
    /// honest answer — "this source is not responding" — needs a timeout to
    /// arrive at.
    public let timeout: TimeInterval

    /// The largest response accepted.
    ///
    /// A map or a ribosome entry can be very large, and streaming a
    /// multi-gigabyte body into memory to then refuse it is worse than
    /// refusing it. Default 64 MB — generous for an mmCIF entry, far below
    /// anything that would exhaust a machine.
    public let maximumBytes: Int

    private let session: URLSession

    public init(timeout: TimeInterval = 60, maximumBytes: Int = 64 << 20) {
        self.timeout = timeout
        self.maximumBytes = maximumBytes
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        // No cookies, no credential store, no shared URL cache. The content
        // cache is `ContentAddressedCache`, which is keyed by what was asked
        // for and is visible to the user; an invisible second cache inside
        // URLSession would make the ledger's account of what was fetched
        // incomplete.
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> Data {
        // https only. A connector manifest carries its own scheme, so this is
        // a backstop rather than the policy — but a silent downgrade to http
        // would send the accession in clear, and the point of classing egress
        // at all is that the classification is true.
        guard url.scheme == "https" else {
            throw FetchError.transport("refusing a non-https request to "
                                       + (url.host ?? "an unknown host"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // The URL is deliberately NOT interpolated into the message: it
            // can carry an accession, and an error string travels into logs
            // and bug reports. The host is enough to act on.
            throw FetchError.transport("\(url.host ?? "host"): "
                                       + error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            // Its own case, so a caller can tell a 404 — which some
            // services use to mean "no record", a real finding — from a
            // failure. See `FetchError.httpStatus`.
            throw FetchError.httpStatus(http.statusCode,
                                        host: url.host ?? "host")
        }
        guard data.count <= maximumBytes else {
            throw FetchError.transport(
                "response from \(url.host ?? "host") is \(data.count) bytes, "
                + "over the \(maximumBytes)-byte limit")
        }
        guard !data.isEmpty else {
            throw FetchError.transport("empty response from "
                                       + (url.host ?? "host"))
        }
        return data
    }
}
