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

    /// One chip: a label, what it counts, and what clicking it does to the
    /// structure on the canvas.
    ///
    /// **A CHIP OPENS RESIDUES, IT DOES NOT GUESS A NOUN.** Marc,
    /// 2026-11-29: *"all annotations and chips should be interactive with the
    /// structure on the canvas like the sequence ruler is."*
    ///
    /// The first version of this panel wrote `select the metal sites` and
    /// `select the modified residues` — English that reads perfectly and
    /// that §5's vocabulary does not contain. Both chips drew LIVE, and both
    /// would have answered *nothing in this structure is called "the metal
    /// sites"*. A chip that looks live and does nothing is the silence R2
    /// forbids, and guessing at the grammar from another module is how it
    /// got there.
    ///
    /// So a chip carries `residues`: the phrases `ResiduePhrase` already
    /// writes, the same ones the sequence ruler opens. Clicking runs the
    /// ruler's own rule over them — sticks on, and selected — rather than
    /// hoping a noun exists. `statement` remains for the chips that name
    /// something the grammar really does have a word for.
    public struct Chip: Sendable, Equatable, Identifiable {
        public let id: String
        /// **WHICH SOURCE SAID THIS**, so the panel can group by it.
        ///
        /// A field rather than a prefix parsed back out of `id`: the id is
        /// an identity and the source is a fact about the chip, and reading
        /// data out of a key is how the two drift apart. Defaulted from the
        /// id's first component, because every caller already names them
        /// that way and a second place to get it wrong is a second place to
        /// get it wrong.
        public let source: String
        /// What the chip reads as, COUNT INCLUDED. The panel drew
        /// "2 metal sites 2" because the label already carried the count and
        /// the view appended it again; `display` is now the only text any
        /// view is allowed to draw.
        public let label: String
        /// How many residues, interactions or components it stands for. Nil
        /// while pending, and nil for a row that is not a count.
        public let count: Int?
        /// The residues clicking it opens, as phrases §5 resolves. Empty
        /// when the chip names something that is not a residue set.
        public let residues: [String]
        /// The statement clicking it submits when it has no residues, or nil
        /// when there is nothing to say. Never a scene change without one.
        public let statement: String?
        public let state: SourceState

        public init(id: String, label: String, count: Int? = nil,
                    residues: [String] = [],
                    statement: String? = nil, state: SourceState = .ready,
                    source: String? = nil) {
            self.id = id
            self.source = source
                ?? id.split(separator: ".").first.map(String.init) ?? id
            self.label = label
            self.count = count
            self.residues = residues
            self.statement = statement
            self.state = state
        }

        /// The one text a view draws. See `label`.
        public var display: String {
            guard let note = state.note else { return label }
            return "\(label) \(note)"
        }

        /// Whether clicking it reaches the structure at all.
        ///
        /// **THIS IS THE GUARD THAT THE OLD CHIPS COULD NOT FAIL.** A chip is
        /// live when it is actionable AND it has residues to open or a
        /// sentence to submit — not when it merely holds a string that looks
        /// like English.
        public var isLive: Bool {
            state.isActionable && (!residues.isEmpty || statement != nil)
        }
    }

    /// **THE SOURCES IN PANEL ORDER, with the structure's own first.**
    ///
    /// It needs no network and is complete offline, so it is the half a
    /// reader can always rely on and it opens expanded. The four databases
    /// fold, because five sources at once is 114 chips on 2RH1 and a
    /// quarter-panel shows twelve of them: a list nobody can reach is not
    /// an improvement on a list that was never fetched.
    public static let sourceOrder =
        ["structure", "PDB", "UniProt", "Pfam", "KLIFS", "GPCRdb"]

    /// **EVERY SOURCE OPENS EXPANDED.**
    ///
    /// Marc, 2026-12-03: *"the annotations panel item should be
    /// non-collapsed on load; use a small icon to indicate it is
    /// collapsible"*. It opened with the structure's own findings showing
    /// and the four databases as one line each, on the reasoning that a
    /// pending lookup has nothing to show yet — but a row that says `21
    /// of 24` and shows none of them reads as a panel that has not
    /// finished, and the gesture to open it is not discoverable from a
    /// text triangle.
    ///
    /// They are all open now, and the chevron beside each heading says it
    /// can be closed.
    public static let expandedByDefault = Set(sourceOrder)

    /// The chips grouped for the panel, in `sourceOrder`, with anything
    /// unrecognised kept at the end rather than dropped.
    public static func grouped(_ chips: [Chip]) -> [(source: String,
                                                     chips: [Chip])] {
        var bySource: [String: [Chip]] = [:]
        var order: [String] = []
        for c in chips {
            if bySource[c.source] == nil { order.append(c.source) }
            bySource[c.source, default: []].append(c)
        }
        let known = sourceOrder.filter { bySource[$0] != nil }
        let rest = order.filter { !sourceOrder.contains($0) }
        return (known + rest).map { ($0, bySource[$0] ?? []) }
    }

    /// What a folded group's header says: how many of its chips can be
    /// clicked, of how many it has.
    public static func summary(of chips: [Chip]) -> String {
        let live = chips.filter(\.isLive).count
        if chips.count == 1, let only = chips.first, !only.isLive {
            // A single inert chip IS its own summary — "(not a kinase)"
            // rather than "0 of 1", which says less.
            return only.state.note ?? "none"
        }
        return "\(live) of \(chips.count)"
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
    ///
    /// **PDB IS NO LONGER ONE OF THEM.** It is the one source in the list that
    /// needs nothing from the network: `_struct_site` is in the coordinate
    /// file, and `pdbChips` draws it live. A chip that said "PDB …" while the
    /// answer was already on disk would be waiting for a letter it had
    /// already opened.
    public static func pendingAnnotations(besides wired: Set<String> = [])
        -> [Chip] {
        annotationSources.filter { $0 != "PDB" && !wired.contains($0) }.map {
            Chip(id: $0, label: $0, count: nil, statement: nil,
                 state: .pending)
        }
    }

    /// **THE SECOND SOURCE THAT NEEDS NO NETWORK: the entry's SITE records.**
    ///
    /// `DerivedAnnotations` works a binding site out from the coordinates, by
    /// distance. `_struct_site` is what the people who solved the structure
    /// SAID it was. Those are different claims and the panel keeps them in
    /// separate rows, because a reader who cannot tell a computed contact
    /// from a deposited assertion cannot tell which one to argue with.
    ///
    /// A site generated by the PDB's own software says so in its tooltip
    /// rather than in its label: it is still the entry's claim, and crowding
    /// the capsule with provenance would make the panel unreadable before it
    /// made it honest.
    public static func pdbChips(_ sites: [DepositedSite],
                                in s: Structure) -> [Chip] {
        guard !sites.isEmpty else {
            // **ABSENT, NOT PENDING.** A structure with no SITE records is
            // answered, and a chip that waits forever for an answer the file
            // already gave is the silence R2 forbids.
            return [Chip(id: "PDB", label: "PDB", count: nil,
                         state: .absent("(no site records)"))]
        }
        var chips = [Chip(id: "PDB", label: "PDB",
                          count: sites.count,
                          residues: ResiduePhrase.observed(
                              sites.flatMap(\.residues), in: s),
                          state: .ready)]
        for site in sites {
            let residues = ResiduePhrase.observed(site.residues, in: s)
            chips.append(Chip(id: "PDB.\(site.id)",
                              label: site.label,
                              count: nil,
                              residues: residues,
                              state: residues.isEmpty
                                     ? .absent("(not modelled)") : .ready))
        }
        return chips
    }

    /// **UNIPROT'S FEATURES, AS CHIPS ON THIS MODEL'S RESIDUES.**
    ///
    /// The first source in Marc's list that needs the network, keyed by the
    /// accession SIFTS gives for the chain — never by uploading a sequence.
    ///
    /// The header chip carries the accession and the entry name, so a reader
    /// can see WHICH protein the panel decided this chain is; that is the
    /// claim most worth being able to dispute, and the one a panel showing
    /// only features would hide. It also says how much of the canonical
    /// sequence this model covers, because a construct that is a third of the
    /// protein changes what every feature below it means.
    public static func uniprotChips(_ entry: UniProtEntry,
                                    mapping: SiftsMapping,
                                    in s: Structure,
                                    authorChain: String) -> [Chip] {
        let shown = entry.features.filter { shownUniProt($0) }
        // **THE SOURCE HEADER SELECTS WHAT THE SOURCE PLACED.** It carried
        // a count and no residues, so it drew INERT beside its own live
        // chips — which reads as "this one failed" rather than "this is a
        // heading". Collected as the chips are built, so the header cannot
        // claim residues the chips below it do not have.
        var everything: [String] = []
        var chips: [Chip] = []
        for (i, f) in shown.enumerated() {
            let placed = UniProtFeatures.residues(
                of: f, accession: entry.accession, mapping: mapping,
                in: s, authorChain: authorChain)
            // **PLACED AND SHOWABLE ARE DIFFERENT.** A feature can land on a
            // residue the sequence declares and the coordinates never saw —
            // β2AR's glycosylation sequons do — so the chip is drawn either
            // way and says which it is.
            let residues = ResiduePhrase.observed(placed, in: s)
            for r in residues where !everything.contains(r) {
                everything.append(r)
            }
            chips.append(Chip(id: "UniProt.\(i)",
                              label: f.label,
                              count: nil,
                              residues: residues,
                              state: residues.isEmpty
                                     ? .absent(placed.isEmpty
                                               ? "(outside this chain)"
                                               : "(not modelled)")
                                     : .ready))
        }
        return [Chip(id: "UniProt", label: "UniProt \(entry.accession)",
                     count: shown.count, residues: everything,
                     state: .ready)] + chips
    }

    /// Whether a UniProt feature belongs in the panel at all. See
    /// `UniProtFeatures.shownTypes` for why the secondary structure is not
    /// among them.
    static func shownUniProt(_ f: UniProtFeature) -> Bool {
        UniProtFeatures.shownTypes.contains(f.type)
    }

    /// **PFAM DOMAINS.** UniProt positions, so they take the SIFTS hop, and
    /// a discontinuous domain contributes all of its fragments to one chip —
    /// it is one domain, however many pieces the file splits it into.
    public static func pfamChips(_ domains: [PfamDomain],
                                 accession: String,
                                 mapping: SiftsMapping,
                                 in s: Structure,
                                 authorChain: String) -> [Chip] {
        guard !domains.isEmpty else {
            return [Chip(id: "Pfam", label: "Pfam",
                         state: .absent("(no Pfam domains)"))]
        }
        var everything: [String] = []
        var chips: [Chip] = []
        for d in domains {
            var placed: [Int] = []
            for range in d.fragments {
                let feature = UniProtFeature(type: d.type, start: range.lowerBound,
                                             end: range.upperBound, description: d.name)
                placed += UniProtFeatures.residues(
                    of: feature, accession: accession, mapping: mapping,
                    in: s, authorChain: authorChain)
            }
            let residues = ResiduePhrase.observed(placed, in: s)
            for r in residues where !everything.contains(r) {
                everything.append(r)
            }
            chips.append(Chip(id: "Pfam.\(d.accession)", label: d.label,
                              residues: residues,
                              state: residues.isEmpty
                                     ? .absent("(not in this chain)") : .ready))
        }
        return [Chip(id: "Pfam", label: "Pfam", count: domains.count,
                     residues: everything, state: .ready)] + chips
    }

    /// **THE KINASE POCKET.** KLIFS answers in AUTHOR numbering, so these
    /// residues take no hop at all — see `DomainAnnotations`.
    ///
    /// The header carries the conformation, because `DFG-in` is the first
    /// thing a kinase reader wants and it is a property of the structure
    /// rather than of any residue. Then one chip per subpocket, which is how
    /// the 85 positions are actually talked about.
    public static func klifsChips(_ structure: KlifsStructure,
                                  pocket: [KlifsPosition],
                                  in s: Structure) -> [Chip] {
        var chips = [Chip(id: "KLIFS", label: "KLIFS · \(structure.summary)",
                          count: pocket.compactMap(\.residue).count,
                          residues: ResiduePhrase.observed(
                              residueIndices(pocket.compactMap(\.residue),
                                             chain: structure.chain, in: s),
                              in: s),
                          state: .ready)]
        var order: [String] = []
        var byRegion: [String: [Int]] = [:]
        for p in pocket {
            guard let n = p.residue else { continue }
            if byRegion[p.region] == nil { order.append(p.region) }
            byRegion[p.region, default: []].append(n)
        }
        for region in order {
            let residues = ResiduePhrase.observed(
                residueIndices(byRegion[region] ?? [],
                               chain: structure.chain, in: s), in: s)
            chips.append(Chip(id: "KLIFS.\(region)", label: region,
                              count: byRegion[region]?.count,
                              residues: residues,
                              state: residues.isEmpty
                                     ? .absent("(not modelled)") : .ready))
        }
        return chips
    }

    /// **THE RESIDUES THAT GET A MARKER RATHER THAN A STRIPE.**
    ///
    /// Marc, 2026-12-05, `what-gets-a-colour = regions-only`: scattered
    /// sites *"get a marker on those residues and a chip, so they are
    /// findable without pretending to be a segment."* This is the chip
    /// half of that sentence.
    ///
    /// It takes `MotifRegions.Split.sites`, so the panel is reading the
    /// same split the figure was coloured from and cannot disagree with it
    /// about which residue is which. One chip per name, commonest first,
    /// and nothing at all when the winning source gave no strays — which
    /// is every GPCR, because GPCRdb answers in segments only.
    public static func siteChips(_ sites: [Int: String], source: String,
                                 in s: Structure) -> [Chip] {
        guard !sites.isEmpty else { return [] }
        var byName: [String: [Int]] = [:]
        for (index, name) in sites { byName[name, default: []].append(index) }
        var chips = [Chip(
            id: "\(source).sites",
            label: "\(source) sites · marked, not coloured",
            count: sites.count, state: .ready)]
        // Commonest first, then by name: a panel that reorders itself
        // between two loads of the same entry is not a record of anything.
        for name in byName.keys.sorted(by: {
            let (a, b) = (byName[$0]!.count, byName[$1]!.count)
            return a == b ? $0 < $1 : a > b
        }) {
            let indices = byName[name]!.sorted()
            chips.append(Chip(id: "\(source).site.\(name)", label: name,
                              count: indices.count,
                              residues: ResiduePhrase.observed(indices, in: s),
                              state: .ready))
        }
        return chips
    }

    /// **THE ROW FOR A SOURCE THAT IS NOT A DATABASE.**
    ///
    /// `FamilyMotifs` assigns the G boxes and the IMGT CDRs from the
    /// sequence at load. On 1N8Z that coloured the figure and titled the
    /// legend `Fv (IMGT)` — and this panel showed four pending database
    /// headers and nothing for the source that had answered. Built, and
    /// wired on one path only: the defect the whole annotations task was
    /// opened to fix, reproduced one surface further along.
    ///
    /// It reads `Structure.motifs` and `Structure.motifSource` rather than
    /// taking an assignment, because for these two families the structure
    /// IS where the answer lives — there was no fetch to carry it from, and
    /// a parameter would invite the app to pass something else.
    ///
    /// **NOTHING WHEN A DATABASE WON.** `ComputedFamilies.isComputed` is
    /// the whole guard: with `KLIFS` in `motifSource` this returns `[]` and
    /// `klifsChips` draws that row, so no load can show two headers for one
    /// assignment.
    ///
    /// The header says where the answer came from instead of a count,
    /// because a reader who sees `Fv (IMGT)` in a column with `Pfam` and
    /// `UniProt` will assume IMGT was asked. It was not.
    /// **SITES AS WELL AS REGIONS, because the engine already reads both
    /// and a panel that reads one of the two is the defect this row was
    /// written to close.**
    ///
    /// `MotifRegions.split` sends a named residue to `sites` when it is
    /// not part of a run of three, and `SelectionEngine` resolves a motif
    /// name against `motifs` merged with `sites` for exactly that reason.
    /// This function read `motifs` alone. Every family that existed when
    /// it was written answers in runs, so it was right on all four of
    /// them — and the fifth, whose whole answer is three residues a
    /// hundred positions apart, would have been selectable, colourable,
    /// nameable in prose, and INVISIBLE in the panel that exists to say
    /// which source answered.
    ///
    /// That is this project's commonest defect, caught this once before
    /// the code that would have exposed it was written rather than after.
    /// `motifs` wins a residue both name, the same way the engine breaks
    /// the same tie: a region is the better answer where one exists.
    public static func computedFamilyChips(in s: Structure) -> [Chip] {
        guard let source = s.motifSource,
              ComputedFamilies.isComputed(source)
        else { return [] }
        // Regions AND sites: a triad is three residues that are not
        // adjacent, so `MotifRegions.split` files it under `sites` and a
        // panel reading `motifs` alone shows no row for it. One property
        // says so now — this was the third place rebuilding the same
        // merge, and `Structure.assignedMotifs` records what the other
        // two cost.
        let assigned = s.assignedMotifs
        guard !assigned.isEmpty else { return [] }
        var byName: [String: [Int]] = [:]
        for (index, name) in assigned { byName[name, default: []].append(index) }
        var chips = [Chip(
            id: "\(source)",
            label: "\(source) · "
                   + (ComputedFamilies.provenance(source) ?? "computed"),
            count: byName.count, state: .ready, source: source)]
        // By first residue, not by size: these are consecutive stretches of
        // one chain and a panel that listed CDR-H3 before CDR-H1 would be
        // ordering a sequence by how long its pieces are.
        for name in byName.keys.sorted(by: {
            let (a, b) = (byName[$0]!.min() ?? 0, byName[$1]!.min() ?? 0)
            return a == b ? $0 < $1 : a < b
        }) {
            let indices = byName[name]!.sorted()
            chips.append(Chip(id: "\(source).\(name)", label: name,
                              count: indices.count,
                              residues: ResiduePhrase.observed(indices, in: s),
                              state: .ready, source: source))
        }
        return chips
    }

    /// Author numbers to residue indices, for the one source that gives them.
    static func residueIndices(_ numbers: [Int], chain: String,
                               in s: Structure) -> [Int] {
        var wanted = Set(numbers)
        var out: [Int] = []
        for (i, r) in s.residues.enumerated() {
            guard let n = r.authSeqID, wanted.contains(n),
                  r.chainIndex >= 0, r.chainIndex < s.chains.count,
                  s.chains[Int(r.chainIndex)].authAsymID == chain else { continue }
            out.append(i)
            wanted.remove(n)
        }
        return out
    }

    /// **GPCRdb's SEGMENTS.** UniProt positions, so they take the hop. One
    /// chip per transmembrane helix and loop, which is the unit a GPCR
    /// reader names — `TM3`, `ECL2`, `H8`.
    /// **RESIDUE INDEX → TRANSMEMBRANE SEGMENT, for the figure.**
    ///
    /// Marc, 2026-12-03: *"do the same for GPCRs using GPCRdb for TM
    /// helices"*. The segments were turned into chips and dropped.
    ///
    /// It walks the same segments and calls the same
    /// `UniProtFeatures.residues` the chips do, so the one mapping rule —
    /// GPCRdb's UniProt numbering onto this model's residues — is written
    /// once. A second copy of that rule is a rule that would be repaired
    /// once, and the panel and the figure would then disagree about which
    /// residue is in TM3.
    public static func gpcrdbMotifs(_ residues: [GPCRdbResidue],
                                    accession: String,
                                    mapping: SiftsMapping,
                                    in s: Structure,
                                    authorChain: String) -> [Int: String] {
        var out: [Int: String] = [:]
        for (name, positions) in GPCRdb.segments(residues) {
            for p in positions {
                let one = UniProtFeature(type: name, start: p, end: p,
                                         description: name)
                for index in UniProtFeatures.residues(
                    of: one, accession: accession, mapping: mapping,
                    in: s, authorChain: authorChain) {
                    out[index] = name
                }
            }
        }
        return out
    }

    public static func gpcrdbChips(_ residues: [GPCRdbResidue],
                                   accession: String,
                                   mapping: SiftsMapping,
                                   in s: Structure,
                                   authorChain: String) -> [Chip] {
        let segments = GPCRdb.segments(residues)
        guard !segments.isEmpty else {
            return [Chip(id: "GPCRdb", label: "GPCRdb",
                         state: .absent("(not a GPCR)"))]
        }
        var everything: [String] = []
        var chips: [Chip] = []
        for (name, positions) in segments {
            var placed: [Int] = []
            for p in positions {
                let one = UniProtFeature(type: name, start: p, end: p,
                                         description: name)
                placed += UniProtFeatures.residues(
                    of: one, accession: accession, mapping: mapping,
                    in: s, authorChain: authorChain)
            }
            let here = ResiduePhrase.observed(placed, in: s)
            for r in here where !everything.contains(r) { everything.append(r) }
            chips.append(Chip(id: "GPCRdb.\(name)", label: name,
                              count: positions.count, residues: here,
                              state: here.isEmpty
                                     ? .absent("(not modelled)") : .ready))
        }
        return [Chip(id: "GPCRdb", label: "GPCRdb", count: segments.count,
                     residues: everything, state: .ready)] + chips
    }

    /// What a UniProt chip's tooltip says: the feature's own words, and the
    /// positions IN UNIPROT NUMBERING, labelled as such. A reader comparing
    /// the panel against the UniProt page needs the number the page uses, and
    /// it is not the number on the ruler.
    public static func note(for f: UniProtFeature, accession: String) -> String {
        var parts = [f.type]
        if !f.description.isEmpty { parts.append(f.description) }
        if let l = f.ligand, !l.isEmpty { parts.append("ligand \(l)") }
        parts.append(f.start == f.end
                     ? "\(accession) position \(f.start)"
                     : "\(accession) positions \(f.start)–\(f.end)")
        return parts.joined(separator: " · ")
    }

    /// What a deposited site's tooltip says: who claimed it, how many
    /// residues it declared, and how many of them are not in this model.
    ///
    /// The last of those is the one that matters. A SITE record can name a
    /// residue in a symmetry copy or in a chain nobody modelled, and a chip
    /// that showed three of four residues without saying so would be quietly
    /// wrong about the site's size.
    public static func note(for site: DepositedSite) -> String {
        var parts: [String] = []
        parts.append(site.isComputed
                     ? "generated by the PDB's software"
                     : "stated by the depositor")
        if let n = site.declaredCount {
            parts.append("\(n) residue\(n == 1 ? "" : "s") declared")
        }
        if site.missing > 0 {
            parts.append("\(site.missing) not in this model")
        }
        if let d = site.details, d != site.label { parts.append(d) }
        return parts.joined(separator: " · ")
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
    /// **TWO ROWS OF CHIPS: a kind, then each site inside it.**
    ///
    /// The kind chip opens every residue of that kind at once; the site
    /// chips open one site each, so a reader can walk the four metal sites
    /// of a structure one at a time instead of lighting all four together.
    /// That is what the sequence ruler gives a reader over a residue range,
    /// in a panel, over sites.
    ///
    /// Every chip's residues come from the annotation's OWN residue indices
    /// through `ResiduePhrase` — never from a noun guessed at §5's
    /// vocabulary. See `Chip`.
    public static func structureChips(_ sites: [DerivedAnnotation],
                                      in s: Structure) -> [Chip] {
        var chips: [Chip] = []
        for kind in DerivedAnnotation.Kind.allCases {
            let ofKind = sites.filter { $0.kind == kind }
            guard !ofKind.isEmpty else { continue }
            // `counted` is the house-style name: the margin once printed
            // "3 ligandContact · 2 metalSite", a raw identifier leaking into
            // the one surface the style governs most strictly.
            // **OBSERVED ONLY.** A residue the sequence declares and the
            // coordinates never saw cannot be drawn and selects nothing;
            // see `ResiduePhrase.observed`.
            let every = ResiduePhrase.observed(
                ofKind.flatMap(\.residues), in: s)
            chips.append(Chip(id: "structure.\(kind)",
                              label: kind.counted(ofKind.count),
                              count: ofKind.count,
                              residues: every,
                              state: every.isEmpty
                                     ? .absent("(not modelled)") : .ready))
            // One chip per site, but only where there is more than one to
            // tell apart: a lone disulphide named twice is noise.
            guard ofKind.count > 1 else { continue }
            // **TWO CHIPS CALLED "Mn site" ARE ONE CHIP, TWICE.** 1ATP has
            // two manganese sites and `DerivedAnnotation` names both after
            // the element, so the panel offered a reader two identical
            // capsules and no way to know which was which until they
            // clicked. Where the labels of a kind collide, the site's own
            // residue number joins the label — and only there, because
            // `SEP197 197` is worse than `SEP197`.
            var times: [String: Int] = [:]
            for a in ofKind { times[a.label, default: 0] += 1 }
            for (i, a) in ofKind.enumerated() {
                let residues = ResiduePhrase.observed(a.residues, in: s)
                var label = a.label
                if times[a.label, default: 0] > 1,
                   let first = a.residues.first,
                   first >= 0, first < s.residues.count,
                   let n = s.residues[first].authSeqID {
                    label += " \(n)"
                }
                // **A SITE WITH NO ATOMS IS STILL DRAWN, AND SAYS SO.**
                // Dropping it would make the kind chip count four sites and
                // the panel show three, which is the quiet kind of wrong.
                chips.append(Chip(id: "structure.\(kind).\(i)",
                                  label: label,
                                  count: nil,
                                  residues: residues,
                                  state: residues.isEmpty
                                         ? .absent("(not modelled)")
                                         : .ready))
            }
        }
        return chips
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
        /// The residues clicking it opens, as phrases §5 resolves — the
        /// sequence ruler's own sentences, so a ligand row puts the ligand
        /// on the canvas in sticks exactly as clicking its residues would.
        ///
        /// **EMPTY FOR A WHOLE CHAIN, DELIBERATELY.** Opening 350 residues
        /// as sticks is not what a reader asking "what is chain A" wants to
        /// see; a chain row selects the chain through the sentence below and
        /// leaves the cartoon alone.
        public let residues: [String]
        /// The sentence that selects what this row names, when there is one.
        public let statement: String?

        public init(label: String, value: String,
                    residues: [String] = [], statement: String? = nil) {
            self.label = label
            self.value = value
            self.residues = residues
            self.statement = statement
        }

        /// Whether clicking it reaches the structure at all.
        public var isLive: Bool { !residues.isEmpty || statement != nil }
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
        // The residue indices behind each bucket, so a row can OPEN what it
        // names rather than hope the grammar has a noun for it.
        var ligandAt: [Int] = []
        var cofactorAt: [Int] = []
        var additiveAt: [Int] = []
        var waters = 0
        for (i, r) in s.residues.enumerated()
        where s.entities[r.entityID]?.type != .polymer {
            let id = r.compID.uppercased()
            if id == "HOH" || id == "DOD" || id == "WAT" {
                waters += 1
            } else if Cofactors.cofactorClass(of: id) != nil {
                cofactors[id, default: 0] += 1
                cofactorAt.append(i)
            } else if ModelHonesty.additives.contains(id) {
                additives[id, default: 0] += 1
                additiveAt.append(i)
            } else {
                ligands[id, default: 0] += 1
                ligandAt.append(i)
            }
        }
        func row(_ label: String, _ counts: [String: Int],
                 _ at: [Int], _ phrase: String) -> Row? {
            guard !counts.isEmpty else { return nil }
            let text = counts.keys.sorted().map { id -> String in
                let n = counts[id] ?? 0
                return n > 1 ? "\(id) × \(n)" : id
            }.joined(separator: ", ")
            return Row(label: label, value: text,
                       residues: ResiduePhrase.observed(at, in: s),
                       statement: phrase)
        }
        var rows: [Row] = []
        if let r = row("ligand", ligands, ligandAt, "select the ligand") {
            rows.append(r)
        }
        if let r = row("co-factor", cofactors, cofactorAt,
                       "select the cofactor") { rows.append(r) }
        // **NAMED AS WHAT IT IS.** `ModelHonesty` says it straight:
        // "crystallisation chemistry, not a ligand of interest".
        if let r = row("crystallisation", additives, additiveAt,
                       "select " + (additives.keys.sorted().first ?? "")) {
            rows.append(r)
        }
        // **THE WATERS ARE SELECTED, NOT OPENED.** There are three hundred of
        // them in a good crystal structure and sticks on all of them is a
        // white hedge where the figure was.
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
