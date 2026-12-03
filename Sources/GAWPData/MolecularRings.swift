import Foundation

/// **THE RINGS OF A CONNECTION TABLE, found from the bonds alone.**
///
/// `Rings` beside this finds PLANAR rings in a loaded structure, from
/// coordinates, for the π-stacking test — five- and six-membered only,
/// judged on flatness, over atoms that have positions. A depiction needs a
/// different thing: every cycle of a dictionary entry's graph, whatever its
/// size and whether or not it is flat, because a layout places rings first
/// and hangs everything else off them.
///
/// Marc, 2026-12-02, of the margin panel's ligand card: an annotated 2-D
/// depiction like the one his BoltzMaker draws.
///
/// **SMALLEST RINGS, NOT ALL RINGS.** Naphthalene has three cycles — two
/// six-membered and the ten-membered perimeter — and a layout that tried to
/// place all three would draw the perimeter over the two it is made of. The
/// set kept here is the smallest set of smallest rings: cycles in size
/// order, each kept only if it contributes a bond no kept ring has. That is
/// the standard construction, it is what a chemist means by "the rings",
/// and for a fused drug-like molecule it is exact.
public enum MolecularRings {

    /// How large a cycle this will look for. Nine covers every ring in a
    /// drug-like molecule and the sugars; a macrocycle beyond it is
    /// reported as unringed rather than found slowly, and the depiction
    /// says so instead of drawing it wrongly.
    public static let largestRing = 9

    /// The rings of a component, smallest first. Each is a cycle of atom
    /// indices in connection order, so consecutive entries are bonded and
    /// the last is bonded to the first.
    public static func smallest(in c: ChemComponent) -> [[Int]] {
        let heavy = Set(c.heavyAtoms)
        var adjacency = [[Int]](repeating: [], count: c.atoms.count)
        for b in c.bonds where heavy.contains(b.a) && heavy.contains(b.b) {
            adjacency[b.a].append(b.b)
            adjacency[b.b].append(b.a)
        }
        var found: [[Int]] = []
        var seen = Set<String>()
        // One search per atom, taking only cycles whose smallest member is
        // the atom searched from. Without that every cycle is found once
        // per atom in it, and a six-ring arrives six times.
        for start in heavy.sorted() {
            var path = [start]
            var onPath: Set<Int> = [start]
            func walk(_ atom: Int) {
                guard path.count <= largestRing else { return }
                for next in adjacency[atom] {
                    if next == start, path.count >= 3 {
                        let key = canonical(path)
                        if seen.insert(key).inserted { found.append(path) }
                        continue
                    }
                    guard next > start, !onPath.contains(next),
                          path.count < largestRing else { continue }
                    path.append(next); onPath.insert(next)
                    walk(next)
                    path.removeLast(); onPath.remove(next)
                }
            }
            walk(start)
        }
        return reduceToSmallest(found)
    }

    /// **THE SMALLEST SET OF SMALLEST RINGS.** Cycles in size order, each
    /// kept only when it brings a bond no kept ring already covers.
    ///
    /// On naphthalene that keeps the two six-rings and drops the
    /// ten-membered perimeter, which is the whole point: the perimeter is
    /// a real cycle and is not a ring anybody draws.
    static func reduceToSmallest(_ cycles: [[Int]]) -> [[Int]] {
        var covered = Set<Int64>()
        var kept: [[Int]] = []
        for cycle in cycles.sorted(by: { $0.count < $1.count }) {
            let edges = bondKeys(cycle)
            if edges.contains(where: { !covered.contains($0) }) {
                kept.append(cycle)
                covered.formUnion(edges)
            }
        }
        return kept
    }

    /// Ring systems: rings sharing at least one BOND, grouped. A spiro
    /// junction shares one atom and not a bond, so the two rings are
    /// separate systems — which is right for a layout, because a spiro
    /// centre is a hinge rather than a fusion.
    public static func systems(_ rings: [[Int]]) -> [[Int]] {
        var parent = Array(rings.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        let keys = rings.map { bondKeys($0) }
        for i in rings.indices {
            for j in (i + 1)..<rings.count where !keys[i].isDisjoint(with: keys[j]) {
                parent[root(i)] = root(j)
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in rings.indices { groups[root(i), default: []].append(i) }
        // **A STABLE ORDER, because a Dictionary has none.** Swift
        // randomises iteration per process, and sorting by ring count
        // alone leaves ties in whatever order `values` produced — so a
        // molecule with two systems of the same size laid out differently
        // on every run. Measured: three runs of dasatinib, three
        // different drawings. The smallest ring index breaks the tie, and
        // that comes from the atom numbering, which is the file's.
        return groups.values
            .map { $0.sorted() }
            .sorted { a, b in
                a.count != b.count ? a.count > b.count
                                   : (a.first ?? 0) < (b.first ?? 0)
            }
    }

    /// The atoms of a ring system, in no particular order.
    public static func atoms(of system: [Int], in rings: [[Int]]) -> Set<Int> {
        var out = Set<Int>()
        for i in system where i < rings.count { out.formUnion(rings[i]) }
        return out
    }

    // MARK: - helpers

    /// A cycle's identity, independent of where it starts and which way it
    /// runs. Two walks of the same ring must not both be kept.
    static func canonical(_ cycle: [Int]) -> String {
        cycle.sorted().map(String.init).joined(separator: ",")
    }

    /// The undirected bonds of a cycle, as sortable keys.
    static func bondKeys(_ cycle: [Int]) -> Set<Int64> {
        var out = Set<Int64>()
        for i in cycle.indices {
            let a = cycle[i], b = cycle[(i + 1) % cycle.count]
            out.insert(Int64(min(a, b)) << 32 | Int64(max(a, b)))
        }
        return out
    }
}
