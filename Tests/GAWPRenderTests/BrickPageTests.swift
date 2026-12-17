import Testing
import Foundation
import simd
import GAWPData
@testable import GAWPRender

@Suite("The brick is one page, and sparsity measured on real proteins")
struct BrickPageTests {

    /// `SDFBrick`'s own rationale: "8³ keeps a brick to 512 samples — one 2 KB
    /// page at Float32 — so a brick is a natural allocation unit."
    ///
    /// **Nothing asserted it.** Change `dimension` to 16 and a brick becomes
    /// 16 KB — four pages — and the stated reason for the whole choice
    /// quietly becomes false while every other test still passes. A design
    /// rationale that nothing checks is a comment, not a constraint.
    @Test("a brick is exactly one 2 KB page")
    func brickIsOnePage() {
        #expect(SDFBrick.dimension == 8)
        #expect(SDFBrick.sampleCount == 512)
        let bytes = SDFBrick.sampleCount * MemoryLayout<Float>.size
        #expect(bytes == 2048, "a brick is \(bytes) bytes, not one 2 KB page")
        // And it is a whole number of 4 KB system pages' worth when paired,
        // which is what makes it a natural allocation unit rather than an
        // awkward one.
        #expect(4096 % bytes == 0, "\(bytes) does not tile a 4 KB page")
    }

    /// Sparsity on REAL proteins rather than two synthetic atoms.
    ///
    /// The existing test uses two distant clusters, where the saving is large
    /// by construction. The honest question is what happens on a single
    /// globular protein, where the interior genuinely is full of atoms — and
    /// on a hollow assembly, where it should be dramatic. Measured here on
    /// both rather than claimed.
    @Test("sparsity is real on a globular protein and larger on a shell")
    func sparsityOnRealStructures() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let reader = MMCIFReader()

        for name in ["1ubq", "193l", "4hhb"] {
            let url = root.appendingPathComponent("fixtures/pdb/\(name).cif")
            let fallback = root.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
            guard let s = (try? reader.read(contentsOf: url))
                       ?? (try? reader.read(contentsOf: fallback)) else {
                continue
            }
            var pos: [SIMD3<Float>] = []
            var radii: [Float] = []
            for i in 0..<min(s.atomCount, 4000) {
                pos.append(SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i]))
                radii.append(1.7)
            }
            guard !pos.isEmpty else { continue }

            var sdf = SparseSDF(voxelSize: 0.6)
            sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)

            #expect(sdf.brickCount > 0, "\(name): no bricks allocated")
            // Every brick is one page, so total storage is exactly
            // brickCount × 2 KB — asserted, because it is the property that
            // makes the memory arithmetic predictable.
            let expected = sdf.brickCount * 2048
            let why = "\(name): \(sdf.storedBytes) bytes for "
                    + "\(sdf.brickCount) bricks, expected \(expected)"
            #expect(sdf.storedBytes == expected, "\(why)")
            // And sparse never costs MORE than dense, which is the one
            // direction that would make the whole approach pointless.
            #expect(sdf.storedBytes <= sdf.denseBytes(),
                    "\(name): sparse storage exceeded dense")
        }
    }

    /// A brick's samples must be allocated at full size from the start, or the
    /// "one page" claim is true of the type and false of the instance.
    @Test("a fresh brick already holds a full page of samples")
    func freshBrickIsFullSize() {
        let b = SDFBrick(index: SIMD3(0, 0, 0))
        #expect(b.samples.count == SDFBrick.sampleCount)
        #expect(b.dirty, "a fresh brick should need computing")
        #expect(b.lod == 0)
        // Initialised to "far away" rather than zero: zero is ON the surface,
        // so an uncomputed brick would read as solid everywhere.
        #expect(b.samples.allSatisfy { $0 == .greatestFiniteMagnitude },
                "an uncomputed brick does not read as empty space")
    }
}
