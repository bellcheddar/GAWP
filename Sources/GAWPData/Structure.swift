// The parsed structure model.
//
// Layout is struct-of-arrays, not array-of-structs, for two reasons that both
// come from `RENDERER.md`: the renderer uploads positions, radii and colours as
// separate Metal buffers, and a trajectory keeps one position array per frame
// against a single shared topology. An array of atom objects would force a
// gather on every frame and a copy on every upload.
//
// Numbering: author and label frames are BOTH retained for every residue.
// `GRAMMAR.md` §9.1 makes author numbering the default frame — it is what the
// paper says and what the user types — but label numbering is what the mmCIF
// dictionary keys on, and SIFTS maps through it, so discarding either one makes
// a whole class of cross-reference impossible later.

import Foundation

public enum EntityType: String, Sendable {
    case polymer, nonPolymer = "non-polymer", water, branched, macrolide
    case unknown

    init(cif: String?) {
        switch cif?.lowercased() {
        case "polymer": self = .polymer
        case "non-polymer": self = .nonPolymer
        case "water": self = .water
        case "branched": self = .branched
        case "macrolide": self = .macrolide
        default: self = .unknown
        }
    }
}

/// What kind of polymer an entity is, from `entity_poly.type`.
///
/// `EntityType` only says *polymer*, and that is not enough to tell a protein
/// from a strand of DNA. The file states which — `polypeptide(L)` against
/// `polydeoxyribonucleotide` — and it was **read for the sequence and thrown
/// away**, so `the protein` selected the DNA in a protein–DNA complex. A
/// silent wrong answer in precisely the structures where it matters most.
public enum PolymerKind: String, Sendable, Equatable {
    case polypeptide, dna, rna, hybrid, saccharide, other

    public init(cif: String?) {
        let t = (cif ?? "").lowercased()
        if t.contains("polypeptide") { self = .polypeptide }
        else if t.contains("polydeoxyribonucleotide")
                 && t.contains("polyribonucleotide") { self = .hybrid }
        else if t.contains("polydeoxyribonucleotide") { self = .dna }
        else if t.contains("polyribonucleotide") { self = .rna }
        else if t.contains("saccharide") { self = .saccharide }
        else { self = .other }
    }

    /// DNA, RNA, or a hybrid strand.
    public var isNucleicAcid: Bool {
        self == .dna || self == .rna || self == .hybrid
    }
}

/// How the structure was determined, from `exptl.method`.
///
/// Read because a HEURISTIC was not good enough. I guessed predicted-ness from
/// the B-factor range — 0…100 with values above 90 — and it fired on
/// haemoglobin, a 1983 crystal structure, because B-factors of 60–100 Å² are
/// entirely ordinary in a flexible loop. The file states the answer on one
/// line and I had written "the reader does not capture `exptl.method`, which
/// would settle it outright" rather than capturing it.
public enum ExperimentalMethod: String, Sendable, Equatable {
    case xray, electronMicroscopy, nmr, neutron, predicted, other, unknown

    public init(cif: String?) {
        let t = (cif ?? "").uppercased()
        if t.isEmpty { self = .unknown }
        else if t.contains("X-RAY") || t.contains("XRAY") { self = .xray }
        else if t.contains("ELECTRON MICROSCOPY")
                 || t.contains("ELECTRON CRYSTALLOGRAPHY") {
            self = .electronMicroscopy
        }
        else if t.contains("NMR") { self = .nmr }
        else if t.contains("NEUTRON") { self = .neutron }
        else if t.contains("PREDICT") || t.contains("THEORETICAL") {
            self = .predicted
        }
        else { self = .other }
    }

