// NounPhrase -> Selection.
//
// The engine is the only place that turns parsed grammar into atom indices, so
// it is also the only place that decides granularity. That decision is made by
// the NOUN, which is the whole point of `GRAMMAR.md` §5: `atoms within 4 Å of
// ATP` is a set of atoms, `residues within 4 Å of ATP` is a set of residues,
// and the user picks which by saying which. PyMOL makes you remember `byres`.
//
// Filters compose by implicit AND (`GRAMMAR.md` §5.2) and each may be negated
// on its own. Nested booleans are not expressible, so there is no tree to walk
// here — just a fold over a list.

import Foundation
import GAWPGrammar

public enum SelectionError: Error, CustomStringConvertible, Equatable {
    case unsupportedEntity(String)
    case unsupportedFilter(String)
    /// `the equivalent residue of X` resolved, and its atoms belong to X.
    ///
    /// Its own case rather than `needsResolver`, because that one appends
    /// "is a vague term (GRAMMAR.md §6) and GAWP has no resolver for it" —
    /// and this is the opposite of a vague term: §5.1 specifies it exactly,
    /// GAWP computed it, and the obstacle is where the answer LIVES.
    /// Borrowing the nearest error wrapped a precise message in a false one.
    case resultInAnotherStructure(String)
    /// The filter is understood but no map is loaded.
    ///
    /// Distinct from `unsupportedFilter` because the two need different
    /// answers from the user: one means "GAWP cannot do this", the other
    /// means "load a map". Collapsing them would send someone looking for a
    /// missing feature that is already built.
    case needsDensityMap(String)
    /// **A FILTER THAT NEEDS THE CRYSTAL, asked of a file that has none.**
    ///
    /// Distinct from `needsDensityMap` only in what is missing, and kept
    /// apart for the same reason: an empty selection here would read as
    /// "no residue is at a crystal contact", which is a statement about a
    /// crystal rather than about the file — and false of every structure
    /// that was ever in one. A predicted model, an NMR ensemble and a
    /// stripped file all land here.
    case needsCrystalSymmetry(String, because: String)
    /// A `GRAMMAR.md` §6 vague term with no resolver behind it.
    ///
    /// Distinct from `unresolvedReference` because the two say opposite
    /// things. "Nothing in this structure is called 'the catalytic triad'" is
    /// false about every kinase ever deposited; the truth is that GAWP has no
    /// detector for one. Telling a user their structure lacks a feature it
    /// plainly has is worse than saying nothing.
    case needsResolver(String)
    /// **A TERM WITH A RESOLVER THAT COULD NOT RESOLVE IT HERE.**
    ///
    /// Distinct from `needsResolver`, and the first version of the cofactor
    /// work used that case and was wrong out loud: it told the user *"'the
    /// cofactor' is a vague term and GAWP has no resolver for it yet. It is
    /// not that this structure lacks one"* — when GAWP now HAS the resolver
    /// and the structure does lack one. Both halves false, in a sentence
    /// written to stop exactly that kind of falsehood.
    ///
    /// The message is passed through verbatim, as `resultInAnotherStructure`
    /// is: it is built where the facts are, and wrapping a precise sentence
    /// in a general one is how it becomes imprecise.
    case couldNotResolveHere(String)
    case unresolvedReference(String)
    case propertyNotLoaded(String)
    case malformedOperand(filter: String, operand: String)
    /// The noun names something that is not made of atoms.
    ///
    /// **THE REASON TRAVELS WITH IT.** This said "is a volume" for every
    /// such noun, which was true while `the map` was the only one — and
    /// became a plausible wrong answer the moment `the ramachandran` joined
    /// it, because the app then told a crystallographer that a φ/ψ plot is a
    /// volume drawn by the volume renderer. Found by sweeping every `Entity`
    /// case through the engine rather than by anyone hitting it.
    case notAnAtomSelection(String, because: String)

    /// **A MOTIF THIS STRUCTURE HAS, THAT NOBODY ASKED A DATABASE FOR.**
    ///
    /// The DFG motif of a kinase opened with no network is not a motif the
    /// structure lacks: it is a motif GAWP did not fetch. Answering
    /// `nothing in this structure is called 'the DFG motif'` denies a thing
    /// that is there, and it is the answer `gawp-cli select` gave for every
    /// one of `ANNOTATION.md` §2's four examples until 2026-12-06.
    case needsAnnotationSource(String, source: String)

    /// **A REGION THIS STRUCTURE HAS THAT GAWP WILL NOT GUESS THE EXTENT
    /// OF.** CDR2 is the case that forced it: IMGT gives it an anchored
    /// start and no anchored end, so its length can be assumed but not
    /// read, and the assumption is wrong by two residues on one antibody
    /// and by seven on the next. Drawing it anyway would put a loop in the
    /// wrong place in a published figure, which is R2's plausible wrong
    /// answer at its most expensive.
    case cannotBePlaced(String, because: String)

    public var description: String {
        switch self {
        case .notAnAtomSelection(let e, let because):
            "'\(e)' is not an atom selection: \(because)"
        case .unsupportedEntity(let e):
            "'\(e)' needs data GAWP has not computed yet"
        case .unsupportedFilter(let f):
            "the filter '\(f)' needs data GAWP has not computed yet"
        case .couldNotResolveHere(let m):
            m
        case .resultInAnotherStructure(let m):
            // Passed through verbatim: the message is built where the facts
            // are, and wrapping it in a sentence of its own is how a precise
            // message becomes a vague one.
            m
        case .needsResolver(let t):
            "'\(t)' is a vague term (GRAMMAR.md §6) and GAWP has no resolver "
            + "for it yet. It is not that this structure lacks one — it is "
            + "that nothing here can find it. §6 requires such a term to "
            + "resolve ONCE and freeze its answer into the script, so a "
            + "guess would be frozen into a published figure."
        case .needsCrystalSymmetry(let f, let because):
            "'\(f)' needs the crystal — a unit cell and a space group — and "
            + "\(because). GAWP will not answer it from the coordinates "
            + "alone: without the lattice there are no neighbouring copies "
            + "to be in contact with, and an empty answer would read as "
            + "'no residue touches a neighbour', which is a claim about a "
            + "crystal this file does not describe."
        case .needsAnnotationSource(let n, let source):
            "'\(n)' is named by \(source), and no \(source) annotation is "
            + "loaded for this structure. That is not the same as this "
            + "structure not having one: GAWP has not asked. Open it in the "
            + "app, where the annotation fetch runs on load, or name the "
            + "residues directly in author numbering."
        case .cannotBePlaced(let n, let because):
            "GAWP will not place '\(n)' in this structure. \(because)"
        case .needsDensityMap(let f):
            "'\(f)' needs a density map, and none is loaded. "
            + "Load one with `load <file>.ccp4` — GAWP will not answer this "
            + "from the coordinates alone, because the answer would be about "
            + "the model rather than the evidence for it."
        case .unresolvedReference(let r):
            "nothing in this structure is called '\(r)'"
        case .propertyNotLoaded(let p):
            "this structure carries no \(p) values"
        case .malformedOperand(let f, let o):
            "filter '\(f)' got an operand it cannot read: '\(o)'"
        }
    }
}

/// **THE TWO ANSWERS, AND WHICH COPY GAVE EACH.**
///
/// `SYMMETRY_MAPS.md` §1.5's first question is "is this interface real?",
/// and an answer a figure legend can cite has to name its reason: a bare
/// selection says *these residues* without saying *because symop 7 makes
/// the tetramer the depositor declared*. The mate names are the renderer's
/// own — the same strings `show the symmetry mates` labels copies with —
/// so the sentence and the picture point at one object.
public struct NeighbourContacts: Sendable {
    /// Residues touching a copy the biological assembly does NOT generate.
    public let crystal: Selection
    /// Residues touching one it does.
    public let biological: Selection
    /// Those copies, by name.
    public let biologicalMates: [String]
    public let crystalMates: [String]
}

public struct SelectionEngine {
    public let structure: Structure
    /// Named selections from `call that X` (`GRAMMAR.md` §4).
    public var named: [String: Selection]

    /// **A NAME ANSWERS WITH OR WITHOUT ITS ARTICLE.** `call the selection
    /// kinase` is written down as `call the selection the kinase` — the
    /// canonical form gives a bare lower-case name its article — so the
    /// name was bound as `the kinase`, and `colour kinase in red`, the
    /// author's own word for it, found nothing. The lookup dropped an
    /// article and never added one. A name is one name either way.
    public func bound(_ name: String) -> Selection? {
        let lower = name.lowercased()
        if let s = named[lower] { return s }
        if lower.hasPrefix("the ") {
            return named[String(lower.dropFirst(4))]
        }
        return named["the " + lower]
    }
    /// The other structures in the session, and the frozen alignments between
    /// them. Absent when only one structure is loaded, in which case the §9.2
    /// comparison filters say so rather than guessing.
    public var peers: StructureSet?
    /// What this structure is called in the session, for `of X` and for the
    /// error messages the comparison filters produce.
    public var selfName: String
    /// DSSP assignment, computed once per structure and passed in rather than
    /// recomputed per query — a session issues many selections against one
    /// structure, and the assignment never changes.
    public var secondary: SecondaryStructure?

    /// Per-residue density support, when a map has been loaded.
    ///
    /// Optional for the same reason `secondary` is: the answer depends on
    /// data the structure alone does not carry. **Without a map the filter
    /// must refuse, not return an empty selection** — an empty answer to
    /// "which residues are not well supported by density" reads as "none of
    /// them", which is the most reassuring possible wrong answer and exactly
    /// what R2 forbids.
    public var densitySupport: [ResidueDensitySupport]?
    public var densityCriteria = DensitySupportCriteria()

    /// **THE DEFECT THIS EXISTS TO FIX: `densitySupport` WAS ASSIGNED IN A
    /// TEST AND NOWHERE ELSE.**
    ///
    /// Found on 2026-12-18 while surveying for RSCC. `select residues not
    /// well supported by density` is `SYMMETRY_MAPS.md` §2.4's worked
    /// example and task 4.6's acceptance criterion; it had a resolver, a
    /// refusal, criteria, a three-state answer and a test — and the only
    /// line in the repository that ever put data in the property was in
    /// `DensitySupportWiringTests`. So the sentence refused in the CLI and
    /// in the app, every time, with a message about loading a map that
    /// loading a map did not change. Built, tested and wired to nothing:
    /// this project's commonest defect, in a feature with its own spec
    /// section.
    ///
    /// It reads `structure.rsccByResidue` now, which both front ends fill
    /// where their map lands — so the selection and `colour by RSCC` are
    /// two views of ONE correlation rather than two that could disagree.
    /// An explicitly assigned `densitySupport` still wins, because a caller
    /// that computed its own with different criteria meant them.
    var effectiveDensitySupport: [ResidueDensitySupport]? {
        if let d = densitySupport { return d }
        guard let r = structure.rsccByResidue, !r.isEmpty else { return nil }
        // Every residue in that dictionary passed `isReliable` on the way
        // in — `rsccByResidue` keeps only those — so the sample count is
        // recorded as the threshold it is known to have met rather than
        // invented. `wellSupported` reads both.
        return r.map { ResidueDensitySupport(
            residueIndex: $0.key, rscc: $0.value,
            sampleCount: densityCriteria.minimumSamples, isReliable: true) }
    }
    /// Solvent accessibility, likewise computed once. Costlier than DSSP, so a
    /// session should hold it rather than let each query rebuild it.
    public var sasa: SASA?
    /// Grid cell size, and so the largest distance a single query may use.
    private let gridCutoff: Float = 12.0
    private let grid: NeighbourGrid

    /// **WHAT THE SCRIPT HAS LEFT IN THE FIGURE, at the point this engine
    /// resolves for** — the atoms no `hide` has taken out, or a later
    /// `show` has put back. Marc, 2026-12-31 (“Do them all”): `select the
    /// visible atoms`, ChimeraX's `@@display`, PyMOL's `visible`.
    ///
    /// The engine reads a structure and nothing else, and what is on show
    /// is a fact about the SCRIPT. So whoever resolves a statement hands
    /// the answer in; nil means nobody did, and a phrase that asks is
    /// refused by name rather than answered with every atom or with none.
    /// `SceneState.onShow` computes it, by the walk the scene builder
    /// does.
    public var onShow: Selection? = SelectionEngine.ambientOnShow

    /// **THE SAME ANSWER, FOR A VERB THAT BUILDS ITS OWN ENGINES.**
    /// `measure` and `compute` resolve their operands several calls deep,
    /// each with a bare engine, and know nothing of the script. Rather
    /// than thread a parameter through every one of them, the caller that
    /// does know sets this for the length of the call —
    /// `SceneState.answering(_:in:_:)` — and an engine made inside it
    /// starts with the answer. Task-local, so it cannot leak into another
    /// statement or another thread.
    @TaskLocal public static var ambientOnShow: Selection?

    /// Whether a name asks about visibility, and what it asks. `the
    /// visible atoms`, `visible`, `the displayed residues`, `the hidden
    /// atoms`.
    public static func visibility(_ lower: String)
        -> (hidden: Bool, wholeResidues: Bool)? {
        var words = lower.split(separator: " ").map(String.init)
        while let w = words.first, ["the", "all", "any"].contains(w) {
            words.removeFirst()
        }
        guard let first = words.first else { return nil }
        let hidden: Bool
        switch first {
        case "visible", "displayed", "shown": hidden = false
        case "hidden", "undisplayed", "invisible": hidden = true
        default: return nil
        }
        switch words.dropFirst().joined(separator: " ") {
        case "", "atoms", "atom": return (hidden, false)
        case "residues", "residue": return (hidden, true)
        default: return nil
        }
    }

    /// Whether a phrase mentions visibility anywhere in it — the cheap
    /// test a caller makes before paying for `onShow`.
    public static func mentionsVisibility(_ phrase: String) -> Bool {
        let low = phrase.lowercased()
        return ["visible", "displayed", "shown", "hidden", "undisplayed",
                "invisible"].contains(where: low.contains)
    }

    public init(structure: Structure, named: [String: Selection] = [:],
                peers: StructureSet? = nil, selfName: String? = nil,
                secondary: SecondaryStructure? = nil, sasa: SASA? = nil) {
        self.structure = structure
        self.named = named
        self.peers = peers
        self.selfName = selfName ?? structure.id
        self.secondary = secondary
        self.grid = NeighbourGrid(x: structure.atoms.x, y: structure.atoms.y,
                                  z: structure.atoms.z,
                                  atoms: Array(0..<structure.atomCount),
                                  cellSize: gridCutoff)
    }

    // MARK: - entry

    public func resolve(_ np: NounPhrase) throws -> Selection {
        var base = try baseSet(np.entity)
        let granular = Self.isResidueGranular(np.entity)

        // An explicit list is a union of names: `chains A and B`.
        if !np.list.isEmpty {
            var union = Selection(universe: structure.atomCount)
            for name in np.list {
                union = union.union(try reference(name, hint: np.entity))
            }
            base = base.intersection(union)
        }

        for f in np.filters {
            let pass = try apply(f, to: base, granular: granular,
                                 of: np.entity)
            base = f.negated ? base.subtracting(pass) : base.intersection(pass)
        }

        // `the top 5 residues by B-factor` — THE COUNT WAS DROPPED.
        //
        // `CountSpec` has carried the superlative and the number since Phase
        // 1, and this resolver never read it: the phrase selected **all 134
        // residues of ubiquitin**, silently. A selection that returns
        // everything when asked for five is the plausible-wrong-answer R2
        // forbids, and the worst shape of it — a caller has no way to tell.
        //
        // §6 lists superlatives among the VAGUE TERMS requiring resolvers, so
        // without a ranking property this refuses rather than guessing which
        // five.
        //
        // **`the first residue of chain I` SELECTED ALL OF CHAIN I —
        // 2026-12-31.** The fix above read the count only when a NUMBER was
        // written, so a superlative on its own fell through to `return
        // base`: 171 atoms for one residue, the same plausible wrong answer
        // with the number left off. `the first` and `the last` with no
        // number are one.
        //
        // **AND `the first 10 residues` NEEDS NO PROPERTY.** It was refused
        // as vague, and it is the least vague phrase in the list: residues
        // have an order, the one the file gives them. With a property
        // (`the first 5 residues by B-factor`) it is still a ranking.
        if let count = np.count {
            let inSequence = rankingProperty == nil
                && (count.superlative == "the first"
                    || count.superlative == "the last")
                && (np.entity == .residues || np.entity == .atoms
                    || np.entity == .chains)
            let n = count.number
                ?? ((inSequence || (rankingProperty != nil
                                    && count.superlative != nil)) ? 1 : 0)
            if n > 0 {
                // **`the first atom of each residue`**, 2026-12-31: the
                // first, in every one of them. The filter that names the
                // group passes everything (see `reference`), and the count
                // is taken within each.
                if inSequence, np.entity != .chains,
                   let group = np.filters.lazy
                    .flatMap(\.operands)
                    .compactMap({ Self.eachOf[$0.lowercased()] }).first,
                   !(np.entity == .residues && group == .residues) {
                    return inEach(group, base, take: n, of: np.entity,
                                  fromTheEnd: count.superlative == "the last")
                }
                if inSequence {
                    return inFileOrder(base, take: n, of: np.entity,
                                       fromTheEnd:
                                        count.superlative == "the last")
                }
                guard let property = rankingProperty else {
                    throw SelectionError.needsResolver(
                        "\(count.superlative ?? "the top") \(n)")
                }
                return try ranked(base, take: n, by: property,
                                  granular: granular)
            }
        }
        return base
    }

    /// The first or last `n` atoms, residues or chains of `base`, in the
    /// order the file lists them.
    ///
    /// Residues are counted as DISTINCT residues — chain, author number,
    /// insertion code — for the reason `ranked` gives: an ensemble has one
    /// entry per model for each, and `the first 10 residues` of 1D3Z must
    /// not be residue 1 ten times. Every copy of a chosen residue is
    /// selected, so the answer is the same residues in every model.
    /// The names that mean “within every one of these”, and what the
    /// one is. `the first atom of each residue`, `the last residue in
    /// every chain`.
    static let eachOf: [String: Entity] = [
        "each residue": .residues, "every residue": .residues,
        "each chain": .chains, "every chain": .chains,
    ]

    /// The first (or last) `n` atoms or residues of `base` within each
    /// residue or chain, in the order the file has them.
    private func inEach(_ group: Entity, _ base: Selection, take n: Int,
                        of entity: Entity, fromTheEnd: Bool) -> Selection {
        let s = structure
        func residue(_ atom: Int) -> Int { Int(s.atoms.residueIndex[atom]) }
        // **A CHAIN IS WHAT `chain E` MEANS: the author's.** The file
        // splits chain E of 1ATP into five — the protein, two ions, the
        // ATP and the water — and grouping on those made `the last 2
        // atoms of every chain` twelve atoms of a structure with two
        // chains. Each of the file's pieces is keyed to the first piece
        // carrying the same author name.
        var firstWithName: [String: Int] = [:]
        let authorChain: [Int] = s.chains.indices.map { c in
            let name = s.chains[c].authAsymID
            if let first = firstWithName[name] { return first }
            firstWithName[name] = c
            return c
        }
        func groupKey(_ atom: Int) -> Int {
            let r = residue(atom)
            guard group == .chains, r >= 0, r < s.residues.count
            else { return r }
            let c = s.residues[r].chainIndex
            return c >= 0 && c < authorChain.count ? authorChain[c] : c
        }
        // Per group, the units in file order: atoms, or residues.
        var units: [Int: [Int]] = [:]
        var seen: [Int: Set<Int>] = [:]
        for a in base.atomIndices {
            let g = groupKey(a)
            let unit = entity == .residues ? residue(a) : a
            if seen[g, default: []].insert(unit).inserted {
                units[g, default: []].append(unit)
            }
        }
        var keep: [Int: Set<Int>] = [:]
        for (g, list) in units {
            keep[g] = Set(fromTheEnd ? list.suffix(n) : list.prefix(n))
        }
        return s.selection { a in
            guard base.contains(a) else { return false }
            let unit = entity == .residues ? residue(a) : a
            return keep[groupKey(a)]?.contains(unit) ?? false
        }
    }

