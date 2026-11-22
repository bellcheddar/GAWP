// Task 4.3 — MRC/CCP4 volume reader. `SYMMETRY_MAPS.md` §2.1–2.2.
//
// §2.1: "`.map` / `.mrc` / CCP4 are straightforward." They are, with two
// exceptions that account for most of the wrong pictures people publish:
//
//   * AXIS ORDER. MAPC/MAPR/MAPS say which crystallographic axis each array
//     dimension corresponds to, and they are frequently NOT 1,2,3. A reader
//     that assumes XYZ produces a map that is transposed — recognisably
//     density, plausibly shaped, and wrong. There is no error message, which
//     is what makes it dangerous.
//   * BYTE ORDER. MACHST records it, and a big-endian map read as
//     little-endian gives values that are absurd rather than subtly wrong, so
//     this one at least announces itself.
//
// §2.2 decision 3 is the other thing this file owes the caller: "Sigma and
// absolute both, explicitly. **State what σ is computed over** (whole map, by
// convention) because it changes the number and nobody says which they used."
// So σ is computed here, over the whole map, and that choice is recorded in the
// returned value rather than left for a caller to assume.

import Foundation

public struct VolumeMap: Sendable {
    /// Samples in array order, x fastest.
    public let samples: [Float]
    /// Array dimensions, as stored.
    public let columns: Int
    public let rows: Int
    public let sections: Int
    /// Grid sampling along the unit cell axes.
    public let gridSampling: (x: Int, y: Int, z: Int)
    /// Unit cell lengths in Å.
    public let cellLengths: (a: Float, b: Float, c: Float)
    /// Unit cell angles in degrees.
    public let cellAngles: (alpha: Float, beta: Float, gamma: Float)
    /// Start indices of the stored region.
    public let origin: (col: Int, row: Int, sec: Int)
    /// MAPC/MAPR/MAPS as read: which cell axis each array axis follows.
    public let axisOrder: (col: Int, row: Int, sec: Int)
    public let minValue: Float
    public let maxValue: Float
    public let meanValue: Float
    /// Standard deviation over the WHOLE map, which is the convention §2.2
    /// decision 3 requires to be stated rather than assumed.
    public let sigma: Float
    /// What σ was computed over, carried so a figure can say so.
    public let sigmaBasis = "whole map"
    /// Space group number, 0 or 1 for EM maps.
    public let spaceGroup: Int

    public var sampleCount: Int { columns * rows * sections }

    /// A value in units of σ. Crystallographers think in σ; this is the
    /// conversion, and it is explicit so nobody has to guess the basis.
    /// The density at a Cartesian point, trilinearly interpolated.
    ///
    /// **THE MAP COULD BE READ AND NOT SAMPLED.** `DensitySupport.perResidue`
    /// takes `observed:` and `calculated:` as closures, and nothing could
    /// supply the observed one — so task 4.6's "select residues not well
    /// supported by density" had a correlation function, a criteria struct
    /// and a reader, with no way to connect them.
    ///
    /// Orthogonal cells only, which is stated rather than assumed: a
    /// triclinic cell needs the full deorthogonalisation matrix, and
    /// returning a plausible number for one would be worse than returning
    /// nil. `nil` outside the map, so a caller cannot mistake "no data" for
    /// "no density" — the difference between an unmodelled region and an
    /// empty one is the whole subject here.
    public func value(at p: SIMD3<Float>) -> Float? {
        guard abs(cellAngles.alpha - 90) < 0.5,
              abs(cellAngles.beta - 90) < 0.5,
              abs(cellAngles.gamma - 90) < 0.5 else { return nil }
        guard gridSampling.x > 0, gridSampling.y > 0, gridSampling.z > 0,
              cellLengths.a > 0, cellLengths.b > 0, cellLengths.c > 0
        else { return nil }

        // Cartesian → fractional → grid index, in the CELL's axis order.
        let fractional = SIMD3<Float>(p.x / cellLengths.a,
                                      p.y / cellLengths.b,
                                      p.z / cellLengths.c)
        let cell = SIMD3<Float>(fractional.x * Float(gridSampling.x),
                                fractional.y * Float(gridSampling.y),
                                fractional.z * Float(gridSampling.z))

        // Then into ARRAY order, which need not be x,y,z — a wrong-axis map
        // looks like density and is wrong, which is why the reader keeps
        // MAPC/MAPR/MAPS rather than assuming them.
        func cellAxis(_ which: Int) -> Float {
            switch which {
            case 1: cell.x
            case 2: cell.y
            default: cell.z
            }
        }
        let g = SIMD3<Float>(cellAxis(axisOrder.col) - Float(origin.col),
                             cellAxis(axisOrder.row) - Float(origin.row),
                             cellAxis(axisOrder.sec) - Float(origin.sec))

        let i0 = Int(floor(g.x)), j0 = Int(floor(g.y)), k0 = Int(floor(g.z))
        guard i0 >= 0, j0 >= 0, k0 >= 0,
              i0 + 1 < columns, j0 + 1 < rows, k0 + 1 < sections
        else { return nil }
        let fx = g.x - Float(i0), fy = g.y - Float(j0), fz = g.z - Float(k0)

        func at(_ i: Int, _ j: Int, _ k: Int) -> Float {
            samples[(k * rows + j) * columns + i]
        }
        let c00 = at(i0, j0, k0) * (1 - fx) + at(i0 + 1, j0, k0) * fx
        let c10 = at(i0, j0 + 1, k0) * (1 - fx) + at(i0 + 1, j0 + 1, k0) * fx
        let c01 = at(i0, j0, k0 + 1) * (1 - fx) + at(i0 + 1, j0, k0 + 1) * fx
        let c11 = at(i0, j0 + 1, k0 + 1) * (1 - fx)
                + at(i0 + 1, j0 + 1, k0 + 1) * fx
        let c0 = c00 * (1 - fy) + c10 * fy
        let c1 = c01 * (1 - fy) + c11 * fy
        return c0 * (1 - fz) + c1 * fz
    }

