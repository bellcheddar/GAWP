import Foundation
import GAWPData
import GAWPGrammar

/// **THE THREE NEW MARGIN PANELS.** Marc, 2026-11-29, having chosen concept
/// 04 of five: *"add 2 new right margin panels … the current panel will be at
/// the top, followed by one panel detailing the annotations from KLIFS,
/// GPCRdb, uniprot, PDB, PFAM etc, and the second panel at the bottom will
/// detail the model details … using a collapsible structure (folded up on
/// load)"*, then: *"add a 4th panel for PLIP interaction data, make them all
/// 25% height"* and *"all chips should be interactive with the structure"*.
///
/// His rulings on the four questions the mockups could not answer:
///
///   1. **Network is required.** Air-gap is not designed around any more. A
///      machine that is offline says so and shows what can be computed from
///      the file.
///   2. **Nothing freezes.** An annotation is recaptured when it is needed
///      again, or flagged when it cannot be.
///   3. **The panels scroll.**
///   4. **They load with headers in place and a pending line**, rather than
///      appearing when their data does.
///
/// A CHIP IS A SENTENCE. `statement` is what clicking it submits, so a panel
/// is a keyboard for the language and not a second way into the scene — §1
/// allows no state change without a script line, and a chip that filtered the
/// figure without writing one would be the defect this project keeps
/// repairing, in a new place and three panels wide.
public enum MarginPanels {

    /// Where a source's data stands. The reason travels WITH the absence,
    /// because "not here" and "not fetched" and "this is not that kind of
    /// structure" are three different facts and a reader acts on them
    /// differently.
    public enum SourceState: Sendable, Equatable {
        /// Asked for, not answered yet. The state every network source is in
        /// on load, and the reason the headers are drawn before the data.
        case pending
        /// Answered, with however many rows it found.
        case ready
        /// No network. What is shown beside it was computed from the file.
        case offline
        /// Looked for and not applicable or not found, with the reason in
        /// the user's terms: "not a GPCR", "no UniProt mapping".
        case absent(String)

        /// Whether a chip stands for something clickable. A pending or
        /// absent source has nothing to select, and a chip that looked live
        /// and did nothing would be the silence R2 forbids.
        public var isActionable: Bool {
            switch self {
            case .ready, .offline: return true
            case .pending, .absent: return false
            }
        }

        /// What the chip says after its label when it has no count.
        public var note: String? {
            switch self {
            case .pending: return "…"
            case .ready: return nil
            case .offline: return "offline"
            case .absent(let why): return why
            }
        }
    }

    /// One chip: a label, what it counts, and the sentence it writes.
    public struct Chip: Sendable, Equatable, Identifiable {
        public let id: String
        public let label: String
        /// How many residues, interactions or components it stands for. Nil
        /// while pending, and nil for a row that is not a count.
        public let count: Int?
        /// The statement clicking it submits, or nil when there is nothing
        /// to say. Never a scene change without one.
        public let statement: String?
        public let state: SourceState

        public init(id: String, label: String, count: Int? = nil,
                    statement: String? = nil, state: SourceState = .ready) {
            self.id = id
            self.label = label
            self.count = count
            self.statement = statement
            self.state = state
        }
    }

    /// The five annotation sources, in the order Marc named them.
    ///
    /// **EVERY ONE IS KEYED BY AN ACCESSION**, never by uploading a sequence
    /// or a set of coordinates. That is not a limitation worked around: §1.2
    /// gives an accession standing consent precisely because it carries none
    /// of the user's own data, and posting a sequence to a server to ask what
    /// family it belongs to is the one thing this tool must not do quietly.
    /// A PDB id and a UniProt accession are enough for all five.
    public static let annotationSources =
        ["KLIFS", "GPCRdb", "UniProt", "PDB", "Pfam"]

    /// The headers drawn before any answer arrives, so the panel has its
    /// shape on load. Marc's answer to question 4.
    public static func pendingAnnotations() -> [Chip] {
        annotationSources.map {
            Chip(id: $0, label: $0, count: nil, statement: nil,
                 state: .pending)
        }
    }

    /// The line a panel shows instead of rows while it is waiting.
    ///
    /// A SENTENCE, not a spinner. §7.1 bans the spinner, and "fetching" with
    /// nothing else said is indistinguishable from a panel that has given up.
    public static func pendingLine(_ source: String) -> String {
        "\(source) · asking"
    }

