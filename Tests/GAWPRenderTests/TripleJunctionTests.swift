import Testing
import Foundation
import GAWPData
import simd
@testable import GAWPRender

/// **WHERE THREE COLOURS MEET, AND WHETHER THE BAND REACHES IT.**
///
/// `SurfaceBuilder` cuts a two-colour triangle along the real boundary and
/// leaves a three-colour one alone, for a stated reason: three colours meet
/// at a POINT, not along a line, and a straight cut there would assert an
/// adjacency the field does not have.
///
/// That left an open worry, carried in the session notes as *"three-colour
/// triangles are never cut, so the seam band does not reach those
/// junctions"* — which would mean a knife edge surviving at exactly the
/// places a figure draws attention to: the axis of a tetramer, the point
/// three chains touch.
///
/// **MEASURED 2026-12-16, AND THE WORRY IS FALSE.** The band does reach
/// them, because the band is relaxed over the mesh's own edges from the
/// crossing vertices, and a junction triangle's corners are corners of the
/// cut triangles around it. Every single one is in the band:
///
/// | fixture | chains | triangles | three-colour | of those, in the band |
/// |---|---|---|---|---|
/// | 4cha | 11 | 81,558 | 110 | **110** |
/// | 1hho | 9 | 65,752 | 48 | **48** |
/// | 1bl8 | 8 | 74,566 | 16 | **16** |
///
/// Two-colour triangles come to ZERO in the finished mesh, which is the cut
/// working: every one of them has been divided into single-colour pieces.
///
/// So this suite is not a fix waiting to happen. It is the guard that keeps
/// the answer true, because the relaxation, the unsharing and the cut are
/// three separate mechanisms and a junction goes hard if any of them stops
/// reaching. It is also the non-vacuous half: a change that stopped
/// producing junctions at all would make "all of them are banded" true by
/// having none, so the count is asserted as well.
@Suite("Where three colours meet on a surface")
struct TripleJunctionTests {

    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Nearest-chain lookup on a uniform grid. The first version of this
    /// probe scanned every atom per sample and the bisection calls the
    /// field six times an edge, which is O(atoms x boundary) and did not
    /// finish. The grid makes it O(1) per sample.
    struct NearestChain {
        let cell: Float = 4.0
        var buckets: [SIMD3<Int32>: [Int32]] = [:]
        let x: [Float], y: [Float], z: [Float], chain: [Int32]

        init(_ s: Structure) {
            var cx: [Float] = [], cy: [Float] = [], cz: [Float] = []
            var ch: [Int32] = []
            for i in 0..<s.atomCount {
                let r = Int(s.atoms.residueIndex[i])
                guard r >= 0, r < s.residues.count else { continue }
                cx.append(s.atoms.x[i]); cy.append(s.atoms.y[i])
                cz.append(s.atoms.z[i])
                ch.append(Int32(s.residues[r].chainIndex))
            }
            x = cx; y = cy; z = cz; chain = ch
            for i in 0..<x.count {
                buckets[Self.key(SIMD3(x[i], y[i], z[i]), cell), default: []]
                    .append(Int32(i))
            }
        }

        static func key(_ p: SIMD3<Float>, _ cell: Float) -> SIMD3<Int32> {
            SIMD3(Int32((p.x / cell).rounded(.down)),
                  Int32((p.y / cell).rounded(.down)),
                  Int32((p.z / cell).rounded(.down)))
        }

        func slot(at q: SIMD3<Float>) -> UInt8 {
            let k = Self.key(q, cell)
            var best = Float.greatestFiniteMagnitude
            var found: Int32 = 0
            var ring: Int32 = 1
            while best == Float.greatestFiniteMagnitude && ring <= 6 {
                for dx in -ring...ring {
                    for dy in -ring...ring {
                        for dz in -ring...ring {
                            guard let b = buckets[k &+ SIMD3(dx, dy, dz)]
                            else { continue }
                            for i in b {
                                let j = Int(i)
                                let d = simd_length_squared(
                                    SIMD3(x[j], y[j], z[j]) - q)
                                if d < best { best = d; found = chain[j] }
                            }
                        }
                    }
                }
                ring += 1
            }
            return UInt8(1 + Int(found) % 60)
        }
    }

