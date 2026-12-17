import Testing
import Foundation
import Metal
import simd
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **THE BOX HAS TO BE INSIDE THE FRAME.**
///
/// `show the unit cell` drew a correct box that ran off all four edges of
/// the window, because every camera framed `visiblePoints` and that is
/// atoms. A 40 Å cell around a 20 Å protein does not fit in a frame chosen
/// for the protein. Three separate paths frame the same picture — the
/// CLI, the app's offscreen exports, and the app's live viewport — and the
/// first fix reached two of them; the real window was photographed before
/// and after to find that out.
///
/// `framingPoints` is the extent. `visiblePoints` stays the atoms, because
/// `Camera.orient` reads it to choose a view DIRECTION and a cell is
/// axis-aligned: orienting on it would spin the molecule to suit the
/// crystal rather than the reader.
@Suite("the cell box is inside the frame")
struct CellFramingTests {
    private func structure(_ name: String) throws -> Structure {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    private func built(_ lines: [String], _ name: String)
        throws -> SceneGPUState? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure(name)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        return try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
    }

    @Test("without the cell the extent is exactly the atoms")
    func noCell() throws {
        guard let st = try built(["show the protein as cartoon"], "1crn")
        else { return }
        #expect(st.framingPoints.count == st.visiblePoints.count)
    }

    @Test("with the cell the extent gains eight corners and the atoms do not")
    func withCell() throws {
        guard let st = try built(["show the protein as cartoon",
                                  "show the unit cell"], "1crn")
        else { return }
        #expect(st.framingPoints.count == st.visiblePoints.count + 8,
                "the eight corners must join the extent")
    }

    /// **THE POSITIVE CONTROL.** Counting eight extra points proves they
    /// were appended, not that they are far enough out to change a frame:
    /// eight copies of the origin would pass that. 1CRN's cell is 40.96 Å
    /// against a protein that spans about 27 Å, so the extent must be
    /// measurably wider than the atoms alone.
    @Test("the extent is actually wider than the atoms")
    func widerThanTheAtoms() throws {
        guard let st = try built(["show the protein as cartoon",
                                  "show the unit cell"], "1crn")
        else { return }
        func span(_ ps: [SIMD4<Float>]) -> Float {
            guard let f = ps.first else { return 0 }
            var lo = SIMD3(f.x, f.y, f.z), hi = lo
            for p in ps {
                lo = simd_min(lo, SIMD3(p.x, p.y, p.z))
                hi = simd_max(hi, SIMD3(p.x, p.y, p.z))
            }
            return (hi - lo).max()
        }
        let atoms = span(st.visiblePoints)
        let all = span(st.framingPoints)
        #expect(all > atoms + 5,
                "extent \(all) against atoms \(atoms); the corners are in the list but not outside the molecule")
        #expect(all >= 40, "the longest cell edge is 40.96 Å: \(all)")
    }

    /// **AND HIDING IT PUTS THE FRAME BACK.** A decoration that cannot be
    /// turned off leaves every later figure framed for a box that is no
    /// longer drawn.
    @Test("hiding the cell returns the extent to the atoms")
    func hidden() throws {
        guard let st = try built(["show the protein as cartoon",
                                  "show the unit cell",
                                  "hide the unit cell"], "1crn")
        else { return }
        #expect(st.framingPoints.count == st.visiblePoints.count)
    }
}
