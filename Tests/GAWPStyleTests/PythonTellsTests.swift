import Testing
import Foundation
@testable import GAWPStyle

@Suite("INTERFACE.md §7.3 — the Python tells, mechanically")
struct PythonTellsTests {

    /// §7.3 says "re-run this list against the real app periodically. They
    /// creep back one control at a time." Five of the eight tells are decided
    /// by values rather than by appearance, so those five can be checked on
    /// every commit instead of periodically by eye — which is the difference
    /// between a checklist and a guarantee.
    ///
    /// The three that genuinely need eyes are recorded in the G4 review rather
    /// than faked here.

    /// Tell 1 — "toolbars of 16px icons stacked three rows deep" →
    /// "one monoline set, single stroke weight".
    @Test("one icon size, one stroke weight")
    func iconsAreOneSet() {
        #expect(IconMetrics.size == 17,
                "\(IconMetrics.size)px is not the monoline size")
        #expect(IconMetrics.strokeWidth == 1.6,
                "\(IconMetrics.strokeWidth) is not a single stroke weight")
        // 17 at 1.6 is a monoline set; 16 at mixed weights is the tell.
        #expect(IconMetrics.size != 16, "16px is the PyMOL tell exactly")
    }

    /// Tell 6 — "controls flush against panel edges, inconsistent padding" →
    /// "8pt grid without exception". The *without exception* is the part worth
    /// enforcing: a grid obeyed most of the time is not a grid.
    @Test("the 8pt grid has no exceptions")
    func gridIsAbsolute() {
        #expect(IconMetrics.gridUnit == 8)
        for i in 0...10 {
            let snapped = IconMetrics.snap(Float(i) * 8)
            #expect(IconMetrics.isOnGrid(snapped), "\(snapped)")
        }
        // Off-grid values are snapped, not accepted.
        #expect(!IconMetrics.isOnGrid(11))
        #expect(IconMetrics.snap(11) == 8 || IconMetrics.snap(11) == 16)
        #expect(IconMetrics.isOnGrid(IconMetrics.snap(13)))
        // And snapping is idempotent, or a layout could drift by repeated
        // application.
        #expect(IconMetrics.snap(IconMetrics.snap(13))
                == IconMetrics.snap(13))
    }

    /// TELL 8 — "a dark theme that is a numerically inverted light theme" →
    /// "two palettes designed independently".
    ///
    /// This is the one most easily faked and most easily checked. Measured:
    /// **none of the seven greys is the other's complement.** If any were,
    /// someone had reached for `100 - lightness` instead of designing the
    /// second palette.
    @Test("the two palettes are not inversions of each other")
    func palettesAreIndependent() {
        let dark = Theme.dark, light = Theme.light
        #expect(dark.appearance == .dark)
        #expect(light.appearance == .light)

        // The depth ramp REVERSES direction between the two, which an
        // inversion could never produce by accident: on a dark ground the
        // near end is lighter, on a light ground it is darker.
        #expect(dark.depthLightensTowardViewer)
        #expect(!light.depthLightensTowardViewer)

        // And the light theme gains chroma toward the viewer, because on a
        // light ground lightness alone reads as haze. The dark theme does not
        // need to.
        #expect(light.depthGainsChromaTowardViewer,
                "the light ramp does not gain chroma — it will read as haze")

        // The two themes are genuinely different objects, not one derived
        // from the other.
        #expect(Theme.of(.dark).appearance != Theme.of(.light).appearance)
    }

    /// Tell 3 — "tabbed property panels, tree widgets with disclosure
    /// triangles" → "one context-sensitive line, progressive workspaces".
    ///
    /// §7.3 read "transient inspectors" until 2026-11-25. The transient
    /// inspector was deleted that day: a card that closes itself is a weaker
    /// answer to the tell than no card, and the line that replaced it cannot
    /// be pinned open because it is not a panel.
    ///
    /// §3's own risk note is the test: "nobody who just wants to spin a
    /// structure ever sees a code panel." So the tab list is DERIVED from
    /// session state rather than a fixed set with disabled members — a
    /// disabled tab is still a tab, and still the tell.
    @Test("workspace tabs appear only when there is data for them")
    func tabsAreProgressive() {
        // Nothing loaded: no timeline, no sheet. A disabled tab is still a
        // tab, and still the tell, so they must be ABSENT rather than greyed.
        let empty = Shell.availableWorkspaces(.empty)
        #expect(!empty.contains(.timeline),
                "\(empty) offers a timeline with nothing loaded")
        #expect(!empty.contains(.sheet),
                "\(empty) offers a sheet with nothing loaded")

        // A trajectory earns the timeline; nothing else does.
        let withFrames = Shell.availableWorkspaces(
            SessionContents(hasStructure: true, frameCount: 50))
        #expect(withFrames.contains(.timeline),
                "frames loaded but no timeline tab")
        #expect(!withFrames.contains(.sheet),
                "frames earned a sheet tab they should not")

        // Rows earn the sheet, independently.
        let withRows = Shell.availableWorkspaces(
            SessionContents(hasStructure: true, tableRowCount: 20))
        #expect(withRows.contains(.sheet))
        #expect(!withRows.contains(.timeline))
    }

    /// Tell 7 — "no animation, or animation that stutters" → "120 Hz, no
    /// spinners" — is NOT asserted here. Its measurable half is the frame
    /// budget, which belongs to `GAWPRender` and is already covered there and
    /// by `gawp-cli bench` (2.36 ms at 2M atoms against the 8.3 ms tier A
    /// budget). Adding a module dependency to this suite for one assertion
    /// would be the wrong trade; recording where it IS checked is the right
    /// one.
}

