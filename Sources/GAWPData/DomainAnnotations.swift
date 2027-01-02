import Foundation

/// **THE THREE REMAINING DATABASE SOURCES: Pfam, KLIFS and GPCRdb.**
///
/// Marc, 2026-11-29, naming the annotations panel's sources. Each is keyed by
/// an ACCESSION and never by uploading a sequence or coordinates, and each
/// answers in a different numbering frame — which is the whole difficulty and
/// the reason they are in one file rather than three.
///
/// | source | keyed by | answers in | needs the SIFTS hop |
/// |---|---|---|---|
/// | Pfam (InterPro) | UniProt accession | UniProt positions | **yes** |
/// | KLIFS | PDB id | **author numbering** | **no** |
/// | GPCRdb | UniProt entry name, lowercased | UniProt positions | **yes** |
///
/// Getting that table wrong in either direction puts a chip on the wrong
/// residues while looking perfectly reasonable: translating KLIFS would be a
/// second translation of an already-translated number, and NOT translating
/// Pfam would read a UniProt position as a residue number.
///
/// **"NEEDS THE SIFTS HOP" IS NOT "NEEDS A SIFTS REQUEST" — 2026-12-15.**
/// The hop is real and unavoidable: Pfam answers in UniProt positions and a
/// figure is drawn in residues, so something has to translate. What the
/// table said for a fortnight, by implication, was that the translation
/// costs a round trip to PDBe. It usually does not. An mmCIF deposited with
/// a protein chain carries `_struct_ref` and `_struct_ref_seq` — which
/// entry, and which of this chain's residues are which of its positions —
/// and `MMCIFReader` now reads them into `Structure.fileMapping`.
///
/// Measured over the committed fixtures: **26 of 30 carry it, 50 segments,
/// 18 of them with a frame offset.** SIFTS is still preferred where it
/// answers, because it is curated and maintained after deposition; the
/// file's copy is what keeps the Domains button working when it does not.
/// See `SiftsMapping.fromStructRef` and `FileMappingTests`.
public enum DomainAnnotations {}

// MARK: - Pfam

/// One Pfam domain on one protein.
public struct PfamDomain: Sendable, Equatable, Identifiable {
    public var id: String { accession }
    /// `PF00001`.
    public let accession: String
    /// `7 transmembrane receptor (rhodopsin family)`.
    public let name: String
    /// `domain`, `family`, `repeat`.
    public let type: String
    /// The InterPro entry it is integrated into, when it is.
    public let integrated: String?
    /// **THE RANGES, IN UNIPROT NUMBERING, and there can be several.**
    ///
    /// A discontinuous domain is ONE entry with several `fragments`, each
    /// with its own start and end. Reading `fragments[0]` alone would
    /// silently shorten every split domain, which is the kind of wrong that
    /// never looks wrong.
    public let fragments: [ClosedRange<Int>]

    public init(accession: String, name: String, type: String,
                integrated: String?, fragments: [ClosedRange<Int>]) {
        self.accession = accession
        self.name = name
        self.type = type
        self.integrated = integrated
        self.fragments = fragments
    }

    /// What the chip says: the family name, which is what a reader knows the
    /// domain by. The accession is in the tooltip.
    public var label: String { name }
}

public enum Pfam {
    /// Parses an InterPro `entry/pfam/protein/uniprot/{accession}` reply.
    ///
    /// Field names read off a real response recorded 2026-11-29, not written
    /// from memory — `fixtures/recorded/README.md` says why that distinction
    /// was worth a request.
    public static func parse(_ data: Data) throws -> [PfamDomain] {
        guard let root = try JSONSerialization.jsonObject(with: data)
                as? [String: Any] else { throw DomainError.malformed("Pfam") }
        var out: [PfamDomain] = []
        for result in root["results"] as? [[String: Any]] ?? [] {
            guard let meta = result["metadata"] as? [String: Any],
                  let accession = meta["accession"] as? String else { continue }
            var ranges: [ClosedRange<Int>] = []
            for protein in result["proteins"] as? [[String: Any]] ?? [] {
                for location in protein["entry_protein_locations"]
                        as? [[String: Any]] ?? [] {
                    for fragment in location["fragments"]
                            as? [[String: Any]] ?? [] {
                        guard let lo = fragment["start"] as? Int,
                              let hi = fragment["end"] as? Int,
                              lo <= hi else { continue }
                        ranges.append(lo...hi)
                    }
                }
            }
            guard !ranges.isEmpty else { continue }
            out.append(PfamDomain(
                accession: accession,
                name: meta["name"] as? String ?? accession,
                type: meta["type"] as? String ?? "domain",
                integrated: meta["integrated"] as? String,
                fragments: ranges))
        }
        return out
    }
}