    /// Whether the model is computed rather than measured.
    ///
    /// AlphaFold and Boltz files carry no `exptl` block at all, so `unknown`
    /// counts: a file that states no experiment was not an experiment. A real
    /// deposition always states one.
    /// **ONLY A STATED PREDICTION COUNTS.**
    ///
    /// This read `self == .predicted || self == .unknown`, on the true
    /// premise that an AlphaFold file carries no `exptl` block -- and so
    /// does every OTHER file that lacks the category. A stripped or
    /// pipeline-produced CIF of a crystal structure was therefore classed as
    /// a prediction, and `LoadDefaults` coloured it BY pLDDT: 1UBQ, a 1.8 A
    /// X-ray structure, opened with an AlphaFold confidence legend over its
    /// own B-factors and every atom in one band. The figure looks
    /// authoritative and is wrong about where the data came from, which is
    /// the one thing §9 exists to protect.
    ///
    /// A prediction is now recognised by POSITIVE EVIDENCE, in
    /// `MMCIFReader`: `exptl.method` saying so, or the `ma_qa_metric`
    /// categories a ModelArchive file carries. `.unknown` means unknown.
    public var isPredicted: Bool { self == .predicted }
}

public struct StructureEntity: Sendable {
    public let id: String
    public let type: EntityType
    public let description: String?
    /// One-letter sequence for polymers, when the file states one.
    public let sequence: String?
    /// For polymers, which kind. Nil when the file does not say.
    public let polymerKind: PolymerKind?

    public init(id: String, type: EntityType, description: String?,
                sequence: String?, polymerKind: PolymerKind? = nil) {
        self.id = id
        self.type = type
        self.description = description
        self.sequence = sequence
        self.polymerKind = polymerKind
    }
}

/// A chemical component reference. The definition itself lives in the CCD; this
/// records only that the structure cites it, plus whatever the file inlined.
public struct ComponentRef: Sendable {
    public let id: String            // e.g. "ATP", "HOH", "MET"
    public let type: String?         // e.g. "L-peptide linking", "non-polymer"
    public let name: String?
    public let formula: String?
    /// **`_chem_comp.formula_weight`, THE PDB'S OWN NUMBER.**
    ///
    /// Stated in every file that names a component — 507.181 for ATP,
    /// 175.209 for arginine — and read by nothing until the ligand card
    /// needed it. Preferred over the weight computed from `formula`,
    /// because it is the figure on the component's own page and the one a
    /// reader will compare against; `ChemicalFormula.molecularWeight` is
    /// the fallback for a file that omits it, and the two are checked
    /// against each other over every component in the fixtures.
    public var formulaWeight: Double?
    /// True for the 20 standard amino acids and the 5 standard nucleotides.
    public var isStandardResidue: Bool { ComponentRef.standard.contains(id) }
    static let standard: Set<String> = aminoAcids.union(nucleotides)

    /// The twenty standard amino acids. A CLOSED SET, which is what lets a
    /// residue name decide protein-or-not when a file states no entity type.
    static let aminoAcids: Set<String> = [
        "ALA","ARG","ASN","ASP","CYS","GLN","GLU","GLY","HIS","ILE","LEU","LYS",
        "MET","PHE","PRO","SER","THR","TRP","TYR","VAL",
    ]

    /// The standard nucleotides, ribo and deoxy.
    ///
    /// Kept separate from the amino acids because they were in one set and
    /// `the protein` therefore matched a nucleotide — the set was named
    /// `standard` and used as though it meant `aminoAcids`.
    static let nucleotides: Set<String> = [
        "A","C","G","U","I","DA","DC","DG","DT","DU","DI",
    ]
}

public struct Residue: Sendable {
    public let compID: String
    /// Author numbering — the default frame (`GRAMMAR.md` §9.1).
    public let authSeqID: Int?
    /// Label numbering — the dictionary's own frame, used by SIFTS.
    public let labelSeqID: Int?
    public let insCode: String?
    public let chainIndex: Int
    public let entityID: String
    /// False when the sequence declares this residue but no atom was observed —
    /// a disordered loop, not a deletion. `ANNOTATION.md` renders these as a
    /// texture, never a colour, so absence is never mistaken for a measurement.
    public let isObserved: Bool
    /// Atom indices in the parent table. Empty when unobserved.
    public let atoms: Range<Int>

