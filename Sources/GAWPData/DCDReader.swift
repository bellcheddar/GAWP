import Foundation

/// **A DCD trajectory: coordinates, and nothing else.**
///
/// `BUILD.md` scoped trajectories out of v1 — *"there is no `.xtc` reader,
/// so Timeline works over NMR models only"* — and Marc asked for the open
/// items on 2026-11-23.
///
/// **A TRAJECTORY CARRIES NO TOPOLOGY.** A DCD is frames of x, y, z and an
/// atom count. It has no element symbols, no residue names, no chains and no
/// connectivity, so it cannot be loaded on its own: it has to be attached to
/// a structure that supplies all of that. That is a property of the format,
/// not a limitation here, and it is why `load traj.dcd` means "apply these
/// coordinates to what is already loaded" rather than "open this".
///
/// DCD rather than XTC, deliberately. XTC is GROMACS' compressed format and
/// its integer packing is several hundred lines of bit-level code whose
/// failure mode is coordinates that are plausible and wrong. DCD is a fixed
/// Fortran record layout that can be read correctly in a page, and NAMD,
/// CHARMM, X-PLOR and LAMMPS all write it.
///
/// **WHAT I HAVE NOT DONE: verified this against a file written by CHARMM or
/// NAMD.** It is implemented from the documented layout and tested against
/// files this module writes itself, which proves the reader agrees with the
/// writer and NOT that either agrees with the field. Treat a real trajectory
/// as the first real test, and the loud failures below as the thing that
/// makes that safe: a mis-read file is far more likely to throw here than to
/// produce coordinates that look reasonable.
public enum DCDReader {

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case tooShort
        case notDCD(String)
        case atomCountMismatch(file: Int, structure: Int)
        case truncated(frame: Int, expected: Int, got: Int)