    /// **THE ONE ANNOTATION SOURCE THAT NEEDS NO NETWORK: the file.**
    ///
    /// `DerivedAnnotations` reads disulphides, metal sites, ligand sites,
    /// sequence motifs, modified residues and chain breaks straight out of
    /// the coordinates, and the ribbon has drawn them since §9's track row
    /// was built. They are annotations by every meaning of the word, they
    /// are exactly what the PDB entry itself asserts, and they are complete
    /// offline — which is Marc's ruling for question 1 in its best case.
    ///
    /// So the panel is useful before a single request leaves the machine,
    /// and the four database sources fill in beside it.
    public static func structureChips(_ sites: [DerivedAnnotation]) -> [Chip] {
        var counts: [DerivedAnnotation.Kind: Int] = [:]
        for a in sites { counts[a.kind, default: 0] += 1 }
        return DerivedAnnotation.Kind.allCases.compactMap { kind in
            guard let n = counts[kind], n > 0 else { return nil }
            // `counted` is the house-style name: the margin once printed
            // "3 ligandContact · 2 metalSite", a raw identifier leaking into
            // the one surface the style governs most strictly.
            let name = kind.counted(n)
            return Chip(id: "structure.\(kind)", label: name, count: n,
                        // **THE SENTENCE IS THE GRAMMAR'S OWN.** `select the
                        // disulphides` is a phrase §5 already resolves, so a
                        // chip types what a reader could have typed.
                        statement: statement(for: kind),
                        state: .ready)
        }
    }

    /// What clicking a structure chip writes, or nil where the grammar has
    /// no phrase for that kind. A chip with no sentence is drawn inert
    /// rather than drawn live and doing nothing.
    static func statement(for kind: DerivedAnnotation.Kind) -> String? {
        switch kind {
        case .disulphide:      return "select the disulphides"
        case .metalSite:       return "select the metal sites"
        case .ligandContact:   return "select the binding site"
        case .modifiedResidue: return "select the modified residues"
        case .motif, .chainBreak: return nil
        }
    }

    /// What a panel says when the machine has no network.
    ///
    /// Marc's answer to question 1: the requirement is dropped and the
    /// absence is flagged. The sentence names what is still true — the model
    /// panel and the interactions are computed from the file and do not care
    /// — so the reader knows which half of the column they can trust.
    public static let offlineLine =
        "No network, so the database panels are empty. "
        + "The model and its interactions are read from the file and stand."
}

/// **THE MODEL PANEL: what this file actually contains.**
///
/// Entirely local, which is why it is the one panel that is complete offline.
/// Everything here is read from the structure the reader already has open:
/// the identifier, what each chain is, which components are ligands, which
/// are co-factors, which are the crystallisation chemistry that got into the
/// drop, and how much water.
///
/// The ligand / co-factor / additive split is `GAWPData`'s own, from
/// `Cofactors.byCompID` and `ModelHonesty.additives`, rather than a fourth
/// opinion about what counts as a ligand. `ANNOTATION.md` §7's question —
/// *"is that a fragment or a cryoprotectant?"* — is the whole reason this
/// panel is worth drawing.
public enum ModelDetails {

    public struct Row: Sendable, Equatable, Identifiable {
        public var id: String { label }
        public let label: String
        public let value: String
        /// The sentence that selects what this row names, when there is one.
        public let statement: String?

        public init(label: String, value: String, statement: String? = nil) {
            self.label = label
            self.value = value
            self.statement = statement
        }
    }

    /// The identifier and the experiment. One row per fact the file states,
    /// and NO row for a fact it does not: an empty resolution reads as "this
    /// structure has no resolution", which is true of a predicted model and
    /// false of a crystal whose file GAWP failed to parse.
    public static func provenance(of s: Structure) -> [Row] {
        var rows: [Row] = []
        rows.append(Row(label: "id", value: s.id.uppercased()))
        if let t = s.title, !t.isEmpty {
            rows.append(Row(label: "title", value: t))
        }
        rows.append(Row(label: "method", value: s.method.rawValue))
        if let g = s.spaceGroupName, !g.isEmpty {
            rows.append(Row(label: "space group", value: g))
        }
        if let c = s.cell {
            rows.append(Row(label: "cell", value: String(
                format: "%.1f × %.1f × %.1f Å", c.a, c.b, c.c)))
        }
        if s.modelNumbers.count > 1 {
            rows.append(Row(label: "models",
                            value: "\(s.modelNumbers.count)"))
        }
        return rows
    }

