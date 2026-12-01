// DenoiseErrorTests.swift — a filtered frame must be NEARER the truth.
import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// **THE DENOISER IS JUDGED AGAINST THE CONVERGED IMAGE, at the sample
/// counts the viewport actually shows.**
///
/// A moving traced frame is ONE sample, filtered; a settling one is filtered
/// until `denoiseBelow`. The only test of the filter measured how much it
/// reduced the difference between neighbouring pixels at four samples, which
/// a blur satisfies by construction — and measured against a 256-sample
/// reference on 2026-12-01, the filter that test passed left a four-sample
/// frame of 1UBQ three times FURTHER from the converged image than the
/// unfiltered one (7.3 → 24.2 of 255). It was removing noise and the
/// shading together: atoms at different depths with similar normals were
/// averaged into each other, across four passes reaching thirty pixels.
///
/// So this asserts what the filter is for. At every count the viewport
/// filters at, the filtered frame's error against the reference must be
/// LOWER than the unfiltered frame's.
@Suite("the live denoiser moves a frame towards the converged image")
struct DenoiseErrorTests {

    static let width = 320, height = 240

    static func build(_ lines: [String], device: MTLDevice,
                      width: Int = DenoiseErrorTests.width,
                      height: Int = DenoiseErrorTests.height)
        throws -> (tracer: RayTracedTierC, camera: Camera) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        var spheres: [SIMD4<Float>] = []
        var indices: [UInt8] = []
        let n = state.geometry.atomCount
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: max(n * 4, 1))
        let col = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: max(n, 1))
        var all: [SIMD4<Float>] = []
        for i in 0..<n {
            let v = SIMD4(pr[i * 4], pr[i * 4 + 1], pr[i * 4 + 2], pr[i * 4 + 3])
            all.append(v)
            if state.geometry.isVisible(i) {
                spheres.append(v); indices.append(col[i])
            }
        }
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(
            positionRadius: spheres, colourIndices: indices,
            palette: PaletteTexture.indices().map {
                SIMD4($0.r, $0.g, $0.b, 1) },
            ribbon: state.ribbon)
        var camera = Camera(isOrthographic: false)
        camera.frame(points: all, aspect: Float(width) / Float(height))
        return (tracer, camera)
    }

    /// Mean absolute error over all three channels, 0…255.
    static func error(_ f: ImpostorRenderer.Frame,
                      _ ref: ImpostorRenderer.Frame) -> Double {
        var sum = 0.0
        for i in stride(from: 0, to: f.colour.count, by: 4) {
            for c in 0..<3 {
                sum += abs(Double(f.colour[i + c]) - Double(ref.colour[i + c]))
            }
        }
        return sum / Double(f.colour.count / 4 * 3)
    }

    @Test("filtered is nearer the reference than unfiltered at 1, 2 and 4 samples, and harmless at 64",
          arguments: [
            ["hide water", "show the protein as spheres"],
            ["hide water", "show the protein as cartoon",
             "colour the protein by secondary structure"],
            ["hide water", "show the protein as surface"],
          ])
    func nearerTheTruth(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let (tracer, camera) = try Self.build(lines, device: device)
        let renderer = try ImpostorRenderer(device: device)
        // A dark ground, which is the viewport's default and the harder
        // case: the figure's edge is its brightest contrast.
        let ground = SIMD3<Float>(0.05, 0.05, 0.06)
        func frame(_ samples: Int, _ denoise: Bool) throws
            -> ImpostorRenderer.Frame {
            try renderer.renderTraced(
                tracer, camera: camera, width: Self.width,
                height: Self.height, samples: samples, bounces: 2,
                denoise: denoise, background: ground)
        }
        let reference = try frame(512, false)
        for samples in [1, 2, 4] {
            let raw = Self.error(try frame(samples, false), reference)
            let filtered = Self.error(try frame(samples, true), reference)
            print(String(format: "denoise   %@ · %d spp · error %.2f raw, %.2f filtered",
                         lines.last ?? "", samples, raw, filtered))
            #expect(filtered < raw,
                    "\(lines.last ?? "") at \(samples) samples: the filtered frame is \(filtered) from the converged image and the unfiltered one \(raw), so the filter made it worse")
        }
        // **AND IT MUST NOT DAMAGE A FRAME THAT IS ALREADY CLEAN.** The
        // export asks for its 64-sample mean to be filtered, and the old
        // filter left that frame three times further from the reference
        // than it found it. The repaired one still cost a fifth, so a frame
        // at or past `denoiseBelow` is no longer filtered at all.
        let raw = Self.error(try frame(64, false), reference)
        let filtered = Self.error(try frame(64, true), reference)
        print(String(format: "denoise   %@ · 64 spp · error %.2f raw, %.2f filtered",
                     lines.last ?? "", raw, filtered))
        #expect(filtered <= raw,
                "\(lines.last ?? "") at 64 samples: filtering took the error from \(raw) to \(filtered); a clean frame must come through intact")
    }

    /// **THE SAMPLER, measured the same way.** Unfiltered frames at the
    /// counts a settling figure passes through, white noise against the
    /// low-discrepancy sequence, both against a 512-sample WHITE reference
    /// so that a biased sequence would show as an error that does not fall.
    @Test("stratified samples converge faster than white noise",
          arguments: [
            ["hide water", "show the protein as spheres"],
            ["hide water", "show the protein as cartoon",
             "colour the protein by secondary structure"],
          ])
    func sampler(_ lines: [String]) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device: this asserted NOTHING")
        try #require(device.supportsRaytracing, "no ray tracing: this asserted NOTHING")
        let (tracer, camera) = try Self.build(lines, device: device)
        let renderer = try ImpostorRenderer(device: device)
        let ground = SIMD3<Float>(0.05, 0.05, 0.06)
        func frame(_ samples: Int, _ sampler: RayTracedTierC.Sampler) throws
            -> ImpostorRenderer.Frame {
            try renderer.renderTraced(
                tracer, camera: camera, width: Self.width,
                height: Self.height, samples: samples, bounces: 2,
                background: ground, sampler: sampler)
        }
        let reference = try frame(512, .white)
        for samples in [4, 16, 64] {
            let white = Self.error(try frame(samples, .white), reference)
            let stratified = Self.error(try frame(samples, .stratified),
                                        reference)
            print(String(format: "sampler   %@ · %d spp · error %.2f white, %.2f stratified",
                         lines.last ?? "", samples, white, stratified))
            if samples == 16 || samples == 64 {
                #expect(stratified < white,
                        "\(lines.last ?? "") at \(samples) samples: \(stratified) from the reference with the sequence and \(white) with white noise")
            }
        }
    }
}
