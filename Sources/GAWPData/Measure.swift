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
}

/// One measured pair, for drawing a dashed line between two atoms.
public struct MeasuredPair: Sendable, Equatable {
    public let a: Int                 // atom index in structure A
    public let b: Int                 // atom index in structure B (same unless noted)
    public let value: Float           // Å, or degrees for an angle
    /// Set when the geometric test used a real hydrogen rather than the
    /// heavy-atom fallback, so a figure caption can be honest.
    public let usedHydrogen: Bool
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
    /// The criteria, verbatim, so the count can be reproduced or disputed.
    public let criteria: String
    public let frozen: String

    public var count: Int { pairs.count }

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
        default:
            head = value.map { String(format: "%.2f Å", $0) } ?? "—"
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
        default:
            head = value.map { String(format: "%.2f", $0) } ?? "—"
            if kind == .distance || kind == .rmsd || kind == .radiusOfGyration
                || kind == .buriedArea {
                head += kind == .buriedArea ? " Å²" : " Å"
            } else if kind == .angle || kind == .dihedral {
                head += "°"
            }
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
    ]

    /// Acceptor heavy atoms, by residue. Backbone O and OXT are added for
    /// every amino acid.
    public static let acceptors: [String: Set<String>] = [
        "ASN": ["OD1"], "ASP": ["OD1", "OD2"], "GLN": ["OE1"],
        "GLU": ["OE1", "OE2"], "HIS": ["ND1", "NE2"], "SER": ["OG"],
        "THR": ["OG1"], "TYR": ["OH"], "MET": ["SD"], "CYS": ["SG"],
        "HOH": ["O"], "DOD": ["O"], "WAT": ["O"],
    ]

    /// Donors whose hydrogen is rotatable, so no angle can be computed from
    /// the heavy atoms. Named explicitly rather than guessed at.
    public static let rotatableDonors: Set<String> = ["OG", "OG1", "OH", "NZ", "SG"]

    /// The atom covalently before a donor, used for the antecedent angle when
    /// the hydrogen is unavailable.
    public static let antecedent: [String: String] = [
        "NE": "CD", "NH1": "CZ", "NH2": "CZ", "ND2": "CG", "NE2": "CD",
        "NZ": "CE", "OG": "CB", "OG1": "CB", "NE1": "CD1", "OH": "CZ",
        "SG": "CB", "ND1": "CG",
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
    private static func isDonor(_ s: Structure, _ atom: Int) -> Bool {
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

    private static func isAcceptor(_ s: Structure, _ atom: Int) -> Bool {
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
        return MeasureResult(
            kind: .distance, subject: "", value: d, pairs: [],
            criteria: single ? "atom to atom" : "centroid to centroid",
            frozen: frozen)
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
