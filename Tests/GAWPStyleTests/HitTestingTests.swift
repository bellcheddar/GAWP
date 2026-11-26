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

    /// A named view's source, from its declaration to the next top-level
    /// one.
    static func viewBody(_ src: String, _ name: String) throws -> String {
        guard let start = src.range(of: "struct \(name): View") else {
            throw TestFailure.notFound("struct \(name)")
        }
        // TO THE NEXT TOP-LEVEL DECLARATION, not to the thing being looked
        // for: slicing up to the gesture put the frame outside the window the
        // moment the gesture moved before it, so the order test could not see
        // both and silently recorded an "it has changed shape" issue instead
        // of checking anything.
        let after = src[start.upperBound...]
        if let next = after.range(of: "\nstruct ") ?? after.range(of: "\nextension ") {
            return String(after[..<next.lowerBound])
        }
        return String(after)
    }

    enum TestFailure: Error { case notFound(String) }

    /// **THE RULE, ON THE SURFACE THAT STILL COVERS THE CANVAS.**
    ///
    /// The inspector this suite was written for was deleted on 2026-11-25.
    /// The hazard was not: `ViewportSiteOverlay` is a `GeometryReader` the
    /// size of the viewport with a tap on every site marker, the same shape
    /// the inspector had, and it would kill the same four gestures if its tap
    /// were attached to the reader instead of to the positioned marker.
    ///
    /// So the rule is about WHICH VIEW the tap hangs off, and the two views
    /// are separate declarations: `body`, which is the full-size reader, and
    /// `marker`, which is positioned. Every gesture belongs in the second.
    ///
    /// **THE FIRST VERSION OF THIS TEST COULD NOT FAIL.** It asserted that
    /// each tap had a `.position(` somewhere before it in the source, which
    /// any tap below the marker function satisfies -- including one moved
    /// onto the reader. Breaking the source on purpose passed it. Asserted
    /// by SLICE now, so the two views are checked separately.
    @Test("the site overlay's taps are on its markers, not on the canvas")
    func tapsArePositioned() throws {
        let view = try Self.viewBody(try Self.app(), "ViewportSiteOverlay")
        guard let split = view.range(of: "private func marker(") else {
            Issue.record("ViewportSiteOverlay no longer has a separate marker view; this test needs rewriting rather than deleting")
            return
        }
        let reader = view[view.startIndex..<split.lowerBound]
        let marker = view[split.upperBound...]

        for gesture in [".onTapGesture", ".gesture(", ".contentShape("] {
            #expect(!reader.contains(gesture),
                    "ViewportSiteOverlay's BODY attaches \(gesture): the body is a GeometryReader the size of the viewport, so that hit area is the whole canvas and rotation, selection, the lasso and every measurement pick die with it -- the defect that shipped in builds 7 to 16.")
        }
        // And the marker, which may take hits, is positioned before it does.
        guard let tap = marker.range(of: ".onTapGesture") else {
            Issue.record("the site markers are no longer clickable; this test needs rewriting rather than deleting")
            return
        }
        #expect(marker[marker.startIndex..<tap.lowerBound].contains(".position("),
                "the site marker takes a tap before it is positioned, so its hit area is whatever space the overlay gave it rather than the marker")
    }

    /// **DECORATION SAYS SO.**
    ///
    /// `.opacity(0)` does not stop hit testing, which was the second half of
    /// the builds 7 to 16 defect. The lesson generalises to anything drawn
    /// over the whole viewport that is not meant to be touched, and
    /// `ViewportAnnotationOverlay` is exactly that: labels placed over the
    /// molecule, which must never eat a drag.
    @Test("a label overlay refuses hits outright")
    func decorationTakesNoHits() throws {
        let body = try Self.viewBody(try Self.app(), "ViewportAnnotationOverlay")
        #expect(body.contains("allowsHitTesting(false)"),
                "ViewportAnnotationOverlay covers the viewport and no longer refuses hits, so its labels swallow drags that should reach the molecule")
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