        public var description: String {
            switch self {
            case .tooShort:
                "this file is too short to be a DCD trajectory"
            case .notDCD(let what):
                "this is not a DCD trajectory: \(what)"
            case .atomCountMismatch(let file, let structure):
                "the trajectory has \(file) atoms and the loaded structure "
                + "has \(structure). A trajectory carries no topology, so it "
                + "can only be applied to the structure it was run on."
            case .truncated(let frame, let expected, let got):
                "the trajectory ends inside frame \(frame): expected "
                + "\(expected) bytes of coordinates and found \(got)"
            }
        }
    }

    public struct Trajectory: Sendable {
        public let atomCount: Int
        /// Frame-major: `frames[f]` holds x, y, z for every atom.
        public let frames: [[SIMD3<Float>]]
        /// True when the file carried unit-cell records.
        public let hasUnitCell: Bool
    }

    /// Reads every frame.
    ///
    /// `expecting` is the atom count of the structure this will be applied
    /// to. It is checked FIRST and reported as a mismatch rather than being
    /// allowed to produce a frame of the wrong length — applying one
    /// structure's trajectory to another is the kind of mistake that yields
    /// a beautiful animation of nonsense.
    public static func read(_ data: Data, expecting: Int? = nil)
        throws -> Trajectory {
        guard data.count >= 100 else { throw Failure.tooShort }

        // **ENDIANNESS FROM THE FIRST RECORD MARKER**, which the format
        // fixes at 84. Guessing from the magic alone would read a
        // big-endian file as little-endian garbage that still parses.
        let leading = data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let bigEndian: Bool
        if leading == 84 { bigEndian = false }
        else if leading.byteSwapped == 84 { bigEndian = true }
        else {
            throw Failure.notDCD("its first record is \(leading) bytes, not 84")
        }

        var cursor = 4
        func u32() throws -> UInt32 {
            guard cursor + 4 <= data.count else { throw Failure.tooShort }
            let v: UInt32 = data.withUnsafeBytes {
                $0.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
            }
            cursor += 4
            return bigEndian ? v.byteSwapped : v
        }
        func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
        func f32() throws -> Float { Float(bitPattern: try u32()) }

        // 'CORD' marks a coordinate trajectory; 'VELD' is velocities, which
        // are not coordinates and must not be drawn as if they were.
        guard cursor + 4 <= data.count else { throw Failure.tooShort }
        let magic = String(decoding: data[cursor..<(cursor + 4)], as: UTF8.self)
        cursor += 4
        guard magic == "CORD" else {
            throw Failure.notDCD("its header says '\(magic)', not 'CORD'")
        }

        // **THE HEADER IS 'CORD' PLUS EXACTLY TWENTY int32, 84 BYTES.**
        //
        // My first version read TWENTY-TWO, and the Swift writer in the test
        // suite wrote twenty-two as well — so the reader and the writer
        // agreed with each other and both disagreed with the format. That is
        // the exact failure the doc comment above warns about, and it was
        // caught by a third implementation written separately from the
        // spec, not by the tests.
        //
        //   1      NSET, the frame count
        //   2-4    first step, stride, last step
        //   5-8    unused
        //   9      NAMNF, the fixed-atom count
        //   10     DELTA, the timestep (float)
        //   11     unit-cell flag
        //   12-19  unused
        //   20     CHARMM version
        let frameCountHeader = Int(try i32())        // 1
        cursor += 4 * 3                              // 2-4
        cursor += 4 * 4                              // 5-8
        let fixedAtoms = Int(try i32())              // 9
        _ = try f32()                                // 10
        let unitCellFlag = Int(try i32())            // 11
        cursor += 4 * 8                              // 12-19
        _ = try i32()                                // 20
        cursor += 4                                  // closing marker

        // Title block.
        let titleBytes = Int(try u32())
        cursor += titleBytes + 4
        // Atom count block.
        guard try u32() == 4 else {
            throw Failure.notDCD("the atom-count record is not 4 bytes")
        }
        let atomCount = Int(try i32())
        cursor += 4

        if let expecting, expecting != atomCount {
            throw Failure.atomCountMismatch(file: atomCount,
                                            structure: expecting)
        }
        // FIXED ATOMS ARE REFUSED RATHER THAN MIS-READ. A file with them
        // stores only the free atoms after the first frame, so reading it as
        // though every frame were complete yields frames that are silently
        // wrong from the second one on.
        guard fixedAtoms == 0 else {
            throw Failure.notDCD("it uses \(fixedAtoms) fixed atoms, which "
                                 + "store only free atoms after frame 1")
        }

        var frames: [[SIMD3<Float>]] = []
        let coordinateBytes = atomCount * 4
        while cursor < data.count {
            if unitCellFlag == 1 {
                // 6 doubles plus two markers.
                let len = Int(try u32())
                cursor += len + 4
            }
            var xs = [Float](), ys = [Float](), zs = [Float]()
            for axis in 0..<3 {
                guard cursor + 4 <= data.count else {
                    if axis == 0 && frames.count == frameCountHeader { break }
                    throw Failure.truncated(frame: frames.count + 1,
                                            expected: coordinateBytes,
                                            got: max(0, data.count - cursor))
                }
                let len = Int(try u32())
                guard len == coordinateBytes,
                      cursor + len + 4 <= data.count else {
                    throw Failure.truncated(frame: frames.count + 1,
                                            expected: coordinateBytes,
                                            got: len)
                }
                var out = [Float](); out.reserveCapacity(atomCount)
                for _ in 0..<atomCount { out.append(try f32()) }
                cursor += 4
                if axis == 0 { xs = out } else if axis == 1 { ys = out }
                else { zs = out }
            }
            guard xs.count == atomCount, ys.count == atomCount,
                  zs.count == atomCount else { break }
            var frame = [SIMD3<Float>](); frame.reserveCapacity(atomCount)
            for i in 0..<atomCount { frame.append(SIMD3(xs[i], ys[i], zs[i])) }
            frames.append(frame)
        }
        return Trajectory(atomCount: atomCount, frames: frames,
                          hasUnitCell: unitCellFlag == 1)
    }

    /// Extensions this reads, so nothing restates the list.
    public static let readableExtensions = ["dcd"]

    public static func canRead(_ url: URL) -> Bool {
        readableExtensions.contains(url.pathExtension.lowercased())
    }
}
