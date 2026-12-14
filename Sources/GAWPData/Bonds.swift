// Bond inference (`ANNOTATION.md` layer ①: topology from the coordinates).
//
// mmCIF does not list bonds for standard residues — they are implied by the
// chemical component dictionary — and most files carry no `struct_conn` for
// intra-residue connectivity either. So bonds are inferred from distance
// against covalent radii, which is what every viewer does and is reliable for
// refined coordinates.
//
// Two decisions that keep it honest:
//
//  - The tolerance is stated and frozen, not tuned until a picture looks right.
//    A bond is declared when the separation is within the sum of covalent radii
//    plus 0.45 Å, the usual figure.
//  - Hydrogen is given a tighter tolerance of its own. With the general figure,
//    an H at 1.4 Å from two different heavy atoms bonds to both, which draws a
//    hydrogen with two bonds and is chemically impossible.
//
// What this deliberately does NOT do is guess bond ORDER. Aromaticity and
// double bonds come from the CCD, and inferring them from geometry is where
// viewers produce confidently wrong chemistry. A bond here is a connection.

import Foundation

public struct Bond: Sendable, Equatable, Hashable {
    public let a: Int32
    public let b: Int32
    /// True when the two atoms are in different residues — the backbone and
    /// disulfide links, which the renderer may want to draw differently.
    public let interResidue: Bool

    public init(a: Int, b: Int, interResidue: Bool) {
        self.a = Int32(min(a, b))
        self.b = Int32(max(a, b))
        self.interResidue = interResidue
    }
}

public struct BondTable: Sendable {
    public let bonds: [Bond]
    /// Bonds per atom, for valence checks and for walking the graph.
    public let perAtom: [[Int32]]

    public init(bonds: [Bond], perAtom: [[Int32]]) {
        self.bonds = bonds
        self.perAtom = perAtom
    }

    /// The bonds whose BOTH atoms are in a set.
    ///
    /// `show ATP as sticks` drew every bond in the file: the table was
    /// inferred for the whole structure and all of it was handed to the
    /// renderer, whatever selection had asked for sticks. A figure of a
    /// ligand site came out as the entire protein in sticks.
    ///
    /// Both atoms, not either: a bond with one end outside the selection
    /// would be drawn half in space, which looks like a modelling error
    /// rather than a selection boundary.
    public func restricted(to atoms: Set<Int32>) -> BondTable {
        let kept = bonds.filter { atoms.contains($0.a) && atoms.contains($0.b) }
        var per = [[Int32]](repeating: [], count: perAtom.count)
        for b in kept {
            if Int(b.a) < per.count { per[Int(b.a)].append(b.b) }
            if Int(b.b) < per.count { per[Int(b.b)].append(b.a) }
        }
        return BondTable(bonds: kept, perAtom: per)
    }

    public var count: Int { bonds.count }
    public func neighbours(of atom: Int) -> [Int32] {
        atom >= 0 && atom < perAtom.count ? perAtom[atom] : []
    }
    public func valence(of atom: Int) -> Int { neighbours(of: atom).count }
}

public enum CovalentRadius {
    /// Single-bond covalent radii in Å (Cordero et al. 2008). Unknown elements
    /// get carbon's radius, which bonds about right for an organic ligand and
    /// is better than refusing to connect anything.
    static let table: [UInt8: Float] = [
        1: 0.31, 5: 0.84, 6: 0.76, 7: 0.71, 8: 0.66, 9: 0.57,
        11: 1.66, 12: 1.41, 13: 1.21, 14: 1.11, 15: 1.07, 16: 1.05,
        17: 1.02, 19: 2.03, 20: 1.76, 25: 1.39, 26: 1.32, 27: 1.26,
        28: 1.24, 29: 1.32, 30: 1.22, 33: 1.19, 34: 1.20, 35: 1.20,
        42: 1.54, 47: 1.45, 48: 1.44, 53: 1.39, 55: 2.44, 56: 2.15,
        78: 1.36, 79: 1.36, 80: 1.32,
    ]
    public static func of(z: UInt8) -> Float { table[z] ?? 0.76 }
}

public enum BondInference {

