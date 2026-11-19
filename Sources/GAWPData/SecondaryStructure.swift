// DSSP secondary structure (`ANNOTATION.md` layer ①: intrinsic, from the
// coordinates alone, always available).
//
// This is Kabsch & Sander (1983), not a φ/ψ lookup. The difference matters:
// torsion-angle methods disagree with the literature at helix ends and miss
// β-bridges entirely, and a structural biologist reading a GAWP cartoon will
// compare it against DSSP output, not against a heuristic. So the electrostatic
// hydrogen-bond energy and the bridge/ladder definitions are implemented as
// published.
//
// Where this deliberately stops short: DSSP's bend (S) and chirality need the
// CA-only geometry terms and add nothing a viewer draws differently, and the
// PPII assignment of later DSSP versions is out of scope. Everything not
// assigned is coil, which is what a cartoon draws as a loop.

import Foundation

public enum SecondaryStructureKind: Character, Sendable, Equatable, CaseIterable {
    case alphaHelix = "H"
    case betaStrand = "E"
    case isolatedBridge = "B"
    case helix310 = "G"
    case piHelix = "I"
    case turn = "T"
    case coil = "-"

    /// What `GRAMMAR.md` calls a helix. 3-10 and π helices are helices to a
    /// user drawing a figure, even though DSSP codes them apart.
    public var isHelix: Bool {
        self == .alphaHelix || self == .helix310 || self == .piHelix
    }
    /// What `GRAMMAR.md` calls a sheet: strands and isolated bridges.
    public var isSheet: Bool { self == .betaStrand || self == .isolatedBridge }
    /// Everything else, which is what a cartoon draws as a loop.
    public var isLoop: Bool { !isHelix && !isSheet }

    public var describing: String {
        switch self {
        case .alphaHelix: "α-helix"
        case .betaStrand: "β-strand"
        case .isolatedBridge: "β-bridge"
        case .helix310: "3₁₀-helix"
        case .piHelix: "π-helix"
        case .turn: "turn"
        case .coil: "coil"
        }
    }
}

/// One backbone hydrogen bond, with its Kabsch–Sander energy.
public struct BackboneHBond: Sendable, Equatable {
    /// Residue index whose N–H donates.
    public let donor: Int
    /// Residue index whose C=O accepts.
    public let acceptor: Int
    public let energy: Float          // kcal/mol, negative is bonded
}

public struct SecondaryStructure: Sendable {
    /// One code per residue of the parent structure, including unobserved
    /// residues, which are always coil — nothing was modelled, so nothing can
    /// be asserted (`ANNOTATION.md` model honesty).
    public let codes: [SecondaryStructureKind]
    public let hbonds: [BackboneHBond]

    public func kind(_ residueIndex: Int) -> SecondaryStructureKind {
        residueIndex >= 0 && residueIndex < codes.count ? codes[residueIndex] : .coil
    }

    /// Contiguous runs of one kind, for drawing and for the annotation ribbon.
    public func segments(in structure: Structure)
        -> [(kind: SecondaryStructureKind, range: Range<Int>)] {
        var out: [(SecondaryStructureKind, Range<Int>)] = []
        var i = 0
        while i < codes.count {
            var j = i + 1
            // A run cannot cross a chain boundary.
            while j < codes.count, codes[j] == codes[i],
                  structure.residues[j].chainIndex == structure.residues[i].chainIndex {
                j += 1
            }
            out.append((codes[i], i..<j))
            i = j
        }
        return out
    }

    public var summary: String {
        var counts: [SecondaryStructureKind: Int] = [:]
        for c in codes { counts[c, default: 0] += 1 }
        return SecondaryStructureKind.allCases
            .compactMap { k in counts[k].map { "\(k.rawValue):\($0)" } }
            .joined(separator: " ")
    }
}

public enum DSSP {

    /// Kabsch & Sander's constant: q1 q2 f = 0.42 · 0.20 · 332 kcal·Å/mol.
    static let energyConstant: Float = 27.888
    /// A bond is declared below this energy, per the paper.
    static let energyCutoff: Float = -0.5
    /// CA–CA pre-filter. Two residues further apart than this cannot hydrogen
    /// bond through the backbone, and skipping them is what keeps the search
    /// near-linear instead of quadratic.
    static let caCutoff: Float = 9.0

