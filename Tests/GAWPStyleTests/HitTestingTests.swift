import Testing
import Foundation
@testable import GAWPStyle

/// **THE DEAD VIEWPORT, and the rule that keeps it alive.**
///
/// Builds 7 to 16 shipped with every viewport interaction dead. The inspector
/// read:
///
/// ```swift
/// .opacity(kept == nil ? 0 : 1)
/// .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
/// .onTapGesture(perform: onDismiss)
/// ```
///
/// Two independent mistakes in three lines:
///
/// 1. **The tap came after the infinite frame**, so its hit area was the
///    whole canvas. A `TapGesture` on top claims the mouse-down and the
///    viewport's `DragGesture` underneath never starts — rotation,
///    selection, the lasso and both measurement picks died in one commit.
/// 2. **`.opacity(0)` does not stop hit testing.** When the inspector moved
///    from `if inspector.isVisible { … }` to always-present-and-transparent,
///    the dead zone stopped being occasional and became permanent.
///
/// NOTHING CAUGHT IT FOR TEN BUILDS, and the reason is worth recording: every
/// instrument this project owns measures frames, pixels or statements.
/// `--frametest` counts frames and atoms, `ci.sh` renders PNGs and measures
/// pixel distributions, the acceptance scripts drive the CLI, which has no
/// mouse at all. All of them passed, because the app did launch, load, render
/// and hold 60 fps — with a window nobody could touch.
///
/// **A `--interactiontest` harness was tried first and is not what guards
/// this.** It posts synthetic `NSEvent`s and hit-tests the window, and when
/// the defect was deliberately restored it still reported the viewport
/// receiving clicks: AppKit's `hitTest` cannot see SwiftUI's gesture routing,
/// and `window.sendEvent` never reaches SwiftUI's recognisers at all. A guard
/// that cannot fail is worth less than no guard, so the rule is asserted
/// here, by source, where it does fail.
@Suite("chrome does not cover the molecule")
struct HitTestingTests {

    static func app() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
    }

    /// The inspector's body, from its `return VStack` to the end of the
    /// computed property.
    static func inspectorBody(_ src: String) throws -> String {
        guard let start = src.range(of: "struct InspectorView") else {
            throw TestFailure.notFound("struct InspectorView")
        }
        // TO THE NEXT TOP-LEVEL DECLARATION, not to the tap: slicing up to
        // the tap put the frame outside the window once the tap moved before
        // it, so the order test could not see both and silently recorded an
        // "it has changed shape" issue instead of checking anything.
        let after = src[start.upperBound...]
        if let next = after.range(of: "\nstruct ") ?? after.range(of: "\nextension ") {
            return String(after[..<next.lowerBound])
        }
        return String(after)
    }

    enum TestFailure: Error { case notFound(String) }

    /// **THE RULE: no gesture after an infinite frame.**
    @Test("the inspector's tap is attached before its full-canvas frame")
    func tapBeforeFrame() throws {
        let body = try Self.inspectorBody(try Self.app())
        guard let tap = body.range(of: ".onTapGesture(perform: onDismiss)"),
              let frame = body.range(of: "maxHeight: .infinity") else {
            Issue.record("the inspector no longer has both a dismiss tap and a full-canvas frame; if that is deliberate, this test needs rewriting rather than deleting")
            return
        }
        #expect(tap.lowerBound < frame.lowerBound,
                "THE INSPECTOR'S TAP IS BACK AFTER ITS INFINITE FRAME: its hit area is the whole canvas, which kills rotation, selection, the lasso and every measurement pick -- the defect that shipped in builds 7 to 16.")
    }

    /// **`.opacity(0)` is not enough**, because it does not stop hit testing.
    @Test("a hidden inspector takes no hits")
    func hiddenMeansNoHits() throws {
        let body = try Self.inspectorBody(try Self.app())
        if body.contains("opacity(kept == nil ? 0 : 1)") {
            #expect(body.contains("allowsHitTesting(kept != nil)"),
                    "the inspector is hidden with .opacity(0) and never disables hit testing, so it keeps swallowing clicks while invisible")
        }
    }

    /// **THE GENERAL FORM**, so the next view to do this is caught too.
    ///
    /// Any `.gesture`, `.onTapGesture` or `.background` within a few lines
    /// AFTER `maxHeight: .infinity` makes that whole rectangle take hits. A
    /// full-canvas rectangle that takes hits is a dead viewport.
    @Test("no view attaches a gesture just after a full-canvas frame")
    func noGestureAfterInfiniteFrame() throws {
        let lines = try Self.app().components(separatedBy: "\n")
        var offenders: [String] = []
        for (i, line) in lines.enumerated()
        where line.contains("maxHeight: .infinity") {
            for j in (i + 1)..<min(i + 6, lines.count) {
                let l = lines[j]
                guard l.contains(".onTapGesture") || l.contains(".gesture(")
                        || l.contains(".contentShape(") else { continue }
                // An explicit opt-out on the SAME chain is the author saying
                // they meant it, and is allowed.
                let window = lines[i..<min(i + 8, lines.count)]
                    .joined(separator: "\n")
                if window.contains("allowsHitTesting(false)") { continue }
                offenders.append("line \(j + 1): \(l.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(offenders.isEmpty,
                "these attach a hit target to a FULL-CANVAS frame, which kills every gesture underneath: \(offenders)")
    }
}
