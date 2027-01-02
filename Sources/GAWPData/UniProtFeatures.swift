import Foundation

/// **WHAT UNIPROT SAYS ABOUT THE PROTEIN, placed on THIS model's residues.**
///
/// Marc, 2026-11-29, naming the annotations panel's sources. This is the first
/// of the four that needs the network, and the `uniprot/entry` endpoint has
/// been declared in `Connectors` since Tier 0 with nothing ever calling it —
/// built and not wired, in the manifest that documents what GAWP may fetch.
///
/// **THE NUMBERS ARE IN A DIFFERENT FRAME AND THAT IS THE WHOLE DIFFICULTY.**
/// A UniProt feature is at a position in the canonical SEQUENCE. The residue a
/// reader clicks is numbered by the AUTHOR of a crystal structure, in a
/// construct that may start at 29, carry a fusion partner, and renumber what
/// it keeps. 2RH1 is all three at once. Putting a UniProt number straight into
/// `residue N of chain A` would select the wrong atoms and look authoritative
/// doing it, which is exactly the rot `AssertedAnnotations` was built to
/// prevent one layer up.
///
/// So every feature goes UniProt → label (through SIFTS, which exists for this
/// and is already fetched by `EntityResolver`) → residue index. A feature that
/// cannot make the hop is NOT placed, and is counted so the panel can say how
/// many did not land.
public struct UniProtFeature: Sendable, Equatable, Identifiable {

    public var id: String { "\(type)|\(start)-\(end)|\(description)" }
    /// UniProt's own word: `Binding site`, `Disulfide bond`, `Glycosylation`.
    public let type: String
    /// First and last position IN UNIPROT NUMBERING. Never shown to a reader
    /// as a residue number; see the note above.
    public let start: Int
    public let end: Int
    public let description: String
    /// `features[].ligand.name` where there is one — `(R)-adrenaline`.
    public let ligand: String?

    public init(type: String, start: Int, end: Int,
                description: String, ligand: String? = nil) {
        self.type = type
        self.start = start
        self.end = end
        self.description = description
        self.ligand = ligand
    }

    /// What the chip says. The type, then whatever distinguishes this one from
    /// the others of its type — a ligand name, a description, or its position.
    public var label: String {
        if let ligand, !ligand.isEmpty { return "\(type) · \(ligand)" }
        if !description.isEmpty {
            // `Helical; Name=1` and `N-linked (GlcNAc...) asparagine` are
            // UniProt's own wording and too long for a capsule; the first
            // clause carries the meaning.
            let head = description.split(separator: ";").first.map(String.init)
                     ?? description
            return "\(type) · \(head.trimmingCharacters(in: .whitespaces))"
        }
        return start == end ? "\(type) \(start)" : "\(type) \(start)–\(end)"
    }
}

/// One entry's features, and what it is.
public struct UniProtEntry: Sendable, Equatable {
    public let accession: String
    /// `ADRB2_HUMAN`.
    public let name: String
    public let proteinName: String?
    /// The canonical sequence's length, which is how a reader can tell at a
    /// glance that the model is a fragment of it.
    public let length: Int?
    public let features: [UniProtFeature]

    // **WHAT THE RESPONSE ALREADY CARRIED AND THIS READER THREW AWAY.**
    //
    // Marc, 2026-12-02, listing the questions the chat tab must answer:
    // *"What is the function of this protein?"*, *"Who is the author of
    // this protein?"*. The first of those has been arriving in every
    // UniProt fetch GAWP has ever made, in `comments`, and been discarded
    // at the door along with the organism, the gene and the keywords. The
    // reader kept only what the sequence ruler needed.
    //
    // The fixture had been trimmed to match: 20 features where the real
    // response has 100, and no `comments` block at all — so a test
    // against it could not have noticed any of this. It now holds the
    // response as the service sends it.

    /// UniProt's own FUNCTION comment, as written, with its evidence tags
    /// stripped. **Nil where UniProt states none**, which is most of
    /// TrEMBL — and a chat tab must say "UniProt records no function for
    /// this accession" rather than compose one.
    public let function: String?
    /// `Homo sapiens`.
    public let organism: String?
    /// `ADRB2`. The first listed gene name; UniProt lists synonyms too and
    /// a chat answer that offered all of them would be answering a
    /// question nobody asked.
    public let gene: String?
    /// UniProt's controlled keywords, in its order.
    public let keywords: [String]

    public init(accession: String, name: String, proteinName: String?,
                length: Int?, features: [UniProtFeature],
                function: String? = nil, organism: String? = nil,
                gene: String? = nil, keywords: [String] = []) {
        self.accession = accession
        self.name = name
        self.proteinName = proteinName
        self.length = length
        self.features = features
        self.function = function
        self.organism = organism
        self.gene = gene
        self.keywords = keywords
    }
}