    public static func assign(_ s: Structure) -> SecondaryStructure {
        let n = s.residueCount
        var codes = [SecondaryStructureKind](repeating: .coil, count: n)
        guard n > 0 else { return SecondaryStructure(codes: codes, hbonds: []) }

        // Backbone atoms per residue, nil where the residue is not a complete
        // amino acid — a ligand, a water, or a residue missing its backbone.
        struct Backbone { var n: Int; var ca: Int; var c: Int; var o: Int }
        var bb = [Backbone?](repeating: nil, count: n)
        for (i, r) in s.residues.enumerated() {
            guard r.isObserved, Aligner.oneLetter(r.compID) != nil else { continue }
            var nIdx: Int?, caIdx: Int?, cIdx: Int?, oIdx: Int?
            for a in r.atoms {
                // Primary conformer only; an altloc would double the bonds.
                guard s.atoms.altLoc[a] == 0 || s.atoms.altLoc[a] == UInt8(ascii: "A")
                else { continue }
                switch s.atomName(a) {
                case "N": nIdx = a
                case "CA": caIdx = a
                case "C": cIdx = a
                case "O": oIdx = a
                default: break
                }
            }
            if let a = nIdx, let b = caIdx, let c = cIdx, let d = oIdx {
                bb[i] = Backbone(n: a, ca: b, c: c, o: d)
            }
        }

        func pos(_ a: Int) -> SIMD3<Float> {
            SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
        }

        // Amide hydrogen. Crystal structures rarely carry it, so DSSP places it
        // 1 Å from N along the direction of the PREVIOUS residue's C=O,
        // reversed. Proline has no amide H and cannot donate.
        var amideH = [SIMD3<Float>?](repeating: nil, count: n)
        for i in 0..<n {
            guard let b = bb[i], s.residues[i].compID != "PRO" else { continue }
            guard i > 0, let prev = bb[i - 1],
                  s.residues[i - 1].chainIndex == s.residues[i].chainIndex else {
                continue    // no preceding residue: the N-terminus does not donate
            }
            let d = pos(prev.c) - pos(prev.o)
            let len = (d * d).sum().squareRoot()
            guard len > 1e-6 else { continue }
            amideH[i] = pos(b.n) + d / len
        }

        // Hydrogen bonds, via a CA grid so the search does not go quadratic.
        let caAtoms = (0..<n).compactMap { bb[$0]?.ca }
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: caAtoms, cellSize: caCutoff)
        var caToResidue = [Int: Int]()
        for i in 0..<n { if let b = bb[i] { caToResidue[b.ca] = i } }

        var bonds: [BackboneHBond] = []
        // energy[donor][acceptor] for the pattern rules, as a dictionary since
        // it is sparse.
        var bonded = Set<Int64>()
        func key(_ d: Int, _ a: Int) -> Int64 { Int64(d) << 32 | Int64(a) }

        for donor in 0..<n {
            guard let db = bb[donor], let h = amideH[donor] else { continue }
            let nPos = pos(db.n)
            for ca in grid.neighbours(ofX: s.atoms.x[db.ca], s.atoms.y[db.ca],
                                      s.atoms.z[db.ca], radius: caCutoff) {
                guard let acceptor = caToResidue[ca], let ab = bb[acceptor] else { continue }
                // A residue cannot bond to itself or to its immediate
                // neighbours: those contacts are the peptide bond geometry.
                if abs(acceptor - donor) < 2 { continue }
                // NOR TO AN ATOM IN ANOTHER MODEL.
                //
                // An NMR ensemble superimposes ten copies, so every residue
                // has nine spatial neighbours it has no physical relationship
                // with whatsoever. Unguarded, DSSP found those contacts and
                // called them hydrogen bonds: 1D3Z came out **81% β-strand**
                // where ubiquitin is about 35%, because the sheets it found
                // ran BETWEEN models.
                //
                // `modelNumber` has been in the atom table since Phase 1 and
                // was used by nothing, so every geometric computation on a
                // multi-model structure had this same flaw.
                if s.atoms.modelNumber[db.ca] != s.atoms.modelNumber[ab.ca] {
                    continue
                }
                let o = pos(ab.o), c = pos(ab.c)
                func dist(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
                    let d = a - b
                    return (d * d).sum().squareRoot()
                }
                let rON = dist(o, nPos), rCH = dist(c, h)
                let rOH = dist(o, h), rCN = dist(c, nPos)
                // Guard the singularities rather than producing an infinite
                // energy that would read as a very strong bond.
                guard rON > 0.1, rCH > 0.1, rOH > 0.1, rCN > 0.1 else { continue }
                let e = energyConstant * (1/rON + 1/rCH - 1/rOH - 1/rCN)
                if e < energyCutoff {
                    bonds.append(BackboneHBond(donor: donor, acceptor: acceptor, energy: e))
                    bonded.insert(key(donor, acceptor))
                }
            }
        }

