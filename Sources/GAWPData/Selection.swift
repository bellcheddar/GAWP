// Selections, and the neighbour search the distance filters need.
//
// A selection is a bitset over ATOMS, not over residues. Residue-level answers
// are derived from it. That direction is forced by the grammar: `sidechains
// within 4 Å of ATP` selects atoms, `residues within 4 Å of ATP` selects whole
// residues, and both have to come from the same machinery or the two disagree
// at the boundary.

import Foundation

/// A set of atom indices, stored as a bitset so intersection and negation are
/// word-at-a-time and so the result can be handed to the renderer as a mask
/// without a conversion pass.
public struct Selection: Sendable, Equatable {
    public private(set) var words: [UInt64]
    public let universe: Int

    public init(universe: Int) {
        self.universe = universe
        self.words = [UInt64](repeating: 0, count: (universe + 63) / 64)
    }

    public init(universe: Int, atoms: some Sequence<Int>) {
        self.init(universe: universe)
        for a in atoms { insert(a) }
    }

    public static func all(universe: Int) -> Selection {
        var s = Selection(universe: universe)
        for i in 0..<universe { s.insert(i) }
        return s
    }

    public mutating func insert(_ atom: Int) {
        guard atom >= 0, atom < universe else { return }
        words[atom >> 6] |= (1 << UInt64(atom & 63))
    }
    public mutating func remove(_ atom: Int) {
        guard atom >= 0, atom < universe else { return }
        words[atom >> 6] &= ~(1 << UInt64(atom & 63))
    }
    public func contains(_ atom: Int) -> Bool {
        guard atom >= 0, atom < universe else { return false }
        return words[atom >> 6] & (1 << UInt64(atom & 63)) != 0
    }

    public var count: Int { words.reduce(0) { $0 + $1.nonzeroBitCount } }
    public var isEmpty: Bool { words.allSatisfy { $0 == 0 } }

    public var atomIndices: [Int] {
        var out = [Int](); out.reserveCapacity(count)
        for (w, word) in words.enumerated() where word != 0 {
            var bits = word
            while bits != 0 {
                let b = bits.trailingZeroBitCount
                out.append(w * 64 + b)
                bits &= bits - 1
            }
        }
        return out
    }

    public func intersection(_ o: Selection) -> Selection {
        var r = self
        for i in 0..<min(words.count, o.words.count) { r.words[i] &= o.words[i] }
        return r
    }
    public func union(_ o: Selection) -> Selection {
        var r = self
        for i in 0..<min(words.count, o.words.count) { r.words[i] |= o.words[i] }
        return r
    }
    public func subtracting(_ o: Selection) -> Selection {
        var r = self
        for i in 0..<min(words.count, o.words.count) { r.words[i] &= ~o.words[i] }
        return r
    }
    /// Complement within the universe. The tail bits past `universe` are
    /// cleared, or a `not` would select atoms that do not exist.
    public func inverted() -> Selection {
        var r = self
        for i in 0..<words.count { r.words[i] = ~words[i] }
        let extra = words.count * 64 - universe
        if extra > 0, var last = r.words.last {
            last &= UInt64.max >> UInt64(extra)
            r.words[r.words.count - 1] = last
        }
        return r
    }
}

public extension Structure {
    /// Residues with at least one selected atom.
    func residueIndices(of sel: Selection) -> [Int] {
        var seen = [Bool](repeating: false, count: residueCount)
        for a in sel.atomIndices {
            let r = Int(atoms.residueIndex[a])
            if r < seen.count { seen[r] = true }
        }
        return seen.enumerated().compactMap { $1 ? $0 : nil }
    }

    /// Grows a selection to every atom of every residue it touches. This is
    /// `byres` — the difference between "the atoms within 4 Å" and "the
    /// residues within 4 Å", which `GRAMMAR.md` keeps distinct by noun.
    func expandedToResidues(_ sel: Selection) -> Selection {
        var out = Selection(universe: atomCount)
        for r in residueIndices(of: sel) {
            for a in residues[r].atoms { out.insert(a) }
        }
        return out
    }

    func selection(where predicate: (Int) -> Bool) -> Selection {
        var s = Selection(universe: atomCount)
        for i in 0..<atomCount where predicate(i) { s.insert(i) }
        return s
    }
}