// MARK: - KLIFS

/// What KLIFS says about one kinase structure.
public struct KlifsStructure: Sendable, Equatable {
    public let structureID: Int
    /// `PKACa`.
    public let kinase: String
    /// The chain KLIFS read, which need not be the first chain of the file.
    public let chain: String
    /// `in` or `out` — the two labels a kinase person looks for first.
    public let dfg: String?
    public let alphaCHelix: String?
    public let ligand: String?

    public init(structureID: Int, kinase: String, chain: String,
                dfg: String?, alphaCHelix: String?, ligand: String?) {
        self.structureID = structureID
        self.kinase = kinase
        self.chain = chain
        self.dfg = dfg
        self.alphaCHelix = alphaCHelix
        self.ligand = ligand
    }

    /// `PKACa · DFG-in · αC-in`, which is the sentence a reader wants before
    /// any residue list.
    public var summary: String {
        var parts = [kinase]
        if let dfg { parts.append("DFG-\(dfg)") }
        if let alphaCHelix { parts.append("αC-\(alphaCHelix)") }
        return parts.joined(separator: " · ")
    }
}

/// One of the 85 KLIFS pocket positions.
public struct KlifsPosition: Sendable, Equatable {
    /// `I.1`, `g.l.4`, `αC.11`, `DFG.81`.
    public let label: String
    /// **AUTHOR NUMBERING ALREADY.** See the table at the top of this file.
    /// Nil where KLIFS records the position as absent from the model.
    public let residue: Int?

    public init(label: String, residue: Int?) {
        self.label = label
        self.residue = residue
    }

    /// The subpocket this position belongs to: everything before the last
    /// dot. `g.l.4` is the glycine-rich loop, `I.1` is β-strand I.
    public var region: String {
        let parts = label.split(separator: ".")
        guard parts.count > 1 else { return label }
        return parts.dropLast().joined(separator: ".")
    }
}

public enum Klifs {
    /// Parses `structures_pdb_list`. Several entries come back when an entry
    /// has more than one kinase chain; the caller picks.
    public static func parseStructures(_ data: Data) throws -> [KlifsStructure] {
        guard let rows = try JSONSerialization.jsonObject(with: data)
                as? [[String: Any]] else { throw DomainError.malformed("KLIFS") }
        return rows.compactMap { row in
            guard let id = row["structure_ID"] as? Int else { return nil }
            func text(_ key: String) -> String? {
                guard let s = row[key] as? String, !s.isEmpty, s != "na"
                else { return nil }
                return s
            }
            return KlifsStructure(
                structureID: id,
                kinase: text("kinase") ?? "kinase",
                chain: text("chain") ?? "A",
                dfg: text("DFG"), alphaCHelix: text("aC_helix"),
                ligand: text("ligand"))
        }
    }

    /// Parses `interactions_match_residues` — 85 rows, in order.
    ///
    /// **`Xray_position` IS A STRING**, and it is `"_"` for a position the
    /// model does not contain. Reading it as a number would either crash or,
    /// worse, quietly drop the gaps and shift every position after them.
    public static func parsePocket(_ data: Data) throws -> [KlifsPosition] {
        guard let rows = try JSONSerialization.jsonObject(with: data)
                as? [[String: Any]] else { throw DomainError.malformed("KLIFS") }
        return rows.compactMap { row in
            guard let label = row["KLIFS_position"] as? String else { return nil }
            let raw = row["Xray_position"] as? String
            return KlifsPosition(label: label, residue: raw.flatMap { Int($0) })
        }
    }
}

// MARK: - GPCRdb

/// One residue as GPCRdb numbers it.
public struct GPCRdbResidue: Sendable, Equatable {
    /// **A UNIPROT POSITION**, so it takes the SIFTS hop.
    public let sequenceNumber: Int
    /// `TM3`, `ECL2`, `H8`, `N-term`.
    public let segment: String
    /// Ballesteros–Weinstein, `3.21x21`. Nil outside the helices.
    public let genericNumber: String?

