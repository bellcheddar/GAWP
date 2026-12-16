// The entity resolver (`DATASOURCES.md` §1.4).
//
// "Not the APIs — the identifier graph between them." Every annotation GAWP
// will ever transfer has to cross from the numbering in the paper (author) to
// the numbering the annotation uses (UniProt, GPCRdb, KLIFS) and back. SIFTS is
// the only honest bridge for the first hop, so it is the keystone, and this is
// the one place that crossing happens — never scattered across call sites.
//
// `GRAMMAR.md` §9.1 earns its keep here. Author numbering is what the user
// types; UniProt numbering is what annotations are indexed by; a residue number
// without a frame is a bug waiting to be printed in a paper.

import Foundation

/// Which numbering a residue number is expressed in. There is no default: a
/// number without a frame is meaningless, so the frame travels with it.
public enum NumberingFrame: Sendable, Hashable, Codable {
    /// What the paper says and the user types (`GRAMMAR.md` §9.1).
    case author
    /// The mmCIF dictionary's own frame; what SIFTS keys on.
    case label
    /// Sequence numbering of a specific UniProt entry.
    case uniprot(String)
    /// A family-specific scheme: GPCRdb/Ballesteros–Weinstein, KLIFS, IMGT.
    case scheme(String)

    public var describing: String {
        switch self {
        case .author: "author"
        case .label: "label"
        case .uniprot(let a): "UniProt \(a)"
        case .scheme(let s): s
        }
    }
}

/// A residue number together with the frame it is expressed in.
public struct FramedNumber: Sendable, Hashable, Codable {
    public let frame: NumberingFrame
    public let number: Int
    public let insertionCode: String?

    public init(frame: NumberingFrame, number: Int, insertionCode: String? = nil) {
        self.frame = frame; self.number = number; self.insertionCode = insertionCode
    }
    public var describing: String { "\(number)\(insertionCode ?? "") [\(frame.describing)]" }
}

/// One contiguous PDB↔UniProt correspondence.
public struct SiftsSegment: Sendable, Equatable, Codable {
    /// **WHO SAID SO, because there are two answers and they differ.**
    ///
    /// SIFTS is the wwPDB's curated mapping, fetched. `_struct_ref_seq` is
    /// the depositor's own alignment, written into the coordinate file and
    /// already on disk. They agree on nearly everything and SIFTS is the
    /// better source where both exist — it is maintained after deposition
    /// and the file is not — but a mapping that came out of the file costs
    /// no request and works with no network at all.
    ///
    /// A reader of a domain figure is entitled to know which one placed the
    /// boundary, so the segment carries it rather than the caller
    /// remembering.
    public enum Source: String, Sendable, Equatable, Codable {
        /// PDBe's `/pdbe/api/mappings/uniprot/{entry}`.
        case sifts
        /// `_struct_ref` and `_struct_ref_seq`, from the file itself.
        case structRef
    }

    public let authorChainID: String
    public let labelChainID: String
    public let entityID: Int
    public let uniprot: String
    public let uniprotName: String
    /// Author numbers can be absent when the mapped residue was never observed,
    /// which is why the label frame carries the mapping and author is derived.
    public let authorStart: Int?
    public let authorEnd: Int?
    public let labelStart: Int
    public let labelEnd: Int
    public let uniprotStart: Int
    public let uniprotEnd: Int
    /// **NIL MEANS THE SOURCE DOES NOT STATE IT, which is not zero.**
    ///
    /// SIFTS gives both. `_struct_ref_seq` gives neither: the differences
    /// between the construct and the database entry are listed separately in
    /// `_struct_ref_seq_dif`, and the fraction of the UniProt entry a
    /// segment covers cannot be known without the entry's length, which a
    /// coordinate file does not carry.
    ///
    /// These were non-optional and defaulted to 0 for a missing value, so a
    /// file-derived segment would have reported "0% identity" — a number
    /// that reads as a failed alignment rather than as silence.
    public let identity: Double?
    public let coverage: Double?
    /// Which of the two sources this came from. Defaults to `sifts` so that
    /// every existing decoder of a frozen record keeps working.
    public var source: Source = .sifts

    public var length: Int { labelEnd - labelStart + 1 }

