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
    /// §2's dynamic resolution: 0.7× while dragging, 1.0× when settled.
    ///
    /// It lives on the HOST rather than at the call site because `layout()`
    /// resizes from the view's own bounds and backing scale. A tier scale
    /// applied only where the gesture fires would be undone by the next
    /// layout pass — silently, and only when the window moved or resized
    /// mid-drag, which is the worst kind of intermittent.
    public var resolutionScale: CGFloat = 1 {
        didSet {
            guard resolutionScale != oldValue, lastSize != .zero else { return }
            resize(width: Int(lastSize.width), height: Int(lastSize.height),
                   scale: lastScale)
        }
    }
    private var lastSize: CGSize = .zero
    private var lastScale: CGFloat = 1

    public func resize(width: Int, height: Int, scale: CGFloat = 1) {
        lastSize = CGSize(width: max(width, 1), height: max(height, 1))
        lastScale = scale
        let effective = scale * resolutionScale
        layer.drawableSize = CGSize(width: lastSize.width * effective,
                                    height: lastSize.height * effective)
        // `contentsScale` stays at the BACKING scale, not the effective one:
        // the layer still occupies the same points on screen and the smaller
        // drawable is upscaled into it. Scaling contents too would shrink the
        // viewport instead of rendering it coarsely.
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
        /// THE FRAME DRIVER, which did not exist.
        ///
        /// `MetalCanvas` declared a per-frame draw callback and nothing ever
        /// called it. The viewport had never drawn a single frame: every
        /// structure, colour, cartoon and selection wired into it reached a
        /// closure nobody ran. The earlier claim that "the structure reaches
        /// the viewport" was true only as far as the callback.
        ///
        /// A `CADisplayLink` on the view's own screen, so the cadence follows
        /// the display the window is actually on — ProMotion at 120 Hz,
        /// an external panel at 60.
        public var draw: ((FrameToken, CAMetalDrawable) -> Void)?
        private var link: CADisplayLink?

        /// Whether any Metal view has ever been placed in a window.
        ///
        /// A GUI session can exist while a process still cannot obtain a
        /// window — a locked screen, a detached session, a remote shell. The
        /// difference matters to a frame check: "no window" means the check
        /// did not run, "no frames" means it ran and the renderer failed, and
        /// a CI failure that is not about the code is how a real one gets
        /// ignored.
        nonisolated(unsafe) public static var everHadWindow = false

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { Self.everHadWindow = true }
            link?.invalidate()
            guard window != nil else { link = nil; return }
            let l = displayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }

        @objc private func tick() {
            guard let host, let draw else { return }
            // Through `beginFrame`, not `layer.nextDrawable()` directly, so
            // the triple-buffer scheduler from task 2.1 governs the frame and
            // its `neverBlocked` invariant still means something. A frame that
            // cannot start is SKIPPED, never waited on.
            guard case let .ready(token, drawable) = host.beginFrame() else {
                return
            }
            draw(token, drawable)
            token.complete()
        }

        // No `deinit` invalidation: `CADisplayLink` is not Sendable and a
        // nonisolated deinit cannot touch it under Swift 6 concurrency. The
        // link is invalidated in `viewDidMoveToWindow` when the view leaves
        // its window, which is the moment that actually matters — a display
        // link outliving its view would retain the view and never fire again
        // anyway, since AppKit tears the window down first.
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
        view.draw = draw
        view.wantsLayer = true
        return view
    }

    public func updateNSView(_ view: LayerBackedView, context: Context) {
        view.host = host
        // The closure captures the current camera and geometry, so a stale one
        // would freeze the viewport on the first frame's state.
        view.draw = draw
    }
}

#endif
