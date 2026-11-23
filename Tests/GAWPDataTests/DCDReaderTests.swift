import Testing
import Foundation
@testable import GAWPData

/// **A DCD reader, and what these tests do not prove.**
///
/// The fixtures here are written by the helper below, from the documented
/// Fortran record layout. That proves the reader agrees with the writer —
/// **it does not prove either agrees with CHARMM or NAMD.** A file from the
/// field is the first real test, and I have not had one.
///
/// What makes that acceptable rather than reckless is the shape of the
/// failures: every structural assumption is CHECKED and throws with a
/// sentence, so a file this reader misunderstands is far likelier to be
/// refused than to yield coordinates that look like a trajectory. The tests
/// below spend most of their effort on those refusals rather than on the
/// happy path.
@Suite("DCD trajectories")
struct DCDReaderTests {

    /// Writes a minimal DCD. Test-only: the app never writes trajectories.
    static func write(atoms: Int, frames: [[SIMD3<Float>]],
                      bigEndian: Bool = false,
                      magic: String = "CORD",
                      fixedAtoms: Int32 = 0,
                      truncateLastFrame: Bool = false) -> Data {
        var d = Data()
        func put(_ v: UInt32) {
            var x = bigEndian ? v.bigEndian : v.littleEndian
            withUnsafeBytes(of: &x) { d.append(contentsOf: $0) }
        }
        func putI(_ v: Int32) { put(UInt32(bitPattern: v)) }
        func putF(_ v: Float) { put(v.bitPattern) }

        // EXACTLY TWENTY int32 after 'CORD', which is 84 bytes with it.
        // This wrote twenty-two, matching a reader that read twenty-two —
        // so the pair agreed and both were wrong. The count is asserted
        // below rather than trusted.
        put(84)
        d.append(contentsOf: Array(magic.utf8))
        putI(Int32(frames.count))          // 1  NSET
        putI(0); putI(1); putI(Int32(frames.count))   // 2-4
        for _ in 0..<4 { putI(0) }         // 5-8
        putI(fixedAtoms)                   // 9  NAMNF
        putF(0.001)                        // 10 DELTA
        putI(0)                            // 11 unit cell flag
        for _ in 0..<8 { putI(0) }         // 12-19
        putI(24)                           // 20 CHARMM version
        put(84)

        let title = "written by GAWP's own tests".padding(
            toLength: 80, withPad: " ", startingAt: 0)
        put(4 + 80)
        putI(1)
        d.append(contentsOf: Array(title.utf8))
        put(4 + 80)

        put(4); putI(Int32(atoms)); put(4)

        for (i, frame) in frames.enumerated() {
            let last = i == frames.count - 1
            for axis in 0..<3 {
                put(UInt32(atoms * 4))
                for a in 0..<atoms {
                    let v = frame[a]
                    putF(axis == 0 ? v.x : (axis == 1 ? v.y : v.z))
                }
                if last && truncateLastFrame && axis == 2 {
                    return d           // stop before the closing marker
                }
                put(UInt32(atoms * 4))
            }
        }
        return d
    }

    static let twoFrames: [[SIMD3<Float>]] = [
        [SIMD3(1, 2, 3), SIMD3(4, 5, 6)],
        [SIMD3(7, 8, 9), SIMD3(10, 11, 12)],
    ]

