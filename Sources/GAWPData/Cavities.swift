import Foundation
import simd

/// The hollows inside a set of atoms: places a probe fits and cannot
/// leave.
///
/// **A CAVITY IS CLOSED.** A groove or a pocket that opens to the outside
/// is not one, however deep: a probe in it can walk out, and where a
/// pocket ends and the outside begins is a judgement this does not make.
/// `the pocket` is the residues round something bound; this is the other
/// question, the one `SelectionEngine` used to decline as "a question
/// about a shape rather than about atoms". It is a question about a
/// shape, and this answers the part of it that has one answer.
///
/// The method, on `MolecularVolume`'s grid of `g` (least distance to an
/// atom's surface):
///
/// 1. a cell with `g > probe` is one a probe's centre can be at;
/// 2. the cells a slightly smaller probe can be at are flooded from the
///    border of the grid, which is outside everything;
/// 3. the probe's cells that the flood does not reach are shut in, and
///    each connected group of them is a cavity;
/// 4. its volume is every cell within `probe` of one of them — the space
///    the probe itself sweeps, which is what the hollow is, and not the
///    smaller space its centre has;
/// 5. its lining is the atoms a probe in it can touch.
///
/// **INTERNAL, as `CalculatedDensity` is and for its reason.** The way in
/// is `the cavities`, through `SelectionEngine`, so the two front ends
/// cannot find cavities two different ways. `ReachabilityTests` refused
/// the public spelling: no other module names it.
enum Cavities {
    struct Cavity: Sendable, Equatable {
        /// Å³ a probe sweeps inside it.
        let volume: Double
        /// The middle of where the probe's centre can be.
        let centre: SIMD3<Float>
        /// The atoms a probe in it can touch, as indices into the
        /// positions given, ascending.
        let lining: [Int]
    }

    struct Result: Sendable, Equatable {
        /// Largest first.
        let cavities: [Cavity]
        let spacing: Float
        let probe: Float
    }

    /// How much smaller than the probe a thing must be before its
    /// getting out counts as the cavity being open. See `find`.
    static let escapeSlack: Float = 0.3