/// Uniform-grid neighbour search.
///
/// A k-d tree would be better for a single query and worse for the many
/// queries a session actually makes, because the grid is rebuilt once per
/// structure and then answers every distance filter in O(1) cells. Cell size is
/// the query cutoff, so a query visits 27 cells.
// `Sendable`: every stored property is a value type of `Float`, `Int` or an
// array of them, so the grid is immutable once built and safe to read from
// any thread. Stated in 2026-12-18 because `CalculatedDensity` holds one and
// is itself `Sendable` — the app computes RSCC off the main actor.
public struct NeighbourGrid: Sendable {
    private let cell: Float
    private let origin: (x: Float, y: Float, z: Float)
    private let dims: (x: Int, y: Int, z: Int)
    private let buckets: [[Int32]]
    private let x: [Float], y: [Float], z: [Float]

    public init(x: [Float], y: [Float], z: [Float], atoms: [Int], cellSize: Float) {
        self.x = x; self.y = y; self.z = z
        self.cell = max(cellSize, 0.5)
        guard !atoms.isEmpty else {
            origin = (0, 0, 0); dims = (1, 1, 1); buckets = [[]]
            return
        }
        var lo = (x: Float.greatestFiniteMagnitude, y: Float.greatestFiniteMagnitude,
                  z: Float.greatestFiniteMagnitude)
        var hi = (x: -Float.greatestFiniteMagnitude, y: -Float.greatestFiniteMagnitude,
                  z: -Float.greatestFiniteMagnitude)
        for a in atoms {
            lo.x = min(lo.x, x[a]); hi.x = max(hi.x, x[a])
            lo.y = min(lo.y, y[a]); hi.y = max(hi.y, y[a])
            lo.z = min(lo.z, z[a]); hi.z = max(hi.z, z[a])
        }
        origin = lo
        dims = (max(1, Int((hi.x - lo.x) / cell) + 1),
                max(1, Int((hi.y - lo.y) / cell) + 1),
                max(1, Int((hi.z - lo.z) / cell) + 1))
        var b = [[Int32]](repeating: [], count: dims.x * dims.y * dims.z)
        for a in atoms {
            let i = Self.clampIndex(x[a], origin.x, cell, dims.x)
            let j = Self.clampIndex(y[a], origin.y, cell, dims.y)
            let k = Self.clampIndex(z[a], origin.z, cell, dims.z)
            b[(k * dims.y + j) * dims.x + i].append(Int32(a))
        }
        buckets = b
    }

    private static func clampIndex(_ v: Float, _ o: Float, _ c: Float, _ n: Int) -> Int {
        min(max(Int((v - o) / c), 0), n - 1)
    }

    /// Every stored atom within `radius` of the point. `radius` must not exceed
    /// the cell size the grid was built with, or the 27-cell sweep misses atoms;
    /// the assertion makes that a build-time error rather than a wrong picture.
    public func neighbours(ofX px: Float, _ py: Float, _ pz: Float,
                           radius: Float) -> [Int] {
        assert(radius <= cell + 1e-4,
               "NeighbourGrid queried at \(radius) Å but built with \(cell) Å cells")
        let ci = Self.clampIndex(px, origin.x, cell, dims.x)
        let cj = Self.clampIndex(py, origin.y, cell, dims.y)
        let ck = Self.clampIndex(pz, origin.z, cell, dims.z)
        let r2 = radius * radius
        var out: [Int] = []
        for k in max(0, ck - 1)...min(dims.z - 1, ck + 1) {
            for j in max(0, cj - 1)...min(dims.y - 1, cj + 1) {
                for i in max(0, ci - 1)...min(dims.x - 1, ci + 1) {
                    for a in buckets[(k * dims.y + j) * dims.x + i] {
                        let ia = Int(a)
                        let dx = x[ia] - px, dy = y[ia] - py, dz = z[ia] - pz
                        if dx * dx + dy * dy + dz * dz <= r2 { out.append(ia) }
                    }
                }
            }
        }
        return out
    }

