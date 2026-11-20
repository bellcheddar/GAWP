import Testing
import Foundation
@testable import GAWPRender

/// A CLICK IS A PRESS THAT DID NOT TURN INTO A DRAG.
///
/// The viewport's pick fired on `mouseDown`, which meant **every orbit began
/// by changing the selection**: SwiftUI's `DragGesture` has a 10-point
/// minimum distance, so the press lands first and the drag only starts once
/// the pointer has moved. Rotating the molecule lit up whatever happened to
/// be under the cursor when you grabbed it.
///
/// The two thresholds must be the same number. A gesture that is a drag to
/// one half of the app and a click to the other does not feel broken, it
/// feels haunted — and that is harder to report than a crash.
@Suite("A click is told apart from a drag")
struct CanvasClickTests {

    static var source: String {
        (try? String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/MetalLayerHost.swift"),
            encoding: .utf8)) ?? ""
    }

    /// The pick happens on release, not on press.
    @Test("the pick waits for mouseUp")
    func picksOnRelease() {
        let src = Self.source
        #expect(src.contains("override func mouseUp"),
                "no mouseUp — the pick still fires on press")
        // And `mouseDown` records rather than fires.
        guard let down = src.range(of: "override func mouseDown"),
              let up = src.range(of: "override func mouseUp") else {
            Issue.record("could not find both handlers")
            return
        }
        let body = src[down.upperBound..<up.lowerBound]
        #expect(!body.contains("onClick("),
                "mouseDown still calls onClick — a drag would select")
    }

    /// AND THE THRESHOLD MATCHES THE DRAG GESTURE'S.
    ///
    /// SwiftUI's `DragGesture` defaults to 10 points. If this drifts above
    /// it, a movement counts as a drag for the camera and a click for the
    /// selection, and both happen at once.
    @Test("the click threshold matches DragGesture's minimum distance")
    func thresholdMatchesSwiftUI() {
        let src = Self.source
        #expect(src.contains("dragThreshold"), "no named threshold")
        // The value, read from the source rather than assumed.
        guard let r = src.range(of: "dragThreshold: CGFloat = ") else {
            Issue.record("the threshold is not a stated constant")
            return
        }
        let rest = src[r.upperBound...].prefix(8)
        let digits = rest.prefix { $0.isNumber || $0 == "." }
        #expect(Double(digits) == 10,
                "threshold is \(digits); DragGesture's minimum is 10")
    }
}