    /// How the user refers to it: author chain + author number + insertion code.
    public func label(chainID: String) -> String {
        let n = authSeqID.map(String.init) ?? labelSeqID.map(String.init) ?? "?"
        return "\(compID)\(n)\(insCode ?? "")/\(chainID)"
    }
}

public struct Chain: Sendable {
    /// Author chain id ("A") — what the user types.
    public let authAsymID: String
    /// Label chain id, which splits author chains by entity.
    public let labelAsymID: String
    public let entityID: String
    public let residues: Range<Int>
}

/// One generated copy in a biological assembly: apply `operExpression` to
/// `asymIDs`. Kept symbolic rather than expanded, because `SYMMETRY_MAPS.md`
/// makes assembly 1 the default view and a 60-mer capsid must not multiply the
/// atom table by 60 on load.
public struct AssemblyGen: Sendable {
    public let asymIDs: [String]
    public let operExpression: String
}

public struct Assembly: Sendable {
    public let id: String
    public let details: String?
    public let oligomericCount: Int?
    public let gens: [AssemblyGen]
}

/// A 3x4 row-major transform from `pdbx_struct_oper_list`.
/// **THE CRYSTAL CELL.** `SYMMETRY_MAPS.md` §1.1's crystallographic source
/// is "space group + cell → symops + lattice translations"; this is the cell
/// half, read from `_cell` exactly as the file states it.
///
/// Angles in degrees, as mmCIF gives them, because converting on the way in
/// would make the stored value disagree with the file and §3's rule is that
/// a measurement carries its own units.
public struct UnitCell: Sendable, Equatable {
    public let a: Double
    public let b: Double
    public let c: Double
    public let alpha: Double
    public let beta: Double
    public let gamma: Double

    public init(a: Double, b: Double, c: Double,
                alpha: Double, beta: Double, gamma: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.alpha = alpha
        self.beta = beta
        self.gamma = gamma
    }

    /// The eight corners of the cell, in Cartesian Å, in the PDB's own
    /// convention: **a** along x, **b** in the xy plane, **c** making up
    /// the rest. Index bit 0 is the a axis, bit 1 is b, bit 2 is c.
    ///
    /// **THE TRICLINIC CASE IS NOT SKIPPED.** A cell drawn as a
    /// rectangular box whenever the angles are not 90° would be a
    /// picture of a different crystal — and it would look entirely
    /// plausible, which is the failure §4 exists to prevent. The
    /// fractional-to-Cartesian matrix is the standard one, so P1 with
    /// α=103° comes out as the parallelepiped it is.
    public var corners: [SIMD3<Float>] {
        let ar = alpha * .pi / 180, br = beta * .pi / 180
        let gr = gamma * .pi / 180
        let cosA = cos(ar), cosB = cos(br), cosG = cos(gr), sinG = sin(gr)
        // Standard orthogonalisation: the volume term is what makes this
        // the cell's own geometry rather than a box with its lengths.
        let v = (cosA - cosB * cosG) / sinG
        let w2 = 1 - cosB * cosB - v * v
        let w = w2 > 0 ? w2.squareRoot() : 0
        let ax = SIMD3<Double>(a, 0, 0)
        let bx = SIMD3<Double>(b * cosG, b * sinG, 0)
        let cx = SIMD3<Double>(c * cosB, c * v, c * w)
        var out: [SIMD3<Float>] = []
        for i in 0..<8 {
            let fa = Double(i & 1), fb = Double((i >> 1) & 1)
            let fc = Double((i >> 2) & 1)
            let p = ax * fa + bx * fb + cx * fc
            out.append(SIMD3<Float>(Float(p.x), Float(p.y), Float(p.z)))
        }
        return out
    }