    public func absolute(fromSigma s: Float) -> Float { meanValue + s * sigma }
    public func sigmaValue(fromAbsolute v: Float) -> Float {
        sigma > 0 ? (v - meanValue) / sigma : 0
    }

    /// Whether this looks like a difference map, which §2.2 decision 2 needs in
    /// order to set paired ±σ contours unasked.
    ///
    /// The signature is a mean near zero with substantial density of both
    /// signs — an Fo−Fc map is a residual, so it straddles zero, while a
    /// 2mFo−DFc or an EM map is almost entirely positive.
    /// Public so a caller can build a volume without a file — the renderer's
    /// tests construct maps whose samples encode their own grid position,
    /// which is the only way to catch an axis-order transpose. A transposed
    /// map of real density still looks like density.
    public init(samples: [Float], columns: Int, rows: Int, sections: Int,
                gridSampling: (x: Int, y: Int, z: Int),
                cellLengths: (a: Float, b: Float, c: Float),
                cellAngles: (alpha: Float, beta: Float, gamma: Float),
                origin: (col: Int, row: Int, sec: Int),
                axisOrder: (col: Int, row: Int, sec: Int),
                minValue: Float, maxValue: Float, meanValue: Float,
                sigma: Float, spaceGroup: Int) {
        self.samples = samples
        self.columns = columns
        self.rows = rows
        self.sections = sections
        self.gridSampling = gridSampling
        self.cellLengths = cellLengths
        self.cellAngles = cellAngles
        self.origin = origin
        self.axisOrder = axisOrder
        self.minValue = minValue
        self.maxValue = maxValue
        self.meanValue = meanValue
        self.sigma = sigma
        self.spaceGroup = spaceGroup
    }

    public var looksLikeDifferenceMap: Bool {
        guard sigma > 0 else { return false }
        let meanNearZero = abs(meanValue) < 0.3 * sigma
        let bothSigns = minValue < -1.5 * sigma && maxValue > 1.5 * sigma
        return meanNearZero && bothSigns
    }
}

public enum MapReadError: Error, CustomStringConvertible {
    case tooShort(Int)
    case notAMap(String)
    case unsupportedMode(Int32)
    case truncated(expected: Int, got: Int)
    case badAxisOrder(col: Int, row: Int, sec: Int)

    public var description: String {
        switch self {
        case .tooShort(let n):
            return "File is \(n) bytes; an MRC header alone is 1024."
        case .notAMap(let stamp):
            return "No \"MAP \" stamp at word 53 (found \"\(stamp)\")."
        case .unsupportedMode(let m):
            return "MRC mode \(m) is not supported (0, 1, 2 and 6 are)."
        case .truncated(let e, let g):
            return "Header declares \(e) samples; file holds \(g)."
        case .badAxisOrder(let c, let r, let s):
            return "MAPC/MAPR/MAPS = \(c),\(r),\(s) is not a permutation of 1,2,3."
        }
    }
}