    private func inFileOrder(_ base: Selection, take n: Int, of entity: Entity,
                             fromTheEnd: Bool) -> Selection {
        let s = structure
        var atoms = Array(base.atomIndices)
        // **THE LAST RESIDUE OF A CHAIN IS NOT ITS LAST WATER.** A chain's
        // waters and ligands carry its letter and follow it in the file, so
        // the first cut answered `the last residue of chain I` with one
        // oxygen. Where the selection holds residues of a polymer — the
        // ones mmCIF numbers along the sequence — only those are counted.
        // A file that numbers none (a PDB file read without SEQRES) is
        // counted whole, as before.
        if entity == .residues {
            let polymer = atoms.filter { a in
                let r = Int(s.atoms.residueIndex[a])
                return r >= 0 && r < s.residues.count
                    && s.residues[r].labelSeqID != nil
            }
            if !polymer.isEmpty { atoms = polymer }
        }
        let counted = Set(atoms)
        if entity == .atoms {
            let keep = Set(fromTheEnd ? atoms.suffix(n) : atoms.prefix(n))
            return s.selection { keep.contains($0) }
        }
        func key(_ atom: Int) -> String? {
            let r = Int(s.atoms.residueIndex[atom])
            guard r >= 0, r < s.residues.count else { return nil }
            let res = s.residues[r]
            let chain = res.chainIndex >= 0 && res.chainIndex < s.chains.count
                ? s.chains[res.chainIndex].authAsymID : ""
            if entity == .chains { return chain }
            return "\(chain)|\(res.authSeqID.map(String.init) ?? "?")|"
                + (res.insCode ?? "")
        }
        var order: [String] = []
        var seen = Set<String>()
        for a in atoms {
            guard let k = key(a), !seen.contains(k) else { continue }
            seen.insert(k)
            order.append(k)
        }
        let keep = Set(fromTheEnd ? order.suffix(n) : order.prefix(n))
        return s.selection { atom in
            guard counted.contains(atom), let k = key(atom)
            else { return false }
            return keep.contains(k)
        }
    }

    /// The property a superlative ranks by, from the statement's
    /// `by PROPERTY` modifier — which the engine does not otherwise see.
    public var rankingProperty: String?

    /// The top `n` by a property, as whole residues when the phrase is
    /// residue-granular.
    ///
    /// Ranked on the residue's MEAN, not its maximum: one loose atom should
    /// not carry a residue into the top five, and a reader comparing a
    /// figure against a B-factor column would find the maximum indefensible.
    private func ranked(_ base: Selection, take n: Int, by property: String,
                        granular: Bool) throws -> Selection {
        let s = structure
        // Only properties the STRUCTURE carries. ipTM and PAE belong to a
        // prediction ensemble GAWP has not loaded, and §12.3's `the top 5
        // predictions by ipTM` must say so rather than rank by something
        // else.
        let values: [Float]
        switch property.lowercased() {
        case "b-factor", "bfactor", "b factor", "plddt":
            values = s.atoms.bFactor
        case "occupancy":
            values = s.atoms.occupancy
        // THE SAME PROPERTIES THE `with` FILTER COMPUTES.
        //
        // `the top 3 residues by SASA` reported *"'SASA' is a vague term"* —
        // about a property GAWP computes from coordinates and which
        // `select residues with SASA above 50` had just started answering.
        // Two tables listing the same quantities and only one of them
        // updated: the filter learned SASA this morning and the ranking did
        // not.
        //
        // RMSF too, since an ensemble makes it real: "the five most mobile
        // residues" is the question an NMR ensemble exists to answer.
        case "sasa", "accessibility":
            values = ShrakeRupley.compute(s).perAtom
        case "rmsf":
            guard let r = RMSF.perResidue(s) else {
                throw SelectionError.resultInAnotherStructure(
                    "by RMSF: this file has \(s.modelNumbers.count) model(s), "
                    + "and a fluctuation needs at least two")
            }
            var perAtom = [Float](repeating: 0, count: s.atomCount)
            for i in 0..<s.atomCount {
                let ri = Int(s.atoms.residueIndex[i])
                if ri >= 0, ri < r.perResidue.count, let v = r.perResidue[ri] {
                    perAtom[i] = v
                }
            }
            values = perAtom
        default:
            throw SelectionError.needsResolver(property)
        }
        var byResidue: [Int: (sum: Float, count: Int)] = [:]
        for i in base.atomIndices {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, i < values.count, values[i].isFinite else { continue }
            byResidue[r, default: (0, 0)].sum += values[i]
            byResidue[r, default: (0, 0)].count += 1
        }
        // RANKED OVER DISTINCT RESIDUES, NOT OVER RESIDUE ENTRIES.
        //
        // The reader gives each model its own entries — 1D3Z has 760 for 76
        // residues — and every copy of a residue shares its value. So
        // `the top 5 residues by RMSF` returned **residue 76 five times**:
        // ubiquitin's C-terminal glycine, correctly identified as the most
        // mobile, and then counted five times over.
        //
        // The count was right and the content was wrong, which is the
        // plausible wrong answer R2 forbids — a figure would highlight one
        // residue while its caption claimed five.
        //
        // Keyed by (chain, author number, insertion code), the same identity
        // RMSF groups by. On a single-model file this is one entry per group
        // and nothing changes, which is why it stayed hidden until an
        // ensemble could be ranked at all.
        struct ResidueID: Hashable {
            let chain: String
            let seq: Int?
            let ins: String?
        }
        func identity(_ r: Int) -> ResidueID {
            let res = s.residues[r]
            let chain = res.chainIndex >= 0 && res.chainIndex < s.chains.count
                ? s.chains[res.chainIndex].authAsymID : ""
            return ResidueID(chain: chain, seq: res.authSeqID,
                             ins: res.insCode)
        }
        var byIdentity: [ResidueID: (sum: Float, count: Int)] = [:]
        for (r, v) in byResidue {
            guard r >= 0, r < s.residues.count else { continue }
            let id = identity(r)
            byIdentity[id, default: (0, 0)].sum += v.sum
            byIdentity[id, default: (0, 0)].count += v.count
        }
        let top = byIdentity
            .map { (id: $0.key, mean: $0.value.sum / Float($0.value.count)) }
            // Ties broken by residue number so the choice is STABLE: a
            // dictionary's order is not, and two runs of one script must not
            // disagree about which five residues the figure shows.
            .sorted { a, b in
                a.mean != b.mean ? a.mean > b.mean
                    : (a.id.seq ?? 0) < (b.id.seq ?? 0)
            }
            .prefix(n)
            .map(\.id)
        let keep = Set(top)
        _ = granular
        return s.selection { atom in
            let r = Int(s.atoms.residueIndex[atom])
            guard base.contains(atom), r >= 0, r < s.residues.count
            else { return false }
            return keep.contains(identity(r))
        }
    }

    /// **§6'S PROMISE, FOR THE CASE WHERE IT WAS BROKEN WORST.**
    ///
    /// *"Replay uses the frozen binding — identical figure, forever."* A
    /// script carrying
    ///
    ///     show the cofactor as sticks
    ///       -> the cofactor = ATP (frozen 2020-01-01)
    ///
    /// was REFUSED on replay — "none of ATP is on PDBe's cofactor list" —
    /// because today's resolver disagreed with the record the figure was
    /// published with. The figure still drew, but the statement did not
    /// apply, so the ATP came back as the load default's spheres instead of
    /// sticks: a published figure that is not the published figure.
    ///
    /// **THE RECORD ANSWERS ONLY WHERE THE RESOLVER REFUSES.** Marc's
    /// decision of 2026-11-28, from three options, and the narrowest: the
    /// ordinary resolution runs first and its answer is always preferred, so
    /// a figure that draws today draws identically tomorrow. The record is
    /// consulted where there is currently NO figure — which is why
    /// `ExecuteScript`'s warning, that a half-wired threading of bindings
    /// silently changes figures, cannot apply here. Nothing that works can
    /// change.
    ///
    /// The other half — whether frozen atoms are what gets DRAWN when the
    /// resolver succeeds but disagrees — is deliberately not this. The CLI
    /// reports that divergence loudly and it stays reported.
    public func resolve(_ object: ObjectPhrase,
                        honouringRecord record: String?) throws -> Selection {
        do {
            return try resolve(object)
        } catch {
            guard let record, !record.isEmpty else { throw error }
            // The range form — `E/49-55, E/57` — which `fromFrozenRanges`
            // already reads back and reports missing ranges for.
            let (ranges, _) = fromFrozenRanges(record)
            if ranges.count > 0 { return ranges }
            // The component form — `the cofactor = ATP (…)`. Three-letter
            // and shorter codes, upper case, which is what a chemical
            // component id is; the words around them are lower case prose.
            let ids = record
                .components(separatedBy: CharacterSet(charactersIn: " ,()=\n"))
                .filter { w in
                    w.count >= 2 && w.count <= 5
                        && w.allSatisfy { $0.isUppercase || $0.isNumber }
                        && w.contains(where: { $0.isLetter })
                }
            guard !ids.isEmpty else { throw error }
            let set = Set(ids)
            let sel = structure.selection {
                set.contains(structure.residue(ofAtom: $0).compID)
            }
            guard sel.count > 0 else { throw error }
            return sel
        }
    }

    public func resolve(_ object: ObjectPhrase) throws -> Selection {
        do {
            return try resolveAsSaid(object)
        } catch SelectionError.unresolvedReference(let text) {
            // **A CHAIN THE SCRIPT HAS RENAMED.** "Nothing is called
            // chain I" is true and no help to somebody whose own script
            // says `rename chain I to chain P` forty lines down.
            if let old = text.split(separator: " ").last.map(String.init),
               let now = structure.renamed(fileChain: old) {
                throw SelectionError.couldNotResolveHere(
                    "chain \(old) is chain \(now) in this script: "
                    + "`rename chain \(old) to chain \(now)` renamed it, "
                    + "and a renaming holds for the whole script, the "
                    + "lines above it included")
            }
            throw SelectionError.unresolvedReference(text)
        }
    }

    private func resolveAsSaid(_ object: ObjectPhrase) throws -> Selection {
        switch object {
        case .noun(let n): return try resolve(n)
        case .reference(let r):
            if let s = bound(r) { return s }
            return try reference(r, hint: nil)
        // **A NAME AND ITS FILTERS, since 2026-12-18.** `show CAU of 2rh1`,
        // `colour my pocket in chain A`.
        //
        // Resolved in the SAME ORDER a noun phrase is — the set first, the
        // filters narrowing it — because `resolve(_ np:)` is the behaviour
        // every other selection in the language already has, and two orders
        // for one word would be the divergence this engine exists to
        // prevent. `granular: true` for the same reason the entity default
        // is: a named selection is residues unless it is atoms, and `byres`
        // is what GAWP does not make the user say.
        case .literal(let r, let filters):
            var base: Selection
            if let s = bound(r) { base = s }
            else { base = try reference(r, hint: nil) }
            for f in filters {
                let pass = try apply(f, to: base, granular: true, of: nil)
                base = f.negated ? base.subtracting(pass)
                                 : base.intersection(pass)
            }
            return base
        // **A SMILES IS SOMETHING TO LOAD, NEVER SOMETHING TO SELECT.**
        //
        // `select smiles CCO` does not mean anything: the string names a
        // molecule to build, not atoms already on the canvas. Once it is
        // loaded it has a name like any other structure and is selected by
        // that. Saying so here rather than falling through to `reference`,
        // which would go looking for a selection called "CCO" and report
        // that there isn't one — true, and no help at all.
        case .smiles(let text):
            throw SelectionError.couldNotResolveHere(
                "\(text) is a SMILES string, which names a molecule to "
                + "load rather than something already in the figure. "
                + "`load smiles \(text)` first, then select it by name.")
        case .conjunction(let parts):
            // **THE UNION, AND EVERY PART MUST RESOLVE.**
            //
            // A conjunction whose second half names nothing is a mistake the
            // user wants to hear about: `show the ligand and the cofactor`
            // on a structure with no cofactor would otherwise draw the
            // ligand and report success, which is a figure that answers a
            // question nobody asked. So a failing part throws rather than
            // being skipped — the same rule §5's `list` already follows.
            var union = Selection(universe: structure.atomCount, atoms: [])
            for part in parts {
                union = union.union(try resolve(part))
            }
            return union
        }
    }

    // MARK: - entities

    /// Whether the noun names residues or atoms. This is what makes `byres`
    /// unnecessary in GAWP.
    static func isResidueGranular(_ e: Entity) -> Bool {
        switch e {
        case .atoms, .hydrogens, .metals: false
        default: true
        }
    }