    /// The twelve edges, as index pairs into `corners`. An edge joins two
    /// corners differing in exactly one axis — computed, because a
    /// hand-typed list of twelve pairs is a list that can be wrong in a
    /// way no picture makes obvious.
    public static var edges: [(Int, Int)] {
        var out: [(Int, Int)] = []
        for i in 0..<8 {
            for bit in 0..<3 where i & (1 << bit) == 0 {
                out.append((i, i | (1 << bit)))
            }
        }
        return out
    }

    /// How the badge and a refusal say it: `73.58 × 76.28 × 80.58 Å,
    /// 90° 90° 90°`.
    public var described: String {
        let l = String(format: "%.2f × %.2f × %.2f Å", a, b, c)
        let ang = String(format: "%g° %g° %g°", alpha, beta, gamma)
        return "\(l), \(ang)"
    }
}

public struct SymmetryOperation: Sendable {
    public let id: String
    public let type: String?
    public let matrix: [Float]   // 12 values: r00 r01 r02 t0 r10 ... t2

    public static let identity = SymmetryOperation(
        id: "1", type: "identity operation",
        matrix: [1,0,0,0, 0,1,0,0, 0,0,1,0])
}

/// Atoms, column-major. Every array has `count` elements and shares indices.
public struct AtomTable: Sendable {
    public var x: [Float] = []
    public var y: [Float] = []
    public var z: [Float] = []
    public var occupancy: [Float] = []
    public var bFactor: [Float] = []
    /// Atomic number; 0 when the element symbol was absent or unrecognised.
    public var elementZ: [UInt8] = []
    /// ASCII altloc, 0 when none. Kept per atom because altlocs are per atom,
    /// not per residue — a single sidechain can be partly ordered.
    public var altLoc: [UInt8] = []
    public var nameID: [Int32] = []        // index into Structure.atomNames
    public var residueIndex: [Int32] = []
    public var serial: [Int32] = []
    public var modelNumber: [Int32] = []
    /// True when the row came from HETATM rather than ATOM.
    public var isHetatm: [Bool] = []

    public var count: Int { x.count }

    mutating func reserve(_ n: Int) {
        x.reserveCapacity(n); y.reserveCapacity(n); z.reserveCapacity(n)
        occupancy.reserveCapacity(n); bFactor.reserveCapacity(n)
        elementZ.reserveCapacity(n); altLoc.reserveCapacity(n)
        nameID.reserveCapacity(n); residueIndex.reserveCapacity(n)
        serial.reserveCapacity(n); modelNumber.reserveCapacity(n)
        isHetatm.reserveCapacity(n)
    }
}

public struct Structure: Sendable {
    public let id: String
    public let title: String?
    /// Settable inside this module only, and by one function: `moving`.
    /// A copy with some atoms somewhere else keeps every other field —
    /// the cell, the header, the motifs — which rebuilding the value field
    /// by field does not unless somebody remembers each one.
    public internal(set) var atoms: AtomTable
    /// Settable inside this module only, and by `Renaming`: a script
    /// may call a chain something else and number its residues from
    /// somewhere else, and nothing else about either ever changes.
    public internal(set) var residues: [Residue]
    public internal(set) var chains: [Chain]
    /// **WHAT THE FILE CALLS EACH CHAIN**, by chain index, once a script
    /// has renamed one; nil until then. Every database that annotates a
    /// structure — SIFTS, KLIFS, the deposited SITE records — speaks the
    /// file's names, so a lookup against one asks `fileChainID` and
    /// `fileSeqID` and never the name a script gave. See `Renaming`.
    public internal(set) var fileChainIDs: [String]?
    /// The file's author number of each residue, by residue index, once
    /// a script has renumbered any; nil until then.
    public internal(set) var fileSeqIDs: [Int?]?
    public let entities: [String: StructureEntity]
    public let components: [String: ComponentRef]
    public let assemblies: [Assembly]
    public let operations: [String: SymmetryOperation]
    /// Interned atom names, indexed by `AtomTable.nameID`.
    public let atomNames: [String]
    /// Distinct `pdbx_PDB_model_num` values, ascending. One for crystallography,
    /// many for NMR ensembles and for a trajectory read as models.
    public let modelNumbers: [Int32]
    /// From `exptl.method`. `.unknown` when the file states none, which is
    /// what a predicted model looks like.
    public var method: ExperimentalMethod = .unknown

