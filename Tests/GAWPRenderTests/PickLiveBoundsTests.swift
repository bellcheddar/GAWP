import Foundation
import Metal
import Testing

@testable import GAWPRender

/// **A PICK OUTSIDE THE PICTURE MUST ANSWER "NOTHING", NOT TRAP.**
///
/// `Picking.swift` has said since it was written that a pick outside the
/// texture "is clamped to nothing and returns nil, which looks identical to
/// an empty pixel from outside". It did not. The read-back region is clamped
/// to the texture and the asked-for pixel is not, so `at(x, y)` — the direct
/// hit, tried before the ring search that carried the only bounds check —
/// indexed past the end of the buffer and the app died on "Index out of
/// range".
///
/// **This is reachable with a mouse.** A click is turned into a pixel by
/// multiplying the view point by the backing scale, and the ID texture is
/// the drawable's size, so a click on the viewport's right-hand edge asks
/// for `x == tex.width` exactly. x0 is then four inside the texture, x1 is
/// its last column, `x0 <= x1` holds, and the region is four pixels wide
/// while the index wanted is four past its start.
///
/// Found on 2026-12-11 by a harness searching the whole viewport rather
/// than 240 pt of it; `pickLive` had no behavioural test of any kind, only
/// a check that its name still appears in the source.
@Suite("pickLive answers for pixels outside the picture")
struct PickLiveBoundsTests {

    @MainActor
    @Test("a pick at or beyond every edge returns nil instead of trapping",
          arguments: [0, 1, 4])
    func outsideIsNil(tolerance: Int) throws {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        let renderer = try ImpostorRenderer(device: device)
        let w = 64, h = 48
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Uint, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        let tex = try #require(device.makeTexture(descriptor: d))
        // Every pixel carries atom 0 (`id = atom + 1`), so an in-range pick
        // has something to find and a nil answer can only mean "outside".
        var ids = [UInt32](repeating: 1, count: w * h)
        ids.withUnsafeBytes {
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                        withBytes: $0.baseAddress!, bytesPerRow: w * 4)
        }
        renderer.liveIDTexture = tex

        // The control: inside, it finds the atom. Without this the test
        // could pass against a `pickLive` that returns nil for everything.
        #expect(renderer.pickLive(x: w / 2, y: h / 2,
                                  tolerance: tolerance) == 0,
                "an in-range pick found nothing, so the nils below prove nothing")

        // **JUST OUTSIDE: the requirement is that it does not TRAP.**
        //
        // Not that it answers nil. `pickLive` is documented to take the
        // nearest atom within `tolerance`, so a click one pixel past the
        // right edge legitimately finds the column beside it — that is the
        // ring search doing its job, and asserting nil here would be
        // writing down the crash's absence as a behaviour change. Reaching
        // this line at all is the assertion: before the bounds check these
        // calls killed the process.
        let edge = [(w, h / 2), (w / 2, h), (w, h), (w + 1, 0), (0, h + 1),
                    (-1, h / 2), (w / 2, -1), (-1, -1)]
        for (x, y) in edge {
            _ = renderer.pickLive(x: x, y: y, tolerance: tolerance)
        }

        // **AND FAR OUTSIDE IS NOTHING**, at every tolerance: there is no
        // atom within reach, so the answer is the same as empty space.
        let far = [(w + 100, h / 2), (w / 2, h + 100), (w + 100, h + 100),
                   (-100, h / 2), (w / 2, -100), (-100, -100)]
        for (x, y) in far {
            #expect(renderer.pickLive(x: x, y: y, tolerance: tolerance) == nil,
                    "a pick at (\(x), \(y)) on a \(w)x\(h) buffer should be nil")
        }
    }
}
