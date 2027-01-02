// Measurements (`SYMMETRY_MAPS.md` §3).
//
// The spec's second invariant is the reason this file exists: "PyMOL, ChimeraX
// and PISA report different H-bond counts for the same structure because their
// cutoffs differ." So every measurement carries the criteria that produced it,
// the criteria are frozen, and the record prints them. A count without its
// cutoffs is not a measurement, it is an opinion.
//
// The frozen H-bond criteria are donor–acceptor ≤ 3.5 Å and D–H···A ≥ 120°.
// Crystal structures mostly lack hydrogens, and for rotatable donors (Ser/Thr/
// Tyr hydroxyls, lysine ammonium) the hydrogen position is not determined by
// the heavy atoms at all. Inventing one would make the angle term a fiction
// dressed as a measurement. So where the hydrogen IS determinate — a backbone
// amide — it is placed and the real angle is used; where it is not, the
// antecedent angle B–D···A ≥ 90° stands in, and the report says which applied
// and to how many bonds.

import Foundation

public enum MeasureKind: String, Sendable, Equatable {
    case distance, angle, dihedral
    case hydrogenBonds = "hydrogen bonds"
    case contacts, clashes
    case buriedArea = "buried area"
    case rmsd
    case radiusOfGyration = "radius of gyration"
    case centreOfMass = "centre of mass"
    // **THE PLIP KINDS — Marc, 2026-12-12.** *"displays all PLIP
    // interactions with the ligand."* `Interactions.profile` has computed
    // all eight since the annotations panel was built, with the atom pairs
    // and the distances; `measure` could reach two of them. Asked for any
    // of these, it answered either "could not resolve two selections" —
    // for a sentence that named both — or, worse, the plain contact count
    // under the name of the kind that was asked for.
    case hydrophobic
    case saltBridges = "salt bridges"
    case metalCoordination = "metal coordination"
    case halogenBonds = "halogen bonds"
    case waterBridges = "water bridges"
    case piStacking = "π-stacking"
    case piCation = "π-cation"
    /// **ALL OF THEM AT ONCE**, which is what a binding site is looked at
    /// as. Marc, 2026-12-12: *"displays all PLIP interactions with the
    /// ligand."* One sentence rather than nine, because the script is the
    /// record of what was done and nine lines per click would bury it.
    case interactions

    /// **THE UNIT OF THE SINGLE NUMBER, IN ONE PLACE.**
    ///
    /// `frozenRecord` formatted it as `"%.2f Å"` and `report` chose between
    /// Å, Å² and degrees — two formatters, and the first was wrong about
    /// every angle. It was unreachable until 2026-11-28: `.angle` has no
    /// case in `MeasureDispatch` and `.dihedral` was refused by name, so no
    /// angular measurement had ever produced a result to format. Giving φ a
    /// sentence made it reachable, and the first run printed **−65.49 Å**
    /// for a torsion.
    ///
    /// A number with the wrong unit is the plausible wrong answer R2
    /// forbids, in the one place a reader copies into a caption.
    public var unit: String {
        switch self {
        case .buriedArea: return " Å²"
        case .angle, .dihedral: return "°"
        case .distance, .rmsd, .radiusOfGyration: return " Å"
        // A count has no unit, and a centre of mass is three numbers whose
        // own text carries them.
        // A count has no unit. The PLIP kinds are counts too: each row
        // carries its own distance, and the measurement itself is "how
        // many of these are there", not one number in Å.
        case .hydrogenBonds, .contacts, .clashes, .centreOfMass,
             .hydrophobic, .saltBridges, .metalCoordination,
             .halogenBonds, .waterBridges, .piStacking, .piCation,
             .interactions:
            return ""
        }
    }
}

/// One measured pair, for drawing a dashed line between two atoms.
public struct MeasuredPair: Sendable, Equatable {
    public let a: Int                 // atom index in structure A
    public let b: Int                 // atom index in structure B (same unless noted)
    public let value: Float           // Å, or degrees for an angle
    /// Set when the geometric test used a real hydrogen rather than the
    /// heavy-atom fallback, so a figure caption can be honest.
    public let usedHydrogen: Bool

    /// **PUBLIC SINCE THE LINES ARE DRAWN.** The type was public and its
    /// fields were, but its memberwise initialiser was not, so nothing
    /// outside `GAWPData` could make one — including the tests for the
    /// renderer that now draws them.
    public init(a: Int, b: Int, value: Float, usedHydrogen: Bool) {
        self.a = a
        self.b = b
        self.value = value
        self.usedHydrogen = usedHydrogen
    }
}

/// A named, frozen result (`SYMMETRY_MAPS.md` §3 invariant ①).
///
/// Named `MeasureResult` rather than `Measurement` because Foundation exports
/// a generic `Measurement<Unit>`, and the collision is ambiguous at every call
/// site outside this module.
public struct MeasureResult: Sendable, Equatable {
    public let kind: MeasureKind
    public let subject: String
    /// The single number, when there is one.
    public let value: Float?
    public let pairs: [MeasuredPair]
    /// **THE TWO POINTS THE NUMBER IS BETWEEN**, when there are two.
    ///
    /// `distance` works between CENTROIDS whenever either side is more
    /// than one atom, which is what "the distance between the ligand and
    /// the site" has to mean — so there is no atom pair to put in `pairs`,
    /// and the figure had nothing to draw. The two points were computed
    /// and thrown away; they are kept now, and `INTERFACE.md` open item 8
    /// is why.
    ///
    /// Empty for a measurement that is not between two places — a radius
    /// of gyration, a count. Two elements otherwise, never one.
    public var endpoints: [SIMD3<Float>] = []
    /// The criteria, verbatim, so the count can be reproduced or disputed.
    public let criteria: String
    public let frozen: String

    /// **ONE MORE TERM IN THE MEASUREMENT'S OWN CRITERIA.**
    ///
    /// A `MeasureResult`'s memberwise initialiser is internal, as Swift
    /// makes it, so a caller outside this module cannot amend a result it
    /// has just been handed — and `criteria` is exactly where a caller
    /// sometimes knows something the arithmetic does not. `MeasureDispatch`
    /// knows whether the author NAMED the thing being measured; `Measure`
    /// only ever sees the selection it was given.
    public func adding(criteria extra: String) -> MeasureResult {
        var out = MeasureResult(
            kind: kind, subject: subject, value: value, pairs: pairs,
            criteria: criteria.isEmpty ? extra : criteria + "; " + extra,
            frozen: frozen)
        out.endpoints = endpoints
        return out
    }