    private func baseSet(_ entity: Entity) throws -> Selection {
        let s = structure
        switch entity {
        case .atoms, .residues, .chains:
            return Selection.all(universe: s.atomCount)

        // **A MATE IS NOT ATOMS**, which `SYMMETRY_MAPS.md` §1.2 settles:
        // instances are an orthogonal axis, so a mate is a transform plus a
        // label and never a selectable thing. `show the symmetry mates` is a
        // scene statement; selecting them is refused here by name, with the
        // count said out loud so the refusal is informative rather than
        // merely correct.
        //
        // The compiler asked this question — the switch stopped being
        // exhaustive the moment the entity existed — which is the right way
        // round: a new noun that nobody decided the meaning of cannot
        // compile.
        case .symmetryMates:
            let n = (try? SymmetryExpander.mates(of: s, within: 5).count) ?? 1
            throw SelectionError.notAnAtomSelection(
                "the symmetry mates",
                because: "they are copies of this structure placed by the "
                    + "crystal's own operators — \(max(0, n - 1)) of them "
                    + "within 5 Å — and a copy is a transform rather than "
                    + "atoms of its own. `show the symmetry mates` draws "
                    + "them; to select atoms NEAR one, say what you want of "
                    + "this copy, because that is where the atoms are.")

        case .map, .differenceMap:
            // A MAP HAS NO ATOMS. `the map` is a volume, and `show the map as
            // mesh` is handled by the volume renderer rather than the
            // selection engine — so asking this engine to resolve it is a
            // caller error, and it is reported as one.
            //
            // Returning an empty selection would be worse than throwing: an
            // empty selection is indistinguishable from "nothing matched", and
            // INTERFACE.md §0 lists exactly that silence as PyMOL tell 7.
            throw SelectionError.notAnAtomSelection(
                entity.canonical,
                because: "it is a volume, drawn by the volume renderer. "
                    + "Select the atoms you want it carved around instead.")

        case .ramachandran:
            // A PLOT HAS NO ATOMS EITHER, for the same reason and with the
            // same consequence if it returned an empty selection instead:
            // `show the ramachandran` would draw nothing and report success.
            //
            // The plot's POINTS do map back to residues, and clicking one
            // writes a `select` line — but that is the overlay turning a
            // click into a statement, not this engine resolving a noun.
            throw SelectionError.notAnAtomSelection(
                "the ramachandran",
                because: "it is a plot of φ and ψ, drawn as an overlay. "
                    + "`show the ramachandran` turns it on; clicking a point "
                    + "writes the `select` line for that residue.")

        case .unitCell:
            // **TWELVE EDGES ARE NOT ATOMS**, and the consequence of
            // returning an empty selection instead is the one this whole
            // family of rulings exists for: `show the unit cell` would
            // draw nothing and report success.
            throw SelectionError.notAnAtomSelection(
                "the unit cell",
                because: "it is the crystal's cell, drawn as twelve edges "
                    + "from a, b, c, α, β and γ. `show the unit cell` "
                    + "turns it on; `show the symmetry mates` places the "
                    + "copies inside it.")

        case .view:
            // **THE CAMERA IS NOT A SET OF ATOMS**, and the two nouns added
            // with it get the same ruling as `the map` and `the
            // ramachandran` for the same reason: an empty selection reads as
            // "nothing matched" and `colour the view red` would report
            // success having done nothing.
            //
            // `turn the view …` and `save the view as …` never reach here —
            // they are camera statements, executed by the camera — so an
            // arrival at this case means a verb was pointed at the wrong
            // noun, which is exactly what should be said out loud.
            throw SelectionError.notAnAtomSelection(
                "the view",
                because: "it is the camera. `turn the view 90 degrees about "
                    + "y` and `save the view as <name>` move and name it; "
                    + "`look at <noun>` points it at something.")

        case .session:
            // **THE SESSION IS NOT A SET OF ATOMS**, and arriving here means
            // a verb was pointed at the wrong noun — `show the session`,
            // `colour the session red`. Said out loud for the same reason as
            // `the view`: an empty selection reads as "nothing matched", and
            // the sentence would report success having done nothing.
            throw SelectionError.notAnAtomSelection(
                "the session",
                because: "it is everything you have done, which is the "
                    + "script. `save the session as <name>` writes it to a "
                    + "file; opening that file brings it back.")

        case .background:
            // **THE SUGGESTION NAMED A SENTENCE THAT LANDS BACK HERE.**
            //
            // It read "`colour the background white` sets it", and that
            // sentence produces this same refusal: the canonical form
            // carries `in`, as every other colour statement does, so what
            // works is `colour the background in white`. A refusal that
            // tells the reader to type something that does not work is the
            // plausible wrong answer R2 forbids, in the one place a user
            // has already been stopped once.
            //
            // Measured 2026-11-27: `colour the background in white` in a
            // script prints `ground white · #FFFFFF` and sets the figure's
            // ground. It is this single-line selection path that cannot
            // resolve it, because the ground is not made of atoms.
            throw SelectionError.notAnAtomSelection(
                "the background",
                because: "it is the figure's ground, not part of the "
                    + "molecule. `colour the background in white` sets it.")

        case .protein:
            return s.selection { isPolymerAminoAcid(s.residue(ofAtom: $0)) }

        case .nucleicAcid:
            return s.selection { isPolymerNucleicAcid(s.residue(ofAtom: $0)) }

        // **A NUCLEOTIDE, SPLIT BY ATOM NAME.** Marc's ruling of 2026-12-18.
        //
        // The partition is the nucleotide's own chemistry and needs no
        // judgement: the phosphate is `P` with its oxygens, the sugar is
        // the PRIMED atoms (`C1'`…`O4'` — and `C1*` in a file written in
        // the old PDB convention), and the base is everything else. So the
        // three sets are disjoint and cover the residue, which is what
        // makes `show the bases as sticks` and `hide the sugars` compose.
        //
        // **AND THE AMBIGUOUS WORD IS ANSWERED, NOT GUESSED AT.** `the
        // sugars` means the ribose here and the glycan to a
        // glycobiologist. On a structure with no nucleic acid in it at all,
        // an empty selection would be a true statement about the ribose and
        // a wrong answer to the question — so it says which word this
        // grammar gives the carbohydrate, and names the components it can
        // see.
        case .bases, .sugars:
            guard s.residues.contains(where: { isPolymerNucleicAcid($0) }) else {
                let sugars = glycanCompIDs().sorted()
                let hint = sugars.isEmpty
                    ? "This structure has no nucleic acid in it."
                    : "This structure has no nucleic acid in it — the "
                        + "sugars in it are \(sugars.joined(separator: ", "))"
                        + ", which this grammar calls `the glycans`."
                let half = entity == .bases ? "base" : "sugar"
                throw SelectionError.couldNotResolveHere(
                    "`\(entity.canonical)` is the \(half) half of a "
                    + "NUCLEOTIDE, split from the other by atom name. \(hint)")
            }
            return s.selection { a in
                let r = s.residue(ofAtom: a)
                guard isPolymerNucleicAcid(r) else { return false }
                let n = s.atomName(a)
                guard !Self.nucleotidePhosphate.contains(n) else { return false }
                let sugar = n.contains("'") || n.contains("*")
                return entity == .sugars ? sugar : !sugar
            }

        // **THE PDB'S OWN MARKING, READ OUT OF THE FILE.** `_chem_comp.type`
        // says `D-saccharide, beta linking` for NAG and `D-saccharide, alpha
        // linking` for GLC, in the entry itself — so a glycan is not
        // guessed from a list of three-letter codes that would go stale.
        //
        // Three markings, because a depositor may model one sugar three
        // ways: a BRANCHED entity (6VXX's and 2RH1's `_pdbx_entity_branch`),
        // a saccharide POLYMER, or a lone non-polymer component whose
        // `_chem_comp.type` still says saccharide. Reading only the first
        // would miss the lone NAG that half the glycoproteins in the PDB
        // carry.
        case .glycans:
            return s.selection { a in isGlycan(s.residue(ofAtom: a)) }

        // **THE ONE OF THE FOUR WITH NO MARKING IN THE FILE** — see
        // `lipidComponents` for the list and for what it cannot do.
        case .lipids:
            return s.selection { a in isLipid(s.residue(ofAtom: a)) }

        case .water:
            return s.selection { ["HOH", "DOD", "WAT"].contains(s.residue(ofAtom: $0).compID) }

        case .hydrogens:
            return s.selection { s.atoms.elementZ[$0] == 1 }

        case .metals:
            return s.selection { Self.metals.contains(s.atoms.elementZ[$0]) }

        case .cofactor:
            // **MATCHED AGAINST PDBe'S LIST, NOT GUESSED.** See
            // `Cofactors.swift` for the provenance; Marc's ruling of
            // 2026-11-26 for why it is a resolver rather than a synonym.
            let present = cofactorsPresent()
            switch present.count {
            case 0:
                // **NAMES WHAT IS THERE.** "No cofactor" on a structure
                // that plainly has a ligand reads as a bug; saying which
                // ligands are present and that none of them is on PDBe's
                // list is the difference between a refusal and an answer.
                let others = ligandCompIDs().sorted()
                // **THE ATP CLAUSE IS CONDITIONAL**, because it was not and
                // read as a non sequitur: on the β2 receptor, whose
                // components are 12P, CAU, CLR, GLC and PLM, the message
                // explained that PDBe excludes ATP. True, and about
                // nothing the user had asked. It is the explanation a
                // kinase needs and noise anywhere else.
                let nucleotides: Set<String> = [
                    "ATP", "ADP", "AMP", "GTP", "GDP", "GMP", "ANP", "ACP",
                    "AGS", "ADN", "CTP", "UTP", "TTP"]
                let says = others.contains { nucleotides.contains($0) }
                    ? ", which treats ATP and the other nucleotides as "
                      + "substrates rather than cofactors"
                    : ""
                throw SelectionError.couldNotResolveHere(
                    others.isEmpty
                    ? "the cofactor — this structure has no non-polymer "
                      + "component at all"
                    : "the cofactor — none of "
                      + others.joined(separator: ", ")
                      + " is on PDBe's cofactor list\(says). Name the "
                      + "component instead")
            case 1:
                return try reference(present[0].id, hint: nil)
            default:
                // **PROPOSES, NEVER PICKS.** §6 freezes the answer into the
                // script, so a guess here would be frozen into a published
                // figure. The candidates are listed with their classes
                // because that is what tells them apart.
                let list = present
                    .map { "\($0.id) (\($0.class))" }
                    .joined(separator: ", ")
                throw SelectionError.couldNotResolveHere(
                    "the cofactor — this structure has \(present.count): "
                    + list + ". Say which one")
            }

        case .donors:
            // **THE RULE `measure the hydrogen bonds` USES, and not a
            // second one.** A selection of donors that the bond finder
            // would not donate from is two answers to one question. So a
            // ligand's N and O are both donor and acceptor here too, for
            // the reason given there: its hydrogens are not known.
            return s.selection { Measure.isDonor(s, $0) }

        case .acceptors:
            return s.selection { Measure.isAcceptor(s, $0) }

        case .carboxylates:
            // The carbon and its two oxygens: the side chains of aspartate
            // and glutamate, and the end of a chain that has its second
            // oxygen in the file. By name, from the residue — a ligand's
            // carboxylate needs its chemistry, which is not read.
            return s.selection { i in
                let r = s.residue(ofAtom: i)
                let name = s.atomName(i)
                switch r.compID {
                case "ASP" where ["CG", "OD1", "OD2"].contains(name):
                    return true
                case "GLU" where ["CD", "OE1", "OE2"].contains(name):
                    return true
                default:
                    break
                }
                guard ["C", "O", "OXT"].contains(name),
                      Aligner.oneLetter(r.compID) != nil else { return false }
                return r.atoms.contains { s.atomName($0) == "OXT" }
            }

        case .disulfides:
            // **GEOMETRY, BECAUSE A CIF'S BOND TABLE IS OPTIONAL.**
            //
            // `struct_conn` carries disulphides when a depositor wrote them,
            // and plenty of files — predicted models above all — have no
            // such category at all. So the rule is the distance every
            // crystallographer uses: two cysteine SG atoms within 2.5 Å.
            // A real S–S bond is 2.03–2.05 Å; 2.5 allows for the modelling
            // error in a 3 Å structure without reaching the 3.5 Å that
            // would start joining unbonded surface cysteines.
            //
            // Both atoms of each pair are returned, and `granular` expands
            // to the whole residues — which is what `show the disulfides as
            // sticks` needs, since a figure of a bridge shows the side
            // chains and not two dots.
            var bridged = Selection(universe: s.atomCount)
            let sg = (0..<s.atomCount).filter {
                s.atoms.elementZ[$0] == 16
                    && s.atomName($0).uppercased() == "SG"
                    && s.residue(ofAtom: $0).compID == "CYS"
            }
            for a in sg {
                for b in sg where b > a {
                    let dx = s.atoms.x[a] - s.atoms.x[b]
                    let dy = s.atoms.y[a] - s.atoms.y[b]
                    let dz = s.atoms.z[a] - s.atoms.z[b]
                    if dx * dx + dy * dy + dz * dz <= 2.5 * 2.5 {
                        bridged.insert(a)
                        bridged.insert(b)
                    }
                }
            }
            return s.expandedToResidues(bridged)

        case .nTerminus, .cTerminus:
            // **THE FIRST AND LAST RESIDUE OF EVERY POLYMER CHAIN**, by
            // author numbering, which is what a figure's label refers to.
            //
            // Every chain, not just the first: a complex has as many
            // termini as it has chains, and answering with one would be a
            // plausible wrong answer in exactly the figures where the word
            // matters.
            var ends = Selection(universe: s.atomCount)
            var firstOfChain: [Int: Int] = [:]
            var lastOfChain: [Int: Int] = [:]
            for r in 0..<s.residueCount {
                let res = s.residues[r]
                guard isPolymerAminoAcid(res), res.isObserved,
                      let seq = res.authSeqID else { continue }
                let chain = res.chainIndex
                if let f = firstOfChain[chain],
                   let fs = s.residues[f].authSeqID {
                    if seq < fs { firstOfChain[chain] = r }
                } else { firstOfChain[chain] = r }
                if let l = lastOfChain[chain],
                   let ls = s.residues[l].authSeqID {
                    if seq > ls { lastOfChain[chain] = r }
                } else { lastOfChain[chain] = r }
            }
            let wanted = entity == .nTerminus ? firstOfChain : lastOfChain
            for (_, r) in wanted {
                for a in s.residues[r].atoms { ends.insert(a) }
            }
            return ends

        case .heteroatoms:
            // **EVERY HETATM, with nothing set aside.** That is the whole
            // difference from `the ligand` below, which deliberately
            // excludes water, metals and the crystallisation additives so
            // that `show the ligand` draws the molecule the figure is
            // about. `hide heteroatoms` means the other thing: clear
            // everything that is not the polymer, in one statement.
            return s.selection { s.atoms.isHetatm[$0] }

        case .smallMolecules:
            // **HETEROATOMS MINUS THE SOLVENT.** Marc's own list — small
            // molecules, ligands, co-factors, crystallisation components —
            // which is every non-polymer component except water. The ions
            // are IN: a crystallisation buffer's sodium is as much a
            // component of the drop as its glycerol, and the stick style
            // still draws a sphere per atom, so a monatomic one stays
            // visible rather than vanishing for want of a bond. Measured on
            // 1ATP's two manganese before this was written.
            return s.selection { a in
                let r = s.residue(ofAtom: a)
                guard !isPolymerAminoAcid(r) else { return false }
                guard !["HOH", "DOD", "WAT"].contains(r.compID) else { return false }
                return s.atoms.isHetatm[a]
            }

        case .ligand:
            // A ligand is what is left once polymer, water, hydrogens and the
            // crystallisation additives are set aside. `SYMMETRY_MAPS.md` keeps
            // additives separable rather than silently hidden, so they are
            // excluded here but remain selectable by name.
            return s.selection { a in
                let r = s.residue(ofAtom: a)
                guard !isPolymerAminoAcid(r) else { return false }
                guard !["HOH", "DOD", "WAT"].contains(r.compID) else { return false }
                guard !Self.metals.contains(s.atoms.elementZ[a]) else { return false }
                guard !Self.additives.contains(r.compID) else { return false }
                return s.atoms.isHetatm[a]
            }

        case .sidechains:
            return s.selection { a in
                let r = s.residue(ofAtom: a)
                guard isPolymerAminoAcid(r) else { return false }
                return !ResidueChemistry.backboneAtoms.contains(s.atomName(a))
            }

        case .backbone:
            // **A NUCLEIC ACID HAS A BACKBONE TOO, 2026-12-30.** `select
            // the backbone` of 1BNA — a DNA dodecamer, 486 atoms of
            // polymer — selected nothing: the word was defined for a
            // peptide and for nothing else. The sugar-phosphate backbone
            // is the phosphate and the primed atoms, by the partition
            // `the bases` and `the sugars` already use, so the three
            // cannot come to disagree about which atom is which.
            return s.selection { a in
                let r = s.residue(ofAtom: a)
                let n = s.atomName(a)
                if isPolymerNucleicAcid(r) {
                    return Self.nucleotidePhosphate.contains(n)
                        || n.contains("'") || n.contains("*")
                }
                guard isPolymerAminoAcid(r) else { return false }
                return ResidueChemistry.backboneAtoms.contains(n)
            }

        case .helices, .sheets, .loops:
            // DSSP, computed from the coordinates alone (`ANNOTATION.md` layer
            // ①). `loops` is everything that is neither helix nor sheet, and
            // only within the polymer: a water is not a loop.
            let ss = secondary ?? DSSP.assign(s)
            return s.selection { a in
                let ri = Int(s.atoms.residueIndex[a])
                guard isPolymerAminoAcid(s.residues[ri]) else { return false }
                let k = ss.kind(ri)
                switch entity {
                case .helices: return k.isHelix
                case .sheets: return k.isSheet
                default: return k.isLoop
                }
            }

        case .interface:
            // Residues that lose solvent accessibility because another chain is
            // there. This is the operational definition — "buried by a
            // partner" — rather than a distance shell, because a distance
            // shell includes residues that face the partner across a gap and
            // are not actually in contact with it.
            //
            // Needs at least two chains. With one chain there is no interface,
            // and saying so beats returning an empty selection that looks like
            // an answer.
            let chains = Set(s.chains.map(\.authAsymID))
            guard chains.count >= 2 else {
                throw SelectionError.unsupportedEntity(
                    "the interface — this structure has only one chain")
            }
            let whole = sasa ?? ShrakeRupley.compute(s)
            var out = Selection(universe: s.atomCount)
            for id in chains {
                let own = s.selection { a in
                    s.chains[s.residue(ofAtom: a).chainIndex].authAsymID == id
                }
                let alone = ShrakeRupley.compute(s, subset: own)
                for (i, r) in s.residues.enumerated() where !r.atoms.isEmpty {
                    guard s.chains[r.chainIndex].authAsymID == id else { continue }
                    // 1 Å² of lost area is above the sampling noise at the
                    // default point count and below any real contact.
                    if alone.perResidue[i] - whole.perResidue[i] > 1.0 {
                        for a in r.atoms { out.insert(a) }
                    }
                }
            }
            return out

        // **THE SITE IS THE RESIDUES THAT LINE WHAT IS BOUND.**
        //
        // This case read *"a pocket needs a cavity-detection pass, which is
        // later work"* and refused. True of the word in the abstract, and
        // not of the sentence anybody types: `show the active site`, `show
        // the binding site`, `show the binding pocket` and `select the
        // binding site residues` are four of fable's 323, and in every one
        // of them there is something bound and the site is the part of the
        // protein around it. `select residues within 5 Å of the ligand`
        // already answered it; the words people use did not.
        //
        // **TWO CASES, AND ONLY ONE OF THEM IS A CAVITY PROBLEM.**
        //
        //   something bound   the site is the residues lining it, measured
        //   nothing bound     a cavity GAWP cannot find, and it says so
        //
        // The second keeps the original refusal, with the reason stated:
        // finding an empty pocket IS the cavity-detection pass, and
        // answering it with the whole protein, or with nothing, would be a
        // plausible wrong answer about the one place a reader looks first.
        //
        // **PROTEIN RESIDUES ONLY.** The ligand is not part of its own site
        // and the waters around it are not either; `show the active site`
        // followed by `show the ligand` is how the figure gets made, and a
        // site that already contained the ligand would make the second
        // sentence do nothing.
        //
        // The shell is frozen into the script, not kept as a word — see
        // `frozenPocket`. §6: a vague term resolves ONCE and the script
        // records what it meant, so a figure rebuilt against a different
        // structure cannot quietly line a different pocket.
        case .pocket:
            // `.ligand` returns a selection and never throws, so there is no
            // error path to catch here: an empty one is the apo case.
            let bound = try baseSet(.ligand)
            // **`couldNotResolveHere`, WHICH IS PASSED THROUGH VERBATIM.**
            // `unsupportedEntity` wraps its argument in "'…' needs data
            // GAWP has not computed yet", so the first version of this read
            // *'the pocket — nothing is bound in this structure, so there is
            // no site to line…' needs data GAWP has not computed yet* — a
            // whole sentence quoted as though it were the name of a noun,
            // and a reason bolted onto a different reason. Measured by
            // reading it on an apo structure, which is the only way that
            // kind of thing is ever found.
            guard bound.count > 0 else {
                throw SelectionError.couldNotResolveHere(
                    "nothing is bound in this structure, so there is no "
                    + "site to line. An empty pocket needs cavity "
                    + "detection, which GAWP does not do: that is a "
                    + "question about a shape rather than about atoms.")
            }
            // **TWO LIGANDS ARE TWO SITES**, and GAWP will not pick one.
            // The same ruling `the cofactor` already follows, for the same
            // reason: a figure of the wrong site is a figure nobody can
            // tell is wrong. The escape hatch is named, because a refusal
            // without one is where a user stops.
            let components = ligandCompIDs().sorted()
            guard components.count <= 1 else {
                throw SelectionError.couldNotResolveHere(
                    "this structure has "
                    + "\(components.count) things bound: "
                    + "\(components.joined(separator: ", ")). Say which "
                    + "site you mean: `select residues within "
                    + "\(Int(Self.pocketShell)) Å of \(components[0])`.")
            }
            let near = try withinDistance(Self.pocketShell, of: bound,
                                          granular: true)
            let lining = near.intersection(try baseSet(.protein))
            guard lining.count > 0 else {
                throw SelectionError.couldNotResolveHere(
                    "what is bound here has no protein residue within "
                    + "\(Int(Self.pocketShell)) Å of it, so there is no "
                    + "site around it")
            }
            return lining

        // **THE RESIDUES ROUND A HOLLOW.** `Cavities` finds the hollows
        // of the polymer with its waters, ligands and ions taken out — a
        // buried water's site is a cavity, and is the commonest kind —
        // and this is every residue with an atom a probe in one of them
        // can touch. Whole residues, as `the pocket` is.
        //
        // None is an answer and not an empty selection: most small
        // proteins are packed solid, and "nothing is selected" would read
        // as the sentence having failed.
        case .cavities:
            let found = try cavities()
            guard !found.cavities.isEmpty else {
                throw SelectionError.couldNotResolveHere(
                    "this structure has no cavity: nowhere inside it that "
                    + "a 1.4 Å probe fits and cannot leave. A groove or a "
                    + "pocket that opens to the outside is not one; `the "
                    + "pocket` is the residues round what is bound")
            }
            var out = Selection(universe: s.atomCount)
            for c in found.cavities {
                for a in c.lining {
                    for b in s.residues[Int(s.atoms.residueIndex[a])].atoms {
                        out.insert(b)
                    }
                }
            }
            return out

        // MODELS ARE PART OF ONE FILE, not a session-level noun.
        //
        // An NMR ensemble is many models in one structure, and `modelNumber`
        // has been read into the atom table since Phase 1 and **used by
        // nothing**. `show model 1` parsed and then failed with "needs data
        // GAWP has not computed yet", while every geometric computation ran
        // across all ten models at once.
        case .models:
            // The whole ensemble. A specific one comes through the noun
            // phrase's identifier list, which `reference` resolves — the same
            // route `chains A and B` takes, so `model 1` needs no special
            // case here.
            return s.selection { _ in true }

        // `both` — §12.2's `show both as cartoon`.
        //
        // A session-level noun, but one with an answer HERE: each member is
        // rendered in turn, so `both` means "this one as well" during every
        // member's build. Resolving it to all of this structure gives exactly
        // the figure the line describes, without the renderer needing to know
        // what "both" means.
        //
        // It stays an error with fewer than two members, because `show both`
        // in a one-structure script is a mistake the user wants to hear
        // about — they loaded one thing and asked for two.
        case .both:
            guard let peers, peers.names.count >= 2 else {
                throw SelectionError.unsupportedEntity(entity.canonical)
            }
            return Selection.all(universe: s.atomCount)

        // Session-level nouns: these name structures, not parts of one.
        case .structures, .predictions, .frames, .seeds, .classes:
            throw SelectionError.unsupportedEntity(entity.canonical)
        }
    }

    /// An identifier naming one model of an ensemble.
    ///
    /// `modelNumber` has been in the atom table since Phase 1 and **used by
    /// nothing**: `show model 1` parsed and failed with "needs data GAWP has
    /// not computed yet", while every geometric computation ran across all
    /// ten models of an NMR structure at once.
    private func modelReference(_ name: String) -> Selection? {
        guard let n = Int32(name.trimmingCharacters(in: .whitespaces))
        else { return nil }
        let s = structure
        guard s.atoms.modelNumber.contains(n) else { return nil }
        return s.selection { s.atoms.modelNumber[$0] == n }
    }

    /// A POLYPEPTIDE, not merely a polymer.
    ///
    /// This returned `e.type == .polymer` — true for DNA, RNA and sugars as
    /// well — while being named for amino acids. On the Drew–Dickerson
    /// dodecamer, a pure B-DNA duplex, `the protein` selected 486 of 566
    /// atoms. In a protein–DNA complex it would have selected both, and a
    /// figure captioned "the protein" would have shown the DNA too.
    ///
    /// The file says which, in `entity_poly.type`. When it does not, the
    /// residue names decide: the twenty amino acids are a closed set and the
    /// nucleotides are a different closed set.
    private func isPolymerAminoAcid(_ r: Residue) -> Bool {
        if let e = structure.entities[r.entityID] {
            guard e.type == .polymer else { return false }
            if let kind = e.polymerKind { return kind == .polypeptide }
        }
        return ComponentRef.aminoAcids.contains(r.compID)
    }

    /// A nucleic-acid polymer: DNA, RNA or a hybrid strand.
    private func isPolymerNucleicAcid(_ r: Residue) -> Bool {
        if let e = structure.entities[r.entityID] {
            guard e.type == .polymer else { return false }
            if let kind = e.polymerKind { return kind.isNucleicAcid }
        }
        return ComponentRef.nucleotides.contains(r.compID)
    }

    /// The entities that are a set of atoms in the structure, and so can be
    /// what a filter measures from. See `reference`, where the grammar's own
    /// table is asked.
    static let atomBearingTargets: Set<Entity> = [
        .protein, .ligand, .cofactor, .water, .metals, .sheets, .helices,
        .loops, .smallMolecules, .heteroatoms, .disulfides, .donors,
        .acceptors, .carboxylates, .nTerminus,
        .cTerminus, .nucleicAcid, .sidechains, .backbone, .hydrogens,
        .pocket, .interface, .cavities,
        // The four nouns of 2026-12-18. All four ARE atoms, so all four can
        // be what a distance is measured from — `within 4 Å of the glycans`
        // is the question a glycosylation figure is made to answer. The
        // table was the half that `the cofactor` and `the metal` were each
        // missing when they were added, so it is filled in the same edit.
        .bases, .sugars, .glycans, .lipids,
    ]

    /// Entity phrases that may appear as the target of a distance filter.
    static let targetPhrases: [String: Entity] = [
        "the ligand": .ligand, "ligand": .ligand,
        "the protein": .protein, "protein": .protein,
        "the nucleic acid": .nucleicAcid, "the dna": .nucleicAcid,
        "the rna": .nucleicAcid,
        "water": .water, "waters": .water,
        "hydrogens": .hydrogens, "metals": .metals,
        // **THE SINGULAR AND ARTICLED FORMS, 2026-11-27.** A filter operand
        // arrives here as a NAME, and this table is what turns it back into
        // an entity — so `coordinating the metal` came back *nothing in
        // this structure is called 'the metal'* while `select metals`
        // worked. The same half-support `the cofactor` had this morning,
        // and the same fix: a word that resolves as a noun must resolve as
        // a target.
        "the metals": .metals, "the metal": .metals, "metal": .metals,
        "the ions": .metals, "ions": .metals, "ion": .metals,
        "the metal ions": .metals, "metal ions": .metals,
        "the water": .water, "the waters": .water,
        "the solvent": .water, "solvent": .water,
        "the heteroatoms": .heteroatoms, "heteroatoms": .heteroatoms,
        "the disulfides": .disulfides, "disulfides": .disulfides,
        "the donors": .donors, "donors": .donors,
        "the acceptors": .acceptors, "acceptors": .acceptors,
        "the carboxylates": .carboxylates, "carboxylates": .carboxylates,
        "the disulphides": .disulfides, "disulphides": .disulfides,
        "the n terminus": .nTerminus, "the c terminus": .cTerminus,
        "sidechains": .sidechains, "backbone": .backbone,
        "the interface": .interface, "the pocket": .pocket,
        "the cavities": .cavities, "cavities": .cavities,
        "the bases": .bases, "bases": .bases,
        "the nucleobases": .bases, "nucleobases": .bases,
        "the sugars": .sugars, "sugars": .sugars,
        "the glycans": .glycans, "glycans": .glycans,
        "the carbohydrates": .glycans, "carbohydrates": .glycans,
        "the lipids": .lipids, "lipids": .lipids,
        // **THE CO-FACTOR, AS A TARGET.** `select the cofactor` already
        // worked — the grammar maps the word to `the ligand` — but a filter
        // operand arrives here as a NAME, so `touching the co-factor` came
        // back "nothing in this structure is called 'the co-factor'". A
        // word that resolves as a noun and not as a target is the kind of
        // half-support that reads as a bug to everyone except the parser.
        //
        // It is no longer the ligand: as of 2026-11-26 it resolves against
        // PDBe's list of 364 cofactor ids, which excludes ATP and every
        // metal. So `touching the co-factor` on a kinase says which
        // components are there and that none of them is a cofactor, rather
        // than quietly answering about the ATP.
        "the cofactor": .cofactor, "cofactor": .cofactor,
        "the co-factor": .cofactor, "co-factor": .cofactor,
        "the cofactors": .cofactor, "cofactors": .cofactor,
        "the co-factors": .cofactor, "co-factors": .cofactor,
    ]

