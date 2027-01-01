import Foundation

/// **THE ANNOTATIONS A FIGURE NEEDS AND THE READER CANNOT COMPUTE.**
///
/// `MMCIFReader` assigns motifs for the families GAWP recognises from
/// sequence alone — the antibody Fv, the GPCR helices, the KRAS switches,
/// the DNA base pairs — so those draw with the network off. **A kinase is
/// different.** Its motifs are KLIFS's, and KLIFS is a web service, so
/// `colour the protein by motif` on 1ATP drew a grey cartoon in
/// `gawp-cli` while the same sentence in the app drew nineteen coloured
/// pocket motifs. Two surfaces, one sentence, different pictures.
///
/// That split only ever showed up in a store screenshot. The app's copy of
/// this lives in `GAWPApp.klifsChips`, which also builds the margin's
/// chips; this is the same two requests without the user interface, so the
/// tool and the app cannot disagree about what a motif is.
///
/// **NOTHING HERE RUNS UNLESS IT IS ASKED FOR.** `BUILD.md` R7 — *"No
/// network in tests. Fixtures are committed."* — and the gate renders
/// figures through this very path, so the caller passes an explicit flag.
/// Default-on would have put KLIFS in the middle of `ci.sh`.
public enum FamilyAnnotations {

    /// KLIFS motifs for a kinase, keyed by residue INDEX like
    /// `Structure.motifs`.
    ///
    /// Nil for a structure that is not a kinase, and nil for every
    /// failure — a block, a timeout, a parse error. **Deliberately not an
    /// error:** a figure that invented motifs because a request failed
    /// would be a wrong picture presented as evidence, and most of the PDB
    /// is not a kinase.
    /// A fetcher allowed to reach exactly the hosts named and no others.
    ///
    /// `DATASOURCES.md` §1.2 gives an accession standing consent because it
    /// carries none of the user's own data; the allow-list keeps that
    /// narrow, so a figure generator asking for motifs cannot quietly
    /// become a client of something nobody named.
    ///
    /// **THE SANDBOXED APP CANNOT WRITE `.build/`.** The tool's cache lives
    /// beside the build products; the app may write only inside its
    /// container, so creating that root fails there and this returned nil —
    /// the margin would have gone on saying `not drawn` beside a figure
    /// that WAS drawn, which is the disagreement this helper exists to end.
    public static func fetcher(
        hosts: Set<String>,
        transport: any Transport = URLSessionTransport()) -> Fetcher? {
        let policy = NetworkPolicy(airGapped: false,
                                   standingConsent: [.accession],
                                   allowedHosts: hosts)
        let roots = [URL(fileURLWithPath: ".build/gawp-cache"),
                     URL(fileURLWithPath: NSTemporaryDirectory())
                         .appendingPathComponent("gawp-cache")]
        guard let cache = roots.lazy
            .compactMap({ try? ContentCache(root: $0) }).first else {
            return nil
        }
        return Fetcher(cache: cache, ledger: EgressLedger(),
                       policy: policy, transport: transport)
    }

    /// Runs an async lookup from a tool that is not already async.
    ///
    /// A semaphore rather than making `executeScript` async: that function
    /// is the whole script executor and threading `await` through it to
    /// reach one optional lookup would be a large change to the one path
    /// the gate depends on. Safe because the tool's caller is not an actor
    /// and nothing else waits on this thread. The timeout is so a figure
    /// generator cannot hang on a service having a bad day.
    public static func sync<T>(
        timeout: TimeInterval = 45,
        _ work: @Sendable @escaping () async -> T?) -> T? {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out: T?
        Task.detached {
            out = await work()
            gate.signal()
        }
        if gate.wait(timeout: .now() + timeout) == .timedOut { return nil }
        return out
    }

    public static func klifsMotifs(
        for s: Structure, pdb: String,
        transport: any Transport = URLSessionTransport()) async -> [Int: String]? {
        guard let fetcher = fetcher(hosts: [Connectors.klifs.host],
                                    transport: transport) else { return nil }
        let code = pdb.lowercased()
        guard let list = try? await fetcher.fetch(
                Connectors.klifs, endpointID: "structures", accession: code,
                reason: "KLIFS pocket for \(code.uppercased())",
                query: ["pdb-codes": code]),
              let entry = try? Klifs.parseStructures(list).first else {
            return nil
        }
        guard let raw = try? await fetcher.fetch(
                Connectors.klifs, endpointID: "pocket",
                accession: String(entry.structureID),
                reason: "KLIFS pocket residues for \(code.uppercased())",
                query: ["structure_ID": String(entry.structureID)]),
              let pocket = try? Klifs.parsePocket(raw) else {
            return nil
        }
        let grouped = MotifGrouping.map(klifs: pocket, in: s,
                                        chain: entry.chain)
        return grouped.isEmpty ? nil : grouped
    }

    /// The same, for a command-line tool that is not already async.
    ///
    /// A semaphore rather than making `executeScript` async: that function
    /// is the whole script executor and threading `await` through it to
    /// reach one optional lookup would be a large change to the one path
    /// the gate depends on. Safe here because the tool's caller is not an
    /// actor and nothing else is waiting on this thread.
    public static func klifsMotifsSync(
        for s: Structure, pdb: String,
        transport: any Transport = URLSessionTransport()) -> [Int: String]? {
        sync { await klifsMotifs(for: s, pdb: pdb, transport: transport) }
    }
}