    public init(sequenceNumber: Int, segment: String, genericNumber: String?) {
        self.sequenceNumber = sequenceNumber
        self.segment = segment
        self.genericNumber = genericNumber
    }
}

public enum GPCRdb {
    /// GPCRdb's own name for a protein: the UniProt ENTRY NAME lowercased.
    /// `ADRB2_HUMAN` → `adrb2_human`. Not the accession, which is the easy
    /// mistake and gives a 404.
    public static func proteinName(uniprotEntryName: String) -> String {
        uniprotEntryName.lowercased()
    }

    public static func parse(_ data: Data) throws -> [GPCRdbResidue] {
        guard let rows = try JSONSerialization.jsonObject(with: data)
                as? [[String: Any]] else { throw DomainError.malformed("GPCRdb") }
        return rows.compactMap { row in
            guard let n = row["sequence_number"] as? Int,
                  let segment = row["protein_segment"] as? String
            else { return nil }
            return GPCRdbResidue(
                sequenceNumber: n, segment: segment,
                genericNumber: row["display_generic_number"] as? String)
        }
    }

    /// The segments in the order a reader expects them, each with its own
    /// residues. Order of first appearance, which is sequence order.
    public static func segments(_ residues: [GPCRdbResidue])
        -> [(name: String, positions: [Int])] {
        var order: [String] = []
        var byName: [String: [Int]] = [:]
        for r in residues {
            if byName[r.segment] == nil { order.append(r.segment) }
            byName[r.segment, default: []].append(r.sequenceNumber)
        }
        return order.map { ($0, byName[$0] ?? []) }
    }
}

enum DomainError: Error, CustomStringConvertible {
    case malformed(String)
    var description: String {
        switch self {
        case .malformed(let who): "the \(who) reply could not be read"
        }
    }
}

// MARK: - Putting Pfam on the residues

extension DomainAnnotations {

    /// **PFAM'S UNIPROT RANGES, TURNED INTO RESIDUE INDICES, ONCE.**
    ///
    /// Marc asked for a Domains button on 2026-12-11. The ranges come back
    /// from InterPro in UNIPROT numbering — the first row of this file's
    /// own table says so, and says the SIFTS hop is required — so this is
    /// where the hop happens, and it happens exactly once. A renderer or a
    /// panel that mapped again would put the kinase domain on the wrong
    /// residues while looking perfectly reasonable.
    ///
    /// **THROUGH THE LABEL FRAME**, because `SiftsMapping` maps that one:
    /// author numbers are absent for unobserved residues in SIFTS and are
    /// not required to be ordered or unique across a fusion. A residue
    /// with no label number is skipped rather than guessed at.
    ///
    /// **A DISCONTINUOUS DOMAIN IS ONE DOMAIN.** `PfamDomain.fragments`
    /// carries every fragment, and all of them are walked: reading
    /// `fragments[0]` alone would silently shorten every split domain,
    /// which is the kind of wrong that never looks wrong.
    ///
    /// Returns an empty map rather than nil when nothing matched, so the
    /// caller can tell "asked and nothing is here" from "never asked" —
    /// `Structure.domains` stays nil for the second, which is what makes
    /// `colour the protein by domain` able to refuse honestly.
    public static func assign(_ domains: [PfamDomain],
                              to structure: Structure,
                              using mapping: SiftsMapping) -> [Int: String] {
        guard !domains.isEmpty else { return [:] }
        var out: [Int: String] = [:]
        for (index, residue) in structure.residues.enumerated() {
            guard let label = residue.labelSeqID else { continue }
            // The file's name for it: SIFTS has not heard of a rename.
            let chain = structure.fileChainID(Int(residue.chainIndex))
            guard let (accession, number) =
                    mapping.uniprotNumber(labelSeq: label, authorChain: chain)
            else { continue }
            for d in domains where d.fragments.contains(where: {
                $0.contains(number)
            }) {
                // **THE FIRST DOMAIN THAT CLAIMS IT, AND NOT A BLEND.**
                //
                // Pfam entries overlap: a residue can be in a family and
                // in a repeat inside it. A residue drawn in two colours is
                // drawn in neither, so the earlier entry keeps it and the
                // later one is simply not shown on that residue — the same
                // rule `motifs` follows for the same reason.
                if out[index] == nil { out[index] = d.label }
                _ = accession
            }
        }
        return out
    }
}
