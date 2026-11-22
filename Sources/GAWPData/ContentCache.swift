// Content-addressed cache (`DATASOURCES.md` §1.1).
//
// "The app must open and work fully with the network off." That is a storage
// requirement before it is a networking one: anything fetched is written to a
// local store keyed by accession AND source version, so a cached answer can be
// served without asking whether it is current, and a figure made from it stays
// reproducible when the source is revised.
//
// Content-addressed rather than path-addressed because the same bytes fetched
// from two routes should occupy one blob, and because the digest is what the
// egress ledger and the freeze record both cite.

import Foundation
import CryptoKit

public struct CacheKey: Sendable, Hashable, Codable {
    public let source: String       // connector id, e.g. "rcsb"
    public let accession: String    // "2RH1"
    public let kind: String         // "mmcif", "bcif", "sifts"
    /// The source's own version or release, e.g. "2026-10". Part of the key, so
    /// a new release is a new entry rather than an overwrite — `re-resolve` can
    /// then report what changed (`DATASOURCES.md` §1.3).
    public let version: String

    public init(source: String, accession: String, kind: String, version: String) {
        self.source = source
        self.accession = accession
        self.kind = kind
        self.version = version
    }

    /// Stable across runs and machines: a plain SHA-256 of the fields, not
    /// Swift's `Hashable`, which is seeded per process.
    public var digest: String {
        let s = "\(source)\u{1}\(accession)\u{1}\(kind)\u{1}\(version)"
        return SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public struct CacheEntry: Sendable, Codable, Equatable {
    public let key: CacheKey
    public let contentDigest: String
    public let byteCount: Int
    public let storedAt: Date
    /// Where it came from, for the freeze record.
    public let origin: String
}

public enum CacheError: Error, CustomStringConvertible, Equatable {
    case notCached(CacheKey)
    case corrupt(expected: String, got: String)

    public var description: String {
        switch self {
        case .notCached(let k):
            "\(k.accession) (\(k.kind)) is not cached yet from \(k.source)"
        case .corrupt(let e, let g):
            "cached blob is corrupt: expected \(e.prefix(12)), got \(g.prefix(12))"
        }
    }
}

public final class ContentCache: @unchecked Sendable {
    public let root: URL
    private let lock = NSLock()
    private var index: [String: CacheEntry] = [:]      // key.digest -> entry
    private let indexURL: URL

    public init(root: URL) throws {
        self.root = root
        self.indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL) {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            index = (try? d.decode([String: CacheEntry].self, from: data)) ?? [:]
        }
    }

    /// Blobs are sharded by the first byte of the digest, so a cache with a
    /// hundred thousand entries does not put them all in one directory.
    private func blobURL(_ contentDigest: String) -> URL {
        root.appendingPathComponent("blobs")
            .appendingPathComponent(String(contentDigest.prefix(2)))
            .appendingPathComponent(contentDigest)
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public func contains(_ key: CacheKey) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let e = index[key.digest] else { return false }
        return FileManager.default.fileExists(atPath: blobURL(e.contentDigest).path)
    }

    public func entry(_ key: CacheKey) -> CacheEntry? {
        lock.lock(); defer { lock.unlock() }
        return index[key.digest]
    }

    /// Reads a cached blob, verifying it. Verification is not paranoia: a
    /// truncated blob from an interrupted write would otherwise be parsed as a
    /// short structure, which is a silent wrong answer.
    public func read(_ key: CacheKey) throws -> Data {
        lock.lock()
        let e = index[key.digest]
        lock.unlock()
        guard let e else { throw CacheError.notCached(key) }
        let data = try Data(contentsOf: blobURL(e.contentDigest))
        let got = Self.digest(data)
        guard got == e.contentDigest else {
            throw CacheError.corrupt(expected: e.contentDigest, got: got)
        }
        return data
    }

    @discardableResult
    public func write(_ data: Data, for key: CacheKey, origin: String) throws -> CacheEntry {
        let contentDigest = Self.digest(data)
        let url = blobURL(contentDigest)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            // Write to a temporary name then move, so a crash cannot leave a
            // half-written blob that passes the existence check.
            let tmp = url.appendingPathExtension("partial-\(UUID().uuidString)")
            try data.write(to: tmp)
            try FileManager.default.moveItem(at: tmp, to: url)
        }
        let e = CacheEntry(key: key, contentDigest: contentDigest,
                           byteCount: data.count, storedAt: Date(), origin: origin)
        lock.lock()
        index[key.digest] = e
        let snapshot = index
        lock.unlock()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        if let d = try? enc.encode(snapshot) { try? d.write(to: indexURL) }
        return e
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        return index.count
    }

    /// **Every accession held, for completions.**
    ///
    /// A user who has fetched something should be offered it again offline,
    /// and §1.1's "work fully with the network off" is hollow if the app
    /// cannot say what it already has. Accessions only: the kind and the
    /// version are the cache's business, and a completion list showing
    /// `1UBQ` three times because three endpoints hold it would be worse
    /// than none.
    public var accessions: [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(Set(index.values.map(\.key.accession))).sorted()
    }

    /// Every version of an accession the cache holds, newest first. This is
    /// what `re-resolve` diffs against (`DATASOURCES.md` §1.3).
    public func versions(source: String, accession: String, kind: String) -> [CacheEntry] {
        lock.lock(); defer { lock.unlock() }
        return index.values
            .filter { $0.key.source == source && $0.key.accession == accession
                      && $0.key.kind == kind }
            .sorted { $0.storedAt > $1.storedAt }
    }
}
