import Foundation

/// **A SECOND LEVEL OF DOMAIN, AND NOT A SECOND COPY OF THE MOTIFS.**
///
/// Marc, 2026-12-12: *"can we give the domains a second level of detail,
/// incorporating things like lobes, transmembrane, ECD? For example, kinases
/// will have a C- and N-lobe, and GPCRs will have ECD, TM and intracellular.
/// This is not to reproduce or repeat the motif, but just a finer drill down
/// on the domain."*
///
/// **THE "NOT THE MOTIF" PART IS THE DESIGN CONSTRAINT, AND IT DECIDES BOTH
/// SOURCES.** GAWP's motif layer already draws a GPCR's TM1…TM7 as seven
/// separate segments and a kinase's β3, αC helix and hinge as separate
/// motifs. Drawing those again under a different heading would be a second
/// copy, which is what Marc ruled out. A drill-down is COARSER than the
/// motifs and FINER than the domain: TM1…TM7 collapse into one membrane
/// band, and β1–β5 and the αC helix collapse into one N-lobe.
///
/// So each source answers a question the motif layer does not:
///
/// | sub-level | source | why not the motifs |
/// |---|---|---|
/// | extracellular · membrane · cytoplasmic | UniProt `Transmembrane` and `Topological domain` | covers the WHOLE chain including the tails GPCRdb has no segment for, and works for any membrane protein — a transporter, a channel — not only the receptors GPCRdb curates |
/// | N-lobe · hinge · C-lobe | the hinge's position, from KLIFS | KLIFS names ~85 pocket residues; the lobes are the whole kinase domain, which is roughly 300 |
///
/// **NEITHER SOURCE IS A NEW FETCH.** The UniProt entry is already held for
/// the annotations panel, and the motifs already arrive for the Motifs
/// button. Both were being read for one purpose and were silent about this
/// one.
public enum Subdomains {

    /// What a sub-level assignment is: a label per residue, the order those
    /// labels should be shown in, and the source that said so.
    ///
    /// **THE ORDER IS CARRIED, NOT SORTED.** "extracellular, membrane,
    /// cytoplasmic" is a spatial sequence and "N-lobe, hinge, C-lobe" is
    /// the order they occur along the chain; alphabetical would give
    /// "cytoplasmic, extracellular, membrane" and "C-lobe, N-lobe, hinge",
    /// both of which read as nonsense in a legend.
    public struct Assignment: Sendable, Equatable {
        public let labels: [Int: String]
        public let order: [String]
        public let source: String

        public init(labels: [Int: String], order: [String], source: String) {
            self.labels = labels
            self.order = order
            self.source = source
        }
    }

    // MARK: - Membrane topology

    /// The three words UniProt's topology uses, in the order they occur
    /// going INTO the cell. `Intramembrane` is folded into the membrane
    /// band: a re-entrant loop is in the membrane without spanning it, and
    /// a fourth colour for it would divide the band this exists to unify.
    public static let topologyOrder = ["extracellular", "membrane",
                                       "cytoplasmic"]

    /// **UNIPROT'S OWN WORDS, MAPPED TO THE THREE.**
    ///
    /// The description is the service's: a `Topological domain` carries
    /// `Extracellular` or `Cytoplasmic`, and `Transmembrane` carries
    /// `Helical` or the helix's name. Anything else is left unassigned
    /// rather than guessed — a residue with no band is better than a
    /// residue in the wrong one, because the wrong one is a claim about
    /// which side of a membrane something faces.
    static func band(type: String, description: String) -> String? {
        switch type {
        case "Transmembrane", "Intramembrane": return "membrane"
        case "Topological domain":
            let d = description.lowercased()
            // **PERIPLASMIC AND LUMENAL ARE EXTRACELLULAR**, in the only
            // sense this colouring means: the far side of the membrane from
            // the cytoplasm. A bacterial transporter and a receptor then
            // read the same way round, which is the point of a band.
            if d.contains("extracellular") || d.contains("periplasmic")
                || d.contains("lumenal") || d.contains("luminal")
                || d.contains("exoplasmic") || d.contains("vacuolar")
                || d.contains("intravirion") { return "extracellular" }
            if d.contains("cytoplasmic") || d.contains("cytosolic")
                || d.contains("mitochondrial matrix")
                || d.contains("nuclear") { return "cytoplasmic" }
            return nil
        default: return nil
        }
    }

