// TracedLightingTests.swift — the tracer's light belongs to the camera.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPStyle

/// **A TRACED FIGURE IS LIT THE SAME FROM EVERY SIDE, AND ON EVERY GROUND.**
///
/// Marc, on 1.52: *"the lighting seems inconsistent and seems to change on
/// rotation, light in some orientations and darker looking in others, but
/// overall the scene is too dark."* Both halves were in `RayTracedTierC`:
/// the key light was a fixed WORLD direction while the rasteriser lights in
/// view space, and a bounce that left the molecule collected the BACKGROUND
/// colour, so on the dark ground there was no ambient light at all.
///
/// A sphere at the camera's target is the same picture from any direction,
/// so any difference between two views of it is the light having stayed
/// behind.
@Suite("the tracer's light is fixed to the camera, and is not the ground")
struct TracedLightingTests {

    static let side = 96

    static func frame(orientation: simd_quatf,
                      ground: SIMD3<Float>) throws -> ImpostorRenderer.Frame {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(positionRadius: [SIMD4(0, 0, 0, 1.6)],
                         colourIndices: [1])
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: false)
        camera.frame(centre: .zero, radius: 1.6)
        camera.orientation = orientation
        return try renderer.renderTraced(
            tracer, camera: camera, width: side, height: side,
            samples: 64, bounces: 2, background: ground)
    }

    /// Mean brightness over the middle of the sphere, clear of its edge.
    static func brightness(_ f: ImpostorRenderer.Frame) -> Double {
        var sum = 0.0, n = 0.0
        for y in (side * 3 / 8)..<(side * 5 / 8) {
            for x in (side * 3 / 8)..<(side * 5 / 8) {
                let i = (y * side + x) * 4
                sum += Double(f.colour[i]) + Double(f.colour[i + 1])
                    + Double(f.colour[i + 2])
                n += 3
            }
        }
        return sum / n
    }

    @Test("a sphere looks the same from every side",
          arguments: [
            simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 1, 0)),
            simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0)),
            simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)),
            simd_quatf(angle: 2.1,
                       axis: simd_normalize(SIMD3<Float>(0.5, -0.3, 0.8))),
          ])
    func sameFromEverySide(_ q: simd_quatf) throws {
        let ground = SIMD3<Float>(0.05, 0.05, 0.06)
        let front = try Self.frame(
            orientation: simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)),
            ground: ground)
        let turned = try Self.frame(orientation: q, ground: ground)
        var sum = 0.0
        for i in stride(from: 0, to: front.colour.count, by: 4) {
            for c in 0..<3 {
                sum += abs(Double(front.colour[i + c])
                           - Double(turned.colour[i + c]))
            }
        }
        let difference = sum / Double(front.colour.count / 4 * 3)
        #expect(difference < 1.0,
                "the same sphere differs by \(difference) of 255 per channel between two views; the light did not turn with the camera")
    }

    /// The ground is behind the figure. It is not what lights it.
    @Test("a sphere is as bright on a dark ground as on a white one")
    func groundIsNotTheSky() throws {
        let q = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        let dark = Self.brightness(try Self.frame(
            orientation: q, ground: SIMD3(0, 0, 0)))
        let light = Self.brightness(try Self.frame(
            orientation: q, ground: SIMD3(1, 1, 1)))
        #expect(dark > 60, "the middle of a lit sphere is \(dark) of 255 on a dark ground")
        #expect(abs(dark - light) < 2,
                "the sphere is \(dark) of 255 on a black ground and \(light) on a white one; the ground is lighting the figure")
    }
}