    /// `GRAMMAR.md` §6's vague terms, minus the two that have real answers.
    ///
    /// A superlative is also vague per §6 — `the best`, `the top 5` — and is
    /// caught by the ranking filter rather than here, because it arrives as a
    /// comparator rather than a name.
    static let vagueTerms: Set<String> = [
        "the binding site", "the catalytic triad", "the hinge",
        "the hrd motif", "the oxyanion hole", "the active site",
    ]

    static let metals: Set<UInt8> = [3,11,12,19,20,25,26,27,28,29,30,42,47,48,55,56,80]
    /// Common crystallisation and cryo additives. Excluded from `the ligand`
    /// but still selectable by name, because `SYMMETRY_MAPS.md` requires
    /// additives to be separable rather than silently dropped.
    ///
    /// The line is drawn at "did the crystallographer add this to get crystals".
    /// Cholesterol (CLR) and glycans (GLC/NAG) stay on the ligand side: they are
    /// part of the biology of a membrane receptor, not bench chemistry. This is
    /// a convention, and a user who disagrees can name the component directly.
    /// The phosphate's atoms in a nucleotide, in both naming conventions the
    /// PDB has used. Everything else divides by the prime: the sugar carries
    /// it, the base does not.
    static let nucleotidePhosphate: Set<String> = [
        "P", "OP1", "OP2", "OP3", "O1P", "O2P", "O3P", "OP4",
    ]

    /// Whether a residue is a carbohydrate, by **the file's own marking**.
    ///
    /// Four ways a depositor may model one sugar, and a reader of only the
    /// first would miss the commonest:
    ///
    ///   1. a BRANCHED entity — `_pdbx_entity_branch.type oligosaccharide`,
    ///      which is how 6VXX's and 2RH1's glycans are deposited;
    ///   2. a polymer whose `entity_poly.type` is a saccharide;
    ///   3. `_chem_comp.type` saying so for the component itself — `NAG
    ///      'D-saccharide, beta linking'`, which is in the entry even when
    ///      the sugar is a lone non-polymer;
    ///   4. the component ID, for a file that carries NO component
    ///      dictionary at all.
    ///
    /// (4) is a backstop rather than a definition, and it exists because
    /// `PDBReader` builds every `ComponentRef` with `type: nil` — so
    /// without it, `show the glycans` on a glycoprotein in PDB format would
    /// have selected nothing and said nothing, which is the silent wrong
    /// answer R2 exists to refuse. The ids are the standard set the PDB
    /// itself uses for the common monosaccharides.
    func isGlycan(_ r: Residue) -> Bool {
        if let e = structure.entities[r.entityID] {
            if e.type == .branched { return true }
            if e.polymerKind == .saccharide { return true }
        }
        if let t = structure.components[r.compID]?.type?.lowercased(),
           t.contains("saccharide") {
            return true
        }
        return Self.saccharideComponents.contains(r.compID)
    }

    /// The saccharide components present, for the message `the sugars`
    /// prints when the structure has no nucleic acid to take a ribose from.
    func glycanCompIDs() -> Set<String> {
        var out: Set<String> = []
        for r in structure.residues where isGlycan(r) { out.insert(r.compID) }
        return out
    }

    /// The common monosaccharide ids — the backstop in `isGlycan`, for files
    /// with no component dictionary. Not a closed set and not meant as one.
    static let saccharideComponents: Set<String> = [
        "NAG", "NDG", "A2G", "NGA", "BMA", "MAN", "GAL", "GLA", "GLC",
        "BGC", "FUC", "FUL", "SIA", "XYP", "XYS", "RAM", "GCU", "BDP",
    ]

    /// **WHAT GAWP CALLS A LIPID, AND WHAT THAT CANNOT DO.**
    ///
    /// The other three nouns of 2026-12-18 read a marking out of the file.
    /// This one has none to read: the PDB classes `CLR` (cholesterol) and
    /// `PLM` (palmitic acid) as `non-polymer`, exactly as it classes a drug,
    /// so **any answer here is a claim GAWP is making** rather than one the
    /// depositor made. Two tests, and the union is the answer:
    ///
    ///   * this list of ids, each of which is named beside it; and
    ///   * the component's own `_chem_comp.name` in the file, against
    ///     `lipidNameStems` — so a lipid nobody listed still matches if the
    ///     entry names it as one.
    ///
    /// **THE LIMIT, STATED:** a lipid that is neither listed here nor named
    /// as one in the file is not matched. `the lipids` does not promise to
    /// be every lipid in the entry, and a figure's script records which
    /// atoms it resolved to — which is what makes the claim checkable by
    /// the reader rather than merely made.
    ///
    /// **DETERGENTS ARE DELIBERATELY OUT.** LDAO, DDM, β-OG and the rest
    /// stand in for lipids in a membrane-protein prep and are not lipids;
    /// calling them one would put a detergent in a figure captioned
    /// "lipids". They stay selectable by their component code.
    static let lipidComponents: Set<String> = [
        "CLR",   // cholesterol — named CHOLESTEROL in 2RH1's own file
        "PLM",   // palmitic acid — PALMITIC ACID, likewise
        "MYR",   // myristic acid
        "STE",   // stearic acid
        "OLA",   // oleic acid
        "OLC",   // monoolein, the lipidic cubic phase host
        "3PE",   // phosphatidylethanolamine
        "PEE",   // DOPE
        "CDL",   // cardiolipin
    ]

    /// Stems matched against `_chem_comp.name`, so the file can name a lipid
    /// GAWP has not listed. Specific on purpose: `acid` alone would take
    /// citrate and acetate, which are crystallisation additives.
    static let lipidNameStems: [String] = [
        "cholesterol", "phosphatidyl", "glycerophospho", "monoolein",
        "cardiolipin", "sphingomyelin", "ceramide", "phosphocholine",
        "palmitic acid", "myristic acid", "stearic acid", "oleic acid",
        "arachidonic acid", "lauric acid", "linoleic acid",
    ]

    /// Whether a residue is a lipid, by the list or by the file's own name
    /// for it. See `lipidComponents` for what this cannot do.
    func isLipid(_ r: Residue) -> Bool {
        if Self.lipidComponents.contains(r.compID) { return true }
        guard let n = structure.components[r.compID]?.name?.lowercased()
        else { return false }
        return Self.lipidNameStems.contains { n.contains($0) }
    }

    static let additives: Set<String> = [
        "GOL","EDO","PEG","PG4","PGE","SO4","PO4","ACT","ACY","DMS","MPD","TRS",
        "EPE","IMD","CIT","MES","FMT","NO3","BU1","BU2","ACM","MOH","IPA","TLA",
        "CL","BR","IOD","NA","K","MG","CA","ZN","UNX","UNL",
    ]

    // MARK: - filters

    private func apply(_ f: Filter, to base: Selection,
                       granular: Bool,
                       // **WHAT THE PHRASE IS ABOUT**, so `named` can tell
                       // `atoms named CB` from `residues named CB`. It was
                       // nil for every filter, which is why an atom name
                       // could never resolve: the one identifier `named`
                       // did not consult was the atom's own.
                       of entity: Entity? = nil) throws -> Selection {
        let s = structure
        switch f.kind {

        // **A BARE RADIUS SELECTS NOTHING ON ITS OWN.**
        //
        // `within 5 Å` with no target is meaningful only on a noun that
        // already says what the distance is measured FROM — the crystal
        // copies, which are near the asymmetric unit because there is
        // nothing else for them to be near. `show the symmetry mates within
        // 5 Å` never reaches here: the statement is intercepted as a scene
        // property before any selection is attempted.
        //
        // Anywhere else the honest answer is a refusal that names the
        // missing half, not a guess at what the user meant. The compiler
        // asked this question — the switch stopped being exhaustive the
        // moment the filter existed — which is the right way round.
        case .withinRadius:
            throw SelectionError.couldNotResolveHere(
                "`within \(f.operands.first ?? "")` needs something to be "
                + "within — say `within \(f.operands.first ?? "") of the "
                + "ligand`, or the thing you are measuring from. The bare "
                + "form reads only on `the symmetry mates`, which are near "
                + "this copy because there is nothing else for them to be "
                + "near.")

        case .inScope:
            // `in chain A`, `in the mutant`. A structure name scopes to a whole
            // member rather than to a chain.
            if let scope = structureScope(f.operands[0]) { return scope }
            let scope = try reference(f.operands[0], hint: .chains)
            // **`residues in selection` ARE WHOLE RESIDUES.** The filter
            // intersects, and for every scope the language can describe
            // that is the same thing: a chain, a helix and the pocket are
            // made of whole residues already. A selection the user BUILT
            // is the exception — `select atoms named CA in chain E` is one
            // atom of each of 336 residues — and there "the residues in
            // it" can only mean the residues those atoms belong to. The
            // intersection answered 336 atoms, which is `atoms in
            // selection` under another name, and left the language with
            // no way to say PyMOL's `byres` or ChimeraX's `select up`.
            // Only for a scope the user named or selected, and only when
            // the noun asks for residues or chains.
            guard boundName(f.operands[0].lowercased()) != nil,
                  entity == .residues || entity == .chains else { return scope }
            if entity == .residues {
                var touched = Set<Int32>()
                for a in scope.atomIndices {
                    touched.insert(s.atoms.residueIndex[a])
                }
                return s.selection { touched.contains(s.atoms.residueIndex[$0]) }
            }
            // By the AUTHOR'S chain, which is what `chain E` selects:
            // the file's own chains split a ligand and the waters off the
            // polymer, and "the whole chain" a Cα belongs to would then
            // be 2,777 atoms where `select chain E` is 2,899.
            var chains = Set<String>()
            for a in scope.atomIndices {
                let r = Int(s.atoms.residueIndex[a])
                if r >= 0 {
                    chains.insert(s.chains[s.residues[r].chainIndex].authAsymID)
                }
            }
            return s.selection {
                let r = Int(s.atoms.residueIndex[$0])
                return r >= 0 && chains.contains(
                    s.chains[s.residues[r].chainIndex].authAsymID)
            }

        case .ofStructure:
            // `residues of the mutant`. Naming this structure selects all of
            // it; naming another selects none OF THIS ONE, which is the
            // composable answer — the caller runs the engine for that member.
            if let scope = structureScope(f.operands[0]) { return scope }
            // `residues of the protein` — AN ENTITY, not a structure.
            //
            // This threw, with "nothing in this structure is called 'the
            // protein'" — about a protein that is plainly there. The
            // asymmetry was invisible to a user: `residues IN the protein`
            // worked, because `.inScope` falls back to `reference`, and
            // `residues OF the protein` did not, because this case did not.
            //
            // Both prepositions express the same relation over an entity, and
            // the grammar parses both, so both resolve. Found by running
            // `compare` with a phrase I would naturally type.
            return try reference(f.operands[0], hint: nil)

        case .without:
            // `sidechains without hydrogens` (GRAMMAR.md §5.4). Subtractive,
            // and at ATOM granularity even when the enclosing noun is
            // residue-granular: excluding hydrogens from a sidechain selection
            // must drop the hydrogen atoms, not every residue that has one.
            guard let e = Self.targetPhrases[f.operands[0]]
                    ?? GrammarVocabulary.entity(named: f.operands[0])
                        .flatMap({ Self.atomBearingTargets.contains($0)
                                   ? $0 : nil }) else {
                throw SelectionError.unresolvedReference(f.operands[0])
            }
            return base.subtracting(try baseSet(e))

        case .named:
            return try reference(f.operands[0], hint: entity)

        case .ofElement:
            // Every atom of one element. `Element.number` is the same table
            // the reader uses, so a symbol the file carries and a symbol a
            // user types resolve identically — and an unknown symbol reads
            // as 0 there, which is why this refuses rather than selecting
            // the atoms whose element nobody could parse.
            let z = Element.number(f.operands[0])
            guard z != 0 else {
                throw SelectionError.unresolvedReference(f.operands[0])
            }
            let sel = s.selection { s.atoms.elementZ[$0] == z }
            guard sel.count > 0 else {
                throw SelectionError.unresolvedReference(f.operands[0])
            }
            return sel

        case .range:
            guard let lo = Int(f.operands[0]), let hi = Int(f.operands[1]) else {
                throw SelectionError.malformedOperand(filter: f.canonical,
                                                      operand: f.operands.joined(separator: " "))
            }
            // Author numbering is the default frame (`GRAMMAR.md` §9.1).
            return s.selection { a in
                guard let n = s.residue(ofAtom: a).authSeqID else { return false }
                return n >= min(lo, hi) && n <= max(lo, hi)
            }

        case .within, .beyond:
            let d = try distance(f.operands[0], f)
            // **A TARGET THAT DESCRIBES RATHER THAN NAMES.**
            //
            // `within 4 Å of the ligand` names a thing and resolves by
            // name; `within 4 Å of hydrophobic residues` describes one, and
            // came back "nothing in this structure is called 'hydrophobic
            // residues'" — true, and useless, about a phrase that is not a
            // name. The parser hands the phrase along now when there is
            // one, and it resolves through the SAME path a phrase in
            // object position takes, so the two cannot mean different
            // things in different places.
            let target = try f.targetPhrase.map { try resolve(.noun($0)) }
                ?? reference(f.operands[1], hint: nil)
            let near = try withinDistance(d, of: target, granular: granular)
            // `beyond` is the complement of `within` over the SAME granularity,
            // so a residue with one atom inside the shell is not also outside it.
            return f.kind == .within ? near : near.inverted()

        case .touching:
            // **`touching a symmetry mate` IS IN `GRAMMAR.md` §5.1'S OWN
            // EBNF**, beside `a crystal contact`, and it answered
            // *"nothing in this structure is called 'a symmetry mate'"* —
            // a sentence that is false twice over. The mates exist; the
            // phrase is not a name; and the spec lists the term as a
            // filter. It reached `reference()` because a symmetry mate is
            // not an atom of this structure and nothing above caught it.
            //
            // Routed to the SAME computation as `a crystal contact`, both
            // kinds together, because touching any copy is what the words
            // say: the lattice/biological split is the question the other
            // two terms ask.
            // The phrase is in `operands`, never in `targetPhrase`: a
            // `NounPhrase` carries an `Entity` from a closed table, and
            // "a symmetry mate" is not in it — which is exactly why this
            // filter fell through to `reference()`.
            if let phrase = f.operands.first,
               Self.namesASymmetryMate(phrase) {
                guard s.cell != nil, s.spaceGroupName != nil else {
                    throw SelectionError.needsCrystalSymmetry(
                        phrase,
                        because: s.cell == nil
                            ? "this file states no unit cell"
                            : "this file states no space group")
                }
                let split = try neighbourContacts()
                let both = split.crystal.union(split.biological)
                return granular ? s.expandedToResidues(both) : both
            }
            // Contact, not centre distance: two atoms touch when their van der
            // Waals spheres do, plus a small tolerance. `SYMMETRY_MAPS.md`
            // freezes the tolerance so a figure is reproducible.
            let target = try f.targetPhrase.map { try resolve(.noun($0)) }
                ?? reference(f.operands[0], hint: nil)
            // The SUBJECT matters as much as the target: `water touching
            // the ATP` is a sentence about water, and the water exclusion
            // must not answer it with nothing.
            return try contacting(target, tolerance: 0.5, granular: granular,
                                  subject: entity)

        case .withProperty:
            return try property(f, granular: granular)

        case .flag:
            return try flag(f.operands[0], base: base, granular: granular)

        case .thatMoved:
            let (threshold, other) = Self.movedOperands(f)
            // `that moved` with no distance means "moved at all"; a 0.5 Å floor
            // keeps coordinate noise out of the answer rather than selecting
            // the whole chain.
            return try comparator(other, f).moved(threshold: threshold ?? 0.5, from: other)

        case .mutatedFrom:
            let other = f.operands[0]
            return try comparator(other, f).mutated(from: other)

        case .presentIn:
            let other = f.operands[0]
            return try comparator(other, f).shared(with: other, present: true)

        case .missingFrom:
            let other = f.operands[0]
            return try comparator(other, f).shared(with: other, present: false)

        // `equivalent` resolves against another structure's selection, `at
        // member` indexes an ensemble, `when` is a trajectory predicate and
        // `by property` is a ranking rather than a mask. Each needs machinery
        // that is not yet built, and an empty selection would draw nothing
        // while looking like an answer.
        // §5.1's `"the equivalent" entity "of" structure-ref`, which was
        // the one filter in §5.1 that nothing implemented.
        //
        // IT DOES THE WORK AND THEN REFUSES, which is a strictly better
        // refusal than the generic one that stood here: the pairing is
        // computed through the frozen alignment, so the message can say
        // whether §9's requirement is even met — *"cross-structure
        // equivalence only ever goes through a frozen alignment"* — and how
        // many residues paired.
        //
        // What it cannot do is DELIVER them. The result lives in the peer's
        // atom indices, and a `Selection` belongs to one structure; a
        // statement that renders another structure's atoms needs the
        // noun-phrase conjunction §5 does not define (recorded in §14). An
        // empty selection here would draw nothing while looking like an
        // answer, and self's atoms would be a plausible wrong one.
        case .equivalent:
            let other = f.operands.count > 1 ? f.operands[1] : ""
            let what = f.operands.first ?? "residue"
            // THE STRUCTURE CANNOT BE ITS OWN EQUIVALENT.
            //
            // The renderer applies a statement to every loaded structure, so
            // this filter reached wild type as well as the mutant and asked
            // the comparator to align wild type to wild type — producing
            // *"wild type and wild type have not been aligned … run `align
            // wild type to wild type`"*, which is advice no one can follow.
            // `structureScope` IS NOT A TEST FOR SELF.
            //
            // It returns non-nil in two cases: the whole structure when the
            // name IS self, and an EMPTY selection when the name is another
            // member — "none of THIS structure is of it". Both are non-nil,
            // so `!= nil` could not tell them apart and the mutant's own
            // render claimed "this IS wild type".
            //
            // A predicate whose nil-ness answers one question and whose
            // value answers another is easy to misread, and I misread it
            // within a minute of reading the function.
            if isSelf(other) {
                throw SelectionError.resultInAnotherStructure(
                    "\(f.canonical): this IS \(other), and a structure is "
                    + "not its own equivalent. The filter belongs on the "
                    + "other structure's statement.")
            }
            let c = try comparator(other, f)
            let r = try c.equivalent(of: base, in: other)
            throw SelectionError.resultInAnotherStructure(
                "\(f.canonical) — the frozen alignment pairs \(r.paired) "
                + "\(what)(s) into \(r.peer), and GAWP computed them; but "
                + "those atoms belong to \(r.peer), and one statement "
                + "renders one structure. Name them in a statement of their "
                + "own: `show residue N of \(other) as sticks`.")

        // §5.1's `"at" member-ref`, where member-ref is
        // `("frame"|"model"|"seed"|"class"|"state") (int | "first" | "last")`.
        //
        // `at model N` NEEDS NOTHING NEW. `modelReference` has selected atoms
        // by model number since Phase 1 — it is how `hint == .models`
        // resolves — and a multi-model file carries them: 1D3Z has ten.
        // Only the filter case was never written, so the whole family threw
        // `unsupportedFilter` and the one member that works went with it.
        //
        // The other four are refused SEPARATELY and for their own reasons, so
        // a user is told which of the five they asked for and why it is not
        // available, rather than that "at" is unsupported.
        case .atMember:
            let kind = (f.operands.first ?? "").lowercased()
            let index = f.operands.count > 1 ? f.operands[1] : ""
            switch kind {
            case "model":
                guard let sel = modelReference(index) else {
                    let have = structure.modelNumbers
                        .map(String.init).joined(separator: ", ")
                    throw SelectionError.resultInAnotherStructure(
                        "at model \(index): this file has "
                        + "\(structure.modelNumbers.count) model(s) — "
                        + "\(have.isEmpty ? "none" : have)")
                }
                return sel
            case "frame":
                throw SelectionError.resultInAnotherStructure(
                    "at frame \(index): a frame is a trajectory step, and v1 "
                    + "has no trajectory reader. A multi-model FILE works: "
                    + "`at model \(index)`, and an NMR ensemble is read as "
                    + "models")
            default:
                throw SelectionError.resultInAnotherStructure(
                    "at \(kind) \(index): \(kind)s come from a prediction "
                    + "ensemble, which v1 does not read. `at model N` works "
                    + "for any multi-model file")
            }

        case .when:
            // §12's example is `select frames when the pocket is open`, with
            // a frozen binding reading `[frozen, pocket-CNN v1.2]`. The
            // condition names a CLASSIFIER, and v1 ships none — so the
            // refusal names that rather than "needs data", which sent a user
            // looking for a file.
            let cond = f.operands.first ?? f.canonical
            throw SelectionError.resultInAnotherStructure(
                "when \(cond): a `when` condition is answered by a trained "
                + "classifier over a trajectory — §12's own example freezes "
                + "`[frozen, pocket-CNN v1.2]` into the script — and v1 "
                + "ships no classifier and reads no trajectory. What a "
                + "single structure can answer is in §5.1's filter list: "
                + "`buried`, `exposed`, `within N Å of X`, "
                + "`with SASA above N`.")

        case .byProperty:
            throw SelectionError.unsupportedFilter(f.canonical)
        }
    }

