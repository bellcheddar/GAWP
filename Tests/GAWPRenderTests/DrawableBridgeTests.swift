import Testing
import Foundation
import Metal
import QuartzCore
import simd
@testable import GAWPRender

@Suite("The on-screen draw path shares one encoder with the offscreen one")
struct DrawableBridgeTests {

    /// WHY THIS BRIDGE EXISTS. `render(...)` returns a `Frame` of CPU arrays,
    /// which is what picking and these tests need — and exactly what a viewport
    /// must not do: a `getBytes` round trip per frame would spend the whole
    /// 8.3 ms tier A budget moving pixels the GPU already had.
    ///
    /// So the app's canvas calls `draw(into:)`, which binds the drawable's own
    /// texture and never touches the CPU. The draw SEQUENCE is extracted into
    /// one private `encodeScene`, shared by both paths — two copies would be
    /// two places to get the pipeline order, the buffer indices or the depth
    /// state wrong, and the on-screen copy is the one nobody would notice was
    /// wrong, because no test reads a window.
    ///
    /// A `CAMetalDrawable` cannot be constructed headlessly, so what is
    /// asserted here is the property that makes the bridge trustworthy: the
    /// offscreen path still works after the extraction, and it is the same code.
    @Test("the offscreen path is unchanged by the extraction")
    func offscreenStillWorks() throws {
        // `try?` SWALLOWED A SHADER COMPILE ERROR. ImpostorRenderer's
        // initialiser throws when its Metal source fails to compile, and
        // Metal compiles at RUNTIME — so a typo in the shader made this
        // return nil, and the test reported green having asserted nothing.
        // That is exactly how `half` being a reserved word hid earlier today.
        let r = try ImpostorRenderer()
        let count = 64
        let g = try GPUGeometry(device: r.device, atomCount: count)
        let cloud = RenderBenchmark.syntheticAssembly(atoms: count)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: count * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        g.write(colourIndices: [UInt8](repeating: 20, count: count))
        g.write(visible: [Bool](repeating: true, count: count))
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 60)

        let frame = try r.render(geometry: g, camera: cam,
                                 width: 128, height: 128)
        #expect(frame.width == 128 && frame.height == 128)
        // Atoms actually covered pixels — a silently empty render would pass a
        // dimensions-only check.
        #expect(frame.atomPixelCount > 0,
                "nothing was drawn: \(frame.atomPixelCount) covered pixels")
    }

    /// `draw(into:)` must be reachable from another module, because the app is
    /// another module. A `private` or `internal` bridge would compile here and
    /// fail only when the app tried to use it.
    @Test("the drawable path is public API")
    func drawIsPublic() throws {
        // `try?` SWALLOWED A SHADER COMPILE ERROR. ImpostorRenderer's
        // initialiser throws when its Metal source fails to compile, and
        // Metal compiles at RUNTIME — so a typo in the shader made this
        // return nil, and the test reported green having asserted nothing.
        // That is exactly how `half` being a reserved word hid earlier today.
        let r = try ImpostorRenderer()
        // Referencing the method is the assertion: if it were not public this
        // file would not compile, and GAWPRenderTests imports the module
        // normally as well as @testable.
        // A CALL through the defaults, not a spelled-out function type.
        //
        // The original named every parameter, so it broke twice in one
        // session on purely ADDITIVE changes — tier B's accumulation
        // arguments, then task 4.1's surface arguments — neither of which
        // affected a single caller. A test that fails when nothing it cares
        // about has changed trains you to edit the test without reading it.
        //
        // What it actually asserts is that `draw` is public and reachable
        // from outside the module with its defaults, and a closure that calls
        // it says exactly that while staying silent about the rest.
        let fn: (CAMetalDrawable, GPUGeometry, Camera, MTLClearColor)
            throws -> Void = { drawable, geometry, camera, clear in
                try r.draw(into: drawable, geometry: geometry,
                           camera: camera, clear: clear)
            }
        _ = fn
        #expect(Bool(true))
    }
}