    static func find(positions: [SIMD3<Float>], radii: [Float],
                            probe: Float = 1.4, spacing: Float = 0.25,
                            escape slack: Float = escapeSlack,
                            budget: Int = MolecularVolume.cellBudget)
        -> Result? {
        guard probe > 0, slack >= 0, slack < probe,
              let f = MolecularVolume.field(
                  positions: positions, radii: radii, probe: probe,
                  spacing: spacing, budget: budget) else { return nil }
        let (nx, ny, nz, h) = (f.nx, f.ny, f.nz, f.h)
        let count = nx * ny * nz
        guard count < Int(Int32.max) else { return nil }
        // **CLOSED TO A SMALLER PROBE, NOT ONLY TO THIS ONE.** The first
        // version flooded the places a 1.4 Å probe can be, through cell
        // faces, and called what the flood missed a cavity. Ubiquitin
        // came back with 26 and crambin with 5, most of them one cell, a
        // few lined by two atoms — and a different set at 0.5 Å spacing
        // than at 0.25. They were necks in the surface narrower than a
        // cell: open, and read as shut by the grid. A hollow is counted
        // only if something `slack` smaller than the probe cannot get
        // out of it either, through faces, edges or corners, which a
        // neck thinner than a cell does not survive and a real wall does.
        //
        // 0 neither · 1 the smaller probe fits, not yet reached
        // · 2 outside · then, of the cells the probe itself fits in:
        // 3 in a cavity, not yet gathered · 4 gathered
        let loose = probe - slack
        var state = [UInt8](repeating: 0, count: count)
        for i in 0..<count where f.g[i] > loose { state[i] = 1 }

        let plane = nx * ny
        func neighbours(_ i: Int, _ body: (Int) -> Void) {
            let x = i % nx, y = (i / nx) % ny, z = i / plane
            for dz in -1...1 where z + dz >= 0 && z + dz < nz {
                for dy in -1...1 where y + dy >= 0 && y + dy < ny {
                    for dx in -1...1 where x + dx >= 0 && x + dx < nx
                        && (dx != 0 || dy != 0 || dz != 0) {
                        body(i + dx + dy * nx + dz * plane)
                    }
                }
            }
        }
        func flood(from seeds: [Int32], taking from: UInt8,
                   as mark: UInt8) -> [Int32] {
            var all = seeds
            var head = 0
            while head < all.count {
                let i = Int(all[head])
                head += 1
                neighbours(i) { j in
                    if state[j] == from {
                        state[j] = mark
                        all.append(Int32(j))
                    }
                }
            }
            return all
        }

        // The outside: every place on the border, and all it leads to.
        var border: [Int32] = []
        for z in 0..<nz { for y in 0..<ny { for x in 0..<nx
        where x == 0 || y == 0 || z == 0
            || x == nx - 1 || y == ny - 1 || z == nz - 1 {
            let i = f.index(x, y, z)
            if state[i] == 1 {
                state[i] = 2
                border.append(Int32(i))
            }
        } } }
        _ = flood(from: border, taking: 1, as: 2)
        // What is left at 1 is shut in. The cavity is the part of it the
        // probe itself fits in.
        for i in 0..<count where state[i] == 1 {
            state[i] = f.g[i] > probe ? 3 : 0
        }

        let k = Int((probe / h).rounded(.up)) + 1
        let p2 = probe * probe
        let maxRadius = radii.max() ?? 0
        var swept = [Bool](repeating: false, count: count)
        var found: [Cavity] = []
        for start in 0..<count where state[start] == 3 {
            state[start] = 4
            let cells = flood(from: [Int32(start)], taking: 3, as: 4)
                .map(Int.init)
            var marked: [Int] = []
            var sum = SIMD3<Double>(repeating: 0)
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            var centres: [SIMD3<Float>] = []
            centres.reserveCapacity(cells.count)
            for i in cells {
                let cx = i % nx, cy = (i / nx) % ny, cz = i / (nx * ny)
                let c = f.centre(cx, cy, cz)
                centres.append(c)
                sum += SIMD3<Double>(c)
                lo = simd_min(lo, c)
                hi = simd_max(hi, c)
                for z in max(0, cz - k)...min(nz - 1, cz + k) {
                    for y in max(0, cy - k)...min(ny - 1, cy + k) {
                        let row = (z * ny + y) * nx
                        for x in max(0, cx - k)...min(nx - 1, cx + k)
                        where !swept[row + x]
                            && simd_distance_squared(f.centre(x, y, z), c) < p2 {
                            swept[row + x] = true
                            marked.append(row + x)
                        }
                    }
                }
            }
            for i in marked { swept[i] = false }

            // An atom lines it if a probe somewhere in it is within a
            // cell of touching.
            let pad = SIMD3<Float>(repeating: maxRadius + probe + h)
            var lining: [Int] = []
            for (a, p) in positions.enumerated()
            where all(p .>= lo - pad) && all(p .<= hi + pad) {
                let touch = radii[a] + probe + h
                let t2 = touch * touch
                if centres.contains(where: {
                    simd_distance_squared($0, p) <= t2
                }) {
                    lining.append(a)
                }
            }
            let each = Double(h) * Double(h) * Double(h)
            found.append(Cavity(
                volume: Double(marked.count) * each,
                centre: SIMD3<Float>(sum / Double(cells.count)),
                lining: lining))
        }
        found.sort {
            $0.volume != $1.volume ? $0.volume > $1.volume
                : ($0.lining.first ?? 0) < ($1.lining.first ?? 0)
        }
        return Result(cavities: found, spacing: h, probe: probe)
    }

    /// Over atoms of a structure, with the radii its surface is drawn
    /// with. `lining` comes back as the structure's own atom indices.
    static func find(_ s: Structure, atoms: [Int],
                            probe: Float = 1.4, spacing: Float = 0.25)
        -> Result? {
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        var index: [Int] = []
        let t = s.atoms
        for i in atoms where i >= 0 && i < s.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            radii.append(Element.radius(z: t.elementZ[i]))
            index.append(i)
        }
        guard let r = find(positions: positions, radii: radii, probe: probe,
                           spacing: spacing) else { return nil }
        return Result(
            cavities: r.cavities.map {
                Cavity(volume: $0.volume, centre: $0.centre,
                       lining: $0.lining.map { index[$0] })
            },
            spacing: r.spacing, probe: r.probe)
    }
}
