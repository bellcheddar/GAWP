// RecordedTransport.swift — the network, as recorded.
//
// BUILD.md 4.18's acceptance is that every tier 0 connector "pass offline
// tests against recorded fixtures", and it did — but the transport that makes
// that possible lived in the TEST file. So the offline path the criterion
// rests on was not shippable: `gawp-cli fetch --offline` accepted the flag,
// ignored it, and went to the network.
//
// `--offline` is in the known-flag list, so it did not even error as unknown.
// A flag that promises no egress and permits it is worse than no flag: a user
// who typed it believed something about what their machine just did.
//
// Moved here, public, so the CLI and the tests use ONE transport. A fixture
// path that only tests can reach is a fixture path nobody can trust.

import Foundation

public struct RecordedTransport: Transport {
    public let directory: URL

    /// Every URL this transport was asked for, so a caller can assert what
    /// would have gone out.
    public final class Log: @unchecked Sendable {
        public var urls: [URL] = []
        public init() {}
    }
    public let log: Log

    public init(directory: URL, log: Log = Log()) {
        self.directory = directory
        self.log = log
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> Data {
        log.urls.append(url)
        // Find a recorded file whose name matches the last path component.
        let name = url.lastPathComponent
        let candidates = (try? FileManager.default
            .contentsOfDirectory(atPath: directory.path)) ?? []
        for file in candidates where file.hasSuffix(name) {
            return try Data(contentsOf: directory.appendingPathComponent(file))
        }
        // **A REQUEST KEYED BY ITS QUERY, which is how KLIFS is asked.**
        // `klifs.net/api/structures_pdb_list?pdb-codes=1atp` has nothing
        // of `klifs.structures.1atp.json` in its last path component, so
        // the two rules around this one could not find a recording that
        // had been committed since the connector was written — and a
        // kinase's motifs, the one annotation the app fetches on every
        // load, could not be replayed by anything but a test that read
        // the file by name. The recording is the connector's (the host's
        // first label) and ends with a value the query carries.
        let service = (url.host ?? "").split(separator: ".").first
            .map(String.init) ?? ""
        let asked = Set((URLComponents(url: url,
                                       resolvingAgainstBaseURL: false)?
            .queryItems ?? []).compactMap(\.value).filter { !$0.isEmpty })
        if !service.isEmpty, !asked.isEmpty {
            for file in candidates.sorted()
            where file.hasPrefix(service + ".") {
                let key = URL(fileURLWithPath: file)
                    .deletingPathExtension().pathExtension
                if asked.contains(key) {
                    return try Data(
                        contentsOf: directory.appendingPathComponent(file))
                }
            }
        }
        // Accession-keyed fallback: the recorded name ends with the accession
        // and extension, which is how EMDB's nested paths resolve.
        for file in candidates
        where name.contains(URL(fileURLWithPath: file)
            .deletingPathExtension().pathExtension) {
            return try Data(contentsOf: directory.appendingPathComponent(file))
        }
        // NAMES WHAT WAS MISSING AND WHAT IS THERE. A bare "not found" leaves
        // a user guessing at a filename convention they have never seen.
        let have = candidates.filter { !$0.hasPrefix(".") }
            .sorted().joined(separator: ", ")
        throw FetchError.transport(
            "no recorded fixture for \(name) in \(directory.lastPathComponent)"
            + " — recorded: \(have.isEmpty ? "nothing" : have)")
    }
}
