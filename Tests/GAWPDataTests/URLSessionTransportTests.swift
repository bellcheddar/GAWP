import Testing
import Foundation
@testable import GAWPData

/// `BUILD.md` R7 forbids tests from touching the network, so these exercise the
/// guards that fire BEFORE a request is made, plus the configuration. The live
/// path is demonstrated by `gawp-cli fetch` and recorded in BENCHMARKS.md
/// instead — a test that proved it would be a test that violated R7.
@Suite("The real transport · guards that fire before any request")
struct URLSessionTransportTests {

    /// A silent downgrade to http would put the accession in clear, and the
    /// whole point of classing egress is that the classification is TRUE.
    /// Refused before any connection is opened, so this needs no network.
    @Test("a non-https URL is refused without connecting")
    func httpIsRefused() async {
        let t = URLSessionTransport()
        for bad in ["http://files.rcsb.org/download/1ubq.cif",
                    "ftp://ftp.ebi.ac.uk/pub/x.map",
                    "file:///etc/passwd"] {
            let url = URL(string: bad)!
            await #expect(throws: FetchError.self) {
                _ = try await t.get(url, headers: [:])
            }
        }
    }

    /// https passes the scheme guard — asserted by the ABSENCE of that specific
    /// refusal, not by connecting. A localhost port nothing is listening on
    /// fails later, in the transport, which is the correct distinction.
    @Test("an https URL passes the scheme guard")
    func httpsPassesTheGuard() async {
        let t = URLSessionTransport(timeout: 1)
        let url = URL(string: "https://127.0.0.1:9/never")!
        do {
            _ = try await t.get(url, headers: [:])
            Issue.record("a connection to a closed port succeeded")
        } catch let e as FetchError {
            guard case .transport(let message) = e else {
                Issue.record("wrong error: \(e)"); return
            }
            #expect(!message.contains("non-https"),
                    "https was refused by the scheme guard: \(message)")
        } catch {
            Issue.record("wrong error type: \(error)")
        }
    }

    /// The error message must not carry the URL, because a URL holds an
    /// accession and an error string travels into logs and bug reports. The
    /// host is enough to act on.
    @Test("an error names the host, never the path")
    func errorsDoNotLeakThePath() async {
        let t = URLSessionTransport(timeout: 1)
        let url = URL(string: "https://127.0.0.1:9/download/SECRET123.cif")!
        do {
            _ = try await t.get(url, headers: [:])
        } catch let e as FetchError {
            let text = "\(e)"
            #expect(!text.contains("SECRET123"),
                    "the accession leaked into an error: \(text)")
            #expect(!text.contains("/download/"),
                    "the path leaked into an error: \(text)")
        } catch {
            Issue.record("wrong error type")
        }
    }

    /// Bounded by construction, so a hanging connector cannot look like a
    /// frozen application, and a huge body cannot be streamed into memory only
    /// to be refused.
    @Test("timeout and size limit are bounded and configurable")
    func boundsAreSet() {
        let d = URLSessionTransport()
        #expect(d.timeout > 0 && d.timeout <= 120, "\(d.timeout)s")
        #expect(d.maximumBytes == 64 << 20, "\(d.maximumBytes)")
        let tight = URLSessionTransport(timeout: 5, maximumBytes: 1024)
        #expect(tight.timeout == 5)
        #expect(tight.maximumBytes == 1024)
    }

    /// THE PRIVACY INVARIANT, asserted where someone adding a header will see
    /// it fail. The User-Agent is fixed and has no setter: the user's name,
    /// email, project and file names must never appear in an outbound request.
    @Test("the User-Agent is generic and carries nothing of the user's")
    func userAgentIsGeneric() {
        #expect(Fetcher.userAgent == "GAWP/1.0")
        let ua = Fetcher.userAgent.lowercased()
        for forbidden in ["@", "marc", "deller", "dellboy", "http", "/users/"] {
            #expect(!ua.contains(forbidden),
                    "the User-Agent contains \(forbidden): \(Fetcher.userAgent)")
        }
    }

    /// `NoTransport` must remain the default, so forgetting to install one
    /// fails CLOSED rather than quietly reaching the network.
    @Test("the default is still no transport")
    func defaultFailsClosed() async {
        let n = NoTransport()
        await #expect(throws: FetchError.noTransport) {
            _ = try await n.get(URL(string: "https://example.invalid/x")!,
                                headers: [:])
        }
    }
}
