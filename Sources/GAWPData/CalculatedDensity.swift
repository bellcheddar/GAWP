// The density the MODEL would produce, for correlating an observed map
// against it.
//
// `DensitySupport.perResidue` takes `calculated` as a parameter and says why:
// "generating it needs scattering factors and an FFT, which belong with the
// MTZ path, and taking it as a parameter keeps this function testable with
// fields whose correlation is known by construction." That was right, and it
// left the selection `residues not well supported by density` and the
// colouring `colour the protein by RSCC` with no production source for the
// other half — the flag has been built and unwired since task 4.6, with
// `densitySupport` assigned in a test and nowhere else.
//
// **THIS IS A REAL-SPACE SUM OF GAUSSIANS, NOT AN FFT**, and the difference
// is stated here rather than discovered by a reader of a figure. A structure
// factor calculation would apply element scattering factors through
// reciprocal space at the map's own resolution; this places one Gaussian per
// atom, weighted by the atom's electron count and widened by its B-factor.
//
// **WHY THAT IS ENOUGH FOR THIS PURPOSE, and only this one.** RSCC is a
// PEARSON CORRELATION, so it is invariant to scale and offset: what it needs
// from a calculated map is the right SHAPE over a residue's envelope, not the
// right absolute electron density. The approximation is the standard one for
// real-space validation; it is not a map anybody should contour, and nothing
// here produces one for display.

import Foundation
import simd

// **INTERNAL, not public — `ReachabilityTests` was right.** It reported both
// this and `AlignmentDeviation` as "public types no other module mentions",
// and the first reading was that it had found a false positive: the feature
// IS wired, from the app and from the CLI. What it had actually found is
// that the entry points are `Structure.annotateRSCC` and
// `StructureSet.annotateRSCC`, which is deliberate — the two front ends must
// not be able to compute RSCC two different ways — and that publishing the
// calculator alongside them offers a second door to the same room. Nothing
// outside this module names either type, so neither needs to be public.
struct CalculatedDensity: Sendable {

    /// **THE BLUR THE MAP ITSELF HAS.** σ² in Å². A deposited 2mFo-DFc map
    /// at 2 Å does not show an atom as a point: the Fourier series is
    /// truncated at the resolution limit, so every atom arrives already
    /// smeared. 1.21 Å² is the width the committed 1CRN control map was
    /// generated at, which makes that fixture the positive control for this
    /// whole file rather than a decoration.
    static let baseVariance: Float = 1.21

    /// Past this, a Gaussian at these widths contributes about 0.6% of its
    /// peak — `exp(-3.5²/(2·1.21))` — and the cost of carrying it is the
    /// whole cost of the calculation. 3.5 Å is also the `NeighbourGrid`
    /// cell size, which the grid asserts a query may not exceed.
    ///
    /// The figure is stated rather than rounded to "negligible" because it
    /// is NOT nothing: a correlation is scale-invariant, so a uniform 0.6%
    /// shoulder dropped from every atom shifts no residue's RSCC, and that
    /// is the reason this truncation is safe here and would not be in a
    /// map meant for display.
    static let cutoff: Float = 3.5

    private let grid: NeighbourGrid
    /// σ² per atom: the map's own blur plus the atom's thermal motion.
    private let variance: [Float]
    /// Electrons per atom, which is what makes a sulphur a peak and a
    /// hydrogen nearly nothing.
    private let weight: [Float]

    init(_ s: Structure) {
        grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                             atoms: Array(0..<s.atomCount),
                             cellSize: Self.cutoff)
        var v = [Float](repeating: Self.baseVariance, count: s.atomCount)
        var w = [Float](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            // B = 8π²⟨u²⟩, so a B-factor is a variance in disguise. A file
            // with no B-factor column reads zero, which adds nothing — the
            // honest answer, since an unknown displacement is not a large
            // one.
            let b = max(0, s.atoms.bFactor[i])
            v[i] = Self.baseVariance + b / (8 * Float.pi * Float.pi)
            // **OCCUPANCY SCALES THE PEAK**, because a half-occupied
            // alternate conformation really does show half the density, and
            // a calculated map that drew it at full height would score the
            // model as disagreeing with a map that agrees with it.
            //
            // **ZERO IS A REAL OCCUPANCY AND IS LEFT AT ZERO.** I wrote a
            // guard here that read a zero as "the column was missing" and
            // substituted 1, which would have been right for a file with no
            // occupancy column and is wrong for every file: both readers
            // already default an absent column to 1 (`MMCIFReader` with
            // `?? 1`, `PDBReader` with `?? 1`), so a zero that reaches here
            // was DEPOSITED — an atom the crystallographer placed and did
            // not model. Giving it full density is the opposite of what the
            // file says, on exactly the atoms a validation figure is about.
            w[i] = Float(s.atoms.elementZ[i]) * max(0, s.atoms.occupancy[i])
        }
        variance = v
        weight = w
    }

    /// The calculated density at a point, or nil when no atom is near enough
    /// to contribute.
    ///
    /// **nil RATHER THAN ZERO, and the distinction is the one
    /// `DensitySupport` already draws elsewhere:** a point with no atom near
    /// it is a point this map says nothing about, and feeding zeroes into a
    /// correlation would score the solvent region as agreement. `perResidue`
    /// drops a sample when either map returns nil.
    func value(at p: SIMD3<Float>) -> Float? {
        // **NO ALLOCATION PER POINT.** This read
        // `grid.neighbours(ofX:…)`, which returns a fresh array — invisible
        // at a few thousand queries and the whole cost at the two million
        // a 3,000-atom entry needs. `forEachNeighbour` is the same walk
        // with the array left out, and it hands back the squared distance
        // the walk already computed rather than making this recompute it.
        var sum: Float = 0
        var n = 0
        grid.forEachNeighbour(ofX: p.x, p.y, p.z, radius: Self.cutoff) { i, d2 in
            sum += weight[i] * exp(-d2 / (2 * variance[i]))
            n += 1
        }
        return n > 0 ? sum : nil
    }

    /// **RSCC PER RESIDUE, AS ONE CALL**, so the two front ends cannot
    /// compute it differently.
    ///
    /// The app and the CLI both load maps, and the project's commonest
    /// defect is code reachable from one of two paths that produce the same
    /// picture. One entry point, taken by both.
    ///
    /// Residues the sampling could not judge are LEFT OUT of the dictionary
    /// rather than entered as zero: "too few points to say" is a third
    /// state, and folding it into "badly supported" would be a claim about
    /// evidence nobody examined.
    static func rsccByResidue(
        structure: Structure,
        observed: VolumeMap,
        criteria: DensitySupportCriteria = DensitySupportCriteria()
    ) -> [Int: Float] {
        let calc = CalculatedDensity(structure)
        let support = DensitySupport.perResidue(
            structure: structure,
            observed: { observed.value(at: $0) },
            calculated: { calc.value(at: $0) },
            criteria: criteria)
        var out: [Int: Float] = [:]
        for r in support where r.isReliable {
            out[r.residueIndex] = r.rscc
        }
        return out
    }
}