    /// One row per chain: what it is and how long it is, with the sentence
    /// that selects it.
    public static func chains(of s: Structure) -> [Row] {
        // **ONE ROW PER AUTHOR CHAIN, not per label chain.** Several label
        // chains share one author id — that is exactly what `labelAsymID`
        // splitting by entity means — and the author id is what the reader
        // types and what `select chain A` resolves against. A panel listing
        // A, B and C for one polypeptide would be describing the file's
        // bookkeeping rather than the molecule.
        var seen = Set<String>()
        var rows: [Row] = []
        for chain in s.chains {
            let id = chain.authAsymID
            let entity = s.entities[chain.entityID]
            guard entity?.type == .polymer else { continue }
            guard seen.insert(id).inserted else { continue }
            let n = chain.residues.count
            guard n > 0 else { continue }
            let what = entity?.description
                ?? entity?.polymerKind?.rawValue
                ?? "polymer"
            rows.append(Row(label: "chain \(id)",
                            value: "\(n) residues · \(what)",
                            statement: "select chain \(id)"))
        }
        return rows
    }

    /// Ligands, co-factors, crystallisation chemistry and water, counted and
    /// kept apart.
    ///
    /// **THE SPLIT IS THE POINT.** A panel that listed `ATP`, `MN`, `GOL` and
    /// `SO4` in one row would be answering "what is in the file" and leaving
    /// the reader to know which of them the paper is about. `Cofactors` and
    /// `ModelHonesty.additives` already hold that knowledge and nothing in
    /// the interface had ever shown it.
    public static func contents(of s: Structure) -> [Row] {
        var ligands: [String: Int] = [:]
        var cofactors: [String: Int] = [:]
        var additives: [String: Int] = [:]
        var waters = 0
        for r in s.residues
        where s.entities[r.entityID]?.type != .polymer {
            let id = r.compID.uppercased()
            if id == "HOH" || id == "DOD" || id == "WAT" {
                waters += 1
            } else if Cofactors.cofactorClass(of: id) != nil {
                cofactors[id, default: 0] += 1
            } else if ModelHonesty.additives.contains(id) {
                additives[id, default: 0] += 1
            } else {
                ligands[id, default: 0] += 1
            }
        }
        func row(_ label: String, _ counts: [String: Int],
                 _ phrase: String) -> Row? {
            guard !counts.isEmpty else { return nil }
            let text = counts.keys.sorted().map { id -> String in
                let n = counts[id] ?? 0
                return n > 1 ? "\(id) × \(n)" : id
            }.joined(separator: ", ")
            return Row(label: label, value: text, statement: phrase)
        }
        var rows: [Row] = []
        if let r = row("ligand", ligands, "select the ligand") { rows.append(r) }
        if let r = row("co-factor", cofactors,
                       "select the cofactor") { rows.append(r) }
        // **NAMED AS WHAT IT IS.** `ModelHonesty` says it straight:
        // "crystallisation chemistry, not a ligand of interest".
        if let r = row("crystallisation", additives,
                       "select " + (additives.keys.sorted().first ?? "")) {
            rows.append(r)
        }
        if waters > 0 {
            rows.append(Row(label: "water", value: "\(waters)",
                            statement: "select the water"))
        }
        return rows
    }

    /// Every row, in the order the panel draws them.
    public static func all(of s: Structure) -> [Row] {
        provenance(of: s) + chains(of: s) + contents(of: s)
    }

    /// The one line the panel shows while it is folded. Marc asked for the
    /// model panel folded on load, so this is what it is folded TO, and it
    /// has to be worth reading on its own.
    public static func summary(of s: Structure) -> String {
        var parts = [s.id.uppercased()]
        if let g = s.spaceGroupName, !g.isEmpty { parts.append(g) }
        let chains = Set(s.chains.map(\.authAsymID)).count
        parts.append(chains == 1 ? "1 chain" : "\(chains) chains")
        return parts.joined(separator: " · ")
    }
}