    public init(authorChainID: String, labelChainID: String, entityID: Int,
                uniprot: String, uniprotName: String,
                authorStart: Int?, authorEnd: Int?,
                labelStart: Int, labelEnd: Int,
                uniprotStart: Int, uniprotEnd: Int,
                identity: Double?, coverage: Double?,
                source: Source = .sifts) {
        self.authorChainID = authorChainID
        self.labelChainID = labelChainID
        self.entityID = entityID
        self.uniprot = uniprot
        self.uniprotName = uniprotName
        self.authorStart = authorStart
        self.authorEnd = authorEnd
        self.labelStart = labelStart
        self.labelEnd = labelEnd
        self.uniprotStart = uniprotStart
        self.uniprotEnd = uniprotEnd
        self.identity = identity
        self.coverage = coverage
        self.source = source
    }
}

/// A whole entry's mapping, frozen at a source version.
public struct SiftsMapping: Sendable, Equatable, Codable {
    public let pdbID: String
    public let segments: [SiftsSegment]
    public let sourceVersion: String
    public let accessed: String

    /// UniProt accessions touching an author chain. More than one is normal and
    /// important: a fusion construct maps to its partner too, and a viewer that
    /// assumes one chain is one protein will annotate the tag as the target.
    public func accessions(authorChain: String) -> [String] {
        var seen: [String] = []
        for s in segments where s.authorChainID == authorChain {
            if !seen.contains(s.uniprot) { seen.append(s.uniprot) }
        }
        return seen
    }

    /// Maps a label-frame residue number to UniProt numbering.
    ///
    /// Goes through the label frame rather than author because author numbers
    /// are absent for unobserved residues in SIFTS, and because author numbers
    /// are not required to be ordered or unique across a fusion.
    public func uniprotNumber(labelSeq: Int, authorChain: String)
        -> (accession: String, number: Int)? {
        for s in segments where s.authorChainID == authorChain
            && labelSeq >= s.labelStart && labelSeq <= s.labelEnd {
            return (s.uniprot, s.uniprotStart + (labelSeq - s.labelStart))
        }
        return nil
    }

    /// The inverse: UniProt number back to the label frame.
    public func labelSeq(uniprotNumber n: Int, accession: String,
                         authorChain: String? = nil) -> Int? {
        for s in segments where s.uniprot == accession
            && n >= s.uniprotStart && n <= s.uniprotEnd
            && (authorChain == nil || s.authorChainID == authorChain!) {
            return s.labelStart + (n - s.uniprotStart)
        }
        return nil
    }

    static func parse(_ data: Data, pdbID: String, sourceVersion: String,
                      accessed: String) throws -> SiftsMapping {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw ResolverError.malformedSifts(pdbID) }
        // PDBe keys the response by lowercased entry id.
        let entry = (root[pdbID.lowercased()] ?? root[pdbID.uppercased()]
                     ?? root.values.first) as? [String: Any]
        let uniprot = entry?["UniProt"] as? [String: Any] ?? [:]

