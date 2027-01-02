import Foundation
import simd

/// The volume a set of atoms encloses: what is inside its molecular
/// surface, and what is inside its van der Waals spheres.
///
/// **THE MOLECULAR SURFACE IS THE SOLVENT-EXCLUDED ONE** — the surface a
/// 1.4 Å probe cannot get inside, which is the surface GAWP draws and the
/// one ChimeraX's `measure volume` and a crystallographer's "volume of
/// the protein" mean. It is larger than the van der Waals volume by the
/// crevices between atoms that water does not fit in.
///
/// **COUNTED ON A GRID, NOT INTEGRATED OVER THE MESH.** The mesh lives in
/// GAWPRender, which the `compute` dispatcher cannot see, and a number
/// that depends on how a surface was triangulated for drawing is the
/// wrong dependency for a measurement. The two are compared in
/// `SurfaceVolumeAgreesWithMeshTests`: three ways to the same number
/// (this count, the mesh's enclosed volume, a sphere's formula), so one
/// restated rule cannot carry its own error into its test.
///
/// The method, on cells of side `spacing`. Each cell holds `g`, the
/// least of (distance to an atom − that atom's radius) at its centre:
///
/// 1. `g ≤ 0` is inside a van der Waals sphere;
/// 2. `g ≤ probe` is inside the ACCESSIBLE surface — where a probe's
///    centre cannot be;
/// 3. a probe centre is put wherever that surface crosses the line
///    between two neighbouring cells, at the point along it where `g`
///    equals `probe`, and every cell nearer than `probe` to one of those
///    centres is one the probe reaches;
/// 4. a cell is EXCLUDED if it is inside a sphere, or inside the
///    accessible surface and not reached.
///
/// **STEP 3 WAS FIRST DONE FROM CELL CENTRES** — erode from the outside
/// cells that border the surface — and the first test written, a lone
/// carbon against 4/3·π·r³, failed it: a cell centre just outside the
/// surface is up to a cell further out than the surface is, so every
/// probe sat too far away and the excluded volume of one atom came out
/// a fifth too large. Interpolating the crossing puts the probe on the
/// surface itself.
public enum MolecularVolume {
    public struct Result: Sendable, Equatable {
        /// Å³ inside the solvent-excluded surface.
        public let excluded: Double
        /// Å³ inside the union of the van der Waals spheres.
        public let vanDerWaals: Double
        /// The cell side used, in Å.
        public let spacing: Float
        public let probe: Float
    }

    /// The most cells a grid may have: four bytes each for `g`. A 0.25 Å
    /// grid over 1ATP is some twenty million. Past this the spacing is
    /// doubled until it fits, and the result says which spacing it used.
    public static let cellBudget = 32_000_000

    /// `g` on a grid: at each cell centre, the least of (distance to an
    /// atom − that atom's radius). `far` where no atom is within its
    /// radius, the probe and two cells — which is outside everything, or
    /// deep inside a hollow. Shared with `Cavities`, so the two cannot
    /// disagree about where the accessible surface is.
    struct Field {
        let nx: Int, ny: Int, nz: Int
        let h: Float
        let origin: SIMD3<Float>
        var g: [Float]
        static let far = Float.greatestFiniteMagnitude

        func centre(_ x: Int, _ y: Int, _ z: Int) -> SIMD3<Float> {
            origin + (SIMD3(Float(x), Float(y), Float(z))
                      + SIMD3(repeating: 0.5)) * h
        }
        func index(_ x: Int, _ y: Int, _ z: Int) -> Int {
            (z * ny + y) * nx + x
        }
    }

