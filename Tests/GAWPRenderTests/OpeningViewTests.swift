import Foundation
import simd
import Testing
import GAWPData
@testable import GAWPRender

/// **THE QUESTION NOBODY HAD ASKED OF `Camera.orient`: is it the broadest
/// face?** It is described as the widest direction across the screen and
/// the thinnest toward the viewer. Until 2027-01-01 it was neither, for
/// any structure with no known way up, and the whole suite was green
/// both before the correction and after it — nothing here looked.
///
/// These ask it of the CAMERA, through the orientation it ends with, on
/// the structures the defect was measured on (BENCHMARKS.md, that date:
/// for 1ATP 151 Å² along the axis it called widest, and 196 along y).
@Suite("a structure opens on its broadest face")
struct OpeningViewTests {

    private func atoms(_ name: String) throws -> [SIMD3<Float>] {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
        return (0..<s.atomCount).map {
            SIMD3(s.atoms.x[$0], s.atoms.y[$0], s.atoms.z[$0])
        }
    }

    private func spread(_ points: [SIMD3<Float>], _ d: SIMD3<Float>,
                        _ e: SIMD3<Float>) -> Double {
        var c = SIMD3<Double>.zero
        for p in points { c += SIMD3<Double>(p) }
        c /= Double(points.count)
        var t = 0.0
        for p in points {
            let q = SIMD3<Double>(p) - c
            t += simd_dot(q, SIMD3<Double>(d)) * simd_dot(q, SIMD3<Double>(e))
        }
        return t / Double(points.count)
    }

    @Test("across is the widest direction there is, and toward the viewer the thinnest",
          arguments: ["1atp.cif", "1bna.cif", "1crn.cif", "1hho.cif"])
    func broadest(_ name: String) throws {
        let points = try atoms(name)
        var camera = Camera()
        camera.orient(points)
        let m = simd_float3x3(camera.orientation)
        let right = m.columns.0, up = m.columns.1, toward = m.columns.2
        let across = spread(points, right, right)
        let tall = spread(points, up, up)
        let deep = spread(points, toward, toward)
        #expect(across >= tall && tall >= deep,
                "\(name): \(across), \(tall), \(deep)")
        // Nothing left between the screen's two directions.
        let left = abs(spread(points, right, up))
        #expect(left < 1e-3 * across,
                "\(name): \(left) Å² left between across and up, of \(across)")
        // And no plain coordinate axis is wider than across — the form
        // the defect was first seen in.
        for axis in [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)] {
            let along = spread(points, axis, axis)
            #expect(along <= across * 1.0001,
                    "\(name): \(along) Å² along \(axis), \(across) across")
        }
    }

    @Test("an up that is known is kept, and across is the widest square to it")
    func hinted() throws {
        let points = try atoms("1atp.cif")
        let hint = simd_normalize(SIMD3<Float>(0.2, 1, -0.3))
        var camera = Camera()
        camera.orient(points, up: hint)
        let m = simd_float3x3(camera.orientation)
        #expect(simd_length(m.columns.1 - hint) < 1e-4, "\(m.columns.1)")
        let across = spread(points, m.columns.0, m.columns.0)
        for step in 1..<36 {
            let q = simd_quatf(angle: Float(step) * .pi / 36, axis: hint)
            let d = q.act(m.columns.0)
            #expect(spread(points, d, d) <= across * 1.0001)
        }
    }

    @Test("too few points leave the view where it was")
    func few() {
        var camera = Camera()
        let before = camera.orientation
        camera.orient([.zero, SIMD3(1, 0, 0)])
        #expect(camera.orientation == before)
    }
}