    /// The frozen tolerances. Stated here once so a bond count can be
    /// reproduced or disputed, exactly as `SYMMETRY_MAPS.md` §3 requires of a
    /// measurement.
    public static let tolerance: Float = 0.45
    public static let hydrogenTolerance: Float = 0.25
    /// Below this, two atoms are the same atom modelled twice (an altloc that
    /// was not filtered, or a duplicated entry), not a bond.
    public static let minimumSeparation: Float = 0.45

    public static func infer(_ s: Structure) -> BondTable {
        let n = s.atomCount
        var perAtom = [[Int32]](repeating: [], count: n)
        var bonds: [Bond] = []
        guard n > 0 else { return BondTable(bonds: [], perAtom: perAtom) }

        let radii = (0..<n).map { CovalentRadius.of(z: s.atoms.elementZ[$0]) }
        let maxRadius = radii.max() ?? 0.76
        // No bond can be longer than this, so it is the grid's cell size.
        let cutoff = 2 * maxRadius + tolerance
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: Array(0..<n), cellSize: cutoff)

        // Waters do not bond to anything: an HOH oxygen sitting 2.7 Å from a
        // protein oxygen is a hydrogen bond, and drawing it as a covalent bond
        // produces a figure full of fictitious chemistry.
        let solvent: Set<String> = ["HOH", "DOD", "WAT"]
        func isSolvent(_ atom: Int) -> Bool {
            solvent.contains(s.residue(ofAtom: atom).compID)
        }
        // Metal ions are coordinated, not covalently bonded. Drawing the
        // coordination as bonds is a common and misleading default.
        func isLoneIon(_ atom: Int) -> Bool {
            let r = s.residue(ofAtom: atom)
            return r.atoms.count == 1 && s.atoms.isHetatm[atom]
        }

        for i in 0..<n {
            if isSolvent(i) || isLoneIon(i) { continue }
            let primaryI = s.atoms.altLoc[i] == 0
                || s.atoms.altLoc[i] == UInt8(ascii: "A")
            guard primaryI else { continue }

            for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i], s.atoms.z[i],
                                     radius: cutoff) where j > i {
                if isSolvent(j) || isLoneIon(j) { continue }
                // Not across models, for the same reason DSSP must not: a
                // superimposed NMR ensemble puts ten copies of every atom
                // within bonding distance of one another, and bonds between
                // them are an artefact of the display, not chemistry.
                if s.atoms.modelNumber[i] != s.atoms.modelNumber[Int(j)] {
                    continue
                }
                guard s.atoms.altLoc[j] == 0
                        || s.atoms.altLoc[j] == UInt8(ascii: "A") else { continue }

                let dx = s.atoms.x[j] - s.atoms.x[i]
                let dy = s.atoms.y[j] - s.atoms.y[i]
                let dz = s.atoms.z[j] - s.atoms.z[i]
                let d = (dx * dx + dy * dy + dz * dz).squareRoot()
                guard d >= minimumSeparation else { continue }

                let bothHeavy = s.atoms.elementZ[i] != 1 && s.atoms.elementZ[j] != 1
                // Two hydrogens never bond to each other in a structure.
                if s.atoms.elementZ[i] == 1 && s.atoms.elementZ[j] == 1 { continue }
                let tol = bothHeavy ? tolerance : hydrogenTolerance
                guard d <= radii[i] + radii[j] + tol else { continue }

                let ri = Int(s.atoms.residueIndex[i])
                let rj = Int(s.atoms.residueIndex[j])
                bonds.append(Bond(a: i, b: j, interResidue: ri != rj))
                perAtom[i].append(Int32(j))
                perAtom[j].append(Int32(i))
            }
        }

        // --- reject 1-3 pairs ---
        //
        // Distance alone cannot tell a bond from a 1-3 pair when one atom is
        // large and the geometry is tight. The palmitoylated Cys341 of 2RH1 is
        // the real example: its SG sits 1.62 Å from the thioester carbon C1
        // and 1.88 Å from that carbon's carbonyl oxygen O2. Sulfur and oxygen
        // radii plus the tolerance allow 2.16 Å, so SG–O2 is declared a bond —
        // giving the sulfur three bonds and inventing a bond that does not
        // exist.
        //
        // The discriminator is the triangle. If two atoms share a neighbour and
        // the edge between them is clearly the LONG side, it is a 1-3 pair. A
        // genuine three-membered ring — cyclopropane at 1.51 Å a side, an
        // epoxide at 1.43–1.47 — has edges of comparable length and survives.
        var threeRingDrops = Set<Bond>()
        for bond in bonds {
            let a = Int(bond.a), c = Int(bond.b)
            let shared = Set(perAtom[a]).intersection(perAtom[c])
            guard !shared.isEmpty else { continue }
            func dist(_ i: Int, _ j: Int) -> Float {
                let dx = s.atoms.x[j] - s.atoms.x[i]
                let dy = s.atoms.y[j] - s.atoms.y[i]
                let dz = s.atoms.z[j] - s.atoms.z[i]
                return (dx * dx + dy * dy + dz * dz).squareRoot()
            }
            let ac = dist(a, c)
            for bRaw in shared {
                let b = Int(bRaw)
                let longest = max(dist(a, b), dist(b, c))
                if ac > longest * 1.15 {
                    threeRingDrops.insert(bond)
                    break
                }
            }
        }
        if !threeRingDrops.isEmpty {
            bonds.removeAll { threeRingDrops.contains($0) }
            perAtom = [[Int32]](repeating: [], count: n)
            for b in bonds {
                perAtom[Int(b.a)].append(b.b)
                perAtom[Int(b.b)].append(b.a)
            }
        }

        // A hydrogen with more than one bond is chemically impossible, so the
        // nearest is kept and the rest dropped. This happens in real files
        // where an H was modelled between two acceptors.
        var dropped = Set<Bond>()
        for i in 0..<n where s.atoms.elementZ[i] == 1 && perAtom[i].count > 1 {
            let sorted = perAtom[i].sorted { x, y in
                func d2(_ k: Int32) -> Float {
                    let dx = s.atoms.x[Int(k)] - s.atoms.x[i]
                    let dy = s.atoms.y[Int(k)] - s.atoms.y[i]
                    let dz = s.atoms.z[Int(k)] - s.atoms.z[i]
                    return dx * dx + dy * dy + dz * dz
                }
                return d2(x) < d2(y)
            }
            for extra in sorted.dropFirst() {
                dropped.insert(Bond(a: i, b: Int(extra),
                                    interResidue: s.atoms.residueIndex[i]
                                        != s.atoms.residueIndex[Int(extra)]))
            }
        }
        if !dropped.isEmpty {
            bonds.removeAll { dropped.contains($0) }
            perAtom = [[Int32]](repeating: [], count: n)
            for b in bonds {
                perAtom[Int(b.a)].append(b.b)
                perAtom[Int(b.b)].append(b.a)
            }
        }

        bonds.sort { ($0.a, $0.b) < ($1.a, $1.b) }
        return BondTable(bonds: bonds, perAtom: perAtom)
    }
}