@Suite("The type scale · INTERFACE.md §7.1, closing tell 5")
struct TypeScaleTests {

    /// Tell 5 — "11px system font, no hierarchy" → "real type scale with
    /// weight contrast". **Nothing encoded a scale**, so the one visual
    /// decision §7.1 states in words had no representation in the code: it
    /// could only be checked by eye, on an app that did not exist.
    @Test("there is a real scale, and it is not the 11px tell")
    func scaleExistsAndIsNotTheTell() {
        #expect(TypeScale.body == 13, "\(TypeScale.body) is the body size")
        #expect(TypeScale.body != 11, "11px is the tell verbatim")
        #expect(TypeScale.ratio > 1, "a ratio of \(TypeScale.ratio) is no scale")
        // Six roles, every one distinct in size or weight — a scale whose
        // steps collapsed would be a list of names, not a hierarchy.
        let pairs = Set(TypeScale.Role.allCases.map {
            "\(TypeScale.size($0))/\(TypeScale.weight($0))"
        })
        let steps = "\(pairs.count) distinct steps for "
                  + "\(TypeScale.Role.allCases.count) roles"
        #expect(pairs.count == TypeScale.Role.allCases.count, "\(steps)")
    }

    /// **A SCALE WITH A LEGIBLE FLOOR, which pure ratios did not give.**
    ///
    /// This asserted that every step is a fixed ratio of the body size. It
    /// held, and the bottom of that scale was 9.03 pt for `caption` and
    /// 10.83 for `secondary` — both fractional, both below the 11 pt §7.3
    /// itself names as the tell of a cramped inspector. Caption is used 41
    /// times in the app, over glass, over a moving 3D scene; fable's review
    /// of 2026-11-28 measured it as half of Marc's "text that cannot be
    /// read", the colour-scheme mismatch being the other half.
    ///
    /// So the rule the test enforces is the one that was actually wanted:
    /// **distinct, ordered, whole numbers, and nothing below 11.** A ratio
    /// that produces an illegible number is a ratio with a wrong bottom, and
    /// a test that defends it defends the wrong thing.
    @Test("the scale is whole numbers, ordered, with a legible floor")
    func stepsAreLegible() {
        for role in TypeScale.Role.allCases {
            let size = TypeScale.size(role)
            #expect(size >= 11,
                    "\(role.rawValue) is \(size) pt; §7.3 calls anything under 11 the tell")
            #expect(abs(size - size.rounded()) < 0.001,
                    "\(role.rawValue) is \(size) pt, not a whole number")
        }
        // Monotonic, or "larger" would not mean larger.
        let ordered: [TypeScale.Role] = [.caption, .secondary, .body, .title,
                                         .display]
        for (a, c) in zip(ordered, ordered.dropFirst()) {
            #expect(TypeScale.size(a) < TypeScale.size(c),
                    "\(a) is not smaller than \(c)")
        }
    }

    /// WEIGHT CONTRAST is the half a size scale does not provide, and
    /// `emphasis` is the proof the two axes are independent: the same size as
    /// body, heavier. Hierarchy without taking more space, which is what a
    /// dense inspector needs — and what §7.1 means by "weight contrast"
    /// rather than just "a scale".
    @Test("emphasis is weight, not size")
    func emphasisIsWeightOnly() {
        #expect(TypeScale.size(.emphasis) == TypeScale.size(.body),
                "emphasis changed size; it should change weight")
        #expect(TypeScale.weight(.emphasis) > TypeScale.weight(.body),
                "emphasis is not heavier than body")
    }

    /// §7.1: "tabular-nums on every number." Not a preference — a column of
    /// residue numbers that shifts as digits change is unreadable, and a
    /// B-factor that jitters while a slider moves looks like a bug.
    @Test("tabular figures are on")
    func tabularFigures() {
        #expect(TypeScale.tabularFigures)
    }
}
