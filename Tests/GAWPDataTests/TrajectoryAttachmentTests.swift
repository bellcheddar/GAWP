import Testing
import Foundation
@testable import GAWPData

/// **Frames become models, matching what an NMR ensemble already looks like.**
///
/// The shape is not improvised: 1D3Z is 12,310 atoms, 760 residues and 10
/// chains — one full set per model — and the Timeline workspace is gated on
/// `frameCount > 1`, which that drives today. A trajectory that produced a
/// single residue set would draw one frame and animate nothing while every
/// count looked plausible.
@Suite("a trajectory attached to a structure")
struct TrajectoryAttachmentTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Three frames in which every atom is displaced by a known amount, so
    /// the coordinates can be checked rather than merely counted.
    static func trajectory(for s: Structure, frames: Int)
        -> DCDReader.Trajectory {
        var all: [[SIMD3<Float>]] = []
        for f in 0..<frames {
            var frame: [SIMD3<Float>] = []
            for i in 0..<s.atomCount {
                frame.append(SIMD3(s.atoms.x[i] + Float(f),
                                   s.atoms.y[i], s.atoms.z[i]))
            }
            all.append(frame)
        }
        return DCDReader.Trajectory(atomCount: s.atomCount, frames: all,
                                    hasUnitCell: false)
    }

    @Test("every frame becomes a model, with a full set of residues and chains")
    func shapeMatchesAnEnsemble() throws {
        let s = try Self.ubiquitin()
        let out = try TrajectoryAttachment.apply(Self.trajectory(for: s, frames: 3),
                                                 to: s)
        #expect(out.atomCount == s.atomCount * 3, "atoms: \(out.atomCount)")
        #expect(out.residueCount == s.residueCount * 3,
                "residues: \(out.residueCount); an ensemble repeats them per model")
        #expect(out.chains.count == s.chains.count * 3,
                "chains: \(out.chains.count)")
        #expect(out.modelNumbers == [1, 2, 3], "models: \(out.modelNumbers)")
    }

    /// **THE COORDINATES ARE THE TRAJECTORY'S AND THE REST IS THE
    /// TOPOLOGY'S.** A DCD has no opinion about elements or B-factors, and
    /// inventing one would be data this never measured.
    @Test("coordinates come from the frames and identity from the structure")
    func coordinatesAndIdentity() throws {
        let s = try Self.ubiquitin()
        let out = try TrajectoryAttachment.apply(Self.trajectory(for: s, frames: 3),
                                                 to: s)
        let n = s.atomCount
        #expect(out.atoms.x[0] == s.atoms.x[0], "frame 1 did not keep its x")
        #expect(out.atoms.x[n] == s.atoms.x[0] + 1,
                "frame 2 is not displaced: \(out.atoms.x[n]) vs \(s.atoms.x[0] + 1)")
        #expect(out.atoms.x[2 * n] == s.atoms.x[0] + 2, "frame 3 is not displaced")
        for f in 0..<3 {
            #expect(out.atoms.elementZ[f * n] == s.atoms.elementZ[0],
                    "the element changed in frame \(f + 1)")
            #expect(out.atoms.nameID[f * n] == s.atoms.nameID[0],
                    "the atom name changed in frame \(f + 1)")
        }
    }

    /// **THE INDICES MUST BE REBASED.** A residue in frame 3 whose atom
    /// range still pointed at frame 1 would draw frame 1's coordinates under
    /// frame 3's label — an animation that does not move, with every count
    /// correct.
    @Test("residue and chain indices are rebased per frame")
    func indicesRebased() throws {
        let s = try Self.ubiquitin()
        let out = try TrajectoryAttachment.apply(Self.trajectory(for: s, frames: 3),
                                                 to: s)
        let n = s.atomCount
        let lastFrameFirstResidue = out.residues[s.residueCount * 2]
        #expect(lastFrameFirstResidue.atoms.lowerBound == 2 * n,
                "frame 3's first residue points at atom \(lastFrameFirstResidue.atoms.lowerBound), not \(2 * n)")
        // And every atom reports the residue in ITS OWN frame.
        let atomInFrame3 = Int(out.atoms.residueIndex[2 * n])
        #expect(atomInFrame3 >= s.residueCount * 2,
                "an atom in frame 3 points at residue \(atomInFrame3), which is in an earlier frame")
    }

    /// Each model's atoms carry its own model number, which is what the
    /// Timeline reads.
    @Test("model numbers run one per frame")
    func modelNumbers() throws {
        let s = try Self.ubiquitin()
        let out = try TrajectoryAttachment.apply(Self.trajectory(for: s, frames: 3),
                                                 to: s)
        let n = s.atomCount
        #expect(out.atoms.modelNumber[0] == 1, "frame 1 is model \(out.atoms.modelNumber[0])")
        #expect(out.atoms.modelNumber[n] == 2, "frame 2 is model \(out.atoms.modelNumber[n])")
        #expect(Set(out.atoms.modelNumber).count == 3,
                "there are \(Set(out.atoms.modelNumber).count) distinct models")
    }

    @Test("an empty trajectory is refused")
    func empty() throws {
        let s = try Self.ubiquitin()
        let none = DCDReader.Trajectory(atomCount: s.atomCount, frames: [],
                                        hasUnitCell: false)
        #expect(throws: TrajectoryAttachment.Failure.self) {
            _ = try TrajectoryAttachment.apply(none, to: s)
        }
    }
}