    /// `of the mutant` / `in wild type`: all of this structure, or none of it.
    private func structureScope(_ name: String) -> Selection? {
        let n = name.lowercased()
        let me = selfName.lowercased()
        if n == me || n == "the " + me || "the " + n == me
            || n == structure.id.lowercased() {
            return Selection.all(universe: structure.atomCount)
        }
        // A name that belongs to another member of the session: none of THIS
        // structure is "of" it.
        if let peers, peers.structure(name) != nil || peers.structure(stripArticle(n)) != nil {
            return Selection(universe: structure.atomCount)
        }
        return nil
    }

    /// Whether a structure-ref names THIS structure.
    ///
    /// Spelled out separately from `structureScope`, whose return value
    /// distinguishes self from peer but whose nil-ness does not.
    private func isSelf(_ name: String) -> Bool {
        let n = name.lowercased()
        let me = selfName.lowercased()
        return n == me || n == "the " + me || "the " + n == me
            || n == structure.id.lowercased()
    }

    private func stripArticle(_ s: String) -> String {
        s.hasPrefix("the ") ? String(s.dropFirst(4)) : s
    }

    private func comparator(_ other: String, _ f: Filter) throws -> Comparator {
        guard let peers else { throw CompareError.noContext(f.canonical) }
        // Accept "wild type" and "the mutant" alike.
        let name = peers.structure(other) != nil ? other : stripArticle(other.lowercased())
        guard peers.structure(name) != nil else {
            throw CompareError.noSuchStructure(other)
        }
        return Comparator(set: peers, selfName: selfName, selfStructure: structure)
    }

    /// `that moved` carries an optional distance and an optional reference, in
    /// that order, so the operand list is 0, 1 or 2 long and a single operand
    /// is ambiguous until you look at it.
    static func movedOperands(_ f: Filter) -> (Float?, String) {
        func measure(_ s: String) -> Float? {
            let head = s.split(separator: " ").first.map(String.init) ?? s
            guard let v = Float(head) else { return nil }
            return v
        }
        if f.operands.count >= 2 {
            return (measure(f.operands[0]), f.operands[1])
        }
        if let only = f.operands.first {
            if let m = measure(only) { return (m, "") }
            return (nil, only)
        }
        return (nil, "")
    }

    private func distance(_ measure: String, _ f: Filter) throws -> Float {
        // Measures arrive canonicalised as "5 Å" / "4.5 Å".
        let numeric = measure.split(separator: " ").first.map(String.init) ?? measure
        guard let v = Float(numeric) else {
            throw SelectionError.malformedOperand(filter: f.canonical, operand: measure)
        }
        guard v <= gridCutoff else {
            throw SelectionError.malformedOperand(
                filter: f.canonical,
                operand: "\(measure) exceeds the \(Int(gridCutoff)) Å neighbour-grid cutoff")
        }
        return v
    }

    private func withinDistance(_ d: Float, of target: Selection,
                                granular: Bool) throws -> Selection {
        let s = structure
        var hit = Selection(universe: s.atomCount)
        for t in target.atomIndices {
            for n in grid.neighbours(ofX: s.atoms.x[t], s.atoms.y[t], s.atoms.z[t], radius: d) {
                hit.insert(n)
            }
        }
        return granular ? s.expandedToResidues(hit) : hit
    }

    /// **5 Å, AND IT IS IN THE SCRIPT RATHER THAN HERE.**
    ///
    /// The shell every viewer uses for "residues around the ligand" and the
    /// one a reader of a figure legend expects. It is frozen into the
    /// statement by `frozenPocket`, so the number a figure was drawn with
    /// travels with the figure and a different one can be said out loud:
    /// `select residues within 4 Å of the ligand` was always available and
    /// still is.
    public static let pocketShell: Float = 5.0

    /// What `the pocket` meant in THIS structure, for §6's freeze, or nil
    /// when the statement does not name it or nothing is bound.
    ///
    /// Follows `frozenCofactor` exactly, for the reason that one records:
    /// without the binding the script keeps the WORD, and the word is a
    /// question — the same line against a structure with a different ligand
    /// lines a different pocket and says nothing about it.
    /// The polymer's cavities: the first model's, with everything that
    /// is not polymer left out.
    func cavities() throws -> Cavities.Result {
        let s = structure
        let first = s.modelNumbers.first
        let polymer = (0..<s.atomCount).filter { a in
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            guard s.entities[r.entityID]?.type == .polymer
                    || ComponentRef.aminoAcids.contains(r.compID)
                    || ComponentRef.nucleotides.contains(r.compID)
            else { return false }
            return first == nil || s.atoms.modelNumber[a] == first!
        }
        guard !polymer.isEmpty else {
            throw SelectionError.couldNotResolveHere(
                "there is no polymer here to have a cavity in")
        }
        // **ONE SEARCH PER SET OF COORDINATES.** A statement that names
        // the cavities asks this three to five times — to resolve it, to
        // freeze it, to draw it — and the search is seconds on a kinase.
        // Keyed on the coordinates themselves and not on the structure's
        // name: a mutation or an alignment moves atoms under one name.
        var hasher = Hasher()
        hasher.combine(polymer.count)
        for a in polymer {
            hasher.combine(s.atoms.x[a])
            hasher.combine(s.atoms.y[a])
            hasher.combine(s.atoms.z[a])
            hasher.combine(s.atoms.elementZ[a])
        }
        let key = hasher.finalize()
        if let kept = CavityCache.shared.value(for: key) { return kept }
        guard let found = Cavities.find(s, atoms: polymer) else {
            throw SelectionError.couldNotResolveHere(
                "there is no polymer here to have a cavity in")
        }
        CavityCache.shared.keep(found, for: key)
        return found
    }

    /// What `the cavities` meant, frozen into the statement as `the
    /// pocket` is: the residues, and under what rule they were found. A
    /// figure rebuilt later reads the residues back and does not search
    /// again, so a change to the rule cannot quietly move it.
    public func frozenCavities(of statement: Statement)
        -> (residues: String, stamp: String)? {
        guard statement.object?.text.lowercased().contains("cavities") == true,
              let found = try? cavities(), !found.cavities.isEmpty,
              let object = statement.object,
              let lining = try? resolve(object), lining.count > 0
        else { return nil }
        let sizes = found.cavities.map(\.volume)
        let n = sizes.count
        let range = n == 1
            ? String(format: "%.0f Å³", sizes[0])
            : String(format: "%.0f to %.0f Å³", sizes[n - 1], sizes[0])
        let stamp = "frozen \(AssertedAnnotation.stampToday()), "
            + "\(n) \(n == 1 ? "cavity" : "cavities") of \(range): where "
            + "a \(found.probe) Å probe fits and one of "
            + String(format: "%.1f", found.probe - Cavities.escapeSlack)
            + " Å cannot get out, in the polymer alone, on a "
            + "\(found.spacing) Å grid"
        return (Self.residueRanges(of: lining, in: structure), stamp)
    }

    public func frozenPocket(of statement: Statement) -> String? {
        let text = statement.object?.text.lowercased() ?? ""
        guard text.contains("pocket") || text.contains("active site")
                || text.contains("binding site") else { return nil }
        let ids = ligandCompIDs().sorted()
        guard ids.count == 1 else { return nil }
        // **THE SCOPE IS PART OF WHAT WAS FROZEN, since 2026-12-18.**
        //
        // This read `baseSet(.pocket)` — the whole lining, every time — and
        // that was exactly right while `the pocket` could take no filter.
        // The moment it could (Marc's `compute-then-filter`), freezing the
        // unscoped set would have written residues into the script that the
        // statement never selected: `colour the pocket in chain E` drawn on
        // one chain and recorded as both. A frozen binding that disagrees
        // with the figure it was taken from is worse than no freeze, because
        // replay would then change the picture.
        //
        // `resolve` is `baseSet` followed by the filters, so asking it is
        // asking for what the statement actually selected.
        // **IT ASKS THE OBJECT, NOT THE NOUN PHRASE — and the first version
        // asked the noun phrase and was silently wrong.**
        //
        // `the pocket` has TWO parse shapes. The canonical noun is
        // `ObjectPhrase.noun`; `the active site`, `the binding site` and
        // `binding pocket` reach the engine as `ObjectPhrase.literal` and
        // are resolved through the engine's own table. A test on 1ATP
        // caught it: the scoped and unscoped freezes came back IDENTICAL,
        // because `statement.object?.nounPhrase` was nil for the literal
        // shape and the code fell through to the whole lining — the exact
        // defect this edit exists to prevent, reintroduced by the edit
        // preventing it, down the other of two paths. The project's
        // commonest defect, caught by its own control.
        //
        // `resolve(_ object:)` handles both shapes and applies the filters
        // either way, so there is one path now.
        let lining: Selection
        if let object = statement.object, let scoped = try? resolve(object) {
            lining = scoped
        } else if let whole = try? baseSet(.pocket) {
            lining = whole
        } else {
            return nil
        }
        return Self.residueRanges(of: lining, in: structure)
    }

    /// **THE STAMP SLOT CARRIES WHAT RESOLVED IT**, which in §6's own
    /// example is `[frozen 2026-11-17, pocket-CNN v1.2]` — a date and the
    /// detector. GAWP's detector is arithmetic, so it names the arithmetic.
    public static func pocketStamp(_ engine: SelectionEngine) -> String {
        let ids = engine.ligandCompIDs().sorted().joined(separator: ", ")
        return "frozen \(AssertedAnnotation.stampToday()), protein within "
            + "\(Int(pocketShell)) Å of \(ids)"
    }