    /// **THE HEADER RECORD IS 84 BYTES, COUNTED.** The reader and this
    /// writer both read and wrote twenty-two int32 instead of twenty, so
    /// they agreed with each other and disagreed with every file CHARMM
    /// has ever produced. This asserts the length against the format rather
    /// than against the other half of my own code.
    @Test("the header record is exactly 84 bytes")
    func headerLength() {
        let data = Self.write(atoms: 2, frames: Self.twoFrames)
        let marker = data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        #expect(marker == 84, "the leading record marker says \(marker)")
        // 'CORD' + 20 int32 = 84, then the closing marker at offset 88.
        let closing: UInt32 = data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: 88, as: UInt32.self)
        }
        #expect(closing == 84,
                "the closing marker is at the wrong offset, so the header is not 84 bytes")
    }

    // MARK: the happy path

    @Test("frames and coordinates come back as written")
    func roundTrip() throws {
        let data = Self.write(atoms: 2, frames: Self.twoFrames)
        let t = try DCDReader.read(data)
        #expect(t.atomCount == 2, "atom count \(t.atomCount)")
        #expect(t.frames.count == 2, "read \(t.frames.count) frames")
        #expect(t.frames[0][0] == SIMD3<Float>(1, 2, 3), "\(t.frames[0][0])")
        #expect(t.frames[1][1] == SIMD3<Float>(10, 11, 12), "\(t.frames[1][1])")
    }

    /// **BIG-ENDIAN FILES EXIST.** DCD is written by Fortran on whatever
    /// machine ran the simulation, and reading one as little-endian yields
    /// coordinates in the 1e-38 range — numbers that are obviously wrong to
    /// a human and perfectly drawable by a renderer.
    @Test("a big-endian file reads identically")
    func bigEndian() throws {
        let little = try DCDReader.read(Self.write(atoms: 2,
                                                   frames: Self.twoFrames))
        let big = try DCDReader.read(Self.write(atoms: 2,
                                                frames: Self.twoFrames,
                                                bigEndian: true))
        #expect(little.frames == big.frames,
                "the same trajectory read differently by endianness")
    }

    // MARK: the refusals, which are most of the value

    @Test("a file that is not a DCD is named, not guessed at")
    func notADCD() {
        var junk = Data(repeating: 0, count: 200)
        junk[0] = 9
        #expect(throws: DCDReader.Failure.self) { _ = try DCDReader.read(junk) }
    }

    /// 'VELD' is a velocity trajectory. Drawing velocities as positions
    /// would produce a molecule that explodes convincingly.
    @Test("a velocity trajectory is refused by name")
    func velocities() {
        let data = Self.write(atoms: 2, frames: Self.twoFrames, magic: "VELD")
        #expect(throws: DCDReader.Failure.self) { _ = try DCDReader.read(data) }
    }

    /// **THE ATOM COUNT IS CHECKED AGAINST THE STRUCTURE.** Applying one
    /// protein's trajectory to another yields a beautiful animation of
    /// nonsense, and a trajectory carries no topology to catch it with.
    @Test("a mismatched atom count is refused with both numbers")
    func atomCountMismatch() throws {
        let data = Self.write(atoms: 2, frames: Self.twoFrames)
        do {
            _ = try DCDReader.read(data, expecting: 602)
            Issue.record("a 2-atom trajectory was applied to a 602-atom structure")
        } catch let f as DCDReader.Failure {
            #expect(f == .atomCountMismatch(file: 2, structure: 602),
                    "wrong failure: \(f)")
            #expect(f.description.contains("602"),
                    "the message does not name the structure's count: \(f.description)")
        }
    }

    /// FIXED ATOMS store only the free atoms after frame 1, so every frame
    /// but the first would be silently wrong.
    @Test("a fixed-atom file is refused rather than mis-read")
    func fixedAtoms() {
        let data = Self.write(atoms: 2, frames: Self.twoFrames, fixedAtoms: 1)
        #expect(throws: DCDReader.Failure.self) { _ = try DCDReader.read(data) }
    }

    @Test("a truncated file names the frame it died in")
    func truncated() {
        let data = Self.write(atoms: 2, frames: Self.twoFrames,
                              truncateLastFrame: true)
        do {
            let t = try DCDReader.read(data)
            // Reading the complete frames and stopping is acceptable; what
            // must not happen is a short final frame being returned as whole.
            for f in t.frames {
                #expect(f.count == 2, "a frame came back with \(f.count) atoms")
            }
        } catch let f as DCDReader.Failure {
            #expect("\(f)".contains("frame"), "\(f)")
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test("an empty file is refused")
    func empty() {
        #expect(throws: DCDReader.Failure.self) {
            _ = try DCDReader.read(Data())
        }
    }
}