    public var count: Int { pairs.count }

    /// **The same measurement, with its SCOPE written into the criteria.**
    ///
    /// `measure contacts within 4 Å of ATP` restricts the partner to ATP's
    /// 4 Å neighbourhood, and the contact test itself is unchanged — so the
    /// count depends on a number the criteria did not mention. §3 decision ②
    /// is the whole reason this file states criteria at all: "PyMOL,
    /// ChimeraX and PISA report different H-bond counts for the same
    /// structure because their cutoffs differ, and none of them state it."
    /// A scope is a cutoff, so it is stated.
    public func scoped(_ note: String) -> MeasureResult {
        var out = MeasureResult(kind: kind, subject: subject, value: value,
                                pairs: pairs,
                                criteria: criteria + ", " + note,
                                frozen: frozen)
        out.endpoints = endpoints
        return out
    }

    /// The frozen-record line, in `SYMMETRY_MAPS.md` §3's own worked format:
    ///
    ///     4 bonds · donor–acceptor ≤ 3.5 Å, D–H···A ≥ 120°         [frozen]
    ///
    /// §3 decision ② is the whole reason this exists: "PyMOL, ChimeraX and
    /// PISA report different H-bond counts for the same structure **because
    /// their cutoffs differ**, and none of them state it. Now two people get
    /// the same answer and a reviewer can see why."
    ///
    /// So the criteria are not a tooltip — they are part of the result, and a
    /// count without them is the fourth unattributed opinion §3 objects to.
    public var frozenRecord: String {
        let head: String
        switch kind {
        case .hydrogenBonds:
            head = "\(pairs.count) bond\(pairs.count == 1 ? "" : "s")"
        case .contacts, .clashes:
            head = "\(pairs.count) \(kind.rawValue)"
        // **AND THE PLIP KINDS COUNT TOO.** Without a case here every
        // one of them fell to `default`, which formats `value` — and
        // these have none, because the measurement IS how many there
        // are. Six kinds that had just been computed correctly each
        // printed its own criteria beside a dash where the number
        // belongs. The kind's raw value is the noun, so no second
        // table of plurals can drift away from the enum.
        case .hydrophobic, .saltBridges, .metalCoordination,
             .halogenBonds, .waterBridges, .piStacking, .piCation,
             .interactions:
            head = "\(pairs.count) \(kind.rawValue)"
        default:
            head = value.map { String(format: "%.2f", $0) + kind.unit } ?? "—"
        }
        return "\(head) · \(criteria)"
    }

    public var report: String {
        var head: String
        switch kind {
        case .hydrogenBonds:
            head = "\(pairs.count) bond\(pairs.count == 1 ? "" : "s")"
        case .contacts, .clashes:
            head = "\(pairs.count) \(kind.rawValue)"
        // A centre of mass has no unit and is not a count: three numbers,
        // carried in its own text. Named before the rule below, which
        // would otherwise report it as "0 centre of mass".
        case .centreOfMass:
            head = value.map { String(format: "%.2f", $0) + kind.unit } ?? "—"
        // **EVERY KIND WHOSE ANSWER IS A COUNT, by the one place that
        // already knows which those are.**
        //
        // This switch named the three kinds that existed when it was
        // written. The seven PLIP kinds were added to `MeasureKind`, to
        // `Interactions` and to the script path, and not here — so
        // `gawp-cli measure 1atp.cif "metal coordination" "the protein"
        // "the metals"` printed
        //
        //     -> — · metal···N/O/S ≤ 2.8 Å
        //       ASN171/E OD1 ··· MN352/E MN   2.09 Å
        //       ASP184/E OD1 ··· MN351/E MN   2.35 Å
        //       ASP184/E OD2 ··· MN351/E MN   2.19 Å
        //       ASP184/E OD2 ··· MN352/E MN   2.14 Å
        //
        // — a headline saying nothing was found above four rows of what
        // was found. A reader scanning headlines reads "no metal
        // coordination" off a structure with two manganese ions in it.
        //
        // Keyed off `unit`, which already states the rule in prose — "A
        // count has no unit. The PLIP kinds are counts too" — so a kind
        // added to that list is reported correctly here the day it is
        // added, and the two cannot drift.
        case let k where k.unit.isEmpty:
            head = "\(pairs.count) \(k.rawValue)"
        default:
            head = value.map { String(format: "%.2f", $0) + kind.unit } ?? "—"
        }
        return "   -> \(head) · \(criteria)         [frozen \(frozen)]"
    }
}

/// Hydrogen-bond chemistry, stated per residue rather than inferred.
///
/// A rule like "every N and O is both a donor and an acceptor" over-counts
/// badly: it makes a carboxylate oxygen a donor and a backbone carbonyl a
/// donor too. These tables are longer but they are auditable, which is what a
/// crystallographer checking a count needs.
public enum HBondChemistry {

    /// Donor heavy atoms, by residue. The backbone N is handled separately
    /// because proline has none and because its hydrogen is determinate.
    public static let donors: [String: Set<String>] = [
        "ARG": ["NE", "NH1", "NH2"], "ASN": ["ND2"], "GLN": ["NE2"],
        "HIS": ["ND1", "NE2"], "LYS": ["NZ"], "SER": ["OG"], "THR": ["OG1"],
        "TRP": ["NE1"], "TYR": ["OH"], "CYS": ["SG"],
        "HOH": ["O"], "DOD": ["O"], "WAT": ["O"],
    ].merging(nucleotide(
        // Adenine: the exocyclic amino group, and nothing else. N1, N3 and
        // N7 are ring nitrogens with no hydrogen.
        a: ["N6"],
        // Guanine: the imino N1 — the Watson–Crick donor — and the amino N2.
        g: ["N1", "N2"],
        // Cytosine: the amino N4.
        c: ["N4"],
        // Thymine and uracil: the imino N3.
        t: ["N3"],
        // The 2'-hydroxyl, which is RNA's and is a donor and an acceptor
        // both. DNA does not have it, so listing it costs nothing there.
        sugar: ["O2'"]
    )) { a, _ in a }