    /// **THE CRYSTAL CELL AND ITS SPACE GROUP, when the file states them.**
    ///
    /// `SYMMETRY_MAPS.md` §1.1 lists crystallographic symmetry as one of the
    /// three sources that reduce to a transform list, and the reader held
    /// neither half of its input: `operations` comes from
    /// `pdbx_struct_oper_list`, which is the ASSEMBLY operators, and nothing
    /// read `_cell` or `_symmetry.space_group_name_H-M` at all.
    ///
    /// Read separately from the operators, and deliberately so: every
    /// committed crystal fixture states a cell and a group name, and NONE
    /// states its operators —
    ///
    ///     1atp  P 21 21 21   a=73.580
    ///     1crn  P 1 21 1     a=40.960
    ///     1ubq  P 21 21 21   a=50.840
    ///     1bna  P 21 21 21   a=24.870
    ///
    /// — so expanding a group to its operators is a table GAWP would have to
    /// carry, and writing one from memory is the plausible-wrong-answer R2
    /// forbids in the place it would matter most. This is the input to that
    /// work, and `nil` for a predicted model or an NMR ensemble, which have
    /// no cell.
    public var cell: UnitCell?
    /// The Hermann–Mauguin name as the file spells it, for example
    /// `P 21 21 21`. Not parsed into operators — see `cell`.
    public var spaceGroupName: String?

    /// **WHAT THE ENTRY SAYS ABOUT ITSELF** — depositors, deposition date,
    /// resolution, keywords and the primary citation. See `PDBHeader`.
    ///
    /// Nil when the file is not an mmCIF or BinaryCIF, which is the honest
    /// answer for a PDB-format file: its header is a different set of
    /// records and nothing reads them yet. A panel showing an empty table
    /// and a panel showing one that was never read are different facts.
    public var header: PDBHeader?

    /// **THE MOTIF EACH RESIDUE BELONGS TO, where a database knows.**
    ///
    /// Marc, 2026-12-03: *"a kinase should be loaded and coloured using
    /// KLIFS motifs by default, each motif in a different colour … do the
    /// same for GPCRs using GPCRdb for TM helices"*.
    ///
    /// Keyed by RESIDUE INDEX, so the renderer needs no second lookup and
    /// cannot disagree with the panel about which residue is in the
    /// glycine-rich loop. KLIFS answers in author numbering and GPCRdb in
    /// its own; both are mapped once, here, when the fetch lands — the
    /// mapping-twice mistake this project has made before.
    ///
    /// Nil where nothing was asked or nothing answered, which is most
    /// structures: it is not a kinase and not a GPCR, and a motif colour
    /// for it would be invented.
    public var motifs: [Int: String]?

    /// Which database said so, for the legend's title and so a reader
    /// knows whose definition of "αC" they are looking at.
    public var motifSource: String?

    /// **THE DOMAIN EACH RESIDUE BELONGS TO, where a database knows.**
    ///
    /// Marc, 2026-12-11: *"Add a 'Domains' button to the left of the
    /// 'Motifs' button which colors the protein and sequence according to
    /// domains. Use NCBI's Conserved Domain Database (CDD) or similar
    /// available data."*
    ///
    /// **THE "SIMILAR AVAILABLE DATA" IS PFAM, AND GAWP ALREADY FETCHES
    /// IT.** `Connectors.pfam` is EMBL-EBI's InterPro endpoint, CC0,
    /// audited, in the shipping connector list, and the app has been
    /// calling it on every load since 2026-11-29 to draw the annotations
    /// panel's domain chips — then throwing the ranges away as far as the
    /// figure was concerned. CDD would be a new host, a new audit and a
    /// new licence for an answer one of GAWP's own connectors was already
    /// giving.
    ///
    /// Keyed by RESIDUE INDEX, exactly like `motifs`, so the renderer
    /// needs no second lookup and cannot disagree with the panel about
    /// which residue is in the kinase domain. **Pfam answers in UNIPROT
    /// numbering**, so the SIFTS hop happens once, where the fetch lands —
    /// `DomainAnnotations.assign` — and never again. Mapping twice is the
    /// mistake `DomainAnnotations`' own header table exists to prevent.
    public var domains: [Int: String]?

