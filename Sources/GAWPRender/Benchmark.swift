// Benchmark harness (`RENDERER.md` §9, task 2.16).
//
// The §9 table is a set of claims, and gate G2 turns on the first of them:
// impostor raster of 2M atoms in ~1.5 ms. This measures that line on the
// actual host rather than trusting it.
//
// What it measures and what it does not, stated because the difference matters
// for reading the number: this is GPU time for the render pass, taken from the
// command buffer's own GPU timestamps. It excludes presentation, compositing,
// SSAO and the UI — which is exactly right for isolating the §9 raster line,
// and wrong for claiming an end-to-end frame rate. A real 120 Hz claim needs
// the display path and is Phase 2's task 2.1.

import Foundation
import Metal
import simd
import GAWPData

public struct RenderBenchmark {

    public struct Result: Sendable {
        public let label: String
        public let atomCount: Int
        public let width: Int, height: Int
        public let frames: Int
        public let medianMilliseconds: Double
        public let p95Milliseconds: Double
        public let minMilliseconds: Double
        /// Frames per second implied by the median GPU time for this pass
        /// alone. Not a frame rate — see the note above.
        public var impliedHz: Double {
            medianMilliseconds > 0 ? 1000 / medianMilliseconds : 0
        }
        public var atomsPerMillisecond: Double {
            medianMilliseconds > 0 ? Double(atomCount) / medianMilliseconds : 0
        }

        public var line: String {
            String(format: "%@  %d atoms @ %dx%d  median %.2f ms  p95 %.2f ms  "
                   + "min %.2f ms  (%.0f Hz for this pass, %.0fk atoms/ms)",
                   label, atomCount, width, height, medianMilliseconds,
                   p95Milliseconds, minMilliseconds, impliedHz,
                   atomsPerMillisecond / 1000)
        }
    }

    /// A synthetic assembly at protein-like packing density.
    ///
    /// Density matters more than count: impostor cost is dominated by overdraw,
    /// so a sparse cloud of 2M atoms would measure something easier than a real
    /// assembly. Heavy atoms in a protein run about 0.05 per Å³, which puts 2M
    /// atoms in a sphere of roughly 210 Å radius — the scale of a viral capsid,
    /// which is the case §9 is budgeting for.
    ///
    /// Atoms are emitted in spatially coherent runs rather than at random,
    /// because a real file lists them along chains and that ordering is what
    /// the depth test actually sees.
    public static func syntheticAssembly(atoms n: Int, radius: Float? = nil)
        -> [(SIMD3<Float>, Float)] {
        let density: Float = 0.05                        // heavy atoms per Å³
        let r = radius ?? pow(3 * Float(n) / (density * 4 * .pi), 1.0 / 3.0)
        var out = [(SIMD3<Float>, Float)]()
        out.reserveCapacity(n)

        // Deterministic, so a benchmark is comparable run to run.
        var state: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Float {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Float(state % 1_000_000) / 1_000_000
        }

        // Chain-like walks: start somewhere in the sphere and take 3.8 Å steps,
        // which is the Cα–Cα spacing and so gives realistic local packing.
        var placed = 0
        while placed < n {
            var p = SIMD3<Float>(rnd() * 2 - 1, rnd() * 2 - 1, rnd() * 2 - 1) * r
            if simd_length(p) > r { p = p / simd_length(p) * r * 0.95 }
            var dir = simd_normalize(SIMD3<Float>(rnd() * 2 - 1, rnd() * 2 - 1,
                                                  rnd() * 2 - 1) + 1e-5)
            let runLength = min(n - placed, 300)
            for _ in 0..<runLength {
                out.append((p, 1.7))
                placed += 1
                // Gentle turning, then reflect back inside if the walk escapes.
                dir = simd_normalize(dir + SIMD3(rnd() - 0.5, rnd() - 0.5,
                                                 rnd() - 0.5) * 0.4)
                p += dir * 3.8
                if simd_length(p) > r { dir = -dir; p += dir * 7.6 }
            }
        }
        return out
    }

    /// A hollow shell, which is the geometry §9 actually names: "capsid =
    /// 35k atoms x 60 instances". A capsid is a shell, not a ball, and the
    /// difference is not cosmetic — impostor cost is dominated by overdraw, and
    /// a filled sphere stacks far more atoms behind each pixel than a shell
    /// does. Measuring only the filled case understates the architecture.
    public static func syntheticShell(atoms n: Int, radius: Float = 300,
                                      thickness: Float = 25)
        -> [(SIMD3<Float>, Float)] {
        var out = [(SIMD3<Float>, Float)]()
        out.reserveCapacity(n)
        var state: UInt64 = 0xD1B54A32D192ED03
        func rnd() -> Float {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Float(state % 1_000_000) / 1_000_000
        }
        var placed = 0
        while placed < n {
            // A point on the sphere, then a short chain walk within the shell.
            let z = rnd() * 2 - 1
            let t = rnd() * 2 * Float.pi
            let r2 = max(0, 1 - z * z).squareRoot()
            var p = SIMD3<Float>(cos(t) * r2, sin(t) * r2, z)
                * (radius - rnd() * thickness)
            var dir = simd_normalize(simd_cross(p, SIMD3<Float>(0, 0, 1)) + 1e-4)
            let run = min(n - placed, 300)
            for _ in 0..<run {
                out.append((p, 1.7))
                placed += 1
                dir = simd_normalize(dir + SIMD3(rnd() - 0.5, rnd() - 0.5,
                                                 rnd() - 0.5) * 0.4)
                p += dir * 3.8
                // Keep the walk inside the shell.
                let d = simd_length(p)
                if d > radius || d < radius - thickness {
                    p = p / d * (radius - thickness * 0.5)
                    dir = simd_normalize(simd_cross(p, dir) + 1e-4)
                }
            }
        }
        return out
    }