    /// **THE SAME WALK WITHOUT THE ARRAY**, for callers that query millions
    /// of points.
    ///
    /// `neighbours(ofX:…)` allocates a fresh `[Int]` per call, which is
    /// invisible at a few thousand queries and is the entire cost at a few
    /// million. `CalculatedDensity` samples a 0.5 Å lattice over every
    /// residue's envelope: a 3,000-atom entry is about two million queries,
    /// so two million allocations, for a number the app computes while the
    /// user waits.
    ///
    /// Same geometry, same cell walk, same radius test — the body below is
    /// the one above with `out.append` replaced by the closure, deliberately
    /// kept adjacent so the two cannot drift.
    @inlinable
    public func forEachNeighbour(ofX px: Float, _ py: Float, _ pz: Float,
                                 radius: Float,
                                 _ body: (Int, Float) -> Void) {
        let ci = Self.clampIndexPublic(px, originX, cellSize, dimX)
        let cj = Self.clampIndexPublic(py, originY, cellSize, dimY)
        let ck = Self.clampIndexPublic(pz, originZ, cellSize, dimZ)
        let r2 = radius * radius
        for k in max(0, ck - 1)...min(dimZ - 1, ck + 1) {
            for j in max(0, cj - 1)...min(dimY - 1, cj + 1) {
                for i in max(0, ci - 1)...min(dimX - 1, ci + 1) {
                    for a in bucketsPublic[(k * dimY + j) * dimX + i] {
                        let ia = Int(a)
                        let dx = xs[ia] - px, dy = ys[ia] - py, dz = zs[ia] - pz
                        let d2 = dx * dx + dy * dy + dz * dz
                        if d2 <= r2 { body(ia, d2) }
                    }
                }
            }
        }
    }

    // Internal mirrors of the private storage, so `forEachNeighbour` can be
    // `@inlinable` — which is what removes the closure call from the inner
    // loop — without making the layout itself public API.
    @usableFromInline var cellSize: Float { cell }
    @usableFromInline var originX: Float { origin.x }
    @usableFromInline var originY: Float { origin.y }
    @usableFromInline var originZ: Float { origin.z }
    @usableFromInline var dimX: Int { dims.x }
    @usableFromInline var dimY: Int { dims.y }
    @usableFromInline var dimZ: Int { dims.z }
    @usableFromInline var bucketsPublic: [[Int32]] { buckets }
    @usableFromInline var xs: [Float] { x }
    @usableFromInline var ys: [Float] { y }
    @usableFromInline var zs: [Float] { z }
    @usableFromInline
    static func clampIndexPublic(_ v: Float, _ o: Float,
                                 _ c: Float, _ n: Int) -> Int {
        clampIndex(v, o, c, n)
    }
}

/// Residue chemistry, for the adjectival flags in `GRAMMAR.md` §5.
///
/// These are conventions, not measurements, so they are stated here once and
/// cited rather than recomputed differently in three places. `buried` and
/// `exposed` are the exceptions — they depend on the structure, not the residue
/// name, and are computed from neighbour counts.
public enum ResidueChemistry {
    /// **VMD'S SET, ADOPTED ON MARC'S RULING OF 2026-11-26.**
    ///
    /// This read `ALA VAL LEU ILE PRO PHE MET TRP GLY CYS`, which matches
    /// none of VMD, Jmol or IMGT — fable checked all three — and worse, the
    /// `polar` set below overlapped it, so CYS and TRP answered to both
    /// words and a user comparing the two got a contradiction.
    ///
    /// Glycine has no side chain to be hydrophobic with. Cysteine is the
    /// arguable one: Kyte–Doolittle scores it +2.5, strongly hydrophobic,
    /// and the keyword lists leave it out. Asked which mattered more,
    /// agreeing with the other viewers or keeping yesterday's figures,
    /// Marc chose agreement — so a figure rebuilt from an old script may
    /// select fewer residues than it did, and will select what PyMOL,
    /// VMD and Mol* call hydrophobic.
    public static let hydrophobic: Set<String> =
        ["ALA","LEU","VAL","ILE","PRO","PHE","MET","TRP"]
    public static let charged: Set<String> = ["ARG","LYS","ASP","GLU","HIS"]
    public static let positive: Set<String> = ["ARG","LYS","HIS"]
    public static let negative: Set<String> = ["ASP","GLU"]
    /// **THE COMPLEMENT, so the two cannot overlap again.** VMD and Jmol
    /// both define polar as "not hydrophobic", and computing it here means
    /// a residue can never answer to both words — which is what happened
    /// when the two sets were typed out separately.
    public static let polar: Set<String> = Set(
        ["ALA","ARG","ASN","ASP","CYS","GLN","GLU","GLY","HIS","ILE","LEU",
         "LYS","MET","PHE","PRO","SER","THR","TRP","TYR","VAL"]
    ).subtracting(hydrophobic)
    public static let aromatic: Set<String> = ["PHE","TYR","TRP","HIS"]

