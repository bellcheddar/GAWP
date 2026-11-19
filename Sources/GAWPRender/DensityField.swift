// Task 4.3 — a density volume the raymarcher can draw.
//
// §2 asks for "MRC/CCP4 3D textures, raymarched isosurface, contour as a
// uniform", accepted on "slider drag with no lag". `MapReader` parses the
// files and `VolumeTexture` holds the samples, and nothing ever drew one.
//
// `fixtures/maps/` is empty and R7 forbids fetching one in a test, so this
// also computes a density from a structure — which is not a stand-in but the
// thing itself: a low-resolution map IS the atoms convolved with a Gaussian,
// and computing one is how every `Fc` map is made. It gives the renderer a
// real volume to march and the tests a deterministic one.

import Foundation
import GAWPData
import Metal
import simd

public enum DensityField {

    /// Samples per Ångström. 1/0.6 Å matches the grid spacing a 2 Å map is
    /// usually sampled on — fine enough that the isosurface is smooth, coarse
    /// enough that a protein fits in a texture.
    public static let defaultSpacing: Float = 0.6

    /// A Gaussian density over the given atoms.
    ///
    /// `resolution` is the nominal map resolution in Ångström; the Gaussian
    /// width follows from it the way it does in a real map, so a 1.5 Å
    /// calculation shows side chains and a 6 Å one shows a tube.
    public static func compute(for structure: Structure, atoms: [Int],
                               resolution: Float = 2.0,
                               spacing: Float = defaultSpacing)
        -> (samples: [Float], dimensions: SIMD3<Int>,
            origin: SIMD3<Float>, spacing: Float)? {
        guard !atoms.isEmpty else { return nil }
        let t = structure.atoms
        var positions: [SIMD3<Float>] = []
        var weights: [Float] = []
        for i in atoms where i >= 0 && i < structure.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            // Scattering goes as atomic number, which is why a map shows
            // sulfur as a lump and hydrogen not at all.
            weights.append(Float(max(t.elementZ[i], 1)))
        }
        guard !positions.isEmpty else { return nil }

        // B = 8π²⟨u²⟩; for a nominal resolution d the usual blur is about
        // d/2.5 as a Gaussian sigma. Padding is 3σ, past which the Gaussian
        // contributes less than the noise in any real map.
        let sigma = max(resolution / 2.5, 0.4)
        let reach = sigma * 3
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let origin = lo - SIMD3(repeating: reach)
        let extent = (hi + SIMD3(repeating: reach)) - origin
        let dim = SIMD3<Int>(
            max(Int((extent.x / spacing).rounded(.up)), 1),
            max(Int((extent.y / spacing).rounded(.up)), 1),
            max(Int((extent.z / spacing).rounded(.up)), 1))
        let total = dim.x * dim.y * dim.z
        guard total > 0, total < 64_000_000 else { return nil }

        var samples = [Float](repeating: 0, count: total)
        let twoSigmaSq = 2 * sigma * sigma
        // NORMALISED, so blurring conserves scattering rather than creating
        // it. The first version used `w * exp(-d²/2σ²)`, whose peak is `w`
        // whatever σ is — so a 4 Å map had MORE total density than a 1.2 Å
        // one and peaked just as high, which is backwards: a map at lower
        // resolution spreads the same electrons over more volume. Caught by a
        // test asserting that a sharper calculation peaks higher.
        let norm = 1 / pow(sigma * (2 * Float.pi).squareRoot(), 3)
        let cellsOut = Int((reach / spacing).rounded(.up))