    /// **THE TABLES WERE PROTEIN AND WATER ONLY, AND SAID SO BY RETURNING
    /// ZERO.** `measure hydrogen bonds` on the Drew–Dickerson dodecamer —
    /// twelve Watson–Crick pairs, about thirty-two bonds — reported **0
    /// bonds** under criteria it printed with full confidence. That is R2's
    /// prohibition exactly: never a plausible wrong answer. Zero is plausible
    /// (a selection might truly have none) and unfalsifiable from the output,
    /// and it is the first thing a structural biologist would measure on a
    /// duplex.
    ///
    /// Spelled per base rather than per atom name because the PDB uses `DA`
    /// for deoxyadenosine and `A` for adenosine, modified bases carry their
    /// own three-letter codes, and a bare atom-name rule would make every
    /// `N1` in the file a donor — including adenine's, which has no hydrogen
    /// and is an ACCEPTOR. That is the over-counting this file's own header
    /// warns about, one residue class further on.
    static func nucleotide(a: Set<String>, g: Set<String>, c: Set<String>,
                           t: Set<String>,
                           sugar: Set<String>) -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for name in ["DA", "A", "ADE"] { out[name] = a.union(sugar) }
        for name in ["DG", "G", "GUA"] { out[name] = g.union(sugar) }
        for name in ["DC", "C", "CYT"] { out[name] = c.union(sugar) }
        for name in ["DT", "T", "THY"] { out[name] = t.union(sugar) }
        for name in ["DU", "U", "URA"] { out[name] = t.union(sugar) }
        return out
    }


    /// Acceptor heavy atoms, by residue. Backbone O and OXT are added for
    /// every amino acid.
    public static let acceptors: [String: Set<String>] = [
        "ASN": ["OD1"], "ASP": ["OD1", "OD2"], "GLN": ["OE1"],
        "GLU": ["OE1", "OE2"], "HIS": ["ND1", "NE2"], "SER": ["OG"],
        "THR": ["OG1"], "TYR": ["OH"], "MET": ["SD"], "CYS": ["SG"],
        "HOH": ["O"], "DOD": ["O"], "WAT": ["O"],
    ].merging(nucleotide(
        // Adenine: the ring nitrogens that carry no hydrogen. N1 is the
        // Watson–Crick acceptor, N3 faces the minor groove and N7 the major
        // groove — which is why a Hoogsteen pair is found by the same test.
        a: ["N1", "N3", "N7"],
        // Guanine: O6 is the Watson–Crick acceptor, N3 and N7 the groove
        // ones. N1 is a DONOR here and must not appear.
        g: ["O6", "N3", "N7"],
        // Cytosine: N3 accepts from guanine's N1, O2 from its N2.
        c: ["O2", "N3"],
        // Thymine and uracil: O4 accepts from adenine's N6, O2 faces the
        // minor groove.
        t: ["O2", "O4"],
        // The phosphate and the sugar. The phosphate oxygens are the
        // strongest acceptors in a nucleic acid and are what a bound protein
        // or a structural water actually contacts — `OP1`/`OP2` in current
        // files, `O1P`/`O2P` in older ones, both spellings because the PDB
        // changed its mind and both are in the archive.
        sugar: ["OP1", "OP2", "O1P", "O2P", "O3'", "O5'", "O4'", "O2'"]
    )) { a, _ in a }

    /// Donors whose hydrogen is rotatable, so no angle can be computed from
    /// the heavy atoms. Named explicitly rather than guessed at.
    public static let rotatableDonors: Set<String> = ["OG", "OG1", "OH", "NZ", "SG"]

    /// The atom covalently before a donor, used for the antecedent angle when
    /// the hydrogen is unavailable.
    public static let antecedent: [String: String] = [
        "NE": "CD", "NH1": "CZ", "NH2": "CZ", "ND2": "CG", "NE2": "CD",
        "NZ": "CE", "OG": "CB", "OG1": "CB", "NE1": "CD1", "OH": "CZ",
        "SG": "CB", "ND1": "CG",
        // THE NUCLEOTIDE DONORS. Without an antecedent the angle cannot be
        // computed from heavy atoms at all, and `test` then has nothing to
        // judge a hydrogenless file by — so a base pair in a structure
        // without riding hydrogens, which is nearly every crystal structure,
        // would fail the very test it was added for.
        //
        // Each is the ring carbon the donor hangs off: adenine's N6 from C6,
        // cytosine's N4 from C4, guanine's N2 from C2. Guanine's imino N1
        // and thymine's N3 sit BETWEEN two ring carbons; C2 is the one both
        // of them share, and the angle it gives is the one that discriminates
        // — a Watson–Crick N1(H)···N3 runs close to anti to the C2–N1 bond.
        "N6": "C6", "N4": "C4", "N2": "C2", "N1": "C2", "N3": "C2",
        "O2'": "C2'",
    ]
}

public enum Measure {

    /// Frozen criteria (`SYMMETRY_MAPS.md` §3 invariant ②).
    public static let hbondMaxDistance: Float = 3.5
    public static let hbondMinAngle: Float = 120
    /// Fallback when the hydrogen is not determinate.
    public static let hbondMinAntecedentAngle: Float = 90
    /// A contact is a van der Waals touch within this tolerance.
    public static let contactTolerance: Float = 0.5
    /// A clash is an overlap of more than this much.
    public static let clashOverlap: Float = 0.4

    // MARK: - hydrogen bonds

    public static func hydrogenBonds(_ s: Structure, between a: Selection,
                                     and b: Selection,
                                     frozen: String = Aligner.today()) -> MeasureResult {
        let geom = BackboneGeometry(s)
        var pairs: [MeasuredPair] = []
        var withH = 0

        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: b.atomIndices, cellSize: hbondMaxDistance)
        // Each (donor, acceptor) ordered pair is tested once in each direction,
        // so a bond between the two selections is found whichever side donates.
        for d in a.atomIndices {
            for acc in grid.neighbours(ofX: s.atoms.x[d], s.atoms.y[d], s.atoms.z[d],
                                       radius: hbondMaxDistance) {
                if let p = test(s, donor: d, acceptor: acc, geom: geom) {
                    pairs.append(p); if p.usedHydrogen { withH += 1 }
                }
                if let p = test(s, donor: acc, acceptor: d, geom: geom) {
                    pairs.append(p); if p.usedHydrogen { withH += 1 }
                }
            }
        }
        // One entry per unordered atom pair. Both directions are tested
        // because either side may donate, but when both pass there is no way
        // to tell which does without hydrogens — and counting it twice would
        // inflate the number the spec exists to make reproducible. A direction
        // established by a real hydrogen wins over one that was not.
        var best: [Int64: MeasuredPair] = [:]
        for p in pairs {
            let key = Int64(min(p.a, p.b)) << 32 | Int64(max(p.a, p.b))
            if let existing = best[key] {
                if p.usedHydrogen && !existing.usedHydrogen { best[key] = p }
            } else {
                best[key] = p
            }
        }
        // Deterministic order, so a frozen record is byte-reproducible.
        pairs = best.values.sorted {
            (min($0.a, $0.b), max($0.a, $0.b)) < (min($1.a, $1.b), max($1.a, $1.b))
        }
        withH = pairs.filter(\.usedHydrogen).count