        var segments: [SiftsSegment] = []
        for (accession, value) in uniprot {
            guard let v = value as? [String: Any] else { continue }
            let name = v["identifier"] as? String ?? v["name"] as? String ?? accession
            for m in (v["mappings"] as? [[String: Any]] ?? []) {
                guard let start = m["start"] as? [String: Any],
                      let end = m["end"] as? [String: Any],
                      let labelStart = start["residue_number"] as? Int,
                      let labelEnd = end["residue_number"] as? Int,
                      let unpStart = m["unp_start"] as? Int,
                      let unpEnd = m["unp_end"] as? Int else { continue }
                segments.append(SiftsSegment(
                    authorChainID: m["chain_id"] as? String ?? "",
                    labelChainID: m["struct_asym_id"] as? String ?? "",
                    entityID: m["entity_id"] as? Int ?? 0,
                    uniprot: accession, uniprotName: name,
                    // null when the residue was never observed.
                    authorStart: start["author_residue_number"] as? Int,
                    authorEnd: end["author_residue_number"] as? Int,
                    labelStart: labelStart, labelEnd: labelEnd,
                    uniprotStart: unpStart, uniprotEnd: unpEnd,
                    identity: (m["identity"] as? NSNumber)?.doubleValue ?? 0,
                    coverage: (m["coverage"] as? NSNumber)?.doubleValue ?? 0))
            }
        }
        // Deterministic order, so a frozen record is byte-reproducible rather
        // than dependent on JSON dictionary iteration.
        segments.sort {
            ($0.authorChainID, $0.labelStart, $0.uniprot)
                < ($1.authorChainID, $1.labelStart, $1.uniprot)
        }
        guard !segments.isEmpty else { throw ResolverError.noMapping(pdbID) }
        return SiftsMapping(pdbID: pdbID, segments: segments,
                            sourceVersion: sourceVersion, accessed: accessed)
    }

    /// **THE SAME MAPPING, OUT OF THE FILE THAT IS ALREADY OPEN.**
    ///
    /// `DomainAnnotations`' own header table says Pfam *"needs the SIFTS
    /// hop"*, and it does — Pfam answers in UniProt positions and a figure
    /// is drawn in residues. What the table does not say is that the hop is
    /// usually a request for something already on disk: an mmCIF deposited
    /// with a protein chain carries `_struct_ref` (which database entry,
    /// which accession) and `_struct_ref_seq` (which residues of this chain
    /// are which positions of that entry).
    ///
    /// Measured over the 30 committed fixtures on 2026-12-15, before this
    /// existed: **26 carry UniProt segments in the file, 50 segments in
    /// all**, and **18 of the 50 have a non-zero frame offset** — 1d3z
    /// +135, 1hvr +56, 1ppn +133, 1n8z +22, 2f6j +2577, 6lu7 +3263, and
    /// 2rh1's lysozyme fusion at −1000. Those eighteen are exactly the
    /// chains where reading a UniProt position as a residue number
    /// misplaces a domain while looking perfectly reasonable, and the file
    /// has been able to prevent it all along.
    ///
    /// **WHAT THIS IS NOT.** It is not a replacement for SIFTS. SIFTS is
    /// curated and maintained after deposition, covers chains whose file
    /// says nothing, and states identity and coverage. This is the offline
    /// answer for the chains the depositor aligned, with `source` set so
    /// nothing downstream has to guess which it got.
    ///
    /// Rows the file leaves as `?` or `.` are skipped rather than guessed,
    /// and a reference to any database but UniProt is ignored: `db_name` is
    /// `PDB`, `NOR`, `GB` and others, and taking their accessions as
    /// UniProt would key an InterPro request on a PDB id.
    static func fromStructRef(refs: [(id: String, db: String?,
                                     code: String?, accession: String?,
                                     entity: String?)],
                              segs: [(refID: String?, chain: String?,
                                      labelStart: Int?, labelEnd: Int?,
                                      authorStart: Int?, authorEnd: Int?,
                                      dbStart: Int?, dbEnd: Int?)],
                              pdbID: String) -> SiftsMapping? {
        var byID: [String: (accession: String, name: String, entity: Int)] = [:]
        for r in refs {
            guard (r.db ?? "").uppercased() == "UNP",
                  let acc = r.accession, acc != "?", acc != "." else { continue }
            byID[r.id] = (acc, r.code ?? acc, Int(r.entity ?? "") ?? 0)
        }
        guard !byID.isEmpty else { return nil }

        var out: [SiftsSegment] = []
        for g in segs {
            guard let rid = g.refID, let ref = byID[rid],
                  let chain = g.chain, chain != "?", chain != ".",
                  let ls = g.labelStart, let le = g.labelEnd,
                  let us = g.dbStart, let ue = g.dbEnd else { continue }
            out.append(SiftsSegment(
                authorChainID: chain,
                // `_struct_ref_seq` names the AUTHOR chain and no other, so
                // the label chain is genuinely unknown here. Empty rather
                // than the author id: they are different frames and a
                // viewer that conflated them would be wrong on any entry
                // where they differ.
                labelChainID: "",
                entityID: ref.entity,
                uniprot: ref.accession, uniprotName: ref.name,
                authorStart: g.authorStart, authorEnd: g.authorEnd,
                labelStart: ls, labelEnd: le,
                uniprotStart: us, uniprotEnd: ue,
                identity: nil, coverage: nil, source: .structRef))
        }
        guard !out.isEmpty else { return nil }
        out.sort {
            ($0.authorChainID, $0.labelStart, $0.uniprot)
                < ($1.authorChainID, $1.labelStart, $1.uniprot)
        }
        return SiftsMapping(pdbID: pdbID, segments: out,
                            sourceVersion: "_struct_ref_seq",
                            accessed: "")
    }
}

public enum ResolverError: Error, CustomStringConvertible, Equatable {
    case malformedSifts(String)
    case noMapping(String)
    case notResolvedOffline(String)

    public var description: String {
        switch self {
        case .malformedSifts(let id): "the SIFTS response for \(id) could not be read"
        case .noMapping(let id): "\(id) has no UniProt mapping in SIFTS"
        case .notResolvedOffline(let id):
            "\(id) is not in the local cache, and GAWP is offline"
        }
    }
}