public struct MapReader {
    public init() {}

    public func read(contentsOf url: URL) throws -> VolumeMap {
        try read(Data(contentsOf: url))
    }

    public func read(_ data: Data) throws -> VolumeMap {
        guard data.count >= 1024 else { throw MapReadError.tooShort(data.count) }

        // The "MAP " stamp at word 53 (byte 208) also tells us the byte order:
        // if it reads correctly as little-endian we are done, and if the bytes
        // are reversed the file is big-endian.
        let stampBytes = [UInt8](data[208..<212])
        let stamp = String(decoding: stampBytes, as: UTF8.self)
        let bigEndian: Bool
        if stamp == "MAP " {
            bigEndian = false
        } else if String(decoding: stampBytes.reversed(), as: UTF8.self) == "MAP " {
            bigEndian = true
        } else {
            throw MapReadError.notAMap(stamp)
        }

        func i32(_ word: Int) -> Int32 {
            let o = word * 4
            let raw = data.subdata(in: o..<(o + 4))
            let v = raw.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            return Int32(bitPattern: bigEndian ? v.byteSwapped : v)
        }
        func f32(_ word: Int) -> Float {
            let o = word * 4
            let raw = data.subdata(in: o..<(o + 4))
            let v = raw.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            return Float(bitPattern: bigEndian ? v.byteSwapped : v)
        }

        let nc = Int(i32(0)), nr = Int(i32(1)), ns = Int(i32(2))
        let mode = i32(3)
        let ncStart = Int(i32(4)), nrStart = Int(i32(5)), nsStart = Int(i32(6))
        let nx = Int(i32(7)), ny = Int(i32(8)), nz = Int(i32(9))
        let xLen = f32(10), yLen = f32(11), zLen = f32(12)
        let alpha = f32(13), beta = f32(14), gamma = f32(15)
        var mapc = Int(i32(16)), mapr = Int(i32(17)), maps = Int(i32(18))
        let amin = f32(19), amax = f32(20), amean = f32(21)
        let ispg = Int(i32(22))
        let nsymbt = Int(i32(23))
        let headerRMS = f32(54)

        // AXIS ORDER. Some writers leave these zero rather than 1,2,3; that is
        // a defaulting bug in the writer, and treating 0,0,0 as "unset, assume
        // standard" is the only reading that recovers the file. Anything else
        // non-permutation is refused rather than guessed at — §2.1's whole
        // point is that a wrong-axis map looks like density and is wrong.
        if mapc == 0 && mapr == 0 && maps == 0 {
            mapc = 1; mapr = 2; maps = 3
        }
        guard Set([mapc, mapr, maps]) == Set([1, 2, 3]) else {
            throw MapReadError.badAxisOrder(col: mapc, row: mapr, sec: maps)
        }

        let count = nc * nr * ns
        let dataStart = 1024 + max(0, nsymbt)
        let bytesPerSample: Int
        switch mode {
        case 0: bytesPerSample = 1
        case 1, 6: bytesPerSample = 2
        case 2: bytesPerSample = 4
        default: throw MapReadError.unsupportedMode(mode)
        }
        let needed = count * bytesPerSample
        guard data.count >= dataStart + needed else {
            throw MapReadError.truncated(
                expected: count,
                got: max(0, (data.count - dataStart) / bytesPerSample))
        }

        var samples = [Float](repeating: 0, count: count)
        let body = data.subdata(in: dataStart..<(dataStart + needed))
        body.withUnsafeBytes { raw in
            switch mode {
            case 0:
                let p = raw.bindMemory(to: Int8.self)
                for i in 0..<count { samples[i] = Float(p[i]) }
            case 1:
                for i in 0..<count {
                    let v = raw.loadUnaligned(fromByteOffset: i * 2,
                                              as: UInt16.self)
                    samples[i] = Float(Int16(bitPattern:
                        bigEndian ? v.byteSwapped : v))
                }
            case 6:
                for i in 0..<count {
                    let v = raw.loadUnaligned(fromByteOffset: i * 2,
                                              as: UInt16.self)
                    samples[i] = Float(bigEndian ? v.byteSwapped : v)
                }
            default:
                for i in 0..<count {
                    let v = raw.loadUnaligned(fromByteOffset: i * 4,
                                              as: UInt32.self)
                    samples[i] = Float(bitPattern:
                        bigEndian ? v.byteSwapped : v)
                }
            }
        }

        // σ OVER THE WHOLE MAP, computed rather than trusted.
        //
        // The header's RMS (word 55) is used when it is present and credible,
        // because that is what the depositor's own tools reported — but many
        // files carry 0 or a negative placeholder, and a σ of zero turns every
        // sigma-level contour into the mean. Recomputing is cheap and the
        // basis is then known, which is exactly what §2.2 decision 3 asks for.
        var sigma = headerRMS
        if !(sigma.isFinite) || sigma <= 0 {
            let n = Float(max(count, 1))
            let mean = samples.reduce(0, +) / n
            var acc: Float = 0
            for s in samples { let d = s - mean; acc += d * d }
            sigma = (acc / n).squareRoot()
        }
        let computedMean = amean.isFinite && amean != 0
            ? amean
            : samples.reduce(0, +) / Float(max(count, 1))

        return VolumeMap(
            samples: samples, columns: nc, rows: nr, sections: ns,
            gridSampling: (nx, ny, nz),
            cellLengths: (xLen, yLen, zLen),
            cellAngles: (alpha, beta, gamma),
            origin: (ncStart, nrStart, nsStart),
            axisOrder: (mapc, mapr, maps),
            minValue: amin, maxValue: amax, meanValue: computedMean,
            sigma: sigma, spaceGroup: ispg)
    }
}

