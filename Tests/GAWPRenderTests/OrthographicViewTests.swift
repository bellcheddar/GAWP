import Testing
import Foundation
import Metal
import simd
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **`use the orthographic view`**, 2026-12-31: parallel rays, so a thing is
/// the same size near and far.
///
/// The sentence was written on 2026-12-30 and taken out the same day,
/// because it was not true: `TracedFigure` set `isOrthographic = false` on
/// its copy of the camera whatever it was handed, and the default figure —
/// with shadows — is traced. The camera's flag alone could not carry a
/// script's wish, since a figure's camera says orthographic by default and
/// the tracer had always ignored it; `statedProjection` is what the script
/// said, and every path draws it.
@Suite("a script can ask for parallel rays, and gets them on both paths")
struct OrthographicViewTests {

    private func walk(_ script: [String], from camera: Camera = Camera())
        -> (Camera, [String]) {
        var c = camera
        let said = ViewStatements.apply(script, to: &c, spheres: { _ in nil })
        return (c, said)
    }

    @Test("the statement sets the projection, whatever the camera started as")
    func stated() {
        for start in [Camera(), Camera(isOrthographic: true)] {
            let (o, said) = walk(["use the orthographic view"], from: start)
            #expect(o.isOrthographic)
            #expect(o.statedProjection == .orthographic)
            #expect(said.first?.contains("parallel rays") == true, "\(said)")
            let (p, _) = walk(["use the perspective view"], from: start)
            #expect(!p.isOrthographic)
            #expect(p.statedProjection == .perspective)
        }
    }

    /// The control. A script that says nothing leaves each path the
    /// default it had, which is why the flag alone was not enough.
    @Test("and a script that does not ask changes nothing")
    func unstated() {
        let (a, _) = walk(["turn the view 30 degrees about y"])
        #expect(a.statedProjection == nil && !a.isOrthographic)
        let (b, _) = walk(["turn the view 30 degrees about y"],
                          from: Camera(isOrthographic: true))
        #expect(b.statedProjection == nil && b.isOrthographic)
    }

    @Test("the camera does not move")
    func stays() {
        let lead = ["turn the view 30 degrees about y",
                    "zoom the view to 40 angstroms"]
        let (before, _) = walk(lead)
        let (after, _) = walk(lead + ["use the orthographic view"])
        #expect(after.target == before.target)
        #expect(after.distance == before.distance)
        #expect(after.orientation.vector == before.orientation.vector)
        #expect(after != before, "and the two cameras are not equal")
    }

    @Test("a saved view is a place: going back to one keeps the projection")
    func savedViews() {
        let (c, said) = walk([
            "save the view as start",
            "use the orthographic view",
            "turn the view 80 degrees about x",
            "use the start view",
        ])
        #expect(c.isOrthographic && c.statedProjection == .orthographic)
        #expect(said.last == "use the start view", "\(said)")
        #expect(c.orientation.vector == Camera().orientation.vector)
    }

