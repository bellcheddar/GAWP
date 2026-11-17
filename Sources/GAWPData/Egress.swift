// Egress classification, policy and ledger (`DATASOURCES.md` §1.2).
//
// The claim GAWP makes is "nothing about your target ever leaves this Mac, and
// here is the log that proves it." A claim like that is only worth making if it
// is enforced in one place that every request must pass through, so this file
// is that place: a request cannot reach the network without being classified
// and recorded first.
//
// The distinction that matters is between asking a public database about a
// public accession and posting a sequence to a search service. Both are
// "network", and conflating them is how an undisclosed target leaks. So egress
// class is a property of the request, declared by the connector, and the policy
// is written in terms of those classes rather than in terms of hosts.

import Foundation

/// What a request would send. Ordered by sensitivity; `>=` comparisons are used
/// by the policy, so the order is load-bearing.
public enum EgressClass: String, Sendable, Codable, CaseIterable, Comparable {
    /// No outbound traffic at all: local compute, or a cache hit.
    case local
    /// A public identifier only — "give me 2RH1". Reveals interest in a
    /// published entry, nothing about the user's own work.
    case accession
    /// Metadata derived from the user's file: chain count, resolution, title.
    case metadata
    /// A residue sequence. This is the one that leaks an undisclosed target.
    case sequence
    /// Atomic coordinates.
    case coordinates

    private var rank: Int {
        switch self {
        case .local: 0
        case .accession: 1
        case .metadata: 2
        case .sequence: 3
        case .coordinates: 4
        }
    }
    public static func < (a: EgressClass, b: EgressClass) -> Bool { a.rank < b.rank }

    /// Whether this class may ever go out without a per-action decision.
    /// Sequence and coordinates never may (`DATASOURCES.md` §1.2).
    public var requiresExplicitConsent: Bool { self >= .sequence }
}

/// Why a request was allowed or refused. Recorded so the ledger explains
/// itself to someone reading it months later, including an IT reviewer.
public enum EgressDecision: String, Sendable, Codable {
    case servedFromCache
    case allowedByPolicy
    case allowedByConsent
    case blockedByAirGap
    case blockedNeedsConsent
    case blockedByPolicy
    case failed

    public var didLeaveMachine: Bool {
        switch self {
        case .allowedByPolicy, .allowedByConsent: true
        case .servedFromCache, .blockedByAirGap, .blockedNeedsConsent,
             .blockedByPolicy, .failed: false
        }
    }
}

/// One line of the ledger. Answers `DATASOURCES.md` §1.2's four questions:
/// what was sent, where, when, why.
public struct EgressRecord: Sendable, Codable, Equatable {
    public let timestamp: Date
    public let connector: String
    /// Host only. A full URL can carry an accession, which is fine, but the
    /// host is what an auditor scans for.
    public let host: String
    public let path: String
    public let egressClass: EgressClass
    public let decision: EgressDecision
    /// Human-readable reason this request was made, e.g. "resolve 2RH1 chain A
    /// to UniProt". Required, because an unexplained outbound request is the
    /// thing the panel exists to surface.
    public let reason: String
    /// What was sent, described rather than quoted: a sequence is not copied
    /// into the log, or the log becomes the leak.
    public let payloadDescription: String
    public let payloadBytes: Int
    /// SHA-256 of the payload, so an auditor can prove what was sent without
    /// the log holding it.
    public let payloadDigest: String?

    public var line: String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        let arrow = decision.didLeaveMachine ? "→" : "⨯"
        // §1.2 asks for four things: what was sent, where, when, why. All four
        // belong on the line, or the panel answers only three of them.
        return "\(f.string(from: timestamp)) \(arrow) \(host)\(path) "
             + "[\(egressClass.rawValue)] \(decision.rawValue) — \(reason) "
             + "— sent: \(payloadDescription)"
    }
}

/// The policy a session runs under.
public struct NetworkPolicy: Sendable, Equatable {
    /// The hard switch. When true nothing reaches the network, and the app
    /// stays fully functional on cache and local compute.
    public var airGapped: Bool
    /// Classes granted standing permission. Sequence and coordinates cannot be
    /// placed here — they are per-action by construction, enforced in `allow`.
    public var standingConsent: Set<EgressClass>
    /// Hosts the user has allowed. Empty means "any host a connector names".
    public var allowedHosts: Set<String>

    public static let `default` = NetworkPolicy(
        airGapped: false,
        standingConsent: [.local, .accession],
        allowedHosts: [])

    /// Offline by default, for a cryo-EM suite or a plane.
    public static let airGap = NetworkPolicy(
        airGapped: true, standingConsent: [.local], allowedHosts: [])

    public init(airGapped: Bool, standingConsent: Set<EgressClass>,
                allowedHosts: Set<String>) {
        self.airGapped = airGapped
        // A standing consent for sequence or coordinates would defeat §1.2, so
        // it is dropped here rather than trusted not to be set.
        self.standingConsent = standingConsent.filter { !$0.requiresExplicitConsent }
        self.allowedHosts = allowedHosts
    }

    /// The decision for one request. `consentGiven` is the result of asking the
    /// user for this specific action, naming the destination.
    public func decide(egressClass: EgressClass, host: String,
                       consentGiven: Bool) -> EgressDecision {
        if egressClass == .local { return .allowedByPolicy }
        if airGapped { return .blockedByAirGap }
        if !allowedHosts.isEmpty, !allowedHosts.contains(host) { return .blockedByPolicy }
        if egressClass.requiresExplicitConsent {
            return consentGiven ? .allowedByConsent : .blockedNeedsConsent
        }
        if standingConsent.contains(egressClass) { return .allowedByPolicy }
        return consentGiven ? .allowedByConsent : .blockedNeedsConsent
    }
}

/// Append-only record of every request GAWP considered making.
///
/// Append-only matters: a ledger a session can rewrite proves nothing. Entries
/// are added and never modified or removed, and the on-disk form is JSON Lines
/// so it survives a crash mid-write with at most the last line lost.
public final class EgressLedger: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [EgressRecord] = []
    private let fileURL: URL?

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            for line in data.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
                if let r = try? decoder.decode(EgressRecord.self, from: Data(line)) {
                    entries.append(r)
                }
            }
        }
    }

    public func record(_ r: EgressRecord) {
        lock.lock(); defer { lock.unlock() }
        entries.append(r)
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard var data = try? encoder.encode(r) else { return }
        data.append(UInt8(ascii: "\n"))
        if FileManager.default.fileExists(atPath: fileURL.path),
           let h = try? FileHandle(forWritingTo: fileURL) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try? data.write(to: fileURL)
        }
    }

    public var all: [EgressRecord] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    /// Only the requests that actually left the machine. This is the number a
    /// user in an air-gapped facility wants to see, and it should be zero.
    public var departed: [EgressRecord] {
        all.filter { $0.decision.didLeaveMachine }
    }

    public func departedCarrying(_ cls: EgressClass) -> [EgressRecord] {
        departed.filter { $0.egressClass >= cls }
    }

    /// The exportable form for `DATASOURCES.md` §1.2's network panel.
    public func report() -> String {
        let rows = all.map(\.line)
        let left = departed.count
        return ([
            "GAWP egress ledger — \(all.count) request(s) considered, "
            + "\(left) left this machine",
            String(repeating: "─", count: 72),
        ] + rows).joined(separator: "\n")
    }
}