        /// DSSP's Hbond(i, j): the C=O of i accepts from the N–H of j.
        func hbond(_ i: Int, _ j: Int) -> Bool {
            guard i >= 0, j >= 0, i < n, j < n else { return false }
            return bonded.contains(key(j, i))
        }
        func sameChain(_ i: Int, _ j: Int) -> Bool {
            guard i >= 0, j >= 0, i < n, j < n else { return false }
            return s.residues[i].chainIndex == s.residues[j].chainIndex
        }
        /// n-turn at i: Hbond(i, i+n).
        func turn(_ n0: Int, _ i: Int) -> Bool {
            sameChain(i, i + n0) && hbond(i, i + n0)
        }

        // --- bridges and ladders (β structure) ---
        //
        // Parallel and antiparallel bridge definitions, verbatim from the
        // paper. A ladder is two or more consecutive bridges; an isolated
        // bridge is B, a ladder is E.
        func parallelBridge(_ i: Int, _ j: Int) -> Bool {
            (hbond(i - 1, j) && hbond(j, i + 1)) || (hbond(j - 1, i) && hbond(i, j + 1))
        }
        func antiparallelBridge(_ i: Int, _ j: Int) -> Bool {
            (hbond(i, j) && hbond(j, i)) || (hbond(i - 1, j + 1) && hbond(j - 1, i + 1))
        }

        // The bridge definitions reference i-1, i+1, j-1 and j+1, so the scan
        // runs strictly inside the array. Bounds are written as explicit
        // guards rather than as range arithmetic, which is where the first
        // version produced an invalid range on the last residue.
        var bridgePartners = [[Int]](repeating: [], count: n)
        if n >= 5 {
            for i in 1..<(n - 1) {
                guard bb[i] != nil else { continue }
                var j = i + 3
                while j < n - 1 {
                    defer { j += 1 }
                    guard bb[j] != nil else { continue }
                    if parallelBridge(i, j) || antiparallelBridge(i, j) {
                        bridgePartners[i].append(j)
                        bridgePartners[j].append(i)
                    }
                }
            }
        }

        // A bridge extends into a ladder when the next residue also bridges to
        // a partner one step along, in either direction.
        var inLadder = [Bool](repeating: false, count: n)
        for i in 0..<n where !bridgePartners[i].isEmpty {
            for j in bridgePartners[i] {
                let continues =
                    (i + 1 < n && bridgePartners[i + 1].contains(where: {
                        $0 == j + 1 || $0 == j - 1 })) ||
                    (i > 0 && bridgePartners[i - 1].contains(where: {
                        $0 == j + 1 || $0 == j - 1 }))
                if continues { inLadder[i] = true }
            }
        }

        // --- assignment, in DSSP's priority order ---
        //
        // H beats E beats G beats I beats T. Assigning in this order and
        // refusing to overwrite is what reproduces published output; assigning
        // in any other order shortens helices at their ends.
        func set(_ i: Int, _ k: SecondaryStructureKind) {
            guard i >= 0, i < n, codes[i] == .coil else { return }
            codes[i] = k
        }

        // α-helix: two consecutive 4-turns.
        for i in 0..<n where turn(4, i) && turn(4, i + 1) {
            for k in (i + 1)...(i + 3) where k < n { set(k, .alphaHelix) }
        }
        // β: ladders first, then isolated bridges.
        for i in 0..<n where inLadder[i] { set(i, .betaStrand) }
        for i in 0..<n where !bridgePartners[i].isEmpty { set(i, .isolatedBridge) }
        // 3-10 helix: two consecutive 3-turns.
        for i in 0..<n where turn(3, i) && turn(3, i + 1) {
            for k in (i + 1)...(i + 2) where k < n { set(k, .helix310) }
        }
        // π-helix: two consecutive 5-turns.
        for i in 0..<n where turn(5, i) && turn(5, i + 1) {
            for k in (i + 1)...(i + 4) where k < n { set(k, .piHelix) }
        }
        // Turn: any remaining n-turn, 3 to 5.
        for i in 0..<n {
            for t in 3...5 where turn(t, i) {
                for k in (i + 1)..<min(i + t, n) { set(k, .turn) }
            }
        }

        return SecondaryStructure(codes: codes, hbonds: bonds)
    }
}
