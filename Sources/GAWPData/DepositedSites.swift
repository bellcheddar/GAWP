import Foundation

/// **WHAT THE PDB ENTRY ITSELF SAYS A SITE IS.**
///
/// Marc, 2026-11-29, naming the annotations panel's sources: *"KLIFS, GPCRdb,
/// uniprot, PDB, PFAM etc"*. Four of those five are database lookups over the
/// network. **This one is not.** `_struct_site` and `_struct_site_gen` are in
/// the coordinate file already — the depositor's own SITE records, with the
/// residues they name and the sentence they wrote about them.
///
/// GAWP had never read them. `DerivedAnnotations` works the sites out from the
/// COORDINATES, by distance, which is a different claim and a weaker one: it
/// says "these residues are within 4 Å of ATP", while the entry says *"BINDING
/// SITE FOR RESIDUE ATP E 355"* and was checked by the people who solved it.
/// Both are worth having, and the panel keeps them apart, because a reader who
/// cannot tell a computed contact from a deposited assertion cannot tell which
/// one to argue with.
///
/// Two kinds, and the difference is in the file:
///
///   * `pdbx_evidence_code` **Software** — the site was generated, usually by
///     a 4 Å sweep around a ligand. A computed claim in a deposited file.
///   * anything else, or nothing — the AUTHOR said so. 1ATP's `AC4` and `AC5`
///     have no evidence code and no details at all: five residues and two
///     residues that the depositor grouped and did not explain.
///
/// The second kind is why `details` is optional rather than defaulted to
/// something readable. A site with no description is a real thing in the PDB
/// and inventing one for it would be GAWP asserting what the entry does not.
public struct DepositedSite: Sendable, Equatable, Identifiable {

    /// The entry's own id for it: `AC1`, `CAT`, `AC4`.
    public let id: String
    /// The depositor's sentence, when there is one. See above for why nil is
    /// a real answer.
    public let details: String?
    /// `pdbx_evidence_code` verbatim — `Software`, `Author`, or nil.
    public let evidence: String?
    /// How many residues `_struct_site` DECLARED, which is not always how many
    /// `_struct_site_gen` lists and not always how many are in the model.
    public let declaredCount: Int?
    /// Residue indices into `Structure.residues`, in the order the file lists
    /// them. Only those actually found: see `missing`.
    public let residues: [Int]
    /// How many listed members could not be matched to a residue in the model.
    ///
    /// **NOT SWALLOWED.** A SITE record can name a residue in a chain that was
    /// not modelled, or in a symmetry copy (`_struct_site_gen.symmetry` other
    /// than `1_555`). Dropping those quietly would make a four-residue site
    /// show as three with nothing said, so the number is kept and the panel
    /// can say it.
    public let missing: Int

    public init(id: String, details: String?, evidence: String?,
                declaredCount: Int?, residues: [Int], missing: Int) {
        self.id = id
        self.details = details
        self.evidence = evidence
        self.declaredCount = declaredCount
        self.residues = residues
        self.missing = missing
    }

    /// Whether the entry says a program made this site rather than a person.
    public var isComputed: Bool {
        evidence?.caseInsensitiveCompare("software") == .orderedSame
    }

    /// What to call it in one chip.
    ///
    /// The depositor's own words when there are any, shortened from the PDB's
    /// shouting house style — `BINDING SITE FOR RESIDUE ATP E 355` becomes
    /// `ATP 355 site` — and the bare id when there are not. Never invented.
    public var label: String {
        guard let d = details, !d.isEmpty, d != "?" else { return "site \(id)" }
        let words = d.split(separator: " ").map(String.init)
        // `BINDING SITE FOR RESIDUE <COMP> <CHAIN> <SEQ>`, the form the PDB's
        // own software writes. Anything else is kept whole: a depositor's
        // sentence is theirs and this is not the place to paraphrase it.
        if words.count == 7, words[0].caseInsensitiveCompare("binding") == .orderedSame,
           words[2].caseInsensitiveCompare("for") == .orderedSame {
            return "\(words[4]) \(words[6]) site"
        }
        return d
    }
}

