// The CAMetalLayer host (task 2.1).
//
// Configuration is the whole content of this file, and two of the settings are
// correctness rather than preference:
//
//  - `colorspace` is pinned to sRGB. `STYLE.md`'s palette is computed in OKLCH
//    and converted to sRGB values; if the layer is left in the display's native
//    space those values are re-interpreted on a wide-gamut screen, every hue
//    shifts, and the equal-perceived-lightness property the palette exists for
//    is silently lost. A figure would then look different on a Studio Display
//    than in the exported PNG.
//  - `maximumDrawableCount` is 3, matching `FrameScheduler`. Leaving it at the
//    default 2 couples the CPU to the display's refresh and reintroduces the
//    stall that the never-block invariant exists to prevent.
//
// The layer is built and configured without a window so that the configuration
// is testable headless. Acquiring a drawable does need a live surface, so that
// path is separated out and reports its absence rather than trapping.

import Foundation
import Metal
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif

public final class MetalLayerHost {
    public let device: MTLDevice
    public let layer: CAMetalLayer
    public let queues: RenderQueues
    public let scheduler: FrameScheduler

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        self.queues = try RenderQueues(device: device)
        self.scheduler = FrameScheduler()

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = ImpostorRenderer.colourFormat
        // Pinned, not inherited. See the note at the top of this file.
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // Matches FrameScheduler.bufferCount: one frame on the CPU, one in the
        // GPU's hands, one presenting.
        layer.maximumDrawableCount = FrameScheduler.bufferCount
        // ProMotion: let the display pace presentation rather than spinning.
        layer.displaySyncEnabled = true
        // Readback is needed for `export`, which renders the same scene at
        // figure resolution and must be able to copy the result out.
        layer.framebufferOnly = false
        layer.isOpaque = true
        // The figure owns its background (`STYLE.md` §7), so the layer must not
        // impose one of its own.
        layer.backgroundColor = nil
        self.layer = layer
    }

    /// Resizes the drawable. Takes the backing scale explicitly rather than
    /// reading it from a screen, so a 2× Retina frame and a 1× export use the
    /// same path.
    public func resize(width: Int, height: Int, scale: CGFloat = 1) {
        layer.drawableSize = CGSize(width: CGFloat(max(width, 1)) * scale,
                                    height: CGFloat(max(height, 1)) * scale)
        layer.contentsScale = scale
    }

    public var drawableSize: (width: Int, height: Int) {
        (Int(layer.drawableSize.width), Int(layer.drawableSize.height))
    }

    /// Begins a frame, or returns nil when every buffer is in flight.
    ///
    /// The two failure modes are kept distinct on purpose. No free buffer means
    /// skip this frame, which is normal and invisible. No drawable means there
    /// is no surface to present to — off-screen, minimised, or headless — which
    /// is a different situation and must not be mistaken for load.
    public enum FrameStart {
        case ready(FrameToken, CAMetalDrawable)
        /// All buffers in flight: skip, do not wait.
        case noFreeBuffer
        /// No surface to present to.
        case noDrawable
    }

    public func beginFrame() -> FrameStart {
        guard let token = scheduler.beginFrame() else { return .noFreeBuffer }
        guard layer.drawableSize.width > 0, layer.drawableSize.height > 0,
              let drawable = layer.nextDrawable() else {
            // Release the slot: a frame that cannot start must not hold a
            // buffer, or the scheduler starves after three attempts.
            token.complete()
            return .noDrawable
        }
        return .ready(token, drawable)
    }

    /// The invariant task 2.1 asserts, as a value the app can check at runtime
    /// and the tests can check in CI.
    public var neverBlocked: Bool { scheduler.neverBlocked }
    public var report: String { scheduler.report }
}

#if canImport(SwiftUI) && canImport(AppKit)

/// SwiftUI wrapper. Deliberately thin: the layer is driven by `MetalLayerHost`
/// and the view's only jobs are to own it and keep its size in step.
public struct MetalCanvas: NSViewRepresentable {
    public final class LayerBackedView: NSView {
        public var host: MetalLayerHost?
        public override func makeBackingLayer() -> CALayer {
            host?.layer ?? CALayer()
        }
        public override var isFlipped: Bool { true }
        public override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            guard let host, let window else { return }
            host.resize(width: Int(bounds.width), height: Int(bounds.height),
                        scale: window.backingScaleFactor)
        }
        public override func layout() {
            super.layout()
            guard let host else { return }
            let scale = window?.backingScaleFactor ?? 1
            host.resize(width: Int(bounds.width), height: Int(bounds.height),
                        scale: scale)
        }
    }

    public let host: MetalLayerHost
    /// Called once per frame with the drawable to render into.
    public let draw: (FrameToken, CAMetalDrawable) -> Void

    public init(host: MetalLayerHost,
                draw: @escaping (FrameToken, CAMetalDrawable) -> Void) {
        self.host = host
        self.draw = draw
    }

    public func makeNSView(context: Context) -> LayerBackedView {
        let view = LayerBackedView()
        view.host = host
        view.wantsLayer = true
        return view
    }

    public func updateNSView(_ view: LayerBackedView, context: Context) {
        view.host = host
    }
}

#endif