    @Test("and a view cannot be saved under a projection's name")
    func reserved() {
        let (c, said) = walk([
            "turn the view 80 degrees about x",
            "save the view as orthographic",
            "turn the view 80 degrees about x",
            "use the orthographic view",
        ])
        #expect(said.contains { $0.contains("name of a projection") },
                "\(said)")
        // It is the projection that was used, not a view that came back.
        let (turned, _) = walk(["turn the view 80 degrees about x",
                                "turn the view 80 degrees about x"])
        #expect(c.orientation.vector == turned.orientation.vector)
        #expect(c.isOrthographic)
    }

    /// Two points the same distance off the axis, one near and one far.
    @Test("parallel rays put equal things at equal sizes; converging ones do not")
    func theGeometry() {
        var cam = Camera(target: .zero, distance: 100)
        func offset(_ z: Float) -> Float {
            let m = cam.viewProjection(aspect: 1)
            func x(_ p: SIMD3<Float>) -> Float {
                let h = m * SIMD4(p.x, p.y, p.z, 1)
                return h.x / h.w
            }
            return x(SIMD3(5, 0, z)) - x(SIMD3(0, 0, z))
        }
        cam.use(.orthographic)
        #expect(abs(offset(30) - offset(-30)) < 1e-5)
        cam.use(.perspective)
        #expect(offset(30) > offset(-30) * 1.5,
                "\(offset(30)) near, \(offset(-30)) far")
    }

    // MARK: - the tracer

    /// How many pixels each of two equal atoms covers in a traced frame:
    /// the two alpha carbons of ubiquitin furthest apart, seen at 45° to
    /// the line between them so one is well in front of the other.
    private func traced(_ projection: Camera.Projection?)
        throws -> (near: Int, far: Int)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try TracedFigureTests.structure()
        var cas: [(seq: Int, atom: Int)] = []
        for r in s.residues {
            guard let seq = r.authSeqID else { continue }
            for a in r.atoms where s.atomName(a) == "CA" {
                cas.append((seq, a))
            }
        }
        func p(_ a: Int) -> SIMD3<Float> {
            SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
        }
        var best: (Float, Int, Int) = (0, 0, 0)
        for i in cas.indices {
            for j in cas.indices where j > i {
                let d = simd_distance(p(cas[i].atom), p(cas[j].atom))
                if d > best.0 { best = (d, i, j) }
            }
        }
        let a = cas[best.1], b = cas[best.2]
        let scene = TracedFigureTests.scene([
            "load 1ubq", "hide atoms",
            "show atoms named CA in residue \(a.seq) as spheres with shadows",
            "show atoms named CA in residue \(b.seq) as spheres with shadows",
        ])
        let state = try SceneRenderer.build(scene: scene, structure: s,
                                            device: device, surfaces: .mesh,
                                            notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        let ab = simd_normalize(p(b.atom) - p(a.atom))
        var side = simd_cross(ab, SIMD3<Float>(0, 0, 1))
        if simd_length(side) < 1e-3 { side = simd_cross(ab, SIMD3(0, 1, 0)) }
        side = simd_normalize(side)
        // The figure's own camera says orthographic by default, as the
        // CLI's does — which is exactly what the tracer used to ignore.
        var camera = Camera(isOrthographic: true)
        camera.target = (p(a.atom) + p(b.atom)) / 2
        camera.distance = best.0 * 3
        camera.look(alongDirection: ab + side, across: simd_cross(ab, side))
        if let projection { camera.use(projection) }
        let frame = try TracedFigure.render(
            scene: scene, state: state, renderer: renderer, camera: camera,
            reframe: false,
            width: 480, height: 360, samples: 4, bounces: 1,
            denoise: false).frame
        let na = frame.ids.filter { $0 == UInt32(a.atom + 1) }.count
        let nb = frame.ids.filter { $0 == UInt32(b.atom + 1) }.count
        // Looking along ab + side, `a` is the nearer of the two.
        return (na, nb)
    }

    @Test("traced in the orthographic view, two equal atoms are equal")
    func tracedParallel() throws {
        guard let got = try traced(.orthographic) else { return }
        #expect(got.near > 100 && got.far > 100, "\(got)")
        let spread = abs(got.near - got.far)
        #expect(Double(spread) < 0.06 * Double(max(got.near, got.far)),
                "\(got.near) px and \(got.far) px")
    }

    /// The control, and the old behaviour: nothing stated, so the tracer
    /// draws in perspective although the camera it is handed says
    /// orthographic. If this ever comes out equal, the test above proves
    /// nothing.
    @Test("traced with nothing stated, or in perspective, the nearer is larger",
          arguments: [Camera.Projection?.none, .perspective])
    func tracedConverging(_ projection: Camera.Projection?) throws {
        guard let got = try traced(projection) else { return }
        #expect(Double(got.near) > 1.4 * Double(got.far),
                "\(got.near) px near and \(got.far) px far")
    }
}