/// **INTERNAL, because only the reader calls it.** `DepositedSite` is public
/// — the panel draws them — but the parse itself has exactly one caller,
/// `MMCIFReader.build`, and a `public` enum no other module mentions is
/// either dead or a feature nothing can reach. `ReachabilityTests` said so
/// within the run.
enum DepositedSites {

    /// Reads `_struct_site` and `_struct_site_gen` out of a parsed block and
    /// resolves each member to a residue in the structure just built.
    ///
    /// Called from `MMCIFReader.build`, where both the block and the residue
    /// table are in hand. Doing it later would mean keeping the CIF alive
    /// beside the `Structure`, and the whole point of `Structure` is that it
    /// is what survives the file.
    static func read(_ block: CIFDataBlock,
                     residues: [Residue],
                     chains: [Chain]) -> [DepositedSite] {
        guard let gen = block["struct_site_gen"], gen.rowCount > 0 else { return [] }

        // **AUTHOR NUMBERING, because that is what a SITE record is written
        // in** and what a reader types. Label numbering is in the category too
        // and would be the easier key; it is also the one that disagrees with
        // the sequence ruler.
        var byKey: [String: Int] = [:]
        for (i, r) in residues.enumerated() {
            guard let n = r.authSeqID,
                  r.chainIndex >= 0, r.chainIndex < chains.count else { continue }
            let key = "\(chains[Int(r.chainIndex)].authAsymID)|\(n)|\(r.insCode ?? "")"
            // First wins: several models repeat every residue, and a site
            // means the one in the first model.
            if byKey[key] == nil { byKey[key] = i }
        }

        var members: [String: [Int]] = [:]
        var lost: [String: Int] = [:]
        for row in 0..<gen.rowCount {
            guard let site = gen.string("site_id", row) else { continue }
            // A member in a symmetry copy is a real part of the site and is
            // NOT a residue of this model; it counts as missing rather than
            // being matched to the copy in the asymmetric unit, which would
            // be a different atom at a different place.
            let sym = gen.string("symmetry", row)
            let chain = gen.string("auth_asym_id", row)
                     ?? gen.string("label_asym_id", row)
            let seq = gen.int("auth_seq_id", row) ?? gen.int("label_seq_id", row)
            let ins = gen.string("pdbx_auth_ins_code", row)
            let code = (ins == nil || ins == "?" || ins == ".") ? "" : ins!
            guard let chain, let seq,
                  sym == nil || sym == "1_555" || sym == "?" || sym == ".",
                  let at = byKey["\(chain)|\(seq)|\(code)"] else {
                lost[site, default: 0] += 1
                continue
            }
            members[site, default: []].append(at)
        }

        // `_struct_site` carries the description. It can be absent while
        // `_struct_site_gen` is present, so the sites are driven by the
        // MEMBERS and the descriptions join them, not the other way round.
        var described: [String: (String?, String?, Int?)] = [:]
        if let cat = block["struct_site"] {
            for row in 0..<cat.rowCount {
                guard let id = cat.string("id", row) else { continue }
                func clean(_ s: String?) -> String? {
                    guard let s, s != "?", s != ".", !s.isEmpty else { return nil }
                    return s
                }
                described[id] = (clean(cat.string("details", row)),
                                 clean(cat.string("pdbx_evidence_code", row)),
                                 cat.int("pdbx_num_residues", row))
            }
        }

        return members.keys.sorted().map { id in
            let d = described[id] ?? (nil, nil, nil)
            return DepositedSite(id: id, details: d.0, evidence: d.1,
                                 declaredCount: d.2,
                                 residues: members[id] ?? [],
                                 missing: lost[id] ?? 0)
        }
    }
}
