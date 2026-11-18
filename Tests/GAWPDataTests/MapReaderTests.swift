import Testing
import Foundation
@testable import GAWPData

@Suite("MRC/CCP4 maps · SYMMETRY_MAPS.md §2")
struct MapReaderTests {

    /// Builds an MRC file in memory, so the tests exercise the reader rather
    /// than a fixture nobody can see into.
    static func makeMap(nc: Int = 4, nr: Int = 3, ns: Int = 2,
                        mode: Int32 = 2,
                        mapc: Int32 = 1, mapr: Int32 = 2, maps: Int32 = 3,
                        rms: Float = 0,
                        bigEndian: Bool = false,
                        values: [Float]? = nil) -> Data {
        var words = [UInt32](repeating: 0, count: 256)
        func setI(_ w: Int, _ v: Int32) { words[w] = UInt32(bitPattern: v) }
        func setF(_ w: Int, _ v: Float) { words[w] = v.bitPattern }

        setI(0, Int32(nc)); setI(1, Int32(nr)); setI(2, Int32(ns))
        setI(3, mode)
        setI(4, 0); setI(5, 0); setI(6, 0)
        setI(7, Int32(nc)); setI(8, Int32(nr)); setI(9, Int32(ns))
        setF(10, 40); setF(11, 30); setF(12, 20)
        setF(13, 90); setF(14, 90); setF(15, 90)
        setI(16, mapc); setI(17, mapr); setI(18, maps)
        let vals = values ?? (0..<(nc * nr * ns)).map { Float($0) }
        setF(19, vals.min() ?? 0)
        setF(20, vals.max() ?? 0)
        setF(21, vals.reduce(0, +) / Float(max(vals.count, 1)))
        setI(22, 1)          // space group
        setI(23, 0)          // nsymbt
        setF(54, rms)

        var out = Data()
        for (i, w) in words.enumerated() {
            var v = w
            // Word 53 is the literal stamp and must not be byte-swapped as a
            // number; it is written below.
            if i == 52 { continue }
            if bigEndian { v = v.byteSwapped }
            out.append(contentsOf: withUnsafeBytes(of: v) { Array($0) })
            if i == 51 {
                // Insert the stamp at word 52 (byte 208).
                out.append(contentsOf: bigEndian
                    ? Array("MAP ".utf8.reversed())
                    : Array("MAP ".utf8))
            }
        }
        // Pad to exactly 1024 bytes.
        if out.count < 1024 { out.append(Data(count: 1024 - out.count)) }
        out = out.prefix(1024)

        for v in vals {
            var bits = v.bitPattern
            if bigEndian { bits = bits.byteSwapped }
            out.append(contentsOf: withUnsafeBytes(of: bits) { Array($0) })
        }
        return out
    }

    @Test("a float32 map reads with its dimensions and cell")
    func readsFloat32() throws {
        let map = try MapReader().read(Self.makeMap())
        #expect(map.columns == 4)
        #expect(map.rows == 3)
        #expect(map.sections == 2)
        #expect(map.sampleCount == 24)
        #expect(map.samples.count == 24)
        #expect(map.samples[0] == 0)
        #expect(map.samples[23] == 23)
        #expect(abs(map.cellLengths.a - 40) < 1e-5)
        #expect(map.spaceGroup == 1)
    }

    /// THE ERROR CLASS §2.1 WARNS ABOUT. MAPC/MAPR/MAPS are frequently not
    /// 1,2,3, and a reader that assumes XYZ produces a TRANSPOSED map —
    /// recognisably density, plausibly shaped, and wrong, with no error
    /// message. So the order is read and carried rather than assumed.
    @Test("axis order is read, not assumed")
    func axisOrderIsCarried() throws {
        let standard = try MapReader().read(Self.makeMap())
        #expect(standard.axisOrder == (1, 2, 3))
        // A ZXY map, which is common in practice.
        let permuted = try MapReader().read(
            Self.makeMap(mapc: 3, mapr: 1, maps: 2))
        #expect(permuted.axisOrder == (3, 1, 2))
    }