    // **THE REST OF THE CLASSES, 2026-11-26.** Marc: *"The examples I gave
    // were not all inclusive, so include all"*. Six sentences were the
    // sample, not the specification.
    //
    // Sources, because a convention stated without one is a guess that has
    // learned to look confident. VMD's residue keywords and IMGT's
    // physicochemical classes, both read by fable from Mol*'s VMD
    // transpiler and IMGT's own tables on 2026-11-26. Where they disagree
    // the disagreement is named here rather than averaged away.

    /// VMD's `aliphatic`. Glycine is in it there, on the grounds that its
    /// side chain is a hydrogen and so is aliphatic by default.
    public static let aliphatic: Set<String> = ["ALA","GLY","ILE","LEU","VAL"]

    /// IMGT's `small`: a side chain of about one heavy atom's reach.
    public static let small: Set<String> =
        ["ALA","CYS","ASP","GLY","ASN","PRO","SER","THR","VAL"]

    /// IMGT's `tiny`, which is `small` minus everything with a shape.
    public static let tiny: Set<String> = ["ALA","GLY","SER"]

    /// The two residues that carry sulfur, which is what a crystallographer
    /// means when they ask for them — anomalous phasing, disulphides, SeMet
    /// substitution.
    public static let sulfurContaining: Set<String> = ["CYS","MET"]

    /// Neither acidic nor basic at pH 7: the complement of `charged` over
    /// the twenty, computed rather than typed so it cannot drift from the
    /// set it is defined against.
    public static let neutral: Set<String> = Set(
        ["ALA","ARG","ASN","ASP","CYS","GLN","GLU","GLY","HIS","ILE","LEU",
         "LYS","MET","PHE","PRO","SER","THR","TRP","TYR","VAL"]
    ).subtracting(["ARG","LYS","ASP","GLU","HIS"])

    /// Backbone atom names, by PDB convention. OXT is the C-terminal oxygen.
    public static let backboneAtoms: Set<String> = ["N","CA","C","O","OXT"]
}

public extension Element {
    /// Van der Waals radii in Å (Bondi, with the common PDB additions). Used by
    /// `touching`, which is a contact test rather than a centre distance.
    static let vdwRadius: [UInt8: Float] = [
        1: 1.20, 6: 1.70, 7: 1.55, 8: 1.52, 9: 1.47, 15: 1.80, 16: 1.80,
        17: 1.75, 35: 1.85, 53: 1.98, 11: 2.27, 12: 1.73, 19: 2.75, 20: 2.31,
        25: 2.05, 26: 2.05, 27: 2.00, 28: 2.00, 29: 2.00, 30: 2.10, 34: 1.90,
    ]
    /// Public because the camera needs it to frame a selection.
    ///
    /// Framing on atom CENTRES clips a space-filling figure, and the camera
    /// cannot ask `renderAttributes` for one selection's worth of radii
    /// without building every atom's. Carbon's 1.70 Å is the fallback, which
    /// is also what the renderer uses for an element it does not know.
    public static func radius(z: UInt8) -> Float { vdwRadius[z] ?? 1.70 }

    /// **THE WIDEST ATOM IN THE TABLE, for the neighbour-search probe.**
    ///
    /// A contact test asks the grid for everything within
    /// `thisRadius + thatRadius + tolerance` and does not yet know what
    /// `that` is, so the probe must assume the widest partner there could
    /// be. `contacting` wrote **2.1** there: a number that covers carbon,
    /// nitrogen, oxygen and sulfur and NOT potassium (2.75), calcium
    /// (2.31) or sodium (2.27). An ion at the edge of a contact was dropped
    /// before the distance was ever computed, in a function whose whole job
    /// is to find contacts. Found 2026-12-05 while routing the
    /// crystal-contact filter through the same rule.
    ///
    /// Derived from the table rather than typed, so a radius added above
    /// widens the probe with it.
    static let widestRadius: Float = vdwRadius.values.max() ?? 1.70
}