    /// Times the impostor raster pass. `warmup` frames are discarded, because
    /// the first frame pays shader specialisation and texture allocation.
    public static func impostorRaster(atoms n: Int, width: Int = 1920,
                                      height: Int = 1080, frames: Int = 30,
                                      warmup: Int = 5,
                                      label: String = "impostor raster",
                                      shell: Bool = false)
        throws -> Result {
        let renderer = try ImpostorRenderer()
        let geometry = try GPUGeometry(device: renderer.device, atomCount: n)
        let cloud = shell ? syntheticShell(atoms: n) : syntheticAssembly(atoms: n)

        let p = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        var colours = [UInt8](repeating: 0, count: n)
        for i in 0..<n { colours[i] = UInt8(1 + (i % 60)) }
        geometry.write(colourIndices: colours)
        geometry.write(visible: [Bool](repeating: true, count: n))

        let bounds = Camera.boundingSphere(cloud.map {
            SIMD4($0.0.x, $0.0.y, $0.0.z, $0.1)
        })
        var camera = Camera(isOrthographic: false)
        camera.frame(centre: bounds.centre, radius: bounds.radius)

        var samples: [Double] = []
        samples.reserveCapacity(frames)
        for i in 0..<(frames + warmup) {
            // Rotate a little each frame so nothing can be cached across frames.
            camera.orbit(dx: 0.01, dy: 0.005)
            let ms = try renderer.timedRender(geometry: geometry, camera: camera,
                                              width: width, height: height)
            if i >= warmup { samples.append(ms) }
        }
        samples.sort()
        func pick(_ q: Double) -> Double {
            samples.isEmpty ? 0
                : samples[min(samples.count - 1, Int(q * Double(samples.count)))]
        }
        return Result(label: label, atomCount: n, width: width, height: height,
                      frames: samples.count,
                      medianMilliseconds: pick(0.5),
                      p95Milliseconds: pick(0.95),
                      minMilliseconds: samples.first ?? 0)
    }
}

public extension RenderBenchmark {

    /// The §1.1 case stated literally: "a 2M-atom capsid is 35k atoms × 60
    /// instances at the cost of one copy of geometry." This measures the raster
    /// cost of that, so the instanced path can be compared against drawing the
    /// same 2.1M atoms as duplicated coordinates.
    static func instancedAssembly(subunitAtoms: Int = 35_000, copies: Int = 60,
                                  width: Int = 1920, height: Int = 1080,
                                  frames: Int = 30, warmup: Int = 5) throws
        -> (result: Result, geometryBytes: Int, duplicatedBytes: Int) {
        let renderer = try ImpostorRenderer()
        let geometry = try GPUGeometry(device: renderer.device,
                                       atomCount: subunitAtoms)
        // One subunit, as a shell section so the copies tile a sphere.
        let cloud = syntheticShell(atoms: subunitAtoms, radius: 300, thickness: 25)
        let p = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: subunitAtoms * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        geometry.write(colourIndices: (0..<subunitAtoms).map { UInt8(1 + $0 % 60) })
        geometry.write(visible: [Bool](repeating: true, count: subunitAtoms))

        var ops: [AssemblyInstance] = [AssemblyExpander.identity()]
        let golden = Float.pi * (3 - Float(5.0.squareRoot()))
        for k in 1..<copies {
            let y = 1 - 2 * Float(k) / Float(max(copies - 1, 1))
            let rad = max(0, 1 - y * y).squareRoot()
            let theta = golden * Float(k)
            let axis = simd_normalize(SIMD3<Float>(cos(theta) * rad, y,
                                                   sin(theta) * rad)
                                      + SIMD3(1e-4, 0, 0))
            let q = simd_quatf(angle: Float(k) * 0.105 + 0.4, axis: axis)
            ops.append(AssemblyInstance(
                transform: Transform(quaternion: (w: Double(q.real),
                                                  x: Double(q.imag.x),
                                                  y: Double(q.imag.y),
                                                  z: Double(q.imag.z))),
                asymIDs: ["A"], provenance: "assembly 1 op \(k + 1)"))
        }
        let instances = try InstanceTransforms(device: renderer.device,
                                               instances: ops)

        var camera = Camera(isOrthographic: false)
        camera.frame(centre: .zero, radius: 340)

        var samples: [Double] = []
        for i in 0..<(frames + warmup) {
            camera.orbit(dx: 0.01, dy: 0.005)
            let ms = try renderer.renderTimed(geometry: geometry, bonds: nil,
                                              ribbon: nil, instances: instances,
                                              camera: camera,
                                              width: width, height: height)
            if i >= warmup { samples.append(ms) }
        }
        samples.sort()
        func pick(_ q: Double) -> Double {
            samples.isEmpty ? 0
                : samples[min(samples.count - 1, Int(q * Double(samples.count)))]
        }
        let result = Result(
            label: "instanced \(copies)x", atomCount: subunitAtoms * copies,
            width: width, height: height, frames: samples.count,
            medianMilliseconds: pick(0.5), p95Milliseconds: pick(0.95),
            minMilliseconds: samples.first ?? 0)
        return (result,
                geometry.residentBytes + instances.residentBytes,
                GPUGeometry.projectedBytes(atoms: subunitAtoms * copies))
    }
}

public extension ImpostorRenderer {
    /// Renders once and returns the GPU time for the pass in milliseconds,
    /// from the command buffer's own timestamps rather than wall clock — wall
    /// clock here would include the CPU's encode and the readback.
    func timedRender(geometry: GPUGeometry, camera: Camera,
                     width: Int, height: Int) throws -> Double {
        let frame = try renderTimed(geometry: geometry, camera: camera,
                                    width: width, height: height)
        return frame
    }
}
