// StructureFactors.swift — reflections to a map.
//
// Task 4.4 is "MTZ → FFT". This is the second half: the first found the
// columns, and finding the right columns is worthless if nothing transforms
// them.
//
// A DIRECT SUMMATION, NOT A FAST ONE, and the difference is stated rather
// than buried. For each grid point this sums over every reflection:
//
//     ρ(x) = (2/V) · Σ |F| · cos(2π(hx + ky + lz) − φ)
//
// which is O(reflections × voxels) where an FFT is O(n log n). At 1,286
// reflections on a 40³ grid that is 82M terms and takes under a second; at
// 200,000 reflections on a 200³ grid — an ordinary 1.5 Å dataset — it would
// be 1.6 × 10¹² and take hours.
//
// So this is correct and usable for small maps and must not be pointed at a
// real dataset without an FFT behind it. `transform` REFUSES past a stated
// size rather than appearing to hang, because a function that silently takes
// four hours is worse than one that says it cannot.
//
// THE FACTOR OF TWO is Friedel's law: an MTZ holds one of each ±(h,k,l) pair
// and the other is its complex conjugate, so each listed reflection
// contributes twice. Omitting it halves every density and leaves a map that
// still looks like a map.
import Foundation

public enum StructureFactors {

    public enum Failure: Error, CustomStringConvertible {
        case tooLarge(terms: Int, limit: Int)
        case noReflections

        public var description: String {
            switch self {
            case .noReflections:
                "no reflections to transform"
            case .tooLarge(let terms, let limit):
                "this is a DIRECT summation, not an FFT: \(terms) terms "
                + "exceeds the \(limit) limit and would take hours. A real "
                + "dataset needs an FFT; this path is for small maps and "
                + "tests."
            }
        }
    }

    /// The largest number of (reflection × voxel) terms this will attempt.
    ///
    /// 200M is about two seconds on one core here. Past it the honest answer
    /// is a refusal naming the reason, not a progress bar.
    public static let termLimit = 200_000_000

    /// Transforms amplitude/phase reflections into a real-space map.
    ///
    /// `reflections` are (h, k, l, |F|, φ°) — the phase in DEGREES, as an MTZ
    /// stores it. Taking them as radians gives a map that is wrong everywhere
    /// and looks like noise, which is at least obvious; taking degrees as
    /// radians where the phases happen to be small would look like density.
    public static func transform(
        reflections: [(h: Int, k: Int, l: Int, amplitude: Float, phase: Float)],
        cell: (a: Float, b: Float, c: Float),
        sampling: (x: Int, y: Int, z: Int),
        spaceGroup: Int = 1,
        /// B-FACTOR SHARPENING, in Å².
        ///
        /// `sharpen the map by −50 Å²` is SYMMETRY_MAPS.md §2.3's own
        /// example and it did nothing — the verb parsed and the statement
        /// was discarded. Each amplitude is scaled by exp(−B·s²/4), where
        /// s = 1/d, so a NEGATIVE B up-weights the high-resolution terms
        /// and sharpens. That is the sign convention every crystallographer
        /// uses and the one the spec's own example assumes.
        ///
        /// Zero leaves the amplitudes exactly as they are, so the
        /// unsharpened path is unchanged rather than multiplied by one.
        sharpenB: Float = 0
    ) throws -> VolumeMap {
        guard !reflections.isEmpty else { throw Failure.noReflections }
        let voxels = sampling.x * sampling.y * sampling.z
        let terms = voxels * reflections.count
        guard terms <= termLimit else {
            throw Failure.tooLarge(terms: terms, limit: termLimit)
        }

        let volume = cell.a * cell.b * cell.c
        var samples = [Float](repeating: 0, count: voxels)
        let twoPi = 2 * Float.pi
        let toRadians = Float.pi / 180

        // Precomputed so the inner loop is arithmetic rather than conversion.
        let prepared = reflections.map { r -> (h: Float, k: Float,
                                               l: Float, f: Float, p: Float) in
            var f = r.amplitude
            if sharpenB != 0 {
                // s² = 1/d² for an orthogonal cell. The reader refuses a
                // triclinic one rather than deorthogonalising wrongly, so
                // this is the same restriction `VolumeMap.value(at:)` states.
                let sx = Float(r.h) / cell.a
                let sy = Float(r.k) / cell.b
                let sz = Float(r.l) / cell.c
                let s2 = sx * sx + sy * sy + sz * sz
                f *= exp(-sharpenB * s2 / 4)
            }
            return (h: Float(r.h), k: Float(r.k), l: Float(r.l),
                    f: f, p: r.phase * toRadians)
        }

        for kz in 0..<sampling.z {
            let z = Float(kz) / Float(sampling.z)
            for jy in 0..<sampling.y {
                let y = Float(jy) / Float(sampling.y)
                let rowBase = (kz * sampling.y + jy) * sampling.x
                for ix in 0..<sampling.x {
                    let x = Float(ix) / Float(sampling.x)
                    var sum: Float = 0
                    for r in prepared {
                        let angle = twoPi * (r.h * x + r.k * y + r.l * z) - r.p
                        sum += r.f * cos(angle)
                    }
                    // Friedel: each listed reflection stands for itself and
                    // its conjugate.
                    samples[rowBase + ix] = 2 * sum / volume
                }
            }
        }

        let mean = samples.reduce(0, +) / Float(samples.count)
        let variance = samples.reduce(Float(0)) {
            $0 + ($1 - mean) * ($1 - mean)
        } / Float(samples.count)

        return VolumeMap(
            samples: samples,
            columns: sampling.x, rows: sampling.y, sections: sampling.z,
            gridSampling: sampling,
            cellLengths: cell,
            cellAngles: (90, 90, 90),
            origin: (0, 0, 0),
            axisOrder: (1, 2, 3),
            minValue: samples.min() ?? 0,
            maxValue: samples.max() ?? 0,
            meanValue: mean,
            sigma: sqrt(variance),
            spaceGroup: spaceGroup)
    }

    /// Reads an MTZ's chosen columns into the tuple `transform` wants.
    ///
    /// The column INDICES come from the detector, so the wrong-column class
    /// of error cannot re-enter here by someone counting columns by hand.
    public static func reflections(
        from rows: [[Float]], columns: [MTZColumn],
        pairing: ColumnPairing
    ) -> [(h: Int, k: Int, l: Int, amplitude: Float, phase: Float)] {
        func index(_ label: String) -> Int? {
            columns.firstIndex { $0.label == label }
        }
        guard let hi = index("H"), let ki = index("K"), let li = index("L"),
              let fi = index(pairing.amplitude),
              let pi = index(pairing.phase) else { return [] }
        return rows.compactMap { row in
            guard row.count > max(max(hi, ki), max(li, max(fi, pi))),
                  row[fi].isFinite, row[pi].isFinite,
                  // A missing amplitude is not a zero one. MTZ writes absent
                  // values as NaN, and treating them as zero puts a hole in
                  // the map where there is simply no measurement.
                  row[fi] > 0 else { return nil }
            return (Int(row[hi]), Int(row[ki]), Int(row[li]),
                    row[fi], row[pi])
        }
    }
}
