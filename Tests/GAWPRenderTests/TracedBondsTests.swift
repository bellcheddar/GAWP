// TracedBondsTests.swift — a traced figure has its sticks.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// **A TRACED FIGURE DRAWS THE BONDS THE SCRIPT ASKED FOR.**
///
/// `RayTracedTierC.build` took spheres and a ribbon and no bonds, so every
/// traced figure was drawn without its sticks: `show the small molecules as
/// sticks with shadows` on 1ATP printed "sticks 33 bonds" and drew 33
/// unconnected dots, in the viewport and in the export. Marc, 2026-12-01:
/// *"selection of a residue on the canvas shows unconnected spheres; the
/// default is supposed to be sticks"*. It went unseen while tracing was
/// opt-in and became every figure when `with shadows` became the default.
@Suite("tier C traces the sticks")
struct TracedBondsTests {

    static func build(_ lines: [String], device: MTLDevice)
        throws -> (scene: SceneState, state: SceneGPUState) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        return (scene, state)
    }

    /// Pixels that are not the white ground.
    static func drawn(_ f: ImpostorRenderer.Frame) -> Int {
        var n = 0
        for i in stride(from: 0, to: f.colour.count, by: 4)
        where Int(f.colour[i]) + Int(f.colour[i + 1]) + Int(f.colour[i + 2])
            < 740 { n += 1 }
        return n
    }

    static let script = ["hide water", "hide the protein",
                         "show the small molecules as sticks with shadows"]

    @Test("every bond the scene holds reaches the tracer")
    func bondsAreGathered() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let (_, state) = try Self.build(Self.script, device: device)
        let held = try #require(state.bonds, "the scene built no bonds, so there is nothing to compare")
        try #require(held.bondCount > 20, "only \(held.bondCount) bonds in the scene: the script no longer draws ATP as sticks")
        let tracer = try RayTracedTierC(device: device)
        let traced = try tracer.build(from: state)
        #expect(traced.bonds == held.bondCount,
                "the scene holds \(held.bondCount) bonds and the tracer was given \(traced.bonds)")
        #expect(tracer.bondCount == held.bondCount,
                "the tracer holds \(tracer.bondCount) bonds of the scene's \(held.bondCount)")
    }

    /// **AND THEY ARE IN THE PICTURE**, which the count alone does not say:
    /// a cylinder that every ray missed would be counted and invisible, as
    /// the first traced ribbon was. The same figure is traced with its bonds
    /// and with the bond list withheld, and the sticks have to add pixels —
    /// a stick is three times as long as the sphere at either end is wide.
    @Test("the bonds add to the picture")
    func bondsAreDrawn() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let (scene, state) = try Self.build(Self.script, device: device)
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: true)
        camera.frame(points: state.visiblePoints, aspect: 4.0 / 3.0)
        let whole = try TracedFigure.render(
            scene: scene, state: state, renderer: renderer, camera: camera,
            width: 320, height: 240, samples: 8, bounces: 1, denoise: false)
        #expect(whole.bonds > 20, "the export traced \(whole.bonds) bonds")

        // The same atoms, and no bonds.
        var bare = state
        bare.bonds = nil
        let dots = try TracedFigure.render(
            scene: scene, state: bare, renderer: renderer, camera: camera,
            width: 320, height: 240, samples: 8, bounces: 1, denoise: false)
        let with = Self.drawn(whole.frame), without = Self.drawn(dots.frame)
        #expect(without > 0, "the atoms alone drew nothing, so there is nothing to compare")
        #expect(Double(with) > Double(without) * 1.5,
                "with its bonds the figure covers \(with) pixels and without them \(without); the sticks are not in the picture")
    }
}