    /// Non-permutations are REFUSED rather than guessed at — a wrong-axis map
    /// looks like density, so silently "fixing" it would publish a lie.
    @Test("a nonsense axis order is refused")
    func badAxisOrderRefused() {
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Self.makeMap(mapc: 1, mapr: 1, maps: 2))
        }
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Self.makeMap(mapc: 7, mapr: 2, maps: 3))
        }
    }

    /// Some writers leave the axis words zero. That is a writer bug, and
    /// treating 0,0,0 as "unset, assume standard" is the only reading that
    /// recovers the file — unlike a genuine non-permutation, which is refused.
    @Test("all-zero axis words default to standard order")
    func zeroAxisOrderDefaults() throws {
        let map = try MapReader().read(Self.makeMap(mapc: 0, mapr: 0, maps: 0))
        #expect(map.axisOrder == (1, 2, 3))
    }

    @Test("big-endian maps are detected from the stamp and read correctly")
    func bigEndian() throws {
        let map = try MapReader().read(Self.makeMap(bigEndian: true))
        #expect(map.columns == 4)
        #expect(map.rows == 3)
        #expect(map.samples[23] == 23)
    }

    /// §2.2 decision 3: "Sigma and absolute both, explicitly. **State what σ is
    /// computed over** (whole map, by convention) because it changes the number
    /// and nobody says which they used."
    @Test("sigma is computed over the whole map and says so")
    func sigmaIsStated() throws {
        let vals: [Float] = [0, 0, 0, 0, 10, 10, 10, 10]
        let map = try MapReader().read(
            Self.makeMap(nc: 2, nr: 2, ns: 2, values: vals))
        #expect(map.sigmaBasis == "whole map")
        // Population σ of {0,0,0,0,10,10,10,10} is 5.
        #expect(abs(map.sigma - 5) < 0.01, "σ = \(map.sigma)")
        // And the conversion both ways is explicit.
        #expect(abs(map.absolute(fromSigma: 1) - (5 + 5)) < 0.01)
        #expect(abs(map.sigmaValue(fromAbsolute: 10) - 1) < 0.01)
    }

    /// A header σ of zero turns every sigma-level contour into the mean, so a
    /// missing or absurd value is recomputed rather than trusted.
    @Test("a zero or negative header RMS is recomputed")
    func badRMSRecomputed() throws {
        let vals: [Float] = [0, 0, 0, 0, 10, 10, 10, 10]
        for bad in [Float(0), -1, .nan] {
            let map = try MapReader().read(
                Self.makeMap(nc: 2, nr: 2, ns: 2, rms: bad, values: vals))
            #expect(map.sigma > 0, "σ stayed \(map.sigma) for header RMS \(bad)")
            #expect(abs(map.sigma - 5) < 0.01)
        }
        // A credible header value is used as given — it is what the
        // depositor's own tools reported.
        let map = try MapReader().read(
            Self.makeMap(nc: 2, nr: 2, ns: 2, rms: 7, values: vals))
        #expect(abs(map.sigma - 7) < 0.01)
    }

    /// §2.2 decision 2 needs difference maps DETECTED, to set paired ±σ
    /// contours unasked. An Fo−Fc map is a residual straddling zero; a 2mFo−DFc
    /// or EM map is almost all positive.
    @Test("a difference map is told apart from a density map")
    func differenceMapDetection() throws {
        // Residual: mean ~0, strong both signs.
        let diff: [Float] = [-30, -10, -3, 0, 0, 3, 10, 30]
        let dm = try MapReader().read(
            Self.makeMap(nc: 2, nr: 2, ns: 2, values: diff))
        #expect(dm.looksLikeDifferenceMap, "mean \(dm.meanValue) σ \(dm.sigma)")

        // Ordinary density: all positive.
        let dens: [Float] = [0, 1, 2, 3, 20, 25, 30, 40]
        let om = try MapReader().read(
            Self.makeMap(nc: 2, nr: 2, ns: 2, values: dens))
        #expect(!om.looksLikeDifferenceMap)
    }

    @Test("int8, int16 and uint16 modes all read")
    func otherModes() throws {
        for mode in [Int32(0), 1, 6] {
            var d = Self.makeMap(nc: 2, nr: 1, ns: 1, mode: mode,
                                 values: [1, 2])
            // Rewrite the body at the right width for the mode.
            d = d.prefix(1024)
            switch mode {
            case 0: d.append(contentsOf: [UInt8(1), UInt8(2)])
            default:
                for v in [UInt16(1), UInt16(2)] {
                    d.append(contentsOf: withUnsafeBytes(of: v) { Array($0) })
                }
            }
            let map = try MapReader().read(d)
            #expect(map.sampleCount == 2)
            #expect(map.samples == [1, 2], "mode \(mode) gave \(map.samples)")
        }
    }

    @Test("a file without the stamp, too short, or truncated is refused")
    func refusesBadFiles() {
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Data(count: 100))
        }
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Data(count: 2048))
        }
        // Header promises 24 samples, body holds none.
        let header = Self.makeMap().prefix(1024)
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Data(header))
        }
    }

    @Test("an unsupported mode is named rather than silently misread")
    func unsupportedMode() {
        #expect(throws: MapReadError.self) {
            _ = try MapReader().read(Self.makeMap(mode: 4))
        }
    }
}
