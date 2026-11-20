import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPStyle

/// A SELECTED ATOM WEARS A RIM, AND AN UNSELECTED ONE DOES NOT.
///
/// The halo is one pass: the vertex stage grows a selected atom's radius by
/// 1.22 and the fragment stage solves the same quadratic against the true
/// radius, painting the difference. A larger radius always gives a larger
/// discriminant, so "outside the atom, inside its shell" is exact and has no
/// tolerance to tune.
///
/// Emissive on purpose — a halo that takes the scene's lighting goes dark on
/// the shadowed side of an atom and stops reading as a selection, which is the
/// one thing it has to do.
@Suite("Selection halo")
struct SelectionHaloTests {

    /// The halo's colour, as the fragment stage writes it. BGRA on readback.
    static let halo = (b: 255, g: 217, r: 64)

    static func isHalo(_ f: ImpostorRenderer.Frame, _ x: Int, _ y: Int) -> Bool {
        let i = (y * f.width + x) * 4
        guard i + 3 < f.colour.count else { return false }
        let b = Int(f.colour[i]), g = Int(f.colour[i + 1]), r = Int(f.colour[i + 2])
        return abs(b - halo.b) <= 6 && abs(g - halo.g) <= 6 && abs(r - halo.r) <= 6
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
        #expect(haloPixels == 0, "\(haloPixels) halo pixels with nothing selected")
    }

    @Test("the selected atom gains a rim and its neighbours do not")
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
        #expect((haloByAtom[1] ?? 0) > 0, "the selected atom has no rim")
        for other in 0..<n where other != 1 {
            #expect((haloByAtom[other] ?? 0) == 0,
                    "atom \(other) has \(haloByAtom[other] ?? 0) halo pixels")
        }
    }

    /// THE RIM IS OUTSIDE THE ATOM, not painted over it. If the halo covered
    /// the atom the selection would hide what it selected, which is the
    /// failure mode a thickness this small is meant to avoid.
    @Test("the rim sits outside the atom, leaving its centre alone")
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
                "the halo covered the atom's centre")
        // And the outermost pixels it claims are halo.
        let edge = try #require(xs.first)
        #expect(Self.isHalo(f, edge, y),
                "the selected atom's outer edge is not halo")
    }
}