        // Scattered rather than gathered: each atom touches only the voxels
        // within 3σ of it, so the cost is atoms × a small box rather than
        // voxels × atoms. The same correction the SDF needed, for the same
        // reason — the brute-force form is O(n·m) over two unrelated sizes.
        for (k, p) in positions.enumerated() {
            let g = (p - origin) / spacing
            let gi = SIMD3<Int>(Int(g.x), Int(g.y), Int(g.z))
            let w = weights[k]
            for dz in -cellsOut...cellsOut {
                let z = gi.z + dz
                guard z >= 0, z < dim.z else { continue }
                for dy in -cellsOut...cellsOut {
                    let y = gi.y + dy
                    guard y >= 0, y < dim.y else { continue }
                    for dx in -cellsOut...cellsOut {
                        let x = gi.x + dx
                        guard x >= 0, x < dim.x else { continue }
                        let centre = origin
                            + SIMD3<Float>(Float(x), Float(y), Float(z))
                            * spacing
                        let d2 = simd_length_squared(centre - p)
                        guard d2 < reach * reach else { continue }
                        samples[(z * dim.y + y) * dim.x + x]
                            += w * norm * exp(-d2 / twoSigmaSq)
                    }
                }
            }
        }
        return (samples, dim, origin, spacing)
    }

    /// An OMIT MAP: density from the whole structure, minus density from the
    /// same structure with a selection left out.
    ///
    /// This is the canonical difference map and the canonical reason to look
    /// at one. Leave the ligand out of the calculation, and positive density
    /// appears exactly where it sits — *"unmodelled density: something is
    /// there"*, which is `DifferenceContours`' own wording for the green
    /// lobe.
    ///
    /// Both halves are computed on ONE grid, because a difference between two
    /// maps on different grids is not a difference, it is an interpolation
    /// artefact wearing one's clothes.
    public static func omit(for structure: Structure,
                            all: [Int], omitted: Set<Int>,
                            resolution: Float = 2.0,
                            spacing: Float = defaultSpacing)
        -> (samples: [Float], dimensions: SIMD3<Int>,
            origin: SIMD3<Float>, spacing: Float)? {
        guard let full = compute(for: structure, atoms: all,
                                 resolution: resolution, spacing: spacing)
        else { return nil }
        let kept = all.filter { !omitted.contains($0) }
        guard kept.count < all.count else { return nil }

        // The partial map is computed over the SAME extent, by passing the
        // full atom list's grid: `compute` sizes its grid from the atoms it
        // is given, so a smaller selection would produce a smaller box.
        guard let partial = computeOnGrid(structure: structure, atoms: kept,
                                          resolution: resolution,
                                          dimensions: full.dimensions,
                                          origin: full.origin,
                                          spacing: full.spacing)
        else { return nil }

        var difference = full.samples
        for i in 0..<difference.count { difference[i] -= partial[i] }
        return (difference, full.dimensions, full.origin, full.spacing)
    }

    /// Density on a GIVEN grid, rather than one sized from the atoms.
    static func computeOnGrid(structure: Structure, atoms: [Int],
                              resolution: Float,
                              dimensions dim: SIMD3<Int>,
                              origin: SIMD3<Float>,
                              spacing: Float) -> [Float]? {
        let t = structure.atoms
        var positions: [SIMD3<Float>] = []
        var weights: [Float] = []
        for i in atoms where i >= 0 && i < structure.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            weights.append(Float(max(t.elementZ[i], 1)))
        }
        let total = dim.x * dim.y * dim.z
        guard total > 0 else { return nil }
        var samples = [Float](repeating: 0, count: total)
        guard !positions.isEmpty else { return samples }

        let sigma = max(resolution / 2.5, 0.4)
        let reach = sigma * 3
        let twoSigmaSq = 2 * sigma * sigma
        let norm = 1 / pow(sigma * (2 * Float.pi).squareRoot(), 3)
        let cellsOut = Int((reach / spacing).rounded(.up))

        for (k, p) in positions.enumerated() {
            let g = (p - origin) / spacing
            let gi = SIMD3<Int>(Int(g.x), Int(g.y), Int(g.z))
            let w = weights[k]
            for dz in -cellsOut...cellsOut {
                let z = gi.z + dz
                guard z >= 0, z < dim.z else { continue }
                for dy in -cellsOut...cellsOut {
                    let y = gi.y + dy
                    guard y >= 0, y < dim.y else { continue }
                    for dx in -cellsOut...cellsOut {
                        let x = gi.x + dx
                        guard x >= 0, x < dim.x else { continue }
                        let centre = origin
                            + SIMD3<Float>(Float(x), Float(y), Float(z))
                            * spacing
                        let d2 = simd_length_squared(centre - p)
                        guard d2 < reach * reach else { continue }
                        samples[(z * dim.y + y) * dim.x + x]
                            += w * norm * exp(-d2 / twoSigmaSq)
                    }
                }
            }
        }
        return samples
    }

    /// Mean and standard deviation, so a contour can be given in SIGMA.
    ///
    /// Crystallographers read maps in sigma, never in absolute units: "the
    /// density at 1σ" means something across maps and "the density at 0.37"
    /// does not. `VolumeUniforms.sigmaLevel` already assumes this; nothing
    /// computed the statistics it needs.
    public static func statistics(_ samples: [Float]) -> (mean: Float,
                                                          sigma: Float) {
        guard !samples.isEmpty else { return (0, 1) }
        var sum: Double = 0
        for v in samples { sum += Double(v) }
        let mean = sum / Double(samples.count)
        var variance: Double = 0
        for v in samples {
            let d = Double(v) - mean
            variance += d * d
        }
        variance /= Double(samples.count)
        return (Float(mean), Float(max(variance.squareRoot(), 1e-6)))
    }
}