    /// Which database named them. `Pfam` today; the field exists because
    /// a reader of a domain figure needs to know whose boundaries they
    /// are looking at, and InterPro, CATH and SCOP disagree about them.
    public var domainSource: String?

    /// **REAL-SPACE CORRELATION PER RESIDUE, where a map has been loaded.**
    ///
    /// Marc's ruling of 2026-12-18, `props: build-four-drop-two`: RSCC is one
    /// of the four. It rides on the structure for the same reason `motifs`
    /// and `domains` do — `ColourScheme.indices(for:in:range:)` is handed a
    /// `Structure` and nothing else, and a colouring that needs the observed
    /// map cannot reach one from there. Computed ONCE, where the map lands,
    /// by `CalculatedDensity.rsccByResidue`, which both front ends call.
    ///
    /// Keyed by RESIDUE INDEX. **A residue the sampling could not judge is
    /// ABSENT rather than zero**: too few points inside the envelope, or a
    /// map flat over it, is "no evidence" and not "badly supported", and a
    /// figure that paints the first as the second is making the accusation
    /// the validation report exists to avoid.
    public var rsccByResidue: [Int: Float]?

    /// Which map it was correlated against, for the legend and because an
    /// RSCC against a 2mFo-DFc map and one against an unsharpened EM map
    /// are not the same number.
    public var rsccSource: String?

    /// **PER-RESIDUE DEVIATION AFTER AN ALIGNMENT, in ångströms.**
    ///
    /// The other half of the same ruling. Set where `align` finishes, from
    /// the frozen correspondence it produced — §9's rule that cross-structure
    /// equivalence only ever goes through a frozen alignment is exactly why
    /// this is recorded rather than recomputed: a colouring that re-derived
    /// its own pairing could disagree with the alignment the figure was
    /// drawn from.
    ///
    /// Keyed by RESIDUE INDEX in THIS structure. A residue with no partner
    /// in the other structure is ABSENT, not zero — an insertion that
    /// matches nothing has no deviation, and painting it as a perfect match
    /// would be the most misleading colour available.
    public var rmsdByResidue: [Int: Float]?

    /// What it was aligned to, so the legend can say so.
    public var rmsdSource: String?

    /// **THE PDB↔UNIPROT MAPPING THE FILE ITSELF CARRIES.**
    ///
    /// Built from `_struct_ref` and `_struct_ref_seq` at load, and nil for
    /// a file that states no UniProt reference — a nucleic-acid entry, a
    /// predicted model, a synthetic construct, or any of the four committed
    /// fixtures that carry none.
    ///
    /// This is the same `SiftsMapping` a SIFTS fetch produces, with
    /// `source == .structRef` on every segment, so everything that already
    /// translates UniProt positions to residues works on it unchanged. It
    /// is NOT a replacement for SIFTS, which is curated, maintained after
    /// deposition and states identity and coverage; it is the answer that
    /// costs no request, for the chains the depositor aligned.
    ///
    /// Why it is worth a field: Pfam is keyed by accession and answers in
    /// UniProt positions, so every domain the app draws needed a SIFTS
    /// request first — for data sitting in the coordinate file it had
    /// already parsed. Measured over the committed fixtures, 26 of 30 carry
    /// it.
    public var fileMapping: SiftsMapping?

