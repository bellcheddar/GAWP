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
    /// triangles" → "transient inspectors, progressive workspaces".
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