public extension Structure {
    func inferBonds() -> BondTable { BondInference.infer(self) }
}

public extension BondTable {

    /// **Atoms this table never touches — the ones a stick figure must not
    /// shrink.**
    ///
    /// A `sticks` style keeps its atoms only to cap the cylinders and round
    /// the joints, so it shrinks them to the bond radius. An atom with NO
    /// bond has no cylinder to cap: shrinking it to 0.18 Å does not make it
    /// a joint, it deletes it from the figure.
    ///
    /// KcsA's three potassiums — the entire point of 1BL8 — were caught by
    /// the opening default `show the small molecules as sticks` and rendered
    /// as nothing. Measured: zero pixels, while the log reported "spheres
    /// the metals — full van der Waals radii". The label was placed
    /// correctly on an atom that was not drawn, which is what Marc reported
    /// on 2026-12-14: *"the metal label on K 403 on the built in example for
    /// 1BL8 is displaced and not on the metal"*. It was on the metal. There
    /// was no metal.
    ///
    /// Here rather than inline in the renderer so the rule has ONE home and
    /// can be checked against a real file.
    func bondless(among selected: some Sequence<Int>,
                  atomCount: Int) -> [Int] {
        var touched = [Bool](repeating: false, count: atomCount)
        for bond in bonds {
            if bond.a >= 0, Int(bond.a) < atomCount {
                touched[Int(bond.a)] = true
            }
            if bond.b >= 0, Int(bond.b) < atomCount {
                touched[Int(bond.b)] = true
            }
        }
        return selected.filter { $0 >= 0 && $0 < atomCount && !touched[$0] }
    }
}