        var criteria = String(format: "donor–acceptor ≤ %.1f Å, D–H···A ≥ %.0f°",
                              hbondMaxDistance, hbondMinAngle)
        // Declare the ligand assumption whenever it was actually used.
        let touchedLigand = pairs.contains { isLigandPolar(s, $0.a) || isLigandPolar(s, $0.b) }
        if touchedLigand {
            criteria += "; ligand N/O taken as donor and acceptor (CCD not consulted)"
        }
        let withoutH = pairs.count - withH
        if withoutH > 0 {
            // Saying this is the whole point: a count whose angle term was
            // partly fabricated must admit it.
            criteria += String(format: "; %d of %d via antecedent angle ≥ %.0f° "
                               + "(hydrogen not determinate)",
                               withoutH, pairs.count, hbondMinAntecedentAngle)
        }
        return MeasureResult(kind: .hydrogenBonds, subject: "", value: nil,
                           pairs: pairs, criteria: criteria, frozen: frozen)
    }

    /// Backbone amide hydrogens, placed where the geometry determines them.
    struct BackboneGeometry {
        /// residue index -> placed amide H
        var amideH: [Int: SIMD3<Float>] = [:]
        /// atom index -> position of the atom covalently before it
        var antecedentOf: [Int: SIMD3<Float>] = [:]

        init(_ s: Structure) {
            func pos(_ a: Int) -> SIMD3<Float> {
                SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            }
            var byName: [[String: Int]] = []
            byName.reserveCapacity(s.residueCount)
            for r in s.residues {
                var m: [String: Int] = [:]
                for a in r.atoms { m[s.atomName(a)] = a }
                byName.append(m)
            }
            for (i, r) in s.residues.enumerated() {
                // Backbone amide: H is 1 Å from N along the previous residue's
                // reversed C=O, exactly as DSSP places it.
                if r.compID != "PRO", i > 0,
                   let n = byName[i]["N"],
                   let pc = byName[i - 1]["C"], let po = byName[i - 1]["O"],
                   s.residues[i - 1].chainIndex == r.chainIndex {
                    let d = pos(pc) - pos(po)
                    let len = (d * d).sum().squareRoot()
                    if len > 1e-6 {
                        amideH[i] = pos(n) + d / len
                        antecedentOf[n] = pos(pc)
                    }
                }
                // Sidechain antecedents, for the heavy-atom fallback.
                for (name, atom) in byName[i] {
                    if let ante = HBondChemistry.antecedent[name],
                       let b = byName[i][ante] {
                        antecedentOf[atom] = pos(b)
                    }
                }
            }
        }
    }

    /// True when `atom` could donate.
    ///
    /// For a ligand, which hydrogens exist depends on the chemical component
    /// definition, and GAWP has not wired the CCD in yet. Until it does, a
    /// ligand's N and O count as BOTH donor and acceptor. That over-proposes
    /// rather than misses, and missing is worse: assigning carazolol's
    /// nitrogens as acceptors only hid its interaction with Asp113, which is
    /// the single most important contact in the 2RH1 paper. The criteria line
    /// declares the assumption so a reader can discount it.
    static func isDonor(_ s: Structure, _ atom: Int) -> Bool {
        let r = s.residue(ofAtom: atom)
        let name = s.atomName(atom)
        if name == "N", r.compID != "PRO", Aligner.oneLetter(r.compID) != nil { return true }
        if let set = HBondChemistry.donors[r.compID], set.contains(name) { return true }
        if isLigandPolar(s, atom) { return true }
        return false
    }

    /// An N or O of a component with no standard-residue definition.
    private static func isLigandPolar(_ s: Structure, _ atom: Int) -> Bool {
        let r = s.residue(ofAtom: atom)
        guard Aligner.oneLetter(r.compID) == nil else { return false }
        guard HBondChemistry.donors[r.compID] == nil else { return false }
        let z = s.atoms.elementZ[atom]
        return z == 7 || z == 8
    }

    static func isAcceptor(_ s: Structure, _ atom: Int) -> Bool {
        let r = s.residue(ofAtom: atom)
        let name = s.atomName(atom)
        if (name == "O" || name == "OXT"), Aligner.oneLetter(r.compID) != nil { return true }
        if let set = HBondChemistry.acceptors[r.compID], set.contains(name) { return true }
        if isLigandPolar(s, atom) { return true }
        return false
    }

    private static func test(_ s: Structure, donor: Int, acceptor: Int,
                             geom: BackboneGeometry) -> MeasuredPair? {
        guard donor != acceptor else { return nil }
        guard isDonor(s, donor), isAcceptor(s, acceptor) else { return nil }
        let dr = Int(s.atoms.residueIndex[donor])
        let ar = Int(s.atoms.residueIndex[acceptor])
        // A residue does not hydrogen bond to itself, and backbone i to i+1 is
        // the peptide bond rather than a hydrogen bond.
        if dr == ar { return nil }
        // The i→i+1 backbone N···O contact is the peptide bond geometry, not a
        // hydrogen bond. Adjacency on the sequence number, not the array index,
        // for the same reason as in `clashes`.
        if s.residues[dr].chainIndex == s.residues[ar].chainIndex,
           let sd = s.residues[dr].labelSeqID ?? s.residues[dr].authSeqID,
           let sa = s.residues[ar].labelSeqID ?? s.residues[ar].authSeqID,
           abs(sd - sa) == 1, s.atomName(donor) == "N", s.atomName(acceptor) == "O" {
            return nil
        }

        let dp = SIMD3(s.atoms.x[donor], s.atoms.y[donor], s.atoms.z[donor])
        let ap = SIMD3(s.atoms.x[acceptor], s.atoms.y[acceptor], s.atoms.z[acceptor])
        let sep = ap - dp
        let dist = (sep * sep).sum().squareRoot()
        guard dist <= hbondMaxDistance, dist > 1.5 else { return nil }

        func angle(_ at: SIMD3<Float>, _ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float {
            let u = x - at, v = y - at
            let nu = (u * u).sum().squareRoot(), nv = (v * v).sum().squareRoot()
            guard nu > 1e-6, nv > 1e-6 else { return 0 }
            let c = max(-1, min(1, (u * v).sum() / (nu * nv)))
            return acos(c) * 180 / .pi
        }

        let name = s.atomName(donor)
        // A determinate hydrogen gives the real D–H···A angle.
        if name == "N", let h = geom.amideH[dr] {
            let theta = angle(h, dp, ap)
            guard theta >= hbondMinAngle else { return nil }
            return MeasuredPair(a: donor, b: acceptor, value: dist, usedHydrogen: true)
        }
        // Otherwise the antecedent angle stands in, and the record says so.
        // It rejects an acceptor sitting behind the donor, which is the part of
        // the angle term that the heavy atoms genuinely do determine.
        if let ante = geom.antecedentOf[donor] {
            let theta = angle(dp, ante, ap)
            guard theta >= hbondMinAntecedentAngle else { return nil }
        }
        return MeasuredPair(a: donor, b: acceptor, value: dist, usedHydrogen: false)
    }

    // MARK: - contacts and clashes

    public static func contacts(_ s: Structure, between a: Selection, and b: Selection,
                                tolerance: Float = contactTolerance,
                                frozen: String = Aligner.today()) -> MeasureResult {
        let pairs = vdwPairs(s, a, b, slack: tolerance, requireOverlap: false)
        return MeasureResult(
            kind: .contacts, subject: "", value: nil, pairs: pairs,
            criteria: String(format: "van der Waals contact within %.1f Å", tolerance),
            frozen: frozen)
    }

    /// **`measure contacts between X and Y within 3.2 Å`: A DISTANCE, NOT
    /// A CONTACT OF RADII**, 2026-12-31. Every pair of atoms, one from
    /// each side, whose centres are within the cutoff — what the other
    /// viewers draw for “all distances shorter than 3.2 Å”. Atoms of one
    /// residue are left out, as they are everywhere in this file: they
    /// are bonded, or next to it.
    ///
    /// The criteria line says which rule was used, because `contacts`
    /// without a cutoff is the van der Waals rule above and the two give
    /// different numbers for the same two selections.
    public static func pairsWithin(_ s: Structure, between a: Selection,
                                   and b: Selection, cutoff: Float,
                                   frozen: String = Aligner.today())
        -> MeasureResult {
        let bIdx = b.atomIndices
        var out: [MeasuredPair] = []
        if !bIdx.isEmpty, cutoff > 0 {
            let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                     atoms: bIdx, cellSize: max(cutoff, 3.0))
            var seen = Set<Int64>()
            for i in a.atomIndices {
                for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i],
                                         s.atoms.z[i], radius: cutoff)
                where j != i {
                    if s.atoms.residueIndex[i] == s.atoms.residueIndex[j] {
                        continue
                    }
                    let dx = s.atoms.x[j] - s.atoms.x[i]
                    let dy = s.atoms.y[j] - s.atoms.y[i]
                    let dz = s.atoms.z[j] - s.atoms.z[i]
                    let d = (dx * dx + dy * dy + dz * dz).squareRoot()
                    guard d <= cutoff, d > 0.1 else { continue }
                    let lo = min(i, j), hi = max(i, j)
                    if seen.insert(Int64(lo) << 32 | Int64(hi)).inserted {
                        out.append(MeasuredPair(a: lo, b: hi, value: d,
                                                usedHydrogen: false))
                    }
                }
            }
            out.sort { ($0.a, $0.b) < ($1.a, $1.b) }
        }
        return MeasureResult(
            kind: .contacts, subject: "", value: nil, pairs: out,
            criteria: String(format: "atom pairs within %.1f Å, centre to "
                                     + "centre, atoms of one residue left out",
                             cutoff),
            frozen: frozen)
    }

    /// **ANY PLIP KIND, from the profile that already computes them all.**
    ///
    /// Marc, 2026-12-12: *"displays all PLIP interactions with the
    /// ligand … with distances displayed next to the bond."*
    ///
    /// **THE GEOMETRY IS NOT REIMPLEMENTED HERE.** `Interactions` owns the
    /// criteria for all eight kinds, prints them with every count, and the
    /// annotations panel shows those numbers. A second salt-bridge rule in
    /// `Measure` would be a second answer to the same question, and the
    /// panel and the measurement would disagree in front of the user. This
    /// reads the profile and reshapes its contacts into pairs.
    ///
    /// Returns nil for a kind the profile did not compute, which is a
    /// different thing from one it computed as zero — `Kind.count` is
    /// optional for exactly that reason, and a caller that flattened the
    /// two would report "no salt bridges" for "salt bridges not computed".
    public static func interaction(_ s: Structure, named kind: MeasureKind,
                                   between a: Selection, and b: Selection,
                                   frozen: String = Aligner.today())
        -> MeasureResult? {
        let profile = Interactions.profile(s, subject: a, environment: b)
        func rows(_ k: Interactions.Kind) -> [MeasuredPair] {
            k.contacts.compactMap { c in
                guard let i = c.subjectAtoms.first,
                      let j = c.environmentAtoms.first else { return nil }
                return MeasuredPair(a: i, b: j, value: c.distance,
                                    usedHydrogen: false)
            }
        }
        // **`measure the interactions` IS EVERY KIND, and says which it
        // found.** One sentence for a binding site, because that is how a
        // binding site is looked at — and the criteria line names each
        // kind with its own count, so an answer of 16 can be read back as
        // the kinds it came from rather than being one unexplained number.
        if kind == .interactions {
            let computed = profile.filter { $0.count != nil }
            guard !computed.isEmpty else { return nil }
            let found = computed.filter { ($0.count ?? 0) > 0 }
            let summary = found.isEmpty
                ? "none of \(computed.count) PLIP kinds"
                : found.map { "\($0.count ?? 0) \($0.name)" }
                    .joined(separator: ", ")
            return MeasureResult(
                kind: kind, subject: "", value: nil,
                pairs: computed.flatMap(rows),
                criteria: "PLIP criteria, per kind — \(summary)",
                frozen: frozen)
        }
        let wanted = kind.rawValue
        guard let found = profile.first(where: { $0.name == wanted }),
              found.count != nil
        else { return nil }
        return MeasureResult(kind: kind, subject: "", value: nil,
                             pairs: rows(found), criteria: found.criteria,
                             frozen: frozen)
    }

    /// A steric clash: van der Waals overlap between atoms that are not
    /// bonded, not near-bonded, and not hydrogen bonding.
    ///
    /// Those exclusions are the whole measurement. Without them a 1.8 Å
    /// refined structure reports hundreds of "clashes" — the first version of
    /// this function gave 386 for ubiquitin, where MolProbity gives a handful.
    /// Every one of those was a peptide bond, a 1-3 angle pair across it, or a
    /// hydrogen bond, all of which are supposed to be closer than the sum of
    /// the van der Waals radii.
    public static func clashes(_ s: Structure, between a: Selection, and b: Selection,
                               overlap: Float = clashOverlap,
                               frozen: String = Aligner.today()) -> MeasureResult {
        let geom = BackboneGeometry(s)
        // Disulfide-linked cysteines are covalently joined, so atoms across the
        // link are 1-3 and 1-4 pairs, not clashes. Crambin's three disulfides
        // produced six false clashes until these were excluded, every one of
        // them a CB···SG pair across an S–S bond.
        var linked = Set<Int64>()
        let sulfurs = (0..<s.atomCount).filter {
            s.atoms.elementZ[$0] == 16 && s.atomName($0) == "SG"
        }
        for (k, i) in sulfurs.enumerated() {
            for j in sulfurs.dropFirst(k + 1) {
                let dx = s.atoms.x[i] - s.atoms.x[j]
                let dy = s.atoms.y[i] - s.atoms.y[j]
                let dz = s.atoms.z[i] - s.atoms.z[j]
                if (dx*dx + dy*dy + dz*dz).squareRoot() < 2.5 {
                    let ri = Int(s.atoms.residueIndex[i]), rj = Int(s.atoms.residueIndex[j])
                    linked.insert(Int64(min(ri, rj)) << 32 | Int64(max(ri, rj)))
                }
            }
        }
        let raw = vdwPairs(s, a, b, slack: -overlap, requireOverlap: true)
        let pairs = raw.filter { p in
            let ri = Int(s.atoms.residueIndex[p.a]), rj = Int(s.atoms.residueIndex[p.b])
            // Sequence neighbours in one chain are covalently linked through
            // the peptide bond, so their backbone atoms are legitimately close.
            //
            // Adjacency is tested on the SEQUENCE NUMBER, not on the array
            // index. Those differ wherever a chain has a gap: the residues
            // either side of a disordered loop sit next to each other in the
            // array while being nowhere near each other in the chain, and
            // excluding them by index would hide a real clash between them.
            if s.residues[ri].chainIndex == s.residues[rj].chainIndex,
               let si = s.residues[ri].labelSeqID ?? s.residues[ri].authSeqID,
               let sj = s.residues[rj].labelSeqID ?? s.residues[rj].authSeqID,
               abs(si - sj) <= 1 { return false }
            // A donor–acceptor pair at hydrogen-bonding distance is a bond,
            // not a clash.
            if test(s, donor: p.a, acceptor: p.b, geom: geom) != nil { return false }
            if test(s, donor: p.b, acceptor: p.a, geom: geom) != nil { return false }
            if linked.contains(Int64(min(ri, rj)) << 32 | Int64(max(ri, rj))) {
                return false
            }
            return true
        }
        return MeasureResult(
            kind: .clashes, subject: "", value: nil, pairs: pairs,
            criteria: String(format: "van der Waals overlap > %.1f Å, excluding "
                             + "bonded, 1-3 and hydrogen-bonded pairs", overlap),
            frozen: frozen)
    }

    private static func vdwPairs(_ s: Structure, _ a: Selection, _ b: Selection,
                                 slack: Float, requireOverlap: Bool) -> [MeasuredPair] {
        let bIdx = b.atomIndices
        guard !bIdx.isEmpty else { return [] }
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: bIdx, cellSize: 6.0)
        var out: [MeasuredPair] = []
        for i in a.atomIndices {
            let ri = Element.radius(z: s.atoms.elementZ[i])
            for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i], s.atoms.z[i],
                                     radius: 6.0) where j != i {
                // Atoms of one residue are bonded, not in contact.
                if s.atoms.residueIndex[i] == s.atoms.residueIndex[j] { continue }
                let dx = s.atoms.x[j] - s.atoms.x[i]
                let dy = s.atoms.y[j] - s.atoms.y[i]
                let dz = s.atoms.z[j] - s.atoms.z[i]
                let d = (dx*dx + dy*dy + dz*dz).squareRoot()
                let limit = ri + Element.radius(z: s.atoms.elementZ[j]) + slack
                let hit = requireOverlap ? d < limit : d <= limit
                if hit, d > 0.1 {
                    out.append(MeasuredPair(a: min(i, j), b: max(i, j), value: d,
                                            usedHydrogen: false))
                }
            }
        }
        // One entry per unordered pair.
        var seen = Set<Int64>()
        var unique: [MeasuredPair] = []
        for p in out.sorted(by: { ($0.a, $0.b) < ($1.a, $1.b) }) {
            let k = Int64(p.a) << 32 | Int64(p.b)
            if seen.insert(k).inserted { unique.append(p) }
        }
        return unique
    }

    // MARK: - scalars

    public static func distance(_ s: Structure, from a: Selection, to b: Selection,
                                frozen: String = Aligner.today()) -> MeasureResult {
        // Between centroids when either side is more than one atom, which is
        // what "the distance between the ligand and the site" has to mean.
        let ca = centroid(s, a), cb = centroid(s, b)
        let d = ca.flatMap { p in cb.map { q -> Float in
            let v = q - p
            return (v * v).sum().squareRoot()
        } }
        let single = a.count == 1 && b.count == 1
        var r = MeasureResult(
            kind: .distance, subject: "", value: d, pairs: [],
            criteria: single ? "atom to atom" : "centroid to centroid",
            frozen: frozen)
        // The points the number is between, so the figure can draw it.
        if let p = ca, let q = cb { r.endpoints = [p, q] }
        return r
    }

    /// **A TORSION, AS A MEASUREMENT.**
    ///
    /// Built here rather than in `MeasureDispatch` because every other kind
    /// is — `hydrogenBonds`, `clashes`, `buriedArea` — and because
    /// `MeasureResult`'s memberwise initialiser is internal to this module.
    /// A second construction site in `GAWPStyle` would be the third copy of
    /// what a measurement's criteria look like.
    ///
    /// **THE CRITERIA NAME THE FOUR ATOMS.** A number on its own is not
    /// reproducible: χ2 of a leucine and χ2 of a tryptophan are different
    /// atoms, and §3's whole argument is that a measurement carries what
    /// produced it.
    public static func torsion(_ s: Structure, residue r: Int,
                               kind: Torsion.Kind,
                               frozen: String = Aligner.today())
        -> MeasureResult {
        do {
            let m = try Torsion.measure(s, residue: r, kind: kind)
            return MeasureResult(
                kind: .dihedral, subject: kind.canonical, value: m.degrees,
                pairs: [],
                criteria: "\(m.kind.canonical) of \(m.residue), the torsion "
                    + m.atoms.joined(separator: "–"),
                frozen: frozen)
        } catch let e as Torsion.Absent {
            return MeasureResult(
                kind: .dihedral, subject: kind.canonical, value: nil,
                pairs: [], criteria: e.reason, frozen: frozen)
        } catch {
            return MeasureResult(
                kind: .dihedral, subject: kind.canonical, value: nil,
                pairs: [], criteria: "\(kind.canonical) could not be measured",
                frozen: frozen)
        }
    }

    /// A torsion that was asked for without one residue to measure it of.
    /// The reason is the caller's, because only the caller knows what the
    /// sentence named.
    // **AN ANGLE AND A DIHEDRAL, BETWEEN THINGS THE SENTENCE NAMES.**
    //
    // 2026-12-29. The grammar took `measure the angle between …` from the
    // day `measure` existed, and the engine answered *NOT MEASURED: GAWP
    // does not compute an angle yet*. For as long as the coverage harness
    // counted "the report gained a line" as "GAWP did it", that refusal
    // was scored as understood — see `scripts/verb_checks.py`. Asked the
    // right question, it was a sentence a structural biologist wrote and
    // GAWP would not answer.
    //
    // The points are `distance`'s points: one atom where the operand is
    // one atom, the centroid where it is more. That is said in the
    // criteria every time, because "the angle between residue 45, residue
    // 72 and residue 184" has no one true reading — centroids, Cα atoms
    // and nearest atoms are all defensible — and a number that does not
    // say which it is is the plausible wrong answer R2 forbids.
    //
    // **NOT DRAWN YET.** `ViewportLabels` draws a measurement with two
    // endpoints. These carry three and four, so the number is returned and
    // the figure is not marked. That is owed and is in the decision log.

    // MARK: the atoms that are selected

    /// **WHICH OF THREE ATOMS IS THE MIDDLE ONE — 2027-01-02.**
    ///
    /// “Measure the angle between three atoms” is how both other viewers'
    /// manuals say it: pick three, then ask. A selection is a set and has
    /// no order, so the middle cannot be the second one picked. It is the
    /// atom bonded to both of the others, which is what a bond angle is
    /// an angle AT. nil when no atom is, or when more than one is (a
    /// three-membered ring): choosing would be inventing the question.
    public static func bondedMiddle(_ s: Structure, _ three: [Int]) -> Int? {
        guard three.count == 3, Set(three).count == 3 else { return nil }
        let bonds = BondInference.infer(s)
        let middles = three.filter { m in
            let near = Set(bonds.neighbours(of: m).map(Int.init))
            return three.allSatisfy { $0 == m || near.contains($0) }
        }
        return middles.count == 1 ? middles[0] : nil
    }

    /// The one way four atoms are bonded in a row, lower index first; nil
    /// when they are not, or when there is more than one way (a ring).
    /// A dihedral read from either end is the same number, sign and all.
    public static func bondedChain(_ s: Structure, _ four: [Int]) -> [Int]? {
        guard four.count == 4, Set(four).count == 4 else { return nil }
        let bonds = BondInference.infer(s)
        func bonded(_ a: Int, _ b: Int) -> Bool {
            bonds.neighbours(of: a).contains(Int32(b))
        }
        var found: [[Int]] = []
        for a in four { for b in four { for c in four { for d in four
        where Set([a, b, c, d]).count == 4 && a < d
            && bonded(a, b) && bonded(b, c) && bonded(c, d) {
            found.append([a, b, c, d])
        } } } }
        return found.count == 1 ? found[0] : nil
    }

    /// The angle at `b`, between `a` and `c`, in degrees.
    public static func angle(_ s: Structure, _ a: Selection, _ b: Selection,
                             _ c: Selection,
                             frozen: String = Aligner.today()) -> MeasureResult {
        func refused(_ why: String) -> MeasureResult {
            MeasureResult(kind: .angle, subject: "", value: nil, pairs: [],
                          criteria: why, frozen: frozen)
        }
        guard let p = centroid(s, a), let q = centroid(s, b),
              let r = centroid(s, c) else {
            return refused("one of the three selects nothing here")
        }
        let u = p - q, v = r - q
        let lu = (u * u).sum().squareRoot(), lv = (v * v).sum().squareRoot()
        guard lu > 1e-4, lv > 1e-4 else {
            return refused("two of the three points coincide, so there is "
                           + "no angle between them")
        }
        let cosine = max(-1, min(1, (u * v).sum() / (lu * lv)))
        let single = a.count == 1 && b.count == 1 && c.count == 1
        var out = MeasureResult(
            kind: .angle, subject: "",
            value: Float(acos(Double(cosine)) * 180 / .pi), pairs: [],
            criteria: single
                ? "atom to atom to atom, at the middle one"
                : "centroid to centroid to centroid, at the middle one — "
                    + "name atoms for the angle between atoms",
            frozen: frozen)
        out.endpoints = [p, q, r]
        return out
    }

    /// The signed dihedral a–b–c–d about the b–c axis, in degrees.
    public static func dihedral(_ s: Structure, _ a: Selection, _ b: Selection,
                                _ c: Selection, _ d: Selection,
                                frozen: String = Aligner.today()) -> MeasureResult {
        guard let p0 = centroid(s, a), let p1 = centroid(s, b),
              let p2 = centroid(s, c), let p3 = centroid(s, d) else {
            return MeasureResult(kind: .dihedral, subject: "", value: nil,
                                 pairs: [],
                                 criteria: "one of the four selects nothing "
                                     + "here", frozen: frozen)
        }
        let axis = p2 - p1
        guard (axis * axis).sum().squareRoot() > 1e-4 else {
            return MeasureResult(kind: .dihedral, subject: "", value: nil,
                                 pairs: [],
                                 criteria: "the two middle points coincide, "
                                     + "so there is no axis to turn about",
                                 frozen: frozen)
        }
        let single = [a, b, c, d].allSatisfy { $0.count == 1 }
        var out = MeasureResult(
            kind: .dihedral, subject: "",
            value: Ramachandran.dihedral(p0, p1, p2, p3), pairs: [],
            criteria: single
                ? "four atoms, signed, about the middle two"
                : "four centroids, signed, about the middle two — name "
                    + "atoms for the dihedral between atoms",
            frozen: frozen)
        out.endpoints = [p0, p1, p2, p3]
        return out
    }

    /// `the dihedral of residue 45` — which one? All three of the backbone's.
    ///
    /// A residue has φ, ψ, ω and up to four χ, so the sentence names no
    /// single number. Choosing one would be a guess; refusing would send
    /// the reader to look up a spelling for what they plainly meant. The
    /// backbone torsions are the three every residue has and the three a
    /// Ramachandran plot is made of, so all three are given, the value is
    /// φ where there is one, and the criteria say so.
    public static func backboneTorsions(_ s: Structure, residue r: Int,
                                        frozen: String = Aligner.today())
        -> MeasureResult {
        var parts: [String] = []
        var first: Float?
        var name = ""
        for kind in [Torsion.Kind.phi, .psi, .omega] {
            guard let m = try? Torsion.measure(s, residue: r, kind: kind)
            else { continue }
            if first == nil { first = m.degrees }
            name = m.residue
            parts.append(String(format: "%@ %.1f°", kind.canonical, m.degrees))
        }
        guard let value = first else {
            return MeasureResult(
                kind: .dihedral, subject: "", value: nil, pairs: [],
                criteria: "this residue has no backbone torsion — it is not "
                    + "an amino acid with a neighbour on either side",
                frozen: frozen)
        }
        return MeasureResult(
            kind: .dihedral, subject: "", value: value, pairs: [],
            criteria: "a residue has several dihedrals, so these are the "
                + "backbone's — " + parts.joined(separator: ", ")
                + " of \(name); the number is the first. `measure chi 1 of "
                + "residue …` for the side chain",
            frozen: frozen)
    }

    public static func torsionRefused(_ kind: Torsion.Kind, why: String,
                                      frozen: String = Aligner.today())
        -> MeasureResult {
        MeasureResult(kind: .dihedral, subject: kind.canonical, value: nil,
                      pairs: [], criteria: why, frozen: frozen)
    }

    public static func radiusOfGyration(_ s: Structure, of sel: Selection,
                                        frozen: String = Aligner.today()) -> MeasureResult {
        let idx = sel.atomIndices
        guard let c = centroid(s, sel), !idx.isEmpty else {
            return MeasureResult(kind: .radiusOfGyration, subject: "", value: nil,
                               pairs: [], criteria: "mass-weighted", frozen: frozen)
        }
        // Mass-weighted, using atomic number as a stand-in for mass: the ratio
        // is what matters and Z tracks mass closely enough for Rg.
        var sum = 0.0, mass = 0.0
        for i in idx {
            let m = Double(max(s.atoms.elementZ[i], 1))
            let dx = Double(s.atoms.x[i] - c.x), dy = Double(s.atoms.y[i] - c.y)
            let dz = Double(s.atoms.z[i] - c.z)
            sum += m * (dx*dx + dy*dy + dz*dz)
            mass += m
        }
        let rg = mass > 0 ? Float((sum / mass).squareRoot()) : nil
        return MeasureResult(kind: .radiusOfGyration, subject: "", value: rg, pairs: [],
                           criteria: "mass-weighted, Z as mass", frozen: frozen)
    }

    /// `measure the centre of mass of X`, as a `MeasureResult`.
    ///
    /// **THE ARITHMETIC WAS BUILT AND TESTED AND NOTHING COULD REACH IT.**
    /// `MeasureKind.centreOfMass` is a declared kind, the grammar accepts
    /// the statement, and `MeasureDispatch` had no case for it -- so it fell
    /// to `default`, returned nil, and the user was told "GAWP could not
    /// resolve two selections", which blames their phrasing for a dispatch
    /// that was never written. A centre of mass needs ONE selection.
    ///
    /// The vector goes in `criteria` because `MeasureResult.value` is a
    /// single Float and a centroid is three. The number a reader copies is
    /// the position, so it has to be in the line rather than implied by it.
    public static func centreOfMassResult(
        _ s: Structure, of sel: Selection,
        frozen: String = Aligner.today()) -> MeasureResult {
        guard let c = centreOfMass(s, of: sel) else {
            return MeasureResult(kind: .centreOfMass, subject: "", value: nil,
                                 pairs: [], criteria: "mass-weighted, Z as mass",
                                 frozen: frozen)
        }
        return MeasureResult(
            kind: .centreOfMass, subject: "",
            // The DISTANCE FROM THE ORIGIN, so `value` carries something
            // true rather than one arbitrary component of three.
            value: (c.x * c.x + c.y * c.y + c.z * c.z).squareRoot(),
            pairs: [],
            criteria: String(format: "at (%.2f, %.2f, %.2f) Å, "
                             + "mass-weighted, Z as mass", c.x, c.y, c.z),
            frozen: frozen)
    }

    public static func centreOfMass(_ s: Structure, of sel: Selection) -> SIMD3<Float>? {
        let idx = sel.atomIndices
        guard !idx.isEmpty else { return nil }
        var acc = SIMD3<Double>(0, 0, 0)
        var mass = 0.0
        for i in idx {
            let m = Double(max(s.atoms.elementZ[i], 1))
            acc += SIMD3(Double(s.atoms.x[i]), Double(s.atoms.y[i]), Double(s.atoms.z[i])) * m
            mass += m
        }
        guard mass > 0 else { return nil }
        let c = acc / mass
        return SIMD3(Float(c.x), Float(c.y), Float(c.z))
    }

    /// Unweighted geometric centre.
    static func centroid(_ s: Structure, _ sel: Selection) -> SIMD3<Float>? {
        let idx = sel.atomIndices
        guard !idx.isEmpty else { return nil }
        var acc = SIMD3<Double>(0, 0, 0)
        for i in idx {
            acc += SIMD3(Double(s.atoms.x[i]), Double(s.atoms.y[i]), Double(s.atoms.z[i]))
        }
        let c = acc / Double(idx.count)
        return SIMD3(Float(c.x), Float(c.y), Float(c.z))
    }

    /// Buried surface area between two parts of one structure: the area each
    /// loses on forming the complex, summed. Reported as the total buried, the
    /// convention PISA and most papers use (some report half of it, which is
    /// why the criteria line says which).
    public static func buriedArea(_ s: Structure, between a: Selection, and b: Selection,
                                  points: Int = ShrakeRupley.defaultPoints,
                                  frozen: String = Aligner.today()) -> MeasureResult {
        func area(_ sel: Selection) -> Float {
            ShrakeRupley.compute(s, points: points, subset: sel).total
        }
        let both = a.union(b)
        let buried = area(a) + area(b) - area(both)
        return MeasureResult(
            kind: .buriedArea, subject: "", value: max(0, buried), pairs: [],
            criteria: "total area buried on both sides, probe 1.4 Å, "
                    + "\(points) points, solvent excluded",
            frozen: frozen)
    }
}