/// A frozen resolution: what was resolved, from which source release, when.
/// `DATASOURCES.md` §1.3 — the resolved answer plus the source version is what
/// makes a figure reproduce in ten years.
public struct FrozenResolution: Sendable, Equatable, Codable {
    public let subject: String
    public let mapping: SiftsMapping

    public init(subject: String, mapping: SiftsMapping) {
        self.subject = subject
        self.mapping = mapping
    }

    /// What the chain actually is, including partners the construct carries.
    public func report(authorChain: String, structure: Structure? = nil) -> String {
        var lines: [String] = []
        let segs = mapping.segments.filter { $0.authorChainID == authorChain }
        let accessions = mapping.accessions(authorChain: authorChain)
        for s in segs {
            // **"identity not stated" IS NOT "0% identity".** The file's own
            // alignment does not carry the number, and printing 0 for it
            // would describe a perfectly good mapping as a failed one.
            var line = String(
                format: "   -> chain %@ → %@ (%@) UniProt %d–%d",
                s.authorChainID, s.uniprot, s.uniprotName,
                s.uniprotStart, s.uniprotEnd)
            if let id = s.identity {
                line += String(format: ", %.0f%% identity", id * 100)
            } else {
                line += ", identity not stated (\(s.source.rawValue))"
            }
            // The second and later accessions on one chain are what a fusion
            // looks like from the outside. Saying so is the point of
            // ANNOTATION.md's model-honesty layer.
            if accessions.count > 1, s.uniprot != accessions[0] {
                line += "   [fusion partner]"
            }
            lines.append(line)
        }
        lines.append("   [frozen, SIFTS \(mapping.sourceVersion), "
                     + "accessed \(mapping.accessed)]")
        return lines.joined(separator: "\n")
    }
}

/// One internal service with a frozen cache, per `DATASOURCES.md` §1.4.
public actor EntityResolver {
    private let fetcher: Fetcher
    private var memo: [String: SiftsMapping] = [:]

    public init(fetcher: Fetcher) { self.fetcher = fetcher }

    /// SIFTS for an entry. Cache first; goes out only if the policy allows it,
    /// and says so plainly when it cannot.
    public func sifts(_ pdbID: String, reason: String? = nil) async throws -> SiftsMapping {
        let id = pdbID.lowercased()
        if let m = memo[id] { return m }

        let manifest = Connectors.sifts
        let why = reason ?? "map \(pdbID.uppercased()) chains to UniProt"
        let data: Data
        do {
            data = try await fetcher.fetch(manifest, endpointID: "mappings",
                                           accession: id, reason: why)
        } catch let e as FetchError {
            // Offline is a normal state, not an error state: say which entry is
            // missing rather than reporting a network failure.
            if case .blocked = e { throw ResolverError.notResolvedOffline(pdbID) }
            if case .noTransport = e { throw ResolverError.notResolvedOffline(pdbID) }
            throw e
        }
        let m = try SiftsMapping.parse(data, pdbID: id,
                                       sourceVersion: manifest.version,
                                       accessed: Aligner.today())
        memo[id] = m
        return m
    }

    /// Seeds the resolver from bytes already on disk. The offline path, and
    /// what tests use so they never touch the network (BUILD.md R7).
    public func seed(_ data: Data, pdbID: String, sourceVersion: String,
                     accessed: String = Aligner.today()) throws -> SiftsMapping {
        let m = try SiftsMapping.parse(data, pdbID: pdbID.lowercased(),
                                       sourceVersion: sourceVersion, accessed: accessed)
        memo[pdbID.lowercased()] = m
        return m
    }

    /// Author residue number -> UniProt number, the full hop with both frames
    /// named. This is the function every transferred annotation goes through.
    public func uniprotNumber(for structure: Structure, residueIndex: Int)
        async throws -> FramedNumber? {
        let r = structure.residues[residueIndex]
        guard let labelSeq = r.labelSeqID else { return nil }
        let chain = structure.chains[r.chainIndex].authAsymID
        let m = try await sifts(structure.id)
        guard let hit = m.uniprotNumber(labelSeq: labelSeq, authorChain: chain) else {
            return nil
        }
        return FramedNumber(frame: .uniprot(hit.accession), number: hit.number)
    }

    public func frozen(_ pdbID: String) async throws -> FrozenResolution {
        FrozenResolution(subject: pdbID.uppercased(), mapping: try await sifts(pdbID))
    }
}
