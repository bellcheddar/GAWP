// Picking (`RENDERER.md`, task 2.7).
//
// Picking reads the ID buffer the frame already wrote. That is the whole
// design, and it is why the acceptance criterion — exact at 2M atoms, one frame
// of latency — is met by construction rather than by optimisation:
//
//  - EXACT, because the ID buffer records which atom actually won the depth
//    test at each pixel. A ray cast against the atom list has to re-derive
//    that, and its answer can disagree with the picture at a silhouette edge
//    or through a transparent surface. Picking what you can see is the only
//    definition users accept.
//  - ONE FRAME, because the answer is already in memory when the frame lands.
//    No second pass, no BVH, nothing to rebuild when an atom moves.
//  - FREE at scale, because the cost is a texture read, not a tree walk. 2M
//    atoms cost exactly what 100 do.
//
// A lasso is the same query over a polygon instead of a point, which is why it
// comes almost for nothing — and why `RENDERER.md` pairs them in one task.

import Foundation
import Metal
import simd
import GAWPData

public extension ImpostorRenderer.Frame {

    /// The atom under a pixel, searching outwards a little.
    ///
    /// A tolerance is not a nicety: at 1-pixel precision a user must hit a
    /// silhouette exactly, and an atom one pixel wide at a far zoom is
    /// effectively unpickable. The search is nearest-first so a click between
    /// two atoms resolves to the closer one rather than to whichever the scan
    /// order reaches.
    func pick(x: Int, y: Int, tolerance: Int = 4) -> Int? {
        if let hit = atom(x: x, y: y) { return hit }
        guard tolerance > 0 else { return nil }
        for radius in 1...tolerance {
            var best: (atom: Int, d2: Int)? = nil
            for dy in -radius...radius {
                for dx in -radius...radius {
                    // Only the ring at this radius; inner rings were searched.
                    guard max(abs(dx), abs(dy)) == radius else { continue }
                    let px = x + dx, py = y + dy
                    guard px >= 0, px < width, py >= 0, py < height else { continue }
                    guard let a = atom(x: px, y: py) else { continue }
                    let d2 = dx * dx + dy * dy
                    if best == nil || d2 < best!.d2 { best = (a, d2) }
                }
            }
            if let best { return best.atom }
        }
        return nil
    }