public enum UniProtFeatures {

    /// **THE TYPES THE PANEL DRAWS, and why the rest are left out.**
    ///
    /// Not an "interesting features" list — a list of what UniProt knows that
    /// GAWP does NOT already know better from the coordinates in front of it.
    ///
    ///   * `Helix`, `Beta strand`, `Turn` are UniProt's record of what some
    ///     PDB entry showed. GAWP runs DSSP on THIS model and draws the answer
    ///     along the sequence row. Two secondary-structure opinions, one of
    ///     them about a different crystal, is how a reader ends up trusting
    ///     the wrong one.
    ///   * `Chain` is the whole protein, which is not an annotation of
    ///     anything.
    ///   * `Sequence conflict` and `Compositional bias` are about the
    ///     sequence record rather than the molecule.
    ///
    /// Everything left is a claim about CHEMISTRY or TOPOLOGY that the
    /// coordinates cannot make on their own: what binds where, what is
    /// modified, what spans the membrane, what a mutation does.
    public static let shownTypes: Set<String> = [
        "Active site", "Binding site", "Site", "Metal binding",
        "Disulfide bond", "Cross-link",
        "Glycosylation", "Lipidation", "Modified residue",
        "Domain", "Region", "Motif", "Repeat", "Zinc finger", "Coiled coil",
        "Transmembrane", "Intramembrane", "Topological domain",
        "Signal", "Propeptide", "Transit peptide", "Peptide",
        "Natural variant", "Mutagenesis",
    ]

    /// The types that were present and deliberately not drawn, counted, so the
    /// panel can say "17 not shown" rather than silently losing them.
    public static func withheld(_ all: [UniProtFeature]) -> Int {
        all.filter { !shownTypes.contains($0.type) }.count
    }