    /// **THE SECOND LEVEL, and only ever inside the first.** A residue with
    /// a sub-domain always has a domain: see `Subdomains` for what the two
    /// sources are and why neither repeats the motif layer. The order is
    /// carried because it is spatial — "extracellular, membrane,
    /// cytoplasmic" and "N-lobe, hinge, C-lobe" both read as nonsense
    /// sorted alphabetically.
    public var subdomains: [Int: String]?
    public var subdomainOrder: [String]?
    public var subdomainSource: String?

    /// **THE RESIDUES THE SAME SOURCE NAMED THAT ARE NOT A SEGMENT.**
    ///
    /// Marc, 2026-12-05, `what-gets-a-colour = regions-only`: a run of
    /// three or more consecutive residues is a motif and gets a colour;
    /// *"scattered sites — ATP contacts, metal ligands, the catalytic
    /// triad — get a marker on those residues and a chip, so they are
    /// findable without pretending to be a segment."*
    ///
    /// Keyed by residue INDEX like `motifs`, and filled from the same
    /// answer by `MotifRegions.split`, so the two can never disagree
    /// about which residue is which. Measured on the real 1ATP pocket:
    /// 79 residues in 16 runs here, six sites — the gatekeeper among
    /// them, because it is one residue and was previously drawn as a
    /// stripe of one.
    public var sites: [Int: String]?

    /// Which database named the sites. The same source as `motifSource`
    /// whenever both are present: `MotifPrecedence` picks one winner and
    /// the split divides that one answer.
    public var sitesSource: String?

    /// The `_struct_site` records the entry carries, if any.
    ///
    /// A `var` with an empty default for the same reason `method` and `cell`
    /// are: the reader fills it after construction, and every other way of
    /// building a `Structure` — binary CIF, PDB, a test fixture written by
    /// hand — keeps working and simply has none. See `DepositedSites`.
    public var depositedSites: [DepositedSite] = []

    public var atomCount: Int { atoms.count }
    public var residueCount: Int { residues.count }
    public var observedResidueCount: Int { residues.lazy.filter(\.isObserved).count }
    public var unobservedResidueCount: Int { residueCount - observedResidueCount }

    /// Chains by author id. Several label chains can share one author id, so
    /// this returns every match.
    public func chains(authAsymID: String) -> [Chain] {
        chains.filter { $0.authAsymID == authAsymID }
    }

    public func atomName(_ atomIndex: Int) -> String {
        let i = Int(atoms.nameID[atomIndex])
        return i >= 0 && i < atomNames.count ? atomNames[i] : ""
    }

    public func residue(ofAtom atomIndex: Int) -> Residue {
        residues[Int(atoms.residueIndex[atomIndex])]
    }

    /// The default assembly per `SYMMETRY_MAPS.md`: assembly "1" when present.
    public var defaultAssembly: Assembly? {
        assemblies.first { $0.id == "1" } ?? assemblies.first
    }
}

/// Element symbol -> atomic number. Covers the elements that occur in the PDB;
/// anything else reads as 0 and renders with the unknown-element radius rather
/// than failing the load.
public enum Element {

    /// **THE METALS A STRUCTURE COORDINATES, written once.**
    ///
    /// This set existed three times — twice in `DerivedAnnotations` and
    /// once in `Interactions` — and the copies had already drifted: the
    /// annotation copies stop at zinc and so cannot see a molybdenum,
    /// silver, cadmium, caesium, barium or mercury site that the
    /// interaction profile reports. A rule written three times is a rule
    /// that gets repaired once.
    ///
    /// Used for ring perception too: a metal–nitrogen coordination bond
    /// is not a ring bond, and treating it as one gave haem four
    /// six-membered "rings" through its iron.
    public static let coordinatingMetals: Set<UInt8> = [
        11, 12, 19, 20, 25, 26, 27, 28, 29, 30, 42, 47, 48, 55, 56, 80,
    ]