    /// Every atom visible inside a screen-space polygon.
    ///
    /// Visible is the operative word: an atom hidden behind another is not
    /// selected, because the ID buffer only holds the winner at each pixel.
    /// That matches what a user means by lassoing what they can see, and it is
    /// a different answer from a frustum query — which would also take
    /// everything behind.
    func atoms(inLasso polygon: [SIMD2<Float>]) -> Set<Int> {
        guard polygon.count >= 3 else { return [] }
        var minX = Float.greatestFiniteMagnitude, minY = minX
        var maxX = -Float.greatestFiniteMagnitude, maxY = maxX
        for p in polygon {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let x0 = max(0, Int(minX.rounded(.down)))
        let x1 = min(width - 1, Int(maxX.rounded(.up)))
        let y0 = max(0, Int(minY.rounded(.down)))
        let y1 = min(height - 1, Int(maxY.rounded(.up)))
        guard x0 <= x1, y0 <= y1 else { return [] }

        var found = Set<Int>()
        for y in y0...y1 {
            for x in x0...x1 {
                guard let a = atom(x: x, y: y) else { continue }
                // Pixel centres, so a polygon drawn tightly around an atom
                // includes it rather than falling between samples.
                if Self.contains(polygon, SIMD2(Float(x) + 0.5, Float(y) + 0.5)) {
                    found.insert(a)
                }
            }
        }
        return found
    }

    func atoms(inRect x: Int, _ y: Int, _ w: Int, _ h: Int) -> Set<Int> {
        atoms(inLasso: [SIMD2(Float(x), Float(y)),
                        SIMD2(Float(x + w), Float(y)),
                        SIMD2(Float(x + w), Float(y + h)),
                        SIMD2(Float(x), Float(y + h))])
    }

    /// Crossing-number point-in-polygon. Handles concave outlines, which a
    /// freehand lasso always is.
    static func contains(_ polygon: [SIMD2<Float>], _ p: SIMD2<Float>) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y) {
                let t = (p.y - a.y) / (b.y - a.y)
                if p.x < a.x + t * (b.x - a.x) { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

public extension ImpostorRenderer {

    /// Picks, and resolves the hit to a residue as well as an atom. A user
    /// clicking a cartoon means the residue; clicking a stick usually means the
    /// atom, and the caller decides which it wanted.
    struct Pick: Sendable, Equatable {
        public let atom: Int
        public let residue: Int
        public let chain: String
    }

    func resolve(_ atom: Int?, in structure: Structure) -> Pick? {
        guard let atom, atom >= 0, atom < structure.atomCount else { return nil }
        let r = Int(structure.atoms.residueIndex[atom])
        return Pick(atom: atom, residue: r,
                    chain: structure.chains[structure.residues[r].chainIndex].authAsymID)
    }

    /// A lasso result as a `Selection`, so it composes with the grammar's
    /// selections and can be named by `call that X`.
    func selection(from atoms: Set<Int>, universe: Int) -> Selection {
        Selection(universe: universe, atoms: atoms)
    }
}

public extension ImpostorRenderer {

    /// **EVERY ATOM THE FRAME ON SCREEN CAN SEE INSIDE A POLYGON.**
    ///
    /// `Frame.atoms(inLasso:)` has existed since task 2.7 and the app never
    /// called it: `finishLasso` projected every residue in the structure and
    /// tested the projections against the path, so a lasso selected what was
    /// hidden, what was behind the molecule, and the waters — a loop round
    /// four residues of 1UBQ came back with residues 100 to 134 of a protein
    /// that has 76. A click, which goes through `pickLive`, had always
    /// answered correctly, so the two disagreed about what was under the
    /// same pixels.
    ///
    /// This is `pickLive` with a polygon instead of a point: the same ID
    /// buffer, the same definition of visible, read back once over the
    /// polygon's bounding box.
    ///
    /// The polygon is in DRAWABLE PIXELS, like `pickLive`'s x and y.
    func pickLive(inLasso polygon: [SIMD2<Float>]) -> Set<Int> {
        guard polygon.count >= 3, let tex = liveIDPickTexture else { return [] }
        var minX = Float.greatestFiniteMagnitude, minY = minX
        var maxX = -Float.greatestFiniteMagnitude, maxY = maxX
        for p in polygon {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let x0 = max(0, Int(minX.rounded(.down)))
        let y0 = max(0, Int(minY.rounded(.down)))
        let x1 = min(tex.width - 1, Int(maxX.rounded(.up)))
        let y1 = min(tex.height - 1, Int(maxY.rounded(.up)))
        guard x0 <= x1, y0 <= y1 else { return [] }
        let w = x1 - x0 + 1, h = y1 - y0 + 1
        var ids = [UInt32](repeating: 0, count: w * h)
        ids.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 4,
                         from: MTLRegionMake2D(x0, y0, w, h), mipmapLevel: 0)
        }
        var found = Set<Int>()
        for y in y0...y1 {
            for x in x0...x1 {
                let v = ids[(y - y0) * w + (x - x0)]
                // 0 is nothing and the sentinel is a bond, the same two
                // exclusions `pickLive` and `Frame.atom(x:y:)` make.
                guard v != 0, v != Frame.bondSentinel else { continue }
                let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                if Frame.contains(polygon, p) { found.insert(Int(v) - 1) }
            }
        }
        return found
    }
}

public extension ImpostorRenderer {

    /// **WHERE THE FIGURE IS, ACCORDING TO THE PICTURE.**
    ///
    /// The average position of every pixel the live pass says has an atom on
    /// it, in drawable pixels, with the count behind it.
    ///
    /// For `--interactiontest`'s framing check, and deliberately read from
    /// the ID buffer rather than computed from the camera: a check that
    /// projected the target with the same matrix the renderer used would
    /// agree with itself whatever the matrix said. This is the picture's own
    /// answer to "where did the molecule end up".
    ///
    /// One readback of the whole buffer, which is 2 MB at the default window
    /// and is why this is an instrument and not something the app calls.
    func liveAtomCentroid() -> (x: Double, y: Double, count: Int)? {
        guard let tex = liveIDPickTexture, tex.width > 0, tex.height > 0
        else { return nil }
        let w = tex.width, h = tex.height
        var ids = [UInt32](repeating: 0, count: w * h)
        ids.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 4,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        var sx = 0.0, sy = 0.0, n = 0
        for y in 0..<h {
            let row = y * w
            for x in 0..<w {
                let v = ids[row + x]
                guard v != 0, v != Frame.bondSentinel else { continue }
                sx += Double(x); sy += Double(y); n += 1
            }
        }
        guard n > 0 else { return nil }
        return (sx / Double(n), sy / Double(n), n)
    }
}