    /// **READING A FROZEN BINDING BACK.**
    ///
    /// §6 promises *"replay uses the frozen binding — identical figure,
    /// forever"*, and nothing read one back: `residueRanges` wrote
    /// `E/49-55, E/57` into the script and no code anywhere turned that
    /// text into atoms again. A record nobody can read is half a record.
    ///
    /// Returns the atoms, and the ranges that found NOTHING. Those matter
    /// more than the atoms: a binding frozen against one numbering and
    /// replayed against another is exactly the case §6 exists for, and the
    /// difference has to be loud. An empty list of missing ranges is the
    /// claim that this structure still contains what the figure was drawn
    /// from.
    public func fromFrozenRanges(_ text: String)
        -> (selection: Selection, missing: [String]) {
        var out = Selection(universe: structure.atomCount)
        var missing: [String] = []
        for part in text.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty else { continue }
            let halves = token.split(separator: "/", maxSplits: 1)
            guard halves.count == 2 else {
                missing.append(token)
                continue
            }
            let chain = String(halves[0])
            let numbers = halves[1].split(separator: "-")
            let lo = Int(numbers.first ?? "")
            let hi = numbers.count > 1 ? Int(numbers[1]) : lo
            guard let lo, let hi, lo <= hi else {
                missing.append(token)
                continue
            }
            var found = false
            for (i, r) in structure.residues.enumerated()
            where !r.atoms.isEmpty {
                guard structure.chains[r.chainIndex].authAsymID == chain,
                      let n = r.authSeqID, n >= lo, n <= hi else { continue }
                for a in structure.residues[i].atoms { out.insert(a) }
                found = true
            }
            if !found { missing.append(token) }
        }
        return (out, missing)
    }

    /// **THE EXACT MACHINE RECORD §6 ASKS FOR**, in §6's own notation:
    /// `E/120-123, E/168, E/170-173`.
    ///
    /// The first version of the pocket freeze recorded the CRITERION —
    /// "residues of the protein within 5 Å of ATP — 29 residues" — which is
    /// readable prose and not a record of anything. §6 wants both, and is
    /// specific about where each goes: the resolution is the residue list,
    /// and the stamp carries the date and what resolved it. A criterion in
    /// the resolution slot means a reader cannot check the figure against
    /// the file, which is the one thing a frozen binding is for.
    public static func residueRanges(of sel: Selection,
                                     in s: Structure) -> String {
        var byChain: [String: [Int]] = [:]
        for r in s.residues where !r.atoms.isEmpty {
            guard r.atoms.contains(where: { sel.contains($0) }),
                  // Author numbering, which is §9.1's default frame and the
                  // numbering a reader of a paper has. A residue with
                  // neither number cannot be named, and is left out rather
                  // than recorded as "?" in a machine record.
                  let number = r.authSeqID ?? r.labelSeqID else { continue }
            byChain[s.chains[r.chainIndex].authAsymID, default: []]
                .append(number)
        }
        guard !byChain.isEmpty else { return "" }
        var parts: [String] = []
        for chain in byChain.keys.sorted() {
            let numbers = byChain[chain]!.sorted()
            var start = numbers[0]
            var prev = numbers[0]
            func flush() {
                parts.append(start == prev
                    ? "\(chain)/\(start)"
                    : "\(chain)/\(start)-\(prev)")
            }
            for n in numbers.dropFirst() {
                if n == prev + 1 { prev = n; continue }
                flush()
                start = n
                prev = n
            }
            flush()
        }
        return parts.joined(separator: ", ")
    }

    /// What `the cofactor` means in THIS structure, for §6's freeze, or nil
    /// when the statement does not name it or it did not resolve to exactly
    /// one component.
    ///
    /// Nil for the ambiguous and the absent cases on purpose: both throw
    /// when the statement runs, and a binding recording "could not tell"
    /// would freeze a refusal into the script.
    public func frozenCofactor(of statement: Statement) -> String? {
        guard statement.object?.text.lowercased().contains("cofactor") == true
                || statement.object?.text.lowercased().contains("co-factor") == true
        else { return nil }
        let present = cofactorsPresent()
        guard present.count == 1 else { return nil }
        return "\(present[0].id) (\(present[0].class), PDBe cofactor list)"
    }

    /// The distinct non-polymer component ids in this structure, by the
    /// same rule `the ligand` uses: what is left once polymer, water,
    /// hydrogens, metals and the crystallisation additives are set aside.
    func ligandCompIDs() -> Set<String> {
        let s = structure
        var out: Set<String> = []
        for a in 0..<s.atomCount where s.atoms.isHetatm[a] {
            let r = s.residue(ofAtom: a)
            guard !isPolymerAminoAcid(r),
                  !["HOH", "DOD", "WAT"].contains(r.compID),
                  !Self.metals.contains(s.atoms.elementZ[a]),
                  !Self.additives.contains(r.compID) else { continue }
            out.insert(r.compID.uppercased())
        }
        return out
    }

    /// Which of them PDBe calls cofactors, with the class that says so.
    ///
    /// **METALS ARE CONSIDERED, even though `ligandCompIDs` drops them**, for
    /// one reason: PDBe's list contains no bare metal, so including them
    /// could only ever add a false positive. Stated here because the next
    /// person to read `ligandCompIDs` will wonder, and because if PDBe ever
    /// adds one this comment is where the answer will be wrong.
    private func cofactorsPresent() -> [(id: String, `class`: String)] {
        ligandCompIDs()
            .compactMap { id in
                Cofactors.cofactorClass(of: id).map { (id: id, class: $0) }
            }
            .sorted { $0.id < $1.id }
    }

    /// **ONE GEOMETRY, TWO ANSWERS: the lattice contacts and the
    /// interfaces the depositor calls biological.**
    ///
    /// Computed together because they are the same contacts sorted by the
    /// transform that produced them, and computing them apart would mean
    /// two definitions of one geometry that can disagree about a single
    /// pair of atoms — this project's recurring defect, under another name.
    ///
    /// **WHAT DECIDES WHICH IS WHICH, and what does not.** A symmetry mate
    /// whose transform the deposited assembly ALSO generates is biological:
    /// haemoglobin's α₂β₂ in 1HHO is made by symop 7_555 (`y,x,-z`), so the
    /// tetramer interface is crystallographic in origin and biological in
    /// fact, and a selector that called it a crystal contact would be wrong
    /// about the most-taught structure in the field. Everything else is
    /// lattice.
    ///
    /// **THIS IS NOT PISA.** `SYMMETRY_MAPS.md` §1.5 and `ANNOTATION.md` §7
    /// both say "PISA-style", meaning a classification from buried area and
    /// interaction energy. GAWP computes no energy here: it reads the
    /// depositor's own assembly, which is an AUTHORITY rather than a
    /// measurement, and it says so when it answers — because a figure
    /// legend reading "biological interface" is a claim, and the reader is
    /// owed its source. A deposition whose assembly is wrong will be
    /// repeated here, faithfully and visibly.
    ///
    /// **TOUCHING MEANS WHAT IT MEANS EVERYWHERE ELSE IN GAWP**: van der
    /// Waals spheres plus the 0.5 Å tolerance, heavy atoms only, water
    /// excluded — `contacting`'s rule, run the other way round, because a
    /// mate has no atoms in this structure's grid. Two definitions of
    /// "touching" in one program is how `residues touching ATP` and
    /// `residues at a crystal contact` start disagreeing about one pair.
    public func neighbourContacts() throws -> NeighbourContacts {
        let s = structure
        // 5 Å is §1.3's own default radius for the mates, and it BOUNDS the
        // search rather than defining a contact: a van der Waals contact is
        // under 5 Å by construction, so a copy further away cannot make one.
        let mates = try SymmetryExpander.mates(of: s, within: 5.0)
            .filter { !$0.isIdentity }
        // The assembly's own transforms, for the sorting above. An absent
        // or unreadable assembly is not an error here — it means every
        // contact is lattice, which is what a file with no assembly says.
        let biologicalTransforms = ((try? s.assemblyInstances()) ?? [])
            .map(\.transform)
        var crystal = Selection(universe: s.atomCount)
        var biological = Selection(universe: s.atomCount)
        // The mates by the names `SymmetryExpander` gave them — "symop 7 +
        // lattice (0,1,0)" — so a caller can SAY which copy made the
        // interface. A classification whose reason cannot be printed is a
        // classification a figure legend cannot honestly cite.
        var biologicalMates: [String] = []
        var crystalMates: [String] = []
        // NOT AN ERROR. A crystal whose neighbours all sit further than 5 Å
        // away has no contacts, and that is an answer; the empty selection
        // is right here and wrong when the lattice is UNKNOWN, which is why
        // the two cases are separated at the call site.
        guard !mates.isEmpty else {
            return NeighbourContacts(crystal: crystal, biological: biological,
                                     biologicalMates: [], crystalMates: [])
        }
        for m in mates {
            let isBiological = biologicalTransforms.contains {
                Self.sameTransform($0, m.transform)
            }
            // **COUNTED WHEN IT TOUCHES, not when it is near.** `mates`
            // returns the copies within 5 Å, which is the search bound and
            // not the contact rule: a copy can sit 4.8 Å away and touch
            // nothing. Reporting it as a contact would overstate the
            // packing by exactly the copies a reader would not see in the
            // picture.
            var touched = false
            for t in 0..<s.atoms.count {
                guard Self.contactable(s, t) else { continue }
                let p = m.transform.apply(x: s.atoms.x[t], y: s.atoms.y[t],
                                          z: s.atoms.z[t])
                let rt = Element.radius(z: s.atoms.elementZ[t])
                let probe = min(rt + Element.widestRadius + 0.5, gridCutoff)
                for n in grid.neighbours(ofX: p.x, p.y, p.z, radius: probe) {
                    guard Self.contactable(s, n) else { continue }
                    let dx = s.atoms.x[n] - p.x
                    let dy = s.atoms.y[n] - p.y
                    let dz = s.atoms.z[n] - p.z
                    let limit = rt + Element.radius(z: s.atoms.elementZ[n])
                        + 0.5
                    guard dx * dx + dy * dy + dz * dz <= limit * limit else {
                        continue
                    }
                    touched = true
                    if isBiological { biological.insert(n) }
                    else { crystal.insert(n) }
                }
            }
            guard touched else { continue }
            if isBiological { biologicalMates.append(m.provenance) }
            else { crystalMates.append(m.provenance) }
        }
        return NeighbourContacts(crystal: crystal, biological: biological,
                                 biologicalMates: biologicalMates,
                                 crystalMates: crystalMates)
    }

    /// Every spelling of the crystal copies, in one place. The noun table
    /// maps `the crystal contacts` onto the same entity, so a sentence can
    /// reach this phrase by either word.
    static func namesASymmetryMate(_ phrase: String) -> Bool {
        let p = phrase.lowercased()
        return p.contains("symmetry mate") || p.contains("crystal contact")
    }

    /// Heavy atoms, and no water. Water is excluded on the way OUT, as in
    /// `contacting`: a solvent shell is not what anybody writing "at a
    /// crystal contact" in a figure legend means, and a sentence that names
    /// water still gets it, because the exclusion lives here and not in the
    /// parser.
    private static func contactable(_ s: Structure, _ a: Int) -> Bool {
        s.atoms.elementZ[a] != 1 && s.residue(ofAtom: a).compID != "HOH"
    }

    /// **TWO TRANSFORMS ARE THE SAME WHEN THEY PUT THE ATOMS IN THE SAME
    /// PLACE**, to within a tolerance, because one comes from the symop
    /// table through the cell and the other from the file's own matrix:
    /// they agree in exact arithmetic and not in `Float`. 1e-3 on the
    /// rotation and 0.05 Å on the translation — far inside the 0.5 Å that
    /// decides a contact, and far outside the rounding in a deposited
    /// matrix written to ten decimal places.
    static func sameTransform(_ a: Transform, _ b: Transform) -> Bool {
        for i in 0..<9 where abs(a.rotation[i] - b.rotation[i]) > 1e-3 {
            return false
        }
        // Written out rather than `simd_distance`, because this file
        // imports Foundation and the grammar and nothing else, and one
        // comparison is not a reason to pull `simd` into it.
        let d = a.translation - b.translation
        return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot() < 0.05
    }

    private func contacting(_ target: Selection, tolerance: Float,
                            granular: Bool,
                            subject: Entity? = nil) throws -> Selection {
        let s = structure
        var hit = Selection(universe: s.atomCount)
        // **HEAVY ATOMS, AND NO WATER.** Marc's ruling of 2026-11-26, asked
        // with the alternatives in front of him.
        //
        // Hydrogens: a contact answer that changes depending on whether the
        // file was refined with riding hydrogens is not an answer about the
        // structure. ChimeraX's `contacts` counts them when they are there,
        // which is why the same query gives different lists on a neutron
        // structure and an X-ray one.
        //
        // Water: `residues touching ATP` returned the solvent shell as well
        // as the protein — 30 residues on the kinase, most of them HOH —
        // and nobody writing that in a figure legend means the waters. A
        // sentence that NAMES water still gets it: the exclusion is on what
        // comes back, not on what can be asked for.
        let wantsWater = subject == .water
            || target.atomIndices.contains {
                s.residue(ofAtom: $0).compID == "HOH"
            }
        func admissible(_ a: Int) -> Bool {
            if s.atoms.elementZ[a] == 1 { return false }
            if !wantsWater, s.residue(ofAtom: a).compID == "HOH" {
                return false
            }
            return true
        }
        for t in target.atomIndices where s.atoms.elementZ[t] != 1 {
            let rt = Element.radius(z: s.atoms.elementZ[t])
            // Query at the largest possible contact distance, then test exactly.
            // `Element.widestRadius`, not 2.1: see its own note. The
            // crystal-contact filter runs this same rule the other way
            // round, and the two must not disagree about one pair.
            let probe = min(rt + Element.widestRadius + tolerance, gridCutoff)
            for n in grid.neighbours(ofX: s.atoms.x[t], s.atoms.y[t], s.atoms.z[t],
                                     radius: probe) {
                let dx = s.atoms.x[n] - s.atoms.x[t]
                let dy = s.atoms.y[n] - s.atoms.y[t]
                let dz = s.atoms.z[n] - s.atoms.z[t]
                guard admissible(n) else { continue }
                let limit = rt + Element.radius(z: s.atoms.elementZ[n]) + tolerance
                if dx * dx + dy * dy + dz * dz <= limit * limit { hit.insert(n) }
            }
        }
        hit = hit.subtracting(target)
        return granular ? s.expandedToResidues(hit) : hit
    }

    private func property(_ f: Filter, granular: Bool) throws -> Selection {
        let s = structure
        let name = f.operands[0]

        // **A RANGE IS A THIRD COMPARISON, NOT TWO FILTERS — 2026-12-25.**
        //
        // `with <property> between <lo> and <hi>`, which is what a
        // continuous legend's ROW means: one band of the ramp, not
        // everything warmer than its lower edge.
        //
        // Both ends INCLUSIVE, and the bounds sorted so a reader who
        // writes them the other way round gets the band rather than
        // nothing. `below` stays strict, as it always was -- changing it
        // would move a count in every existing script.
        let isRange = f.operands.count >= 4 && f.operands[1] == "between"
        let above = f.operands[1] == "above"

        func number(_ k: Int) throws -> Float {
            let raw = f.operands[k]
            guard let v = Float(raw.split(separator: " ").first.map(String.init)
                                ?? raw) else {
                throw SelectionError.malformedOperand(filter: f.canonical,
                                                      operand: raw)
            }
            return v
        }
        var rangeLo: Float = 0, rangeHi: Float = 0
        if isRange {
            let a = try number(2), b = try number(3)
            rangeLo = min(a, b); rangeHi = max(a, b)
        }
        let threshold = isRange ? rangeLo : try number(2)

        // pLDDT is written into the B-factor column by AlphaFold, so the two
        // share a source but NOT a meaning: high B is bad, high pLDDT is good.
        // Conflating them would inverse a ramp, so each is named separately and
        // anything GAWP has not loaded is refused rather than approximated.
        let values: [Float]
        switch name {
        case "B-factor", "pLDDT": values = s.atoms.bFactor
        case "occupancy":         values = s.atoms.occupancy
        case "atom count":
            // Of the residue the atom is in: every atom of a residue
            // carries its residue's count, so the residue's mean is the
            // count and `atoms with atom count above 9` is the atoms of
            // such residues.
            values = (0..<s.atomCount).map {
                Float(s.residue(ofAtom: $0).atoms.count)
            }
        // SASA IS COMPUTED, NOT CARRIED.
        //
        // `select residues with SASA above 50` threw *"this structure
        // carries no SASA values"* — false in the same way the rainbow
        // refusal was. Shrake–Rupley needs nothing but coordinates and radii,
        // `gawp-cli sasa` has computed it since Phase 4, and `buried` /
        // `exposed` in this very file already call it on demand twenty lines
        // below. Only the NUMERIC filter refused.
        //
        // Per-atom, because the filter may be atom-granular; the
        // residue-granular path below takes the mean, which for SASA is the
        // right reduction — a residue's area is the sum of its atoms', and
        // the mean over its atoms orders residues the same way.
        case "SASA", "sasa", "accessibility":
            values = (sasa ?? ShrakeRupley.compute(s)).perAtom
        // **HYDROPHOBICITY, WHICH THE COLOURING HAD AND THE FILTER DID
        // NOT — 2026-12-25.**
        //
        // `colour the protein by hydrophobicity` has worked for months.
        // `select residues with hydrophobicity above 1.5` answered
        // "hydrophobicity is not loaded" — false in exactly the way the
        // SASA refusal above was false. Kyte–Doolittle needs nothing but
        // the residue name, and GAWP already had the table; it was in
        // `GAWPStyle`, which `GAWPData` cannot import, so the property
        // existed on one side of a module boundary and not the other.
        // The table now lives in `Hydrophobicity` and both read it.
        //
        // Marc asked for interactive legends including hydrophobicity's.
        // Its rows are Kyte–Doolittle BANDS — "greasy, > +1.5" — so the
        // only honest phrase for a row is the band itself. Giving the
        // greasy row `the hydrophobic residues` instead would select the
        // CHEMISTRY class, a different set from the one the row is
        // coloured by, and the key would be pointing at the wrong atoms.
        //
        // **A residue with no Kyte–Doolittle value is EXCLUDED, not
        // zero.** Zero would put every ligand, nucleotide, ion and water
        // in the middle of the scale, so `below -1.5` would be honest and
        // `above 1.5` would be honest while "neutral" quietly swept up
        // the whole solvent. `-.infinity` fails `> threshold` and
        // `.infinity` fails `< threshold`, so a residue off the scale is
        // never selected by either direction.
        case "hydrophobicity", "Kyte-Doolittle", "hydropathy":
            let kd = Hydrophobicity.perAtom(s)
            // A residue off the scale must fail EVERY comparison, the
            // range included -- `.nan` loses all three, which is exactly
            // the wanted answer and the reason it is used rather than an
            // infinity picked to suit one direction.
            values = kd.map { $0 ?? (isRange ? .nan : (above ? -.infinity : .infinity)) }
        default: throw SelectionError.propertyNotLoaded(name)
        }

        // **ONE PREDICATE, BOTH PATHS.** The atom-granular branch below
        // and the residue-granular branch after it each had their own
        // copy of the comparison; adding the range to one and not the
        // other is the defect this project finds in itself most often.
        func passes(_ v: Float) -> Bool {
            if isRange { return v >= rangeLo && v <= rangeHi }
            return above ? v > threshold : v < threshold
        }

        if !granular {
            return s.selection { passes(values[$0]) }
        }
        // For a residue-granular noun the residue's MEAN is compared, not each
        // atom: "residues with B-factor above 50" is a statement about residues.
        //
        // EXCEPT SASA, WHICH SUMS. A residue's accessible area IS the sum of
        // its atoms' — that is what the number means and what every table
        // in the literature reports. The mean orders residues identically,
        // so I nearly left it, but the THRESHOLD is the whole filter: a user
        // who writes `SASA above 50` means 50 Å² of residue, and against a
        // per-atom mean that selected NOTHING, because single atoms rarely
        // reach 50 Å².
        //
        // A reduction that silently rescales the user's number is a wrong
        // answer dressed as an empty one.
        let sums = ["SASA", "sasa", "accessibility"].contains(name)
        var out = Selection(universe: s.atomCount)
        for r in s.residues where !r.atoms.isEmpty {
            var sum: Float = 0
            for a in r.atoms { sum += values[a] }
            let v = sums ? sum : sum / Float(r.atoms.count)
            if passes(v) {
                for a in r.atoms { out.insert(a) }
            }
        }
        return out
    }

    private func flag(_ word: String, base: Selection,
                      granular: Bool) throws -> Selection {
        let s = structure
        func byResidueName(_ set: Set<String>) -> Selection {
            s.selection { set.contains(s.residue(ofAtom: $0).compID) }
        }
        switch word {
        case "hydrophobic": return byResidueName(ResidueChemistry.hydrophobic)
        case "charged":     return byResidueName(ResidueChemistry.charged)
        case "polar":       return byResidueName(ResidueChemistry.polar)
        case "aromatic":    return byResidueName(ResidueChemistry.aromatic)
        // **ACIDIC AND BASIC, 2026-11-26.** The sets were already here as
        // `negative` and `positive` — the chemistry was stated and had no
        // word to reach it, so `select all acidic residues` came back
        // *nothing in this structure is called 'acidic residues'*. Marc
        // asked for that sentence by name.
        //
        // The pairs are not synonyms in general — a residue's charge is a
        // property of the solution and its acidity is a property of the
        // sidechain — but at pH 7 for the twenty amino acids they pick out
        // the same residues, which is what every viewer means by them.
        case "acidic":      return byResidueName(ResidueChemistry.negative)
        case "basic":       return byResidueName(ResidueChemistry.positive)
        // **AND THE REST OF THEM**, after Marc said the six sentences were
        // examples rather than a list. Each word that means the same set as
        // another is routed to it here rather than given a set of its own,
        // so `nonpolar` and `hydrophobic` cannot drift apart.
        case "positive", "positively charged":
            return byResidueName(ResidueChemistry.positive)
        case "negative", "negatively charged":
            return byResidueName(ResidueChemistry.negative)
        case "aliphatic":   return byResidueName(ResidueChemistry.aliphatic)
        case "small":       return byResidueName(ResidueChemistry.small)
        case "tiny":        return byResidueName(ResidueChemistry.tiny)
        case "neutral":     return byResidueName(ResidueChemistry.neutral)
        case "nonpolar", "non-polar", "apolar":
            return byResidueName(ResidueChemistry.hydrophobic)
        case "sulfur-containing", "sulphur-containing":
            return byResidueName(ResidueChemistry.sulfurContaining)

        // **`SYMMETRY_MAPS.md` §1.5: WHAT SYMMETRY IS ACTUALLY FOR.**
        //
        // > Not "show mates" as an end in itself. Two real daily questions:
        // > **is this interface real?** and **is my ligand on a special
        // > position or at a crystal contact?** … The useful selector is
        // > contact-driven, and the filter term `a crystal contact`
        // > (`ANNOTATION.md` §8) is exactly this.
        //
        // Both terms have parsed since the multi-word flags went in and
        // both were refused here with "needs data GAWP has not computed
        // yet" — accurate, and a description of a GAP rather than of a
        // missing feature: the operators, the cell and
        // `SymmetryExpander.mates` arrived on 2026-11-28 and nothing asked
        // them either question.
        case "a crystal contact", "at a crystal contact",
             "a biological interface", "at a biological interface":
            let wantsBiological = word.contains("biological")
            guard s.cell != nil else {
                throw SelectionError.needsCrystalSymmetry(
                    word, because: "this file states no unit cell")
            }
            guard s.spaceGroupName != nil else {
                throw SelectionError.needsCrystalSymmetry(
                    word, because: "this file states no space group")
            }
            let split = try neighbourContacts()
            let hit = wantsBiological ? split.biological : split.crystal
            return granular ? s.expandedToResidues(hit) : hit

        // SYMMETRY_MAPS.md §2.4's worked example, and task 4.6's acceptance:
        // `select residues not well supported by density`.
        case "well supported by density", "not well supported by density":
            guard let support = effectiveDensitySupport else {
                // LOUD. The alternative is an empty selection, which reads as
                // "every residue is well supported" — a reassuring wrong
                // answer about the one thing a reviewer is checking.
                throw SelectionError.needsDensityMap(word)
            }
            let wantSupported = word == "well supported by density"
            var byResidue = [Bool?](repeating: nil,
                                    count: structure.residues.count)
            for r in support where r.residueIndex >= 0
                && r.residueIndex < byResidue.count {
                byResidue[r.residueIndex] =
                    DensitySupport.wellSupported(r, densityCriteria)
            }
            return s.selection { atom in
                let r = Int(s.atoms.residueIndex[atom])
                guard r >= 0, r < byResidue.count,
                      // A residue with too few samples is NEITHER supported
                      // nor unsupported. It is excluded from both answers,
                      // because "we could not tell" is a third state and
                      // folding it into either one would be a claim about
                      // evidence that was never examined.
                      let supported = byResidue[r] else { return false }
                return supported == wantSupported
            }

        // `surface residues` is what half the field says for `exposed`, and
        // it is the same computation: neighbour counts, not a residue's
        // name. Routed here rather than given a branch of its own, so the
        // two words cannot start meaning different things.
        case "buried", "exposed", "surface":
            // Real solvent accessibility (Shrake–Rupley), compared on the
            // RELATIVE value: 30 Å² is buried for tryptophan and fully exposed
            // for glycine, so absolute area cannot answer the question.
            let area = sasa ?? ShrakeRupley.compute(s)
            var out = Selection(universe: s.atomCount)
            for (i, r) in s.residues.enumerated() where !r.atoms.isEmpty {
                // A residue with no reference maximum has no relative
                // accessibility, so it is neither buried nor exposed rather
                // than defaulted into one of them.
                guard let buried = area.isBuried(residue: i) else { continue }
                if buried == (word == "buried") {
                    for a in r.atoms { out.insert(a) }
                }
            }
            return out

        // Conservation, variability and flexibility are transferred or computed
        // annotations, not properties of coordinates (`ANNOTATION.md` layers ②
        // and ③). `clashing` needs the validation report.
        case "conserved", "variable", "flexible", "rigid", "clashing":
            throw SelectionError.unsupportedFilter(word)
        default:
            throw SelectionError.unsupportedFilter(word)
        }
    }

    // MARK: - references

    /// A pronoun, `selection`, or a name the script gave — with or without
    /// its article.
    ///
    /// `atoms in selection` resolved and `atoms in the selection` answered
    /// *nothing in this structure is called 'the selection'*: the binding
    /// is keyed on the bare noun, the object position strips the article
    /// before it gets here, and a filter's target does not. The two
    /// spellings are one phrase to anyone writing them.
    private func boundName(_ lower: String) -> Selection? {
        if let n = bound(lower) { return n }
        if lower.hasPrefix("the ") { return nil }
        return nil
    }

    /// Resolves a name that appeared inside a filter: a chain, a component, a
    /// named selection, or an entity phrase.
    private func reference(_ raw: String, hint: Entity?) throws -> Selection {
        let s = structure
        let text = raw.trimmingCharacters(in: .whitespaces)
        let lower = text.lowercased()

        if let n = boundName(lower) { return n }

        // `of each residue`, `in every chain`: all of them. What it means
        // is in the count it is written with — see `inEach`.
        if Self.eachOf[lower] != nil { return s.selection { _ in true } }

        // **WHAT IS ON SHOW.** See `onShow`. Ahead of everything else: no
        // structure has a chain, a component or a motif called `visible`,
        // and before this the phrase fell to the last line of this
        // function and was told nothing in the structure is called that.
        if let asked = Self.visibility(lower) {
            guard let onShow else {
                throw SelectionError.couldNotResolveHere(
                    "which atoms are on show depends on what the script has "
                    + "hidden so far, and `\(text)` was read here without "
                    + "the script. It can be selected, counted, shown, "
                    + "hidden, coloured and labelled.")
            }
            // A residue is on show if any atom of it is, and hidden only
            // if none is: `the residues that have atoms displayed`.
            var residuesOnShow = Set<Int32>()
            if asked.wholeResidues {
                for i in 0..<s.atomCount where onShow.contains(i) {
                    residuesOnShow.insert(s.atoms.residueIndex[i])
                }
            }
            return s.selection { i in
                let shown = asked.wholeResidues
                    ? residuesOnShow.contains(s.atoms.residueIndex[i])
                    : onShow.contains(i)
                return shown != asked.hidden
            }
        }

        // **A MOTIF A DATABASE NAMED.** `ANNOTATION.md` §2's own examples:
        // `select the DFG motif`, `select 6.48`, `select CDR-H3`, `select
        // switch II`. Before this, all four refused — two of them on data
        // already in `Structure.motifs`, already colouring the figure and
        // already read back in prose by `StructureFacts`. See `MotifNames`.
        //
        // Ahead of `structureScope` and every later branch because a motif
        // name is the most specific thing the phrase can be: `TM3` is a
        // GPCRdb segment before it is anything else, and resolving it as a
        // chain id would answer a different question with no error.
        //
        // Sites as well as regions. `MotifRegions.split` moves a residue
        // the source named into `sites` when it is not part of a run of
        // three, and a user asking for the gatekeeper must not be told it
        // does not exist because it is one residue wide.
        // `motifs` wins a residue both name, which is the same precedence
        // `MotifPrecedence` applies between sources: a region is the better
        // answer where one exists.
        let assigned = s.assignedMotifs
        if let name = MotifNames.match(text, in: assigned) {
            var hit = Selection(universe: s.atomCount)
            for r in MotifNames.residues(named: name, in: assigned)
            where r >= 0 && r < s.residues.count {
                for a in s.residues[r].atoms { hit.insert(a) }
            }
            // A motif is a set of RESIDUES, so the answer is in residues:
            // every atom of every residue the source named, never the
            // subset that happens to carry the motif's own atoms.
            return hit
        }
        if let three = MotifNames.dfg(text, in: assigned) {
            var hit = Selection(universe: s.atomCount)
            for r in three where r >= 0 && r < s.residues.count {
                for a in s.residues[r].atoms { hit.insert(a) }
            }
            return hit
        }

        // **DOMAINS AND TOPOLOGY BANDS ARE NAMED REGIONS TOO, AND NOTHING
        // COULD SELECT ONE — 2026-12-25.**
        //
        // `assignedMotifs` is `motifs` merged with `sites`. `domains` and
        // `subdomains` are the same shape -- residue index to name -- and
        // were in neither, so `select the kinase domain` could not resolve
        // on any structure, however complete its annotation. The figure
        // could be COLOURED by domain and the sentence could not name one.
        //
        // Found through a defect of my own: build 93 gave every legend row
        // a selection phrase, and the domain legend's rows got
        // `the <domain>`. Those rows shipped as DEAD CONTROLS -- they
        // wrote a sentence that selected nothing. The motif and chain rows
        // had tests; the domain rows had none, which is the whole reason
        // nothing said so. See `LegendDomainRowTests`.
        //
        // **ORDER: narrower first.** A motif is narrower than a topology
        // band, which is narrower than the domain containing it, so a name
        // that two layers somehow share resolves to the smaller region --
        // the same precedence `MotifPrecedence` applies between sources.
        for layer in [s.subdomains, s.domains] {
            guard let layer, !layer.isEmpty,
                  let name = MotifNames.match(text, in: layer) else { continue }
            var hit = Selection(universe: s.atomCount)
            for r in MotifNames.residues(named: name, in: layer)
            where r >= 0 && r < s.residues.count {
                for a in s.residues[r].atoms { hit.insert(a) }
            }
            return hit
        }

        // **AND WHEN NOTHING WAS FETCHED, SAY WHAT WAS NOT FETCHED.**
        //
        // `nothing in this structure is called 'the DFG motif'` is false on
        // every kinase opened without a network: the structure has one, and
        // GAWP knows which database names it. R2 — a missing feature must be
        // loud — is not satisfied by a true-sounding denial.
        if assigned.isEmpty, let source = MotifNames.sourceThatNames(text) {
            throw SelectionError.needsAnnotationSource(text, source: source)
        }

        // **AND A REGION WE CAN SEE BUT WILL NOT MEASURE.** Checked after
        // the match, never before: if a future source ever does place CDR2,
        // the assignment answers and this branch is simply not reached. A
        // refusal that outranked a real answer would freeze today's limit
        // into the grammar.
        // **ONLY FOR A STRUCTURE OF THAT FAMILY.** A kinase asked for
        // `CDR-H2` was being told GAWP would not guess its CDR2's length,
        // which says the kinase has one. See `FamilyMotifs.unplaceable`.
        // The table holds a LIST per name, because a name need not be
        // unique across families, and the family picks the sentence. No
        // match means this structure is not of a family that refuses the
        // name, and it falls through to the true answer: `nothing in this
        // structure is called '…'`.
        if let nos = FamilyMotifs.unplaceable[MotifNames.normalise(text)],
           let no = nos.first(where: { $0.family == s.motifSource }) {
            let because = no.because
            throw SelectionError.cannotBePlaced(text, because: because)
        }

        // A BARE STRUCTURE NAME: `colour wild type in light grey`.
        //
        // `structureScope` has always handled this for the `of`/`in` FILTER
        // forms — `residues of the mutant` — and a bare name used as the
        // OBJECT never reached it. So §12.2's two colour lines resolved to
        // nothing and both structures took the default grey: the comparison
        // figure with its entire point removed, because the comparison IS the
        // colours.
        //
        // Naming this structure selects all of it; naming another selects
        // none OF THIS ONE, which is what lets one shared scene render
        // correctly for each member in turn.
        if let scope = structureScope(text) { return scope }

        // A model number, when the noun phrase said `model`. Hinted rather
        // than guessed: a bare "1" is a chain id as often as a model number,
        // and resolving it by shape would make `chain 1` mean something
        // different in a file that happens to have a model 1.
        if hint == .models, let m = modelReference(text) { return m }

        // A BARE NUMBER IN A RESIDUE LIST IS AN AUTHOR RESIDUE NUMBER.
        //
        // §5's `list` production applies to any entity, and once residues
        // could PARSE a list — `show residues 238, 240 and 242` — each
        // element arrived here and failed with *"nothing in this structure is
        // called '238'"*, which is false about a residue that is plainly
        // there.
        //
        // §9.1 calls the rule load-bearing: "`residue 238` always means
        // author numbering of the named structure. Never a global index.
        // Never `label_seq_id`." So this reads `authSeqID` and nothing else.
        if hint == .residues, let n = Int(text) {
            let sel = s.selection { a in
                s.residue(ofAtom: a).authSeqID == n
            }
            // LOUD when the number is not in the file. A residue list with a
            // typo in it would otherwise quietly select the others and the
            // figure would be short of one sidechain with nothing said.
            guard sel.count > 0 else {
                throw SelectionError.unresolvedReference("residue \(n)")
            }
            return sel
        }

        // "conformer A" — `GRAMMAR.md` §7.1's third axis.
        //
        // The spec is explicit that altlocs are **both present at once**,
        // occupancy-weighted, and that conflating them with frames "is how a
        // figure silently shows half a disordered sidechain". Showing both by
        // default is therefore right. But a figure that wants to discuss one
        // conformer must be able to NAME it, and `conformer A` parsed and
        // then failed with "nothing in this structure is called 'conformer
        // A'" — on crambin at 0.54 Å, where 381 of 843 atoms carry an altloc.
        //
        // Atoms with no altloc at all belong to EVERY conformer: a backbone
        // shared by two side-chain conformations is part of both, and
        // dropping it would break the chain `conformer A` is meant to show.
        if lower.hasPrefix("conformer ") || lower.hasPrefix("altloc ") {
            let id = text.split(separator: " ").dropFirst()
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            guard let letter = id.uppercased().unicodeScalars.first,
                  letter.isASCII else {
                throw SelectionError.unresolvedReference(text)
            }
            let code = UInt8(letter.value)
            let present = s.atoms.altLoc.contains(code)
            guard present else { throw SelectionError.unresolvedReference(text) }
            return s.selection {
                s.atoms.altLoc[$0] == 0 || s.atoms.altLoc[$0] == code
            }
        }

        // "chain A", "chains A and B"
        // **`of residue 355`, WHICH ONLY WORKED WITHOUT THE WORD.**
        //
        // A bare number resolves a few lines above, but only when the
        // noun being filtered is already residue-granular. `atoms named
        // PG of residue 355 of chain E` parses exactly right — three
        // filters, `named`, `of residue 355`, `of chain E` — and then
        // refused with *"nothing in this structure is called 'residue
        // 355'"*, about a residue plainly there, because this fell
        // through to the vague-term branch. `chain E` works one case
        // below by exactly this shape, and the asymmetry was invisible:
        // both are "of <kind> <id>".
        //
        // Found on 2026-12-08 looking for the sentence a click on a
        // ligand atom should write. Without it there is NO WAY TO SAY ONE
        // ATOM OF ONE RESIDUE: `atoms named O of chain E` takes the
        // backbone oxygen of every residue in the chain, and the `and`
        // form is a union, which returned all 31 atoms of ATP. §1 says
        // nothing changes the figure without a script line, so a click
        // that cannot be said is a click that cannot be made.
        //
        // **ONE NUMBER, not a list.** The chain branch below loops over
        // ids and unions them, and this was written to match it until
        // `atoms named CA of residues 50 and 51 of chain E` turned out to
        // be refused by the PARSER — "nested boolean logic is not part of
        // the grammar" — so the loop handled input that cannot arrive. A
        // union that never runs is a guard that cannot fail.
        if lower.hasPrefix("residue ") || lower.hasPrefix("residues ") {
            let rest = text.split(separator: " ").dropFirst()
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
            guard let n = Int(rest) else {
                throw SelectionError.unresolvedReference(text)
            }
            let sel = s.selection { a in
                s.residue(ofAtom: a).authSeqID == n
            }
            // LOUD when the number is not in the file, for the same reason
            // the bare-number branch above is: a typo would otherwise
            // quietly select nothing and leave the figure unchanged with
            // nothing said.
            guard !sel.isEmpty else {
                throw SelectionError.unresolvedReference(text)
            }
            return sel
        }

        if lower.hasPrefix("chain ") || lower.hasPrefix("chains ") {
            let ids = text.split(separator: " ").dropFirst()
                .map { String($0) }.filter { $0 != "and" && $0 != "," }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
            var out = Selection(universe: s.atomCount)
            var matched = false
            for id in ids {
                let sel = s.selection { a in
                    s.chains[s.residue(ofAtom: a).chainIndex].authAsymID == id
                }
                if !sel.isEmpty { matched = true }
                out = out.union(sel)
            }
            guard matched else { throw SelectionError.unresolvedReference(text) }
            return out
        }

        // GRAMMAR.md §6's VAGUE TERMS, which need a resolver GAWP has not
        // got. Listed from the spec verbatim:
        //
        //   "Vague terms requiring resolvers include: `the binding site`,
        //    `the pocket`, `the interface`, `the catalytic triad`,
        //    `the hinge`, `the HRD motif`, `the oxyanion hole`, and every
        //    superlative."
        //
        // `the pocket` and `the interface` are handled below — the first
        // refuses through `baseSet`, the second is computed geometrically
        // from inter-chain contacts, which is a real answer rather than a
        // guess. The rest reached the generic "nothing in this structure is
        // called …", which is FALSE about every kinase ever deposited.
        // **THE POCKET UNDER ITS OTHER NAMES IS NOT A TERM WITHOUT A
        // RESOLVER.** `select the active site` resolves — the grammar reads
        // it as `the pocket`, which this engine computes. As a filter's
        // target the same words arrived here as a NAME, met the list just
        // below, and were answered *"'the active site' is a vague term and
        // GAWP has no resolver for it yet"*. A refusal that is false of the
        // sentence one position to the left.
        if GrammarVocabulary.entity(named: lower) == .pocket {
            return try baseSet(.pocket)
        }

        if Self.vagueTerms.contains(lower) {
            throw SelectionError.needsResolver(text)
        }

        // An entity phrase used as a target: "the ligand", "the protein", "water".
        // Only the phrases that can name a target are listed; the grammar's full
        // synonym table is its own business and stays behind its module.
        if let e = Self.targetPhrases[lower] {
            return try baseSet(e)
        }
        // THE ARTICLE, ADDED OR OMITTED. `atoms of water` canonicalises the
        // operand to "the water", which the table does not list — while
        // `water` and `waters` are both there. A user cannot be expected to
        // know which spelling a clause will produce.
        //
        // Tried only AFTER the literal lookup, so a phrase that is in the
        // table with its article — "the pocket", "the interface" — still
        // matches itself. Stripping articles unconditionally is what broke
        // `call that the pocket` once before; this is the surgical form of
        // the same idea.
        if lower.hasPrefix("the "),
           let e = Self.targetPhrases[String(lower.dropFirst(4))] {
            return try baseSet(e)
        }
        if let e = Self.targetPhrases["the " + lower] {
            return try baseSet(e)
        }

        // A component id: ATP, HEM, HOH. Case-insensitive because users type
        // `atp` and the PDB stores `ATP`.
        // **THE ARTICLE IS NOT PART OF THE NAME.** `the ATP` came back
        // "nothing in this structure is called 'the ATP'", which is false
        // about a structure with ATP in it — and `the` is exactly how
        // anybody refers to the one ligand in a figure. Marc wrote `in
        // contact with the ATP` and `the co-factor`; fable found the same
        // thing from the other end, counting it among the quantifier and
        // article failures.
        //
        // Stripped HERE and not earlier, so the entity phrases above —
        // `the protein`, `the ligand`, `the map` — still match as the
        // phrases they are, and only a component id ever sees the bare
        // word.
        let bare = lower.hasPrefix("the ")
            ? String(text.dropFirst(4)) : text
        let upper = bare.uppercased()
        if s.components[upper] != nil || s.residues.contains(where: { $0.compID == upper }) {
            let sel = s.selection { s.residue(ofAtom: $0).compID == upper }
            if !sel.isEmpty { return sel }
        }

        // **AN ATOM NAME, WHEN THE PHRASE IS ABOUT ATOMS: `atoms named CB`.**
        //
        // Marc, 2026-11-26: *"select all cb atoms"*. The phrase parsed and
        // then came back "nothing in this structure is called 'CB'",
        // because `named` only ever looked at saved selections, component
        // ids and chains — the one identifier it did not consult was the
        // atom's own name, which `Structure.atomName` has carried all
        // along.
        //
        // **ONLY UNDER AN ATOM HINT**, so a residue phrase cannot match an
        // atom name by accident: `residues named CA` must stay a refusal
        // about a residue called CA rather than quietly selecting every
        // α-carbon in the structure. Case-insensitive, like the component
        // ids above, because people type `cb` and the PDB stores `CB`.
        if hint == .atoms {
            let wanted = text.uppercased()
            let sel = s.selection { s.atomName($0).uppercased() == wanted }
            if !sel.isEmpty { return sel }
        }

        // A bare chain id, when the hint says chains: `in A`.
        if hint == .chains, text.count <= 4 {
            let sel = s.selection { s.chains[s.residue(ofAtom: $0).chainIndex].authAsymID == text }
            if !sel.isEmpty { return sel }
        }

        // **`the heme` IS THE HEME, AND THE DATA FOR THAT IS COMMITTED.**
        //
        // `select the heme` answered *"nothing in this structure is called
        // 'the heme'"* about 1HHO, where the heme is sitting there as two
        // HEM groups — 86 atoms, which `select HEM` has always returned.
        // The sentence is in fable's 323 and the answer was false.
        //
        // **NOT A NICKNAME TABLE.** `Cofactors.byCompID` is the PDBe
        // cofactor list, already in this repository and already used by
        // `the cofactor`, and it maps a component id to its CLASS NAME:
        // HEM → "Heme", GSH → "Glutathione", FAD → "Flavin adenine
        // dinucleotide". So the class name IS the word people use, and
        // matching the typed word against the classes PRESENT IN THIS
        // STRUCTURE needs no new data and no guessing. `the glutathione`
        // and `the flavin` work for the same reason, and a class that is
        // not here refuses as any other unknown name does.
        //
        // Whole-word match against the class, not a prefix: `the heme` must
        // not also answer for a structure whose only cofactor is
        // "Hemoglobin-like" something.
        if let classed = cofactorClassNamed(lower), classed.count > 0 {
            return classed
        }

        // **A PRONOUN WITH NOTHING TO REFER TO.**
        //
        // `it`, `that`, `them`, `those`, `these` are §1.4's reference
        // register, and `named["it"]` is how a caller binds them (see
        // `withAntecedent`). Arriving HERE means nothing was bound, and the
        // honest answer is not "nothing in this structure is called 'it'" —
        // which is true of every structure ever deposited and tells a user
        // nothing about what to do next.
        //
        // Found 2026-11-27 by resolving what the PARSER produces: `invert
        // the selection` rewrites to `select atoms not in it` and `expand
        // the selection by 4 Å` to `select residues within 4 Å of it`, both
        // asserted by `SwitchAndAlgebraTests` at the level of the rewritten
        // TEXT, whose comment says *"`it` is GAWP's pronoun for the current
        // selection, so neither of these needs a new referent"*. Neither
        // sentence resolved. `select atoms not in it` is also one of the
        // sixteen canonical lines the on-device model is shown.
        // **`the selection` GETS ITS OWN REFUSAL, BECAUSE IT HAS ITS OWN
        // ANSWER.** A pronoun with nothing bound is told to say what it
        // means once; `the selection` is told to select something, which is
        // a different instruction and the only one that is true of it.
        // Marc's ruling of 2026-12-24, after this phrase was measured
        // colouring 327 atoms of 1CRN and reporting "ok" (§14).
        if lower == Self.selectionNoun {
            throw SelectionError.couldNotResolveHere(
                "nothing is selected, so `the selection` names nothing. "
                + "`select the ligand`, or click a residue, and `the "
                + "selection` means that from then on.")
        }

        if Self.pronouns.contains(lower) {
            throw SelectionError.couldNotResolveHere(
                "'\(text)' is GAWP's word for what is selected now, and "
                + "nothing is selected. Say what you mean once — `select "
                + "the ligand` — and `\(text)` refers to it from then on.")
        }

        // **A BARE ENTITY WORD AS A NAME MEANS A FILTER'S TARGET CARRIED A
        // CLAUSE, AND §5 KEEPS THOSE FLAT.**
        //
        // A target MAY describe itself with the two filters that say which
        // atoms it is — `of element MN`, `named CB` — and `describedTarget`
        // takes those. A clause-led one is different: in `within 4 Å of
        // residues that moved more than 2 Å`, the clause is as likely to
        // belong to the residues being SELECTED as to the target, and §5
        // gives it to the outer phrase.
        //
        // So the target arrives here as the bare word `residues`, and
        // "nothing in this structure is called 'residues'" is true and
        // tells a user nothing. §1.4's reference register is the spec's own
        // answer: describe it once, name it, use the name.
        if ["residues", "atoms", "chains", "sidechains", "backbone",
            "residue", "atom", "chain"].contains(lower) {
            throw SelectionError.couldNotResolveHere(
                "a filter's target cannot carry a clause — §5 keeps those "
                + "flat, so `within 4 Å of \(lower) that …` reads as two "
                + "filters on the thing you are selecting. Name it first: "
                + "`select \(lower) that …`, then `call that the ones I "
                + "mean`, then `select residues within 4 Å of the ones I "
                + "mean`. (`of element X` and `named X` need none of this: "
                + "those describe the target and are taken with it.)")
        }

        // **`the nucleotide` NAMES TWO DIFFERENT THINGS.**
        //
        // In a kinase it is the ATP in the active site; in a DNA structure
        // it is a base of the chain. One of fable's 323, and the answer was
        // *"nothing in this structure is called 'the nucleotide'"* — false
        // in both readings, since whichever one the user meant is in front
        // of them.
        //
        // The same ruling as `D184`: GAWP will not choose, and says both,
        // naming what this structure actually has. A kinase has no bases to
        // offer and a DNA duplex has no bound nucleotide, so in practice
        // the message is one sentence long.
        if ["the nucleotide", "nucleotide", "the nucleotides",
            "nucleotides"].contains(lower) {
            let bound = ligandCompIDs().sorted()
                .filter { ["ATP", "ADP", "AMP", "GTP", "GDP", "GMP", "ANP",
                           "ACP", "ADN", "NAD", "FAD"].contains($0) }
            let polymer = Set(s.residues.filter { !$0.atoms.isEmpty }
                .map { $0.compID.uppercased() })
                .intersection(["DA", "DC", "DG", "DT", "DU",
                               "A", "C", "G", "U"])
            var options: [String] = []
            if !bound.isEmpty {
                options.append("the bound one — `select "
                               + bound.joined(separator: "` or `select ") + "`")
            }
            if !polymer.isEmpty {
                options.append("a base of the chain — `select the nucleic "
                               + "acid`, or `select residue <n>`")
            }
            guard !options.isEmpty else {
                throw SelectionError.couldNotResolveHere(
                    "this structure has neither a bound nucleotide nor a "
                    + "nucleic acid chain, so there is nothing `\(text)` "
                    + "could mean here.")
            }
            // **ONE READING IS NOT AN AMBIGUITY — AND SO IT IS NOT A
            // REFUSAL EITHER, since 2026-12-29.**
            //
            // The first version said "means two things and GAWP will not
            // choose" and then offered a single option, which is a refusal
            // arguing with itself. The second said "here it can only be
            // the bound one — `select ATP`" and still refused: it named
            // the answer and declined to give it. That was one of the four
            // dead sentences on fable's 323 — `select the nucleotide`, on
            // a kinase with ATP in the active site.
            //
            // The ruling this implements is `D184`'s and is unchanged:
            // GAWP will not CHOOSE. With one reading there is no choice to
            // decline. Where a structure has both — a polymerase with a
            // nucleic acid chain and a bound dNTP — the refusal below
            // still stands and still names both.
            if options.count == 1 {
                if !bound.isEmpty {
                    let codes = Set(bound)
                    return s.selection {
                        codes.contains(s.residue(ofAtom: $0).compID.uppercased())
                    }
                }
                return try baseSet(.nucleicAcid)
            }
            throw SelectionError.couldNotResolveHere(
                "`\(text)` means two things and this structure has both, so "
                + "GAWP will not choose: " + options.joined(separator: "; or ")
                + ".")
        }

        // **A STYLE IS A REPRESENTATION, NOT ATOMS.**
        //
        // `select the surface`, `colour the surface by electrostatics`.
        // "Nothing in this structure is called 'the surface'" is true and
        // tells a user nothing: the surface is on their screen. The styles
        // are listed from `Style`'s own cases by the scene, which this
        // module cannot import — so the words are checked here against the
        // same spellings, and `styleWordsAgree` fails if the two drift.
        // **A FLAG WITH ITS NOUN LEFT OFF.** `select hydrophobic` reads as
        // a name, because `call that hydrophobic` is a legal sentence and
        // the parser cannot know whether anyone said it. Nothing is bound
        // to the word here, so say what it is and what the sentence was
        // probably for — 32 of the 36 flags answered only *nothing in this
        // structure is called 'charged'*.
        do {
            let bare = lower.hasPrefix("the ") ? String(lower.dropFirst(4)) : lower
            if GrammarVocabulary.flags.contains(bare) {
                throw SelectionError.couldNotResolveHere(
                    "`\(bare)` describes residues rather than naming "
                    + "anything, and no selection has been called that. "
                    + "Say which: `\(bare) residues`.")
            }
        }

        // **ANY NOUN THE PARSER ACCEPTS AS AN OBJECT IS A TARGET TOO.**
        //
        // `targetPhrases` above is this module's own list of the nouns a
        // filter may point at, and it had fallen behind the grammar's by 65
        // spellings: the strands, the helices, the loops, the small
        // molecules, every hyphenated terminus. Asked of the grammar's
        // table instead, after everything more specific has had its turn —
        // a component id or a chain called `SC` still wins over the
        // abbreviation for sidechains.
        //
        // Only nouns that are made of atoms. `residues`, `atoms` and
        // `chains` have the message just above, which is the right one;
        // the map, the view and the session are not selections at all.
        if let e = GrammarVocabulary.entity(named: lower),
           Self.atomBearingTargets.contains(e) {
            return try baseSet(e)
        }

        // **AND ITS PLURAL.** `hide cartoons` is a line GAWP writes and
        // the scene reads — `SceneState.namesAStyle` drops the `s` — and
        // this said *nothing in this structure is called 'cartoons'* about
        // it, so the one-statement `render` refused a sentence `run`
        // carried out. Found 2026-12-30 by the coverage harness, which
        // asks `render`.
        var styleNoun = lower.hasPrefix("the ")
            ? String(lower.dropFirst(4)) : lower
        if !Self.styleWords.contains(styleNoun), styleNoun.hasSuffix("s"),
           Self.styleWords.contains(String(styleNoun.dropLast())) {
            styleNoun = String(styleNoun.dropLast())
        }
        if Self.styleWords.contains(styleNoun) {
            throw SelectionError.notAnAtomSelection(
                text,
                because: "a \(styleNoun) "
                    + "is a way of DRAWING atoms rather than a set of them. "
                    + "`show <selection> as \(styleNoun)` "
                    + "draws it and `hide \(lower)` takes it off.")
        }

        // **THE SEQUENCE PANEL IS PART OF THE WINDOW, NOT THE FIGURE.**
        //
        // `show the sequence` is an ACTION the command bar performs — it
        // opens the panel and writes no statement, because fable's rule 3
        // keeps chrome out of a figure's provenance. A `.gawp` FILE
        // therefore cannot open one, and a file containing that line
        // reached here as a name and answered "nothing in this structure is
        // called 'the sequence'", which is true and explains nothing.
        //
        // The message says which of the two it is, so somebody who typed
        // the line into a script learns the rule rather than the symptom.
        if ["the sequence", "sequence", "the sequences"].contains(lower) {
            throw SelectionError.notAnAtomSelection(
                text,
                because: "it is the chain read out as letters, in a panel "
                    + "beside the figure. Typing `show the sequence` opens "
                    + "it; a SCRIPT cannot, because a panel is part of the "
                    + "window rather than part of the figure and an "
                    + "exported figure is the same either way.")
        }

        // **SYMMETRY, THE UNIT CELL AND THE ASSEMBLY ARE IN THE FILE.**
        //
        // The last three of fable's 323 that are not decisions, and the
        // refusal was the uninformative kind: *"nothing in this structure
        // is called 'the unit cell'"* — false of any crystal structure, and
        // false in the same way the metal, the cofactor and the heme were.
        // 1ATP carries its assembly (a 2-mer with one generator) and its
        // symmetry operations, and `Structure` has read both since Phase 1.
        //
        // What is missing is the ability to BUILD the copies, which is the
        // `SYMMETRY_MAPS.md` work. Saying that is the difference between a
        // missing feature and a wrong answer about the data — R2's own
        // distinction — and the message names what the file holds so a
        // reader knows the information is there to be used.
        // **AND THE ASSEMBLY IS NOT THE SAME QUESTION AS THE LATTICE.**
        //
        // The first version of this said, for all six spellings, that GAWP
        // "does not BUILD the copies yet". Measured against 1ATP, the
        // structure it was written for, that is wrong: 1ATP declares
        // `assembly 1 (2-mer) — 1 generator(s)`, the generator is the
        // identity over two asym ids, and both chains are already in the
        // file. There are no copies to build and none missing.
        //
        // Worse, for a structure whose assembly DOES generate copies,
        // `SceneRenderer.build` has drawn them since the gap in its own
        // comment was closed — so "does not build them" would be false in
        // the other direction.
        //
        // Three different answers, so three branches. The thing they share
        // is `SYMMETRY_MAPS.md` §1.2: an instance is a transform plus a
        // label, never atoms, so none of these is ever an atom selection
        // however much of it GAWP builds.
        if ["the biological assembly", "biological assembly", "the assembly"]
            .contains(lower) {
            let instances = (try? AssemblyExpander.instances(of: s)) ?? []
            let generated = instances.filter { !$0.isIdentity }.count
            let name = s.assemblies.first { $0.id == "1" }?.id
                ?? s.assemblies.first?.id
            if s.assemblies.isEmpty {
                throw SelectionError.couldNotResolveHere(
                    "this file declares no biological assembly, so there is "
                    + "nothing for `\(text)` to name. What is on screen is "
                    + "the asymmetric unit, which is all the file holds.")
            }
            if generated == 0 {
                throw SelectionError.couldNotResolveHere(
                    "assembly \(name ?? "1") is what you are already looking "
                    + "at: its generator is the identity, so the deposited "
                    + "chains ARE the assembly and nothing is copied. "
                    + "`\(text)` has no atoms of its own to select.")
            }
            throw SelectionError.couldNotResolveHere(
                "assembly \(name ?? "1") is already drawn — \(generated) "
                + "generated cop\(generated == 1 ? "y" : "ies") beside the "
                + "deposited chains. They are instances rather than atoms "
                + "(SYMMETRY_MAPS.md §1.2: a transform and a label), so "
                + "`\(text)` is not something a selection can name.")
        }
        // **`the symmetry mates` LEFT THIS LIST when it became an Entity.**
        //
        // It stayed for one build and made the new `case .symmetryMates`
        // unreachable — a guard that cannot fail, created and caught inside
        // ten minutes, because this string branch runs before entity
        // resolution. The lattice spellings below have no entity of their
        // own and still belong here.
        // **THE UNIT CELL IS NOT IN THIS LIST ANY MORE.** It was lumped
        // with the symmetry nouns and refused on the grounds that GAWP
        // "does not place the copies yet" — a message that had outlived
        // its own limitation twice over. Mates ARE placed: `show the
        // symmetry mates` returns 8 for 1ATP with its symops and
        // translations. And a cell box never needed them: it is twelve
        // edges from a, b, c, α, β, γ, all of which that very refusal
        // printed back to the reader while declining to draw them.
        if ["symmetry", "symmetry copies"]
            .contains(lower) {
            let assemblies = s.assemblies.count
            let ops = s.operations.count
            var has: [String] = []
            if assemblies > 0 {
                has.append("\(assemblies) assembl\(assemblies == 1 ? "y" : "ies")")
            }
            if ops > 0 { has.append("\(ops) symmetry operation(s)") }
            // `couldNotResolveHere`, passed through verbatim.
            // `unsupportedEntity` quotes its argument as a noun's NAME and
            // appends "needs data GAWP has not computed yet" — which made
            // this read as a whole sentence in quotation marks with a
            // second reason bolted onto the end. The same mistake as the
            // apo pocket's first message, eight hours apart.
            // **AND IT NAMES THE CELL IT CANNOT EXPAND.** Saying "the
            // space group and cell are there" while being unable to state
            // either was a claim the message could not back; they are read
            // now, so it says them.
            var carries = has
            if let g = s.spaceGroupName {
                // **AND HOW MANY OPERATORS THAT GROUP HAS.** The table is
                // carried now (`SpaceGroupTable`, generated from gemmi), so
                // the message can state the number instead of implying GAWP
                // does not know it. What is missing is the expansion, not
                // the operators — and a refusal that says which of the two
                // is the difference between a missing feature and a gap in
                // the data.
                let n = (try? Symop.operators(ofSpaceGroup: g))?.count
                carries.append("space group \(g)"
                               + (n.map { " (\($0) operators)" } ?? ""))
            }
            if let c = s.cell { carries.append("cell \(c.described)") }
            throw SelectionError.couldNotResolveHere(
                "GAWP reads this file's symmetry"
                + (carries.isEmpty ? "" : " — \(carries.joined(separator: ", "))")
                + " — and does not place the copies yet. The operators "
                + "are known; applying them to the atoms and drawing the "
                + "result is the part that is missing, so there are no "
                + "mates to select. Biological assemblies are a separate "
                + "thing and are drawn. (`SYMMETRY_MAPS.md` §1.)")
        }

        // **A LABEL IS A DECORATION, NOT ATOMS.**
        //
        // `select the labels` and `colour the labels red` land here, and
        // "nothing in this structure is called 'the labels'" is the same
        // uninformative truth as it was for `it`: no structure has anything
        // called that, and the sentence a user wants is about the labels
        // they just put on.
        // **AND SO ARE THE SCALE BAR AND THE LEGEND — 2026-12-30.** `hide
        // the scale bar` was looked up as though a residue might be called
        // that. `Furniture` decides what counts, so this, the scene and
        // the save panel cannot come to disagree about it.
        // **AND NEITHER IS A QUESTION.** `show the version` was looked up
        // the same way. `Report` says which objects are questions.
        if let report = Report.named(text) {
            throw SelectionError.notAnAtomSelection(text, because:
                "it is a question about the program or the file, and "
                + "not part of the molecule. `\(report.sentence)` answers "
                + "it, on a line of its own.")
        }
        if Furniture.names(text) {
            let because: String
            if Furniture.scaleBar(text) != nil {
                because = "the scale bar is drawn on the figure rather "
                    + "than being part of the molecule. `show the scale "
                    + "bar` and `hide the scale bar` switch it, and `show "
                    + "a 10 Å scale bar` chooses its length."
            } else if Furniture.isLegend(text) {
                because = "the legend is drawn on the figure rather than "
                    + "being part of the molecule. `show the legend` and "
                    + "`hide the legend` switch it."
            } else {
                because = "it is the page rather than part of the "
                    + "molecule. `label the figure as Kinase with ATP` "
                    + "gives it a title and `hide the title` takes it off."
            }
            throw SelectionError.notAnAtomSelection(text, because: because)
        }
        if ["the labels", "labels", "the label"].contains(lower) {
            throw SelectionError.notAnAtomSelection(
                text,
                because: "labels are drawn on the figure rather than being "
                    + "part of the molecule. `label <selection>` adds them "
                    + "and `hide the labels` takes them all off.")
        }

        // **`select nothing` IS AN INSTRUCTION, NOT A NAME.**
        //
        // `deselect` canonicalises to it, and the engine looked the word up
        // as though a residue might be called "nothing": *"nothing in this
        // structure is called 'nothing'"*. The scene clears the selection on
        // this statement (`SceneState.selected`), so the sentence works in
        // the app and only its report was wrong.
        if lower == "nothing" || lower == "none" {
            throw SelectionError.notAnAtomSelection(
                text,
                because: "it is the empty selection. `select nothing` "
                    + "clears what is selected; nothing needs looking up.")
        }

        // **`D184` NAMES TWO DIFFERENT THINGS, so it says both.**
        //
        // `Asp184` has rewritten to `residue 184 named ASP` since 1.42, and
        // that rewrite is deliberately restricted to THREE-letter codes.
        // The comment on `rewriteResidueCodeAndNumber` records why: *"`D184`
        // means Asp184 to one reader and chain D residue 184 to another, and
        // both conventions are in daily use. A rewrite would have to choose,
        // silently, in a sentence about an atom someone is going to publish.
        // It stays refused, where the model can ask which was meant."*
        //
        // It did not stay refused. It parsed as a NAME and came back
        // "nothing in this structure is called 'D184'" — which is false of
        // 1ATP, where chain E residue 184 is an aspartate and D184 is what
        // the paper calls it. The decision was right; the message was the
        // part that never happened. A component id of the same shape (`G39`,
        // `A12`) resolves above and never reaches here.
        if let (code, number) = Self.oneLetterCodeAndNumber(text) {
            // **`D184` IS ASP184. Marc's ruling, 2026-11-29:** *"D184 means
            // Asp184 and NOT chain D residue 184, D184 is the correct
            // nomenclature for the residue and not the chain."*
            //
            // It used to refuse and name both readings, on the argument
            // that both conventions are in daily use and a silent choice
            // would be made in a sentence about an atom somebody is going
            // to publish. The argument was sound and the premise was not:
            // this is how a paper writes a residue, and a chain is written
            // `chain D` when it is meant.
            //
            // **AND IT IS SAFE HERE, WHERE IT WOULD NOT BE IN THE PARSER.**
            // A component id of this shape — `G39` in a duplex, `A12` —
            // resolves far above this line, so by the time a name reaches
            // here it is not a component in this structure. Rewriting
            // one-letter codes in the parser instead would have turned
            // guanine 39 into glycine 39 in every nucleic-acid structure,
            // which is the kind of silent wrong answer this whole file is
            // arranged to prevent.
            // Each code that letter can mean, standard first. A paper
            // writes a methylated lysine K72 as well, so a structure that
            // has MLY where another has LYS answers the same sentence.
            let codes = Self.oneLetterCodesAndNumber(text)?.0 ?? [code]
            for candidate in codes {
                let residue = s.selection { a in
                    let r = s.residue(ofAtom: a)
                    return r.compID == candidate && r.authSeqID == number
                }
                if !residue.isEmpty { return residue }
            }
            // Read as a residue and there is no such residue. The chain
            // form is named because somebody who meant it needs the words,
            // not because GAWP is still undecided.
            let chain = text.prefix(1).uppercased()
            throw SelectionError.couldNotResolveHere(
                "'\(text)' means \(code)\(number), and this structure has "
                + "no \(code) at \(number). If you meant residue "
                + "\(number) of chain \(chain), say `residue \(number) of "
                + "chain \(chain)`.")
        }

        throw SelectionError.unresolvedReference(text)
    }

    /// The atoms of every component here whose PDBe cofactor class is the
    /// word that was typed, or nil when no class matches.
    ///
    /// The article is dropped first and the comparison is on whole words,
    /// so `the heme` matches the class "Heme" and nothing matches a class
    /// that merely contains the word.
    func cofactorClassNamed(_ text: String) -> Selection? {
        var want = text
        for prefix in ["the ", "a ", "an "] where want.hasPrefix(prefix) {
            want = String(want.dropFirst(prefix.count))
            break
        }
        guard !want.isEmpty else { return nil }
        let s = structure
        var wanted: Set<String> = []
        for a in 0..<s.atomCount where s.atoms.isHetatm[a] {
            let id = s.residue(ofAtom: a).compID.uppercased()
            guard let klass = Cofactors.byCompID[id] else { continue }
            if klass.lowercased() == want { wanted.insert(id) }
        }
        guard !wanted.isEmpty else { return nil }
        return s.selection { wanted.contains(s.residue(ofAtom: $0).compID.uppercased()) }
    }

    /// `D184` → ("ASP", 184), and nil for anything else.
    ///
    /// Only a letter that IS an amino-acid code: `X7` is not a residue and
    /// must stay an ordinary unresolved name.
    static func oneLetterCodeAndNumber(_ text: String) -> (String, Int)? {
        guard let (codes, number) = oneLetterCodesAndNumber(text),
              let first = codes.first else { return nil }
        return (first, number)
    }

    /// **EVERY THREE-LETTER CODE THAT LETTER CAN MEAN, STANDARD FIRST.**
    ///
    /// This was `oneLetterTable.first(where: { $0.value == want })`, which is
    /// a search over a DICTIONARY: `K` maps from `LYS` and also from `KCX`,
    /// `MLY`, `M3L` and `ALY`, the modified lysines the table carries so a
    /// methylated structure still aligns against its native counterpart, and
    /// `first` over a dictionary returns whichever the hash seed puts first.
    /// Measured on 1ATP: `select K72` resolved to **MLY**72 and refused,
    /// about a structure whose catalytic LYS72 is one of the most written-
    /// about residues in the kinase literature. The same binary could answer
    /// differently on the next launch.
    ///
    /// So the order is stated rather than discovered: the standard residue
    /// first, then the modified forms, each tried against the structure in
    /// turn. `K72` is LYS72 where there is one and MLY72 where the file has
    /// a methylated lysine there, which is what the paper means by K72 in
    /// both cases. Alphabetical among the modified ones, so two runs of the
    /// same binary cannot disagree.
    public static func oneLetterCodesAndNumber(_ text: String) -> ([String], Int)? {
        guard text.count >= 2, let letter = text.first,
              letter.isLetter else { return nil }
        let digits = String(text.dropFirst())
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber),
              let number = Int(digits) else { return nil }
        let want = Character(letter.uppercased())
        let all = Aligner.oneLetterTable
            .filter { $0.value == want && $0.key.count == 3 }
            .map(\.key)
        guard !all.isEmpty else { return nil }
        let standard = all.filter { ComponentRef.aminoAcids.contains($0) }.sorted()
        let modified = all.filter { !ComponentRef.aminoAcids.contains($0) }.sorted()
        return (standard + modified, number)
    }

    /// §1.4's reference register, matching the grammar's own set and the
    /// command layer's. Three copies of a word list is two too many, and
    /// this one exists because `GAWPData` cannot import `GAWPStyle`; the
    /// test `pronounSetsAgree` fails if they ever diverge.
    public static let pronouns: Set<String> = ["it", "that", "them",
                                               "those", "these"]

    /// **WHAT `the selection` COLLAPSES TO, AND IT IS NOT A PRONOUN.**
    ///
    /// The parser rewrites the words to this single token; it binds to what
    /// `select` set, where a pronoun binds to the last phrase mentioned.
    /// Spelled here rather than read from `GrammarVocabulary` for the same
    /// reason the set above is — `referentsAgree` fails if the two diverge.
    public static let selectionNoun = "selection"

    /// The style names, as `GAWPStyle.Style` spells them. `GAWPData` cannot
    /// import `GAWPStyle`, which is why this list is here; the test
    /// `styleWordsAgree` compares the two and fails if either moves.
    public static let styleWords: Set<String> = [
        "lines", "sticks", "ball and stick", "spheres", "dots",
        "cartoon", "ribbon", "tube", "worm", "trace",
        "surface", "mesh", "volume", "slice",
    ]

    /// **BINDS THE PRONOUNS TO WHAT THEY REFER TO**, by resolving the
    /// antecedent phrase once and naming the result.
    ///
    /// `named` already carries `call that X` selections and is consulted
    /// before every other interpretation of a bare word, so binding `it`
    /// there makes `colour it blue`, `select atoms not in it` and `select
    /// residues within 4 Å of it` resolve through exactly the path a named
    /// selection does — rather than a second mechanism that would answer
    /// differently in some case nobody thought to try.
    ///
    /// An antecedent that does not resolve binds nothing, so the message
    /// above still fires: a pronoun pointing at a phrase that selects no
    /// atoms is the same situation as a pronoun pointing at nothing.
    /// **BINDS THE PRONOUNS TO ATOMS**, which is the form a script needs.
    ///
    /// The phrase form below could not chain: after `select atoms not in
    /// it`, the scene's antecedent is the PHRASE "atoms not in it", and
    /// re-resolving that phrase needs the antecedent that preceded it. A
    /// script is a chain of such statements, so what travels forward is the
    /// SELECTION, resolved once, exactly as the user left it.
    ///
    /// Caught by `theScriptIsQuiet`, running the four sentences in the order
    /// a user would type them. The first three passed statement by
    /// statement; the fourth is where the chain was.
    public func binding(pronounsTo sel: Selection) -> SelectionEngine {
        var bound = self
        for p in Self.pronouns { bound.named[p] = sel }
        return bound
    }

    /// **BINDS `the selection`, AND ONLY FROM A REAL SELECTION.**
    ///
    /// Deliberately not folded into `binding(pronounsTo:)`. That one is
    /// called with the ANTECEDENT — the last phrase any of `show`, `colour`,
    /// `hide` or `select` mentioned — and binding this word there is exactly
    /// the defect Marc ruled on: `colour the selection in red` answering
    /// with whatever was last coloured. A caller that has only an antecedent
    /// must not be able to bind this word by accident, so it has to ask.
    public func binding(selectionTo sel: Selection) -> SelectionEngine {
        var bound = self
        bound.named[Self.selectionNoun] = sel
        return bound
    }

    public func withAntecedent(_ phrase: String?) -> SelectionEngine {
        guard let phrase, !phrase.isEmpty,
              !Self.pronouns.contains(phrase.lowercased()),
              phrase.lowercased() != Self.selectionNoun else { return self }
        // **THROUGH THE GRAMMAR, not `.literal`.** The antecedent is a noun
        // PHRASE — "the ligand", "residues within 5 Å of ATP" — and
        // `.literal` sends it to `reference`, which reads names and chains
        // and would answer "nothing is called 'the ligand'" for a phrase the
        // grammar parses perfectly. `select <phrase>` is how the phrase was
        // written in the first place, so it is how it is read back.
        guard let st = try? Canon.parse("select " + phrase),
              let object = st.object,
              let sel = try? resolve(object), sel.count > 0 else { return self }
        // **A COPY, mutated.** Rebuilding through `init` dropped
        // `densitySupport` and `densityCriteria`, so a bound pronoun silently
        // disabled the density filters for the rest of the statement — the
        // kind of loss that shows up as a different defect somewhere else.
        return binding(pronounsTo: sel)
    }
}

/// The last few cavity searches, by what was searched. See
/// `SelectionEngine.cavities`.
final class CavityCache: @unchecked Sendable {
    static let shared = CavityCache()
    private let lock = NSLock()
    private var kept: [(key: Int, value: Cavities.Result)] = []

    func value(for key: Int) -> Cavities.Result? {
        lock.lock()
        defer { lock.unlock() }
        return kept.first { $0.key == key }?.value
    }

    func keep(_ value: Cavities.Result, for key: Int) {
        lock.lock()
        defer { lock.unlock() }
        kept.removeAll { $0.key == key }
        kept.append((key, value))
        if kept.count > 4 { kept.removeFirst() }
    }
}