    static func field(positions: [SIMD3<Float>], radii: [Float],
                      probe: Float, spacing wanted: Float,
                      budget: Int) -> Field? {
        guard !positions.isEmpty, positions.count == radii.count,
              probe >= 0, wanted > 0, budget > 0 else { return nil }
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for (p, r) in zip(positions, radii) {
            lo = simd_min(lo, p - SIMD3(repeating: r + probe))
            hi = simd_max(hi, p + SIMD3(repeating: r + probe))
        }
        var h = wanted
        func dims(_ h: Float) -> (Int, Int, Int)? {
            // Two cells of margin, so the border of the grid is outside
            // the accessible surface on every side.
            let n = (hi - lo) / h
            guard n.x < 1e7, n.y < 1e7, n.z < 1e7 else { return nil }
            return (Int(n.x.rounded(.up)) + 4, Int(n.y.rounded(.up)) + 4,
                    Int(n.z.rounded(.up)) + 4)
        }
        while true {
            if let (a, b, c) = dims(h),
               !a.multipliedReportingOverflow(by: b).overflow,
               !(a * b).multipliedReportingOverflow(by: c).overflow,
               a * b * c <= budget { break }
            h *= 2
        }
        guard let (nx, ny, nz) = dims(h) else { return nil }
        var f = Field(nx: nx, ny: ny, nz: nz, h: h,
                      origin: lo - SIMD3(repeating: 2 * h),
                      g: [Float](repeating: Field.far, count: nx * ny * nz))

        // `g`, only as far out as it is needed: one cell past the
        // accessible surface, so a crossing has a value on both sides.
        for (p, r) in zip(positions, radii) {
            let reach = r + probe + 2 * h
            func span(_ c: Float, _ o: Float, _ n: Int) -> ClosedRange<Int>? {
                let a = max(0, Int(((c - reach - o) / h).rounded(.down)))
                let b = min(n - 1, Int(((c + reach - o) / h).rounded(.up)))
                return a <= b ? a...b : nil
            }
            guard let xs = span(p.x, f.origin.x, nx),
                  let ys = span(p.y, f.origin.y, ny),
                  let zs = span(p.z, f.origin.z, nz) else { continue }
            for z in zs {
                for y in ys {
                    let row = (z * ny + y) * nx
                    for x in xs {
                        let d = simd_distance(f.centre(x, y, z), p) - r
                        if d < f.g[row + x] { f.g[row + x] = d }
                    }
                }
            }
        }
        return f
    }

    public static func compute(positions: [SIMD3<Float>], radii: [Float],
                               probe: Float = 1.4,
                               spacing wanted: Float = 0.25,
                               budget: Int = cellBudget) -> Result? {
        guard let f = field(positions: positions, radii: radii, probe: probe,
                            spacing: wanted, budget: budget) else { return nil }
        let (nx, ny, nz, h, origin) = (f.nx, f.ny, f.nz, f.h, f.origin)
        let g = f.g
        let far = Field.far
        func centre(_ x: Int, _ y: Int, _ z: Int) -> SIMD3<Float> {
            f.centre(x, y, z)
        }

        // The cells a probe on the accessible surface reaches.
        let k = Int((probe / h).rounded(.up)) + 1
        var reached = [Bool](repeating: false, count: g.count)
        func reach(from c: SIMD3<Float>) {
            let at = (c - origin) / h - SIMD3(repeating: 0.5)
            let (cx, cy, cz) = (Int(at.x.rounded()), Int(at.y.rounded()),
                                Int(at.z.rounded()))
            let p2 = probe * probe
            for z in max(0, cz - k)...min(nz - 1, cz + k) {
                for y in max(0, cy - k)...min(ny - 1, cy + k) {
                    let row = (z * ny + y) * nx
                    for x in max(0, cx - k)...min(nx - 1, cx + k)
                    where simd_distance_squared(centre(x, y, z), c) < p2 {
                        reached[row + x] = true
                    }
                }
            }
        }
        if probe > 0 {
            let steps = [(1, 0, 0), (0, 1, 0), (0, 0, 1)]
            for z in 0..<nz { for y in 0..<ny { for x in 0..<nx {
                let a = g[(z * ny + y) * nx + x]
                guard a != far else { continue }
                for (dx, dy, dz) in steps {
                    let (X, Y, Z) = (x + dx, y + dy, z + dz)
                    guard X < nx, Y < ny, Z < nz else { continue }
                    let b = g[(Z * ny + Y) * nx + X]
                    guard b != far, (a <= probe) != (b <= probe)
                    else { continue }
                    // Where along the edge `g` is `probe`.
                    let t = (probe - a) / (b - a)
                    reach(from: simd_mix(centre(x, y, z), centre(X, Y, Z),
                                         SIMD3(repeating: t)))
                }
            } } }
        }

        var excluded = 0, vdw = 0
        for i in g.indices where g[i] <= probe {
            if g[i] <= 0 {
                vdw += 1
                excluded += 1
            } else if !reached[i] {
                excluded += 1
            }
        }
        let each = Double(h) * Double(h) * Double(h)
        return Result(excluded: Double(excluded) * each,
                      vanDerWaals: Double(vdw) * each,
                      spacing: h, probe: probe)
    }

    /// Over atoms of a structure, with the radii its surface is drawn with.
    public static func compute(_ s: Structure, atoms: [Int],
                               probe: Float = 1.4,
                               spacing: Float = 0.25) -> Result? {
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        let t = s.atoms
        for i in atoms where i >= 0 && i < s.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            radii.append(Element.radius(z: t.elementZ[i]))
        }
        return compute(positions: positions, radii: radii, probe: probe,
                       spacing: spacing)
    }
}
