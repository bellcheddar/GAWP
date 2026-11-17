// Solvent-accessible surface area (`ANNOTATION.md` layer ①).
//
// Shrake & Rupley (1973): roll a probe of water's radius over the van der Waals
// surface by sampling points on an expanded sphere around each atom and
// counting those no neighbour occludes. This replaces the neighbour-count
// heuristic that `buried` and `exposed` used first, which ranked the clear
// cases correctly and disagreed at the margin — the margin being exactly where
// a user asks the question.
//
// Relative accessibility, not absolute area, is what answers "is this residue
// buried": 30 Å² is buried for tryptophan and fully exposed for glycine. So the
// per-residue area is divided by that residue type's maximum in an extended
// tripeptide (Tien et al. 2013), and the threshold is stated on the relative
// value.

import Foundation

public struct SASA: Sendable {
    /// Å² per atom, parallel to the structure's atom table.
    public let perAtom: [Float]
    /// Å² per residue.
    public let perResidue: [Float]
    /// Per-residue area as a fraction of that residue type's maximum. nil for
    /// anything with no reference value — a ligand, a water, a modified residue
    /// — because a fraction of an unknown maximum is not a number.
    public let relative: [Float?]

    public var total: Float { perAtom.reduce(0, +) }

    /// `ANNOTATION.md`'s convention. 25% is the usual dividing line in the
    /// literature; it is stated here once and cited rather than repeated.
    public static let buriedBelow: Float = 0.25

    public func isBuried(residue i: Int) -> Bool? {
        guard i >= 0, i < relative.count, let r = relative[i] else { return nil }
        return r < Self.buriedBelow
    }
}

public enum ShrakeRupley {

    /// Water's radius. Shrake & Rupley used 1.4 Å and so does everyone since,
    /// which matters because changing it changes every published number.
    public static let probeRadius: Float = 1.4
    /// Sample count. 960 is Shrake & Rupley's own; 256 is within ~1% and is
    /// what a viewer wants when the user is dragging a slider.
    public static let defaultPoints = 256

    /// Fibonacci sphere. The original paper subdivided an icosahedron; a golden
    /// spiral gives an equally even distribution in two lines and with no
    /// special-casing of the poles.
    static func unitSphere(_ n: Int) -> [SIMD3<Float>] {
        guard n > 0 else { return [] }
        let golden = Float.pi * (3 - 5.0.squareRoot().float)
        var out = [SIMD3<Float>](); out.reserveCapacity(n)
        for i in 0..<n {
            let y = 1 - 2 * Float(i) / Float(max(n - 1, 1))
            let r = max(0, 1 - y * y).squareRoot()
            let theta = golden * Float(i)
            out.append(SIMD3(cos(theta) * r, y, sin(theta) * r))
        }
        return out
    }

    /// `includeSolvent` defaults to false, and that default is the whole
    /// reason this parameter exists. Ordered waters are part of the model but
    /// not part of the molecule's surface: counting them both adds their own
    /// area and shields the protein underneath, which on 1UBQ moves the total
    /// from ~4,800 Å² to ~5,700 Å² and makes the number incomparable with
    /// every published value. Stripping bulk solvent is the convention.
    /// `subset` restricts BOTH the surface measured and the atoms that occlude
    /// it, which is what makes a buried-area calculation possible: the area of
    /// chain A alone means chain B is not there to shield it.
    public static func compute(_ s: Structure, points: Int = defaultPoints,
                               probe: Float = probeRadius,
                               includeSolvent: Bool = false,
                               subset: Selection? = nil) -> SASA {
        let n = s.atomCount
        var perAtom = [Float](repeating: 0, count: n)
        guard n > 0 else {
            return SASA(perAtom: perAtom,
                        perResidue: [Float](repeating: 0, count: s.residueCount),
                        relative: [Float?](repeating: nil, count: s.residueCount))
        }

        // Hydrogens are left out: crystal structures mostly lack them, and a
        // surface that changes depending on whether they were modelled is not
        // comparable between structures.
        let solvent: Set<String> = ["HOH", "DOD", "WAT"]
        let heavy = (0..<n).filter {
            guard s.atoms.elementZ[$0] != 1 else { return false }
            if let subset, !subset.contains($0) { return false }
            if !includeSolvent, solvent.contains(s.residue(ofAtom: $0).compID) {
                return false
            }
            return true
        }
        let radii = (0..<n).map { Element.radius(z: s.atoms.elementZ[$0]) }
        let maxRadius = (heavy.map { radii[$0] }.max() ?? 1.7) + probe

        // Two atoms can occlude each other only within the sum of their
        // expanded radii, so the grid is built at that bound.
        let cutoff = 2 * maxRadius
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: heavy, cellSize: cutoff)
        let sphere = unitSphere(points)
        let weight = 4 * Float.pi / Float(points)

        for i in heavy {
            let ri = radii[i] + probe
            let ci = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            // Candidate occluders, once per atom rather than once per point.
            var neighbours: [(c: SIMD3<Float>, r2: Float)] = []
            for j in grid.neighbours(ofX: ci.x, ci.y, ci.z, radius: cutoff) where j != i {
                let rj = radii[j] + probe
                let cj = SIMD3(s.atoms.x[j], s.atoms.y[j], s.atoms.z[j])
                let d = cj - ci
                // Only neighbours whose expanded spheres actually reach this one.
                if (d * d).sum() < (ri + rj) * (ri + rj) {
                    neighbours.append((cj, rj * rj))
                }
            }
            var accessible = 0
            for p in sphere {
                let test = ci + p * ri
                var occluded = false
                for nb in neighbours {
                    let d = test - nb.c
                    if (d * d).sum() < nb.r2 { occluded = true; break }
                }
                if !occluded { accessible += 1 }
            }
            perAtom[i] = weight * ri * ri * Float(accessible)
        }

        var perResidue = [Float](repeating: 0, count: s.residueCount)
        for i in 0..<n {
            let r = Int(s.atoms.residueIndex[i])
            if r < perResidue.count { perResidue[r] += perAtom[i] }
        }
        let relative = (0..<s.residueCount).map { i -> Float? in
            guard let maxASA = maxASA[s.residues[i].compID], maxASA > 0 else { return nil }
            guard s.residues[i].isObserved else { return nil }
            return perResidue[i] / maxASA
        }
        return SASA(perAtom: perAtom, perResidue: perResidue, relative: relative)
    }

    /// Maximum accessible surface area per residue, in an extended Ala-X-Ala
    /// tripeptide (Tien et al. 2013, theoretical values). Only the 20 standard
    /// residues have one; everything else yields nil relative accessibility
    /// rather than a fabricated denominator.
    public static let maxASA: [String: Float] = [
        "ALA": 129, "ARG": 274, "ASN": 195, "ASP": 193, "CYS": 167,
        "GLN": 225, "GLU": 223, "GLY": 104, "HIS": 224, "ILE": 197,
        "LEU": 201, "LYS": 236, "MET": 224, "PHE": 240, "PRO": 159,
        "SER": 155, "THR": 172, "TRP": 285, "TYR": 263, "VAL": 174,
        // Selenomethionine behaves as methionine for this purpose.
        "MSE": 224,
    ]
}

private extension Double {
    var float: Float { Float(self) }
}