/// **Opening a map file, for both binaries.**
///
/// `MapReader` reads CCP4/MRC and `StructureFactors.transform` turns MTZ
/// reflections into a `VolumeMap`, and the function that chose between them
/// lived inside `gawp-cli` and nowhere else. `SceneRenderer.build` has taken
/// a `map:` parameter since Phase 4, so the app could have shown density all
/// along: it simply had no way to open one, and the rail's `map` tool emitted
/// `show the map` with nothing to show.
public enum MapFile {
    /// Extensions this opens, for the open panel and the document types.
    public static let readableExtensions = ["ccp4", "map", "mrc", "mtz"]

    public static func canRead(_ url: URL) -> Bool {
        readableExtensions.contains(url.pathExtension.lowercased())
    }

    /// Reads a map, returning it with a sentence describing what was done.
    ///
    /// The sentence is not decoration. An MTZ is not a map: it is structure
    /// factors, and turning it into one involves a column pairing and an FFT
    /// on a grid somebody chose. A density figure whose provenance is "it
    /// appeared" is the kind of figure this project exists to refuse.
    ///
    /// `grid` is the sampling along *a*; the other two follow the cell so
    /// voxels stay roughly cubic. 24 is enough to see a contour and cheap
    /// enough to run while someone waits — `StructureFactors` refuses a
    /// transform whose term count would take minutes rather than silently
    /// choosing a coarser grid.
    public static func read(contentsOf url: URL, kind: MapKind = .twoFoFc,
                            grid: Int = 24, sharpenB: Float = 0)
        throws -> (map: VolumeMap, note: String) {
        guard url.pathExtension.lowercased() == "mtz" else {
            let v = try MapReader().read(contentsOf: url)
            return (v, "\(url.lastPathComponent) · "
                       + "\(v.columns)×\(v.rows)×\(v.sections) grid")
        }
        let data = try Data(contentsOf: url)
        let mtz = try MTZReader().read(data)
        let pairing = try MTZColumnDetector.detect(in: mtz, wanting: kind)
        let rows = try MTZReader().reflections(
            data, columns: mtz.columns.count, count: mtz.reflectionCount)
        let reflections = StructureFactors.reflections(
            from: rows, columns: mtz.columns, pairing: pairing)
        let sampling = (x: grid,
                        y: max(4, Int(Float(grid) * mtz.cellLengths.b
                                      / mtz.cellLengths.a)),
                        z: max(4, Int(Float(grid) * mtz.cellLengths.c
                                      / mtz.cellLengths.a)))
        let map = try StructureFactors.transform(
            reflections: reflections, cell: mtz.cellLengths,
            sampling: sampling, spaceGroup: mtz.spaceGroupNumber,
            sharpenB: sharpenB)
        let note = pairing.describe(resolution: mtz.resolutionRange.high,
                                    gridSpacing: nil)
            + " · FFT \(sampling.x)×\(sampling.y)×\(sampling.z) from "
            + "\(reflections.count) reflections"
            + (sharpenB != 0 ? " · sharpened \(sharpenB) Å²" : "")
            + "   [frozen]"
        return (map, note)
    }
}