    /// Whether this element coordinates rather than bonds in a ring.
    public static func isCoordinatingMetal(_ z: UInt8) -> Bool {
        coordinatingMetals.contains(z)
    }

    static let z: [String: UInt8] = [
        "H":1,"HE":2,"LI":3,"BE":4,"B":5,"C":6,"N":7,"O":8,"F":9,"NE":10,
        "NA":11,"MG":12,"AL":13,"SI":14,"P":15,"S":16,"CL":17,"AR":18,"K":19,
        "CA":20,"SC":21,"TI":22,"V":23,"CR":24,"MN":25,"FE":26,"CO":27,"NI":28,
        "CU":29,"ZN":30,"GA":31,"GE":32,"AS":33,"SE":34,"BR":35,"KR":36,
        "RB":37,"SR":38,"Y":39,"ZR":40,"NB":41,"MO":42,"TC":43,"RU":44,"RH":45,
        "PD":46,"AG":47,"CD":48,"IN":49,"SN":50,"SB":51,"TE":52,"I":53,"XE":54,
        "CS":55,"BA":56,"LA":57,"CE":58,"PR":59,"ND":60,"SM":62,"EU":63,"GD":64,
        "TB":65,"DY":66,"HO":67,"ER":68,"TM":69,"YB":70,"LU":71,"HF":72,"TA":73,
        "W":74,"RE":75,"OS":76,"IR":77,"PT":78,"AU":79,"HG":80,"TL":81,"PB":82,
        "BI":83,"PO":84,"RA":88,"AC":89,"TH":90,"PA":91,"U":92,"NP":93,"PU":94,
        "AM":95,"CM":96,"D":1,   // deuterium reads as hydrogen
    ]
    public static func number(_ symbol: String?) -> UInt8 {
        guard let s = symbol?.uppercased(), !s.isEmpty else { return 0 }
        return z[s] ?? 0
    }

    /// **THE SYMBOL FOR AN ATOMIC NUMBER**, which nothing could ask for
    /// until a coordinate writer needed one: a PDB `ATOM` record carries
    /// the element in columns 77-78, and a file written without it is one
    /// that other viewers guess their way through.
    ///
    /// Built from `z` so the two cannot disagree, and `nil` for 0 — the
    /// atomic number a load gives an atom whose element the file did not
    /// state. A writer must say that out loud rather than inventing carbon.
    ///
    /// D is deliberately absent: it shares Z with H, and `symbol(1)` has to
    /// answer one of them. The file's own `D` is lost on a round trip
    /// through a PDB written here, which matters only for neutron
    /// structures and is the reason `cif` exists in the same writer.
    public static func symbol(_ number: UInt8) -> String? {
        guard number > 0 else { return nil }
        return reverse[number]
    }

    private static let reverse: [UInt8: String] = {
        var out: [UInt8: String] = [:]
        for (sym, n) in z where sym != "D" {
            // Shortest spelling wins, so a two-letter symbol never loses to
            // a one-letter alias.
            if let have = out[n], have.count <= sym.count { continue }
            out[n] = sym
        }
        return out
    }()
}

extension ExperimentalMethod {
    /// How the method reads in a figure's own chrome.
    ///
    /// In the MODEL rather than the app, because what an experimental method
    /// is called is a fact about structural biology and not a layout choice —
    /// and because `AppSurfaceTests` is right that the app should decide
    /// nothing the models already decide.
    ///
    /// `cryo-EM` and `X-ray`, not the raw-value spellings: those are cif
    /// identifiers, and showing one to a crystallographer in place of the
    /// name they use would read as a bug even though it is accurate.
    public var displayLabel: String {
        switch self {
        case .xray:              "X-ray"
        case .electronMicroscopy: "cryo-EM"
        case .nmr:               "NMR"
        case .neutron:           "neutron"
        case .predicted:         "predicted"
        case .other:             "other method"
        case .unknown:           "method not stated"
        }
    }
}
