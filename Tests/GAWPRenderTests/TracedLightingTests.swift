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

/// **A BURIED POINT IS DARKER THAN AN EXPOSED ONE.**
///
/// Marc, on 1.53: *"looks like the old rastered version, flat and no
/// depth"*. The camera-fixed rig that shipped in it had been judged by mean
/// brightness, which had gone from 23 to 118 and was reported as the fix.
/// Brightness is not what a traced figure is for. The first rig summed to
/// 1.7 on an open face and clipped, and gave a cavity the same unshadowed
/// fill and the same ambient floor as a face, so on 1ATP the spread of luma
/// relative to its mean had fallen from 0.55 to 0.70 in 1.52 to 0.25 on a
/// surface.
///
/// This asks the question directly, on geometry where the answer is not in
/// doubt: one sphere seen face on, alone, and the same sphere at the bottom
/// of a well of sixteen others that stand between it and the sky and the key
/// without standing between it and the eye.
@Suite("a traced cavity is darker than a traced face")
struct TracedDepthTests {

    static let side = 96

    static func centreBrightness(cupped: Bool) throws -> Double {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        var spheres: [SIMD4<Float>] = [SIMD4(0, 0, 0, 1.6)]
        if cupped {
            // Two rings of eight, standing towards the eye: a well about
            // 2.4 Å across and 5 Å deep with the sphere at the bottom.
            for z in [Float(2.6), 5.0] {
                for k in 0..<8 {
                    let a = Float(k) * .pi / 4
                    spheres.append(SIMD4(3.4 * cos(a), 3.4 * sin(a), z, 2.2))
                }
            }
        }
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(positionRadius: spheres,
                         colourIndices: [UInt8](repeating: 1,
                                                count: spheres.count))
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: false)
        // Framed on the middle sphere in both, so the same pixels are it.
        camera.frame(centre: .zero, radius: 5)
        let f = try renderer.renderTraced(
            tracer, camera: camera, width: side, height: side,
            samples: 128, bounces: 2, background: SIMD3(0, 0, 0))
        // The few pixels at the very middle: the top of the middle sphere.
        var sum = 0.0, n = 0.0
        for y in (side / 2 - 2)..<(side / 2 + 2) {
            for x in (side / 2 - 2)..<(side / 2 + 2) {
                let i = (y * side + x) * 4
                sum += Double(f.colour[i]) + Double(f.colour[i + 1])
                    + Double(f.colour[i + 2])
                n += 3
            }
        }
        return sum / n
    }

    @Test("the bottom of a cup is under a third as bright as the same sphere in the open")
    func cupIsDark() throws {
        let open = try Self.centreBrightness(cupped: false)
        let cup = try Self.centreBrightness(cupped: true)
        print(String(format: "depth     a sphere in the open %.0f of 255, at the bottom of a cup %.0f", open, cup))
        #expect(open > 120,
                "a sphere in the open is \(open) of 255 at its middle, which is too dark to call lit")
        #expect(open < 250,
                "a sphere in the open is \(open) of 255 at its middle: the rig is clipping, and a clipped face has no shading left in it")
        #expect(cup < open * 0.3,
                "the bottom of a cup is \(cup) of 255 and the same sphere in the open \(open); occlusion is not darkening it enough to read as depth")
        #expect(cup > 8,
                "the bottom of a cup is \(cup) of 255: black, where it should be dark")
    }
}