    /// 4cha and 1hho rather than all three: they are the extremes of the
    /// measurement above (110 junction triangles and 48), and
    /// `GAWPRenderTests` is already the slowest bundle in the gate.
    @Test("every three-colour junction is inside the seam band",
          arguments: ["4cha", "1hho"])
    func junctionsAreBanded(_ id: String) throws {
        let url = Self.root()
            .appendingPathComponent("fixtures/cif/\(id).cif")
        let s = try MMCIFReader().read(contentsOf: url)
        let near = NearestChain(s)
        var p = SurfaceBuilder.Parameters()
        p.voxelSize = 0.8
        let m = SurfaceBuilder.mesh(for: s, atoms: Array(0..<s.atomCount),
                                    parameters: p) { near.slot(at: $0) }
        let stride = InterleavedMesh.floatsPerVertex
        var three = 0, two = 0, one = 0
        var threeInBand = 0, threeHard = 0
        var oneHard = 0, oneInBand = 0
        var i = 0
        while i + 2 < m.indices.count {
            let v = (0..<3).map { Int(m.indices[i + $0]) }
            let c = v.map { Int(m.vertices[$0 * stride + 3]) }
            // In-band iff at least one corner names a colour across a seam.
            let banded = v.enumerated().contains { (k, idx) in
                let packed = m.vertices[idx * stride + 7]
                return Int(packed) != c[k] || packed - Float(Int(packed)) < 0.95
            }
            i += 3
            let distinct = Set(c).count
            if distinct == 3 {
                three += 1
                if banded { threeInBand += 1 } else { threeHard += 1 }
            } else if distinct == 2 { two += 1 }
            else {
                one += 1
                if banded { oneInBand += 1 } else { oneHard += 1 }
            }
        }
        _ = oneInBand
        _ = oneHard
        print("surface   \(id): \(s.chains.count) chains, "
              + "\(one + two + three) triangles, \(three) three-colour "
              + "(\(threeInBand) banded, \(threeHard) hard), \(two) "
              + "two-colour")

        // **NON-VACUOUS FIRST.** "All of them are in the band" is also true
        // of a mesh with none, and a colouring that stopped producing
        // junctions — one chain, or a slot lookup that collapsed — would
        // pass the real check below while measuring nothing.
        let floors = ["4cha": 40, "1hho": 20]
        let floor = floors[id] ?? 10
        let few = "\(id) has \(three) three-colour triangle(s) where the "
            + "measurement of 2026-12-16 found at least \(floor); the "
            + "colouring or the mesher changed and this suite is now "
            + "measuring a surface with no junctions on it"
        #expect(three >= floor, "\(few)")

        // **THE CLAIM ITSELF.** A junction triangle outside the band is a
        // knife edge at the point three chains touch.
        let hard = "\(threeHard) of \(three) three-colour triangles on "
            + "\(id) are outside the seam band — the relaxation no longer "
            + "reaches a junction from the cuts around it, so the colour "
            + "changes over one triangle instead of over "
            + "SurfaceBuilder.seamBand"
        #expect(threeHard == 0, "\(hard)")

        // **AND THE CUT STILL WORKS**, which is what makes two-colour zero.
        // A non-zero count here means triangles straddling a boundary are
        // reaching the renderer uncut, which is the staircase the cut was
        // written to remove.
        let uncut = "\(two) two-colour triangle(s) survive on \(id); the "
            + "cut divides every one of them, so any at all means it ran "
            + "on only part of the mesh"
        #expect(two == 0, "\(uncut)")

        // A junction is a rarity and must stay one: if three-colour
        // triangles ever became common, the "three colours meet at a point"
        // reasoning for leaving them uncut would no longer hold.
        let share = Double(three) / Double(max(one + two + three, 1))
        let rare = "three-colour triangles are "
            + "\(String(format: "%.2f", share * 100))% of \(id)'s mesh, "
            + "where the measurement found at most 0.14%; they are left "
            + "uncut because they are points, and a percentage this size "
            + "is a line"
        #expect(share < 0.01, "\(rare)")
    }
}