    /// Parses a `rest.uniprot.org/uniprotkb/{accession}.json` response.
    ///
    /// The field names are the service's own, read off a real response
    /// recorded on 2026-11-29 rather than written from memory — see
    /// `fixtures/recorded/README.md` for why that distinction was worth one
    /// network request.
    public static func parse(_ data: Data) throws -> UniProtEntry {
        guard let root = try JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let accession = root["primaryAccession"] as? String else {
            throw UniProtError.malformed
        }
        let description = root["proteinDescription"] as? [String: Any]
        let recommended = description?["recommendedName"] as? [String: Any]
        let fullName = (recommended?["fullName"] as? [String: Any])?["value"]

        var features: [UniProtFeature] = []
        for raw in root["features"] as? [[String: Any]] ?? [] {
            guard let type = raw["type"] as? String,
                  let location = raw["location"] as? [String: Any],
                  let from = location["start"] as? [String: Any],
                  let to = location["end"] as? [String: Any] else { continue }
            // **A POSITION UNIPROT IS NOT SURE OF IS NOT A POSITION.** The
            // modifier is `EXACT` for every feature of P07550 and is not
            // always: `UNKNOWN` and `OUTSIDE` exist, and placing one of those
            // on a residue would be inventing a number the service declined
            // to give.
            guard from["modifier"] as? String == "EXACT",
                  to["modifier"] as? String == "EXACT",
                  let start = from["value"] as? Int,
                  let end = to["value"] as? Int else { continue }
            let ligand = (raw["ligand"] as? [String: Any])?["name"] as? String
            features.append(UniProtFeature(
                type: type, start: start, end: end,
                description: raw["description"] as? String ?? "",
                ligand: ligand))
        }
        // **THE FUNCTION COMMENT, with UniProt's evidence tags removed.**
        //
        // UniProt writes its evidence inline — "…couples to both G(s) and
        // G(i) proteins (PubMed:2831218, PubMed:7915137)." — which is
        // correct for a database and wrong read aloud in a chat panel.
        // The citations are stripped from the sentence and nothing is
        // added in their place: the answer's source is the accession, and
        // that is what the panel shows beside it.
        var function: String?
        for raw in root["comments"] as? [[String: Any]] ?? [] {
            guard raw["commentType"] as? String == "FUNCTION" else { continue }
            let texts = raw["texts"] as? [[String: Any]] ?? []
            let joined = texts.compactMap { $0["value"] as? String }
                .joined(separator: " ")
            if !joined.isEmpty { function = stripEvidence(joined) }
            break
        }

        let organism = (root["organism"] as? [String: Any])?[
            "scientificName"] as? String
        // The first listed gene only. UniProt lists synonyms beside it,
        // and an answer offering all of them answers a question nobody
        // asked.
        let gene = (root["genes"] as? [[String: Any]])?.first
            .flatMap { ($0["geneName"] as? [String: Any])?["value"] as? String }
        let keywords = (root["keywords"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }

        return UniProtEntry(
            accession: accession,
            name: root["uniProtkbId"] as? String ?? accession,
            proteinName: fullName as? String,
            length: (root["sequence"] as? [String: Any])?["length"] as? Int,
            features: features,
            function: function,
            organism: organism,
            gene: gene,
            keywords: keywords)
    }

    /// **UNIPROT'S INLINE CITATIONS, REMOVED FROM A SENTENCE.**
    ///
    /// `(PubMed:2831218, PubMed:7915137)` and `(By similarity)` are
    /// evidence, not prose. Removing them is the only edit made to
    /// UniProt's wording: the sentence that reaches the panel is
    /// otherwise theirs, because a paraphrase of a curated description is
    /// a new claim with nobody's name on it.
    static func stripEvidence(_ text: String) -> String {
        var out = ""
        var depth = 0
        var bracketed = ""
        for character in text {
            if character == "(" {
                depth += 1
                if depth == 1 { bracketed = ""; continue }
            }
            if character == ")" , depth > 0 {
                depth -= 1
                if depth == 0 {
                    // A parenthesis that is NOT evidence stays: "(Epi)",
                    // "(R)-adrenaline" and "(By similarity)" are three
                    // different things and only the citations go.
                    let isEvidence = bracketed.contains("PubMed:")
                        || bracketed.contains("ECO:")
                        || bracketed.lowercased() == "by similarity"
                        || bracketed.lowercased() == "probable"
                    if !isEvidence { out += "(" + bracketed + ")" }
                    continue
                }
            }
            if depth > 0 { bracketed.append(character) } else { out.append(character) }
        }
        // Tidy the spaces and stray punctuation the removal leaves behind.
        while out.contains("  ") { out = out.replacingOccurrences(of: "  ", with: " ") }
        out = out.replacingOccurrences(of: " .", with: ".")
        out = out.replacingOccurrences(of: " ,", with: ",")
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// **THE HOP: a UniProt range onto this model's residues.**
    ///
    /// UniProt number → label number (SIFTS) → residue index. Returns the
    /// residues it could place; a feature outside the modelled range places
    /// none, and the caller counts that rather than hiding it.
    ///
    /// **A DISULPHIDE IS TWO RESIDUES, NOT A RANGE.** UniProt writes a
    /// disulphide bond as `start` and `end` — the two cysteines — in exactly
    /// the same shape as a domain written as first and last residue. Walking
    /// `start...end` for 2RH1's `Disulfide bond 106..191` would select
    /// eighty-six residues and call them a bond. The paired types are listed
    /// here because the file gives no other way to tell them apart.
    public static let pairedTypes: Set<String> = ["Disulfide bond", "Cross-link"]

    public static func residues(of feature: UniProtFeature,
                                accession: String,
                                mapping: SiftsMapping,
                                in s: Structure,
                                authorChain: String) -> [Int] {
        let positions: [Int] = pairedTypes.contains(feature.type)
            ? [feature.start, feature.end]
            : Array(feature.start...max(feature.start, feature.end))
        var out: [Int] = []
        for p in positions {
            // The mapping speaks the file's chain names; `authorChain`
            // is the one a reader uses. See `Renaming`.
            guard let label = mapping.labelSeq(
                    uniprotNumber: p, accession: accession,
                    authorChain: s.fileChainName(said: authorChain)),
                  let at = residueIndex(labelSeq: label, chain: authorChain,
                                        in: s) else { continue }
            if !out.contains(at) { out.append(at) }
        }
        return out
    }

    /// Label number plus author chain to a residue index.
    ///
    /// Scans rather than indexing: `labelSeqID` is not an offset into
    /// `residues` — waters and ligands have none at all, and a multi-model
    /// file repeats every number.
    static func residueIndex(labelSeq: Int, chain: String,
                             in s: Structure) -> Int? {
        for (i, r) in s.residues.enumerated() {
            guard r.labelSeqID == labelSeq,
                  r.chainIndex >= 0, r.chainIndex < s.chains.count,
                  s.chains[Int(r.chainIndex)].authAsymID == chain else { continue }
            return i
        }
        return nil
    }
}

/// **INTERNAL, because nothing outside this module names it.** It is thrown
/// from a public function, which Swift allows, and a caller reports it by its
/// description like any other error. A `public` enum no other module mentions
/// is either dead or a feature nothing can reach, and `ReachabilityTests`
/// says so within the run.
enum UniProtError: Error, CustomStringConvertible {
    case malformed
    var description: String {
        switch self {
        case .malformed: "the UniProt entry could not be read"
        }
    }
}
