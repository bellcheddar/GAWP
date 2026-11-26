import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPStyle

/// A SELECTED ATOM IS OUTLINED, AND AN UNSELECTED ONE IS NOT.
///
/// **THESE TESTS OUTLIVED WHAT THEY WERE WRITTEN FOR, which is the best
/// thing that can be said about a test.** They were written for a rim: the
/// vertex stage grew a selected atom by 1.22 and the fragment stage painted
/// the shell between the two radii in a fixed cyan. That marked ATOMS, so a
/// residue drawn as a cartoon lit nothing, and it moved the geometry to show
/// a UI state.
///
/// On 2026-11-26 the selection became a screen-space outline in Mol*'s own
/// colours — see `MarkingPass.swift`. Every assertion below survived the
/// change with only the colour altered, because each one asks about the
/// PICTURE rather than about the mechanism: nothing selected draws nothing,
/// the selected atom is marked and its neighbours are not, and the band
/// straddles the silhouette instead of covering what it marks.
@Suite("Selection outline")
struct SelectionHaloTests {

    /// Mol*'s `highlightEdgeColor`, and the brighter inner half of the band
    /// (`× innerEdgeFactor`, clamped). BGRA on readback.
    static let outer = (b: 107, g: 48, r: 200)
    static let inner = (b: 161, g: 72, r: 255)

    static func isHalo(_ f: ImpostorRenderer.Frame, _ x: Int, _ y: Int) -> Bool {
        let i = (y * f.width + x) * 4
        guard i + 3 < f.colour.count else { return false }
        let b = Int(f.colour[i]), g = Int(f.colour[i + 1]), r = Int(f.colour[i + 2])
        func near(_ c: (b: Int, g: Int, r: Int)) -> Bool {
            abs(b - c.b) <= 6 && abs(g - c.g) <= 6 && abs(r - c.r) <= 6
        }
        return near(outer) || near(inner)
    }

    /// Three atoms in a row, so a selected one sits beside unselected ones and
    /// the halo cannot be confused with a background or an edge effect.
    static func row(_ r: ImpostorRenderer, radius: Float = 1.6,
                    spacing: Float = 8) throws -> (GPUGeometry, Camera, Int) {
        let n = 3
        let g = try GPUGeometry(device: r.device, atomCount: n)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        let span = Float(n - 1) * spacing
        for i in 0..<n {
            p[i * 4] = Float(i) * spacing - span / 2
            p[i * 4 + 1] = 0; p[i * 4 + 2] = 0; p[i * 4 + 3] = radius
        }
        // A mid grey, so the halo's cyan cannot be mistaken for the atom.
        g.write(colourIndices: [UInt8](repeating: 0, count: n))
        g.write(visible: [Bool](repeating: true, count: n))
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: span / 2 + radius * 2, padding: 0.1)
        return (g, cam, n)
    }

    @Test("nothing selected draws no halo anywhere")
    func emptySelectionIsNoHalo() throws {
        let r = try ImpostorRenderer()
        let (g, cam, _) = try Self.row(r)
        g.write(selected: [false, false, false])
        let size = 300
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)
        var haloPixels = 0
        for y in 0..<size where y % 3 == 0 {
            for x in 0..<size where Self.isHalo(f, x, y) { haloPixels += 1 }
        }
        #expect(haloPixels == 0, "\(haloPixels) outline pixels with nothing selected")
    }

    @Test("the selected atom is outlined and its neighbours are not")
    func onlySelectedGainsARim() throws {
        let r = try ImpostorRenderer()
        let (g, cam, n) = try Self.row(r)
        // The middle atom only.
        g.write(selectedIndices: [1])
        let size = 300
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // Scan the centre row and attribute every halo pixel to the atom it
        // touches, by reading the id buffer at the same pixel.
        let y = size / 2
        var haloByAtom: [Int: Int] = [:]
        for x in 0..<size where Self.isHalo(f, x, y) {
            let id = Int(f.ids[y * size + x])
            haloByAtom[id - 1, default: 0] += 1
        }
        #expect((haloByAtom[1] ?? 0) > 0, "the selected atom has no outline on it")
        for other in 0..<n where other != 1 {
            #expect((haloByAtom[other] ?? 0) == 0,
                    "atom \(other) has \(haloByAtom[other] ?? 0) outline pixels on it")
        }
    }

    /// THE BAND STRADDLES THE SILHOUETTE, not the whole atom. If the
    /// outline covered what it marks the selection would hide the thing
    /// selected, which is the failure mode a one-pixel band avoids — and
    /// why only the atom's own EDGE pixels take the brighter inner colour.
    @Test("the outline sits on the silhouette, leaving the centre alone")
    func rimIsOutsideNotOver() throws {
        let r = try ImpostorRenderer()
        let (g, cam, _) = try Self.row(r)
        g.write(selectedIndices: [1])
        let size = 300
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)
        let y = size / 2
        let xs = (0..<size).filter { Int(f.ids[y * size + $0]) == 2 }
        let mid = try #require(xs.isEmpty ? nil : xs[xs.count / 2])
        // Dead centre of the selected atom is the atom, not the halo.
        #expect(!Self.isHalo(f, mid, y),
                "the outline covered the atom's centre")
        // And the outermost pixels it claims are halo.
        let edge = try #require(xs.first)
        #expect(Self.isHalo(f, edge, y),
                "the selected atom's own silhouette pixel is not outlined")
    }
}
