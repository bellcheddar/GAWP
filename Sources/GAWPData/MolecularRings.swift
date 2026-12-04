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
        // **A METAL'S COORDINATION IS NOT A RING BOND.**
        //
        // Haem's iron is listed in the CCD as singly bonded to all four
        // pyrrole nitrogens, so this found four SIX-MEMBERED rings
        // through the iron — Fe–N–C–C–C–N — on top of the four real
        // pyrroles. They are not rings any chemist would draw, and the
        // depiction tried to satisfy all four at once by placing one
        // iron inside four different hexagons. The result was eight
        // crossing bonds, which the layout then refused outright: that
        // refusal was the right call about a wrong graph.
        //
        // Removing the metal leaves what a chemist sees: four pyrroles
        // joined by four methine bridges, with the iron coordinated in
        // the middle. Every consumer of `smallest` wants that — a
        // coordination ring is not aromatic, not a scaffold and not
        // something to count.
        let heavy = Set(c.heavyAtoms)
        var adjacency = [[Int]](repeating: [], count: c.atoms.count)
        for b in c.bonds where heavy.contains(b.a) && heavy.contains(b.b) {
            guard !Element.isCoordinatingMetal(c.atoms[b.a].elementZ),
                  !Element.isCoordinatingMetal(c.atoms[b.b].elementZ)
            else { continue }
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
        var kept = reduceToSmallest(found)
        kept += macrocycles(in: c, adjacency: adjacency, covering: kept)
        return kept
    }

    /// **THE RINGS TOO BIG FOR THE SEARCH ABOVE, found a cheaper way.**
    ///
    /// Marc, 2026-12-03: *"do the porphyrin work"*. A porphyrin's
    /// sixteen-membered macrocycle IS part of the smallest set of
    /// smallest rings — haem's SSSR is four pyrroles and the macrocycle,
    /// five rings for five independent cycles. The depth-first search
    /// above simply cannot see it: at `largestRing` 9 it stops seven
    /// atoms short, and raising that limit makes the search exponential
    /// on every molecule to fix a handful.
    ///
    /// So the big ones are found only where something is missing. A bond
    /// in no small ring is either a bridge — a bond whose removal
    /// disconnects the molecule, which is most of them — or part of a
    /// larger cycle. Asking which is one breadth-first search for a path
    /// between the bond's ends that avoids the bond itself: no path means
    /// a bridge and no ring, and the shortest path that exists IS the
    /// smallest cycle through that bond.
    ///
    /// Linear per bond, and only for bonds the small search left over, so
    /// an ordinary drug molecule pays a few breadth-first searches that
    /// all fail immediately.
    static func macrocycles(in c: ChemComponent,
                            adjacency: [[Int]],
                            covering rings: [[Int]]) -> [[Int]] {
        var covered = Set<String>()
        for ring in rings {
            for i in 0..<ring.count {
                covered.insert(bondKey(ring[i], ring[(i + 1) % ring.count]))
            }
        }
        var out: [[Int]] = []
        // Sorted, so two runs give the same rings in the same order: a
        // drawing that differed between runs is a defect this file has
        // already shipped once.
        for b in c.bonds.sorted(by: { ($0.a, $0.b) < ($1.a, $1.b) }) {
            guard b.a < adjacency.count, b.b < adjacency.count,
                  adjacency[b.a].contains(b.b) else { continue }
            let key = bondKey(b.a, b.b)
            guard !covered.contains(key) else { continue }
            guard let cycle = smallestCycle(through: b.a, and: b.b,
                                            adjacency: adjacency) else {
                continue
            }
            // Everything this cycle covers is covered, so a macrocycle is
            // found once rather than once per bond in it.
            for i in 0..<cycle.count {
                covered.insert(bondKey(cycle[i],
                                       cycle[(i + 1) % cycle.count]))
            }
            out.append(cycle)
        }
        return out
    }

    /// The shortest cycle through one bond, or nil when the bond is a
    /// bridge. Breadth-first from `a` to `z` with the bond `a–z` removed.
    static func smallestCycle(through a: Int, and z: Int,
                              adjacency: [[Int]]) -> [Int]? {
        var came = [Int: Int]()
        var seen: Set<Int> = [a]
        var queue = [a]
        var head = 0
        while head < queue.count {
            let here = queue[head]; head += 1
            // Neighbours in order, so the path found is reproducible.
            for next in adjacency[here].sorted() {
                // The bond itself is the one route that does not count.
                if here == a && next == z { continue }
                if here == z && next == a { continue }
                guard seen.insert(next).inserted else { continue }
                came[next] = here
                if next == z {
                    var path = [z]
                    var cursor = z
                    while let prev = came[cursor] {
                        path.append(prev)
                        cursor = prev
                    }
                    // **A CAP, so a whole-molecule cycle is not called a
                    // ring.** Twenty-four takes every porphyrin,
                    // corrin and cyclic peptide macrocycle a ligand
                    // carries; beyond that the "ring" is the molecule.
                    guard path.count <= 24 else { return nil }
                    return path.reversed()
                }
                queue.append(next)
            }
        }
        return nil
    }

    static func bondKey(_ a: Int, _ b: Int) -> String {
        a < b ? "\(a)-\(b)" : "\(b)-\(a)"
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