    /// Membrane topology for every residue SIFTS can place, or nil when the
    /// entry says nothing about a membrane — which is most proteins, and is
    /// not a failure.
    ///
    /// **THE SIFTS HOP IS REQUIRED HERE**, for the same reason it is in
    /// `DomainAnnotations.assign`: UniProt answers in UniProt numbering and
    /// the structure is in its own frame.
    public static func topology(_ features: [UniProtFeature],
                                in s: Structure,
                                using mapping: SiftsMapping) -> Assignment? {
        let bands = features.compactMap { f -> (ClosedRange<Int>, String)? in
            guard f.start <= f.end,
                  let b = band(type: f.type, description: f.description)
            else { return nil }
            return (f.start...f.end, b)
        }
        // **ONE SPAN IS NOT A TOPOLOGY.** A single `Transmembrane` feature
        // with no `Topological domain` beside it would paint one band and
        // leave the rest of the chain blank, which says less than no
        // colouring at all. Both sides must be named for the figure to
        // mean "this is where the membrane is".
        let kinds = Set(bands.map(\.1))
        guard kinds.contains("membrane"), kinds.count > 1 else { return nil }

        var labels: [Int: String] = [:]
        for (i, r) in s.residues.enumerated() {
            guard let label = r.labelSeqID,
                  Int(r.chainIndex) < s.chains.count else { continue }
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            guard let (_, n) = mapping.uniprotNumber(labelSeq: label,
                                                     authorChain: chain)
            else { continue }
            // First band to claim it keeps it; UniProt's spans do not
            // overlap, so the loop is a lookup rather than a precedence.
            if let hit = bands.first(where: { $0.0.contains(n) }) {
                labels[i] = hit.1
            }
        }
        guard !labels.isEmpty else { return nil }
        return Assignment(labels: labels,
                          order: topologyOrder.filter { b in
                              labels.values.contains(b)
                          },
                          source: "UniProt topology")
    }

    // MARK: - Kinase lobes

    public static let lobeOrder = ["N-lobe", "hinge", "C-lobe"]

    /// **THE LOBES, SPLIT AT THE HINGE, ACROSS THE WHOLE DOMAIN.**
    ///
    /// The hinge is where the two lobes meet — that is what a hinge is —
    /// so one boundary defines both sides, and every residue of the kinase
    /// domain falls on one of them. Taking the lobes from KLIFS membership
    /// instead would colour only the ~85 residues KLIFS names and leave the
    /// other two thirds of the domain blank.
    ///
    /// **WITHIN ONE CHAIN, because a residue index is not a position.**
    /// Indices run across the whole model, so in a two-chain structure
    /// "before the hinge" would sweep in the entire preceding chain. The
    /// comparison is made only against residues of the hinge's own chain.
    ///
    /// Returns nil unless the structure has both a hinge and a kinase
    /// domain: without the domain there is nothing to subdivide, and the
    /// lobes of a non-kinase are not a thing this can name.
    public static func kinaseLobes(in s: Structure) -> Assignment? {
        guard let motifs = s.motifs, let domains = s.domains else {
            return nil
        }
        let hinge = motifs.filter { $0.value.lowercased().contains("hinge") }
        guard let first = hinge.keys.min(), let last = hinge.keys.max(),
              first < s.residues.count
        else { return nil }
        let chain = s.residues[first].chainIndex

        var labels: [Int: String] = [:]
        for (i, name) in domains {
            guard name.lowercased().contains("kinase"),
                  i < s.residues.count,
                  s.residues[i].chainIndex == chain else { continue }
            if hinge[i] != nil { labels[i] = "hinge" }
            else if i < first { labels[i] = "N-lobe" }
            else if i > last { labels[i] = "C-lobe" }
        }
        // **BOTH LOBES, OR NEITHER.** A model containing only the C-lobe
        // would otherwise come out one flat colour labelled as a
        // subdivision, which claims a split that is not visible.
        let found = Set(labels.values)
        guard found.contains("N-lobe"), found.contains("C-lobe") else {
            return nil
        }
        return Assignment(labels: labels,
                          order: lobeOrder.filter { found.contains($0) },
                          source: "KLIFS hinge")
    }

    // MARK: - Whichever applies

    /// The sub-level for this structure, or nil when neither source has
    /// anything to say — which is the common case and draws the plain
    /// domain colouring, unchanged.
    ///
    /// **TOPOLOGY FIRST.** A membrane protein that is also a kinase — a
    /// receptor tyrosine kinase — has both, and the membrane is the coarser
    /// and more surprising fact about it. The lobes are still reachable by
    /// the motif layer, which names them individually.
    public static func assign(_ s: Structure,
                              features: [UniProtFeature],
                              mapping: SiftsMapping?) -> Assignment? {
        if let m = mapping,
           let t = topology(features, in: s, using: m) { return t }
        return kinaseLobes(in: s)
    }
}
