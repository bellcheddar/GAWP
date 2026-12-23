import Testing
import Foundation
@testable import GAWPStyle

/// **LEGEND OPTION 2, ON THE LADDER.**
///
/// Marc, 2026-12-17: *"The one line on modifier-hold, plus a generated help
/// section"*. The generated section is `HelpPage.movingSection`; this is the
/// other half — what the one line says while ⇧ or ⌥ is held, and what it
/// must not cover to say it.
///
/// The hard part of a context-sensitive readout is not drawing it, it is
/// deciding what wins when two things are live at once — `OverlayLine`'s own
/// opening comment. A hint is a new contender on that ladder, so where it
/// sits is the thing worth testing, not the string.
@Suite("what the one line says while a modifier is held")
struct NavigationHintTests {

    private var loaded: OverlayLine.Loaded {
        OverlayLine.Loaded(name: "1UBQ", provenance: "76 residues",
                           siteCount: 0, hasMap: false)
    }

    @Test("holding shift says what shift does")
    func shiftSpeaks() {
        let says = NavigationBindings.hint(holding: .shift, on: .mouse)
        let line = OverlayLine.resolve(.init(
            navigation: .init(says: says ?? "", modifier: "⇧"),
            structure: loaded))
        #expect(line?.level == .navigation)
        #expect(line?.subject == "⇧")
        #expect(line?.detail == "⇧-drag moves")
        #expect(line?.controls == OverlayLine.Controls.none,
                "the hint grew a button; it is a readout")
    }

    /// **A HINT WITH NOTHING TO SAY IS NOT A LINE**, which is the rule, and
    /// it is tested on an empty hint rather than on ⌥'s.
    ///
    /// Until 2026-12-17 this asked `NavigationBindings.hint(holding: .option)`
    /// and asserted it was `nil`, because every depth row was planned; its
    /// own failure message read *"⌥ has a live binding now — add it to the
    /// hint"*, and that is exactly what happened the day `Camera.Slab` and
    /// `clip the view to N angstroms` were built. The guard predicted its
    /// own retirement and it was right.
    ///
    /// What it was really holding is the LADDER's rule — an empty string
    /// must not cover the structure's line with nothing — and that rule has
    /// nothing to do with which modifier happens to be silent today. It is
    /// asked of an empty hint directly now, so it cannot retire again.
    @Test("a hint with nothing to say leaves the line beneath it alone")
    func anEmptyHintIsNotALine() {
        let line = OverlayLine.resolve(.init(
            navigation: .init(says: "", modifier: "⌥"),
            structure: loaded))
        #expect(line?.level == .structure,
                "an empty hint covered the structure's line with nothing")
        #expect(line?.subject == "1UBQ")
    }

    /// **AND ⌥ NOW HAS SOMETHING TO SAY**, which is the other half: the
    /// slab is real, the gesture is live, and a modifier whose row works
    /// must announce itself or the feature is undiscoverable.
    @Test("holding option announces the gesture it now has")
    func optionAnnouncesTheSlab() throws {
        let says = try #require(
            NavigationBindings.hint(holding: .option, on: .mouse),
            "⌥ says nothing though a depth row is live")
        let line = OverlayLine.resolve(.init(
            navigation: .init(says: says, modifier: "⌥"),
            structure: loaded))
        #expect(line?.level == .navigation,
                "⌥'s hint does not reach the navigation rung")
        #expect(line?.subject == "⌥")
        #expect(line?.detail == says)
        #expect(line?.controls == OverlayLine.Controls.none,
                "the hint grew a button; it is a readout")
    }

    /// **COVERED, NOT CANCELLED** — the ladder's own rule. The structure's
    /// line is unchanged underneath and comes back when the key is let go.
    @Test("the hint covers the structure and gives it back")
    func coveredNotCancelled() {
        let held = OverlayLine.Input(
            navigation: .init(says: "⇧-drag moves", modifier: "⇧"),
            structure: loaded)
        var released = held
        released.navigation = nil
        #expect(OverlayLine.resolve(held)?.level == .navigation)
        let back = OverlayLine.resolve(released)
        #expect(back?.level == .structure)
        #expect(back?.subject == "1UBQ")
        #expect(back?.detail == "76 residues")
    }

    // ------------------------------------------------------- the ladder

    /// **A FAILURE IS NEVER COVERED BY A HINT ABOUT TURNING THE FIGURE.**
    @Test("a problem outranks the hint")
    func problemWins() {
        let line = OverlayLine.resolve(.init(
            problem: "`show the pocket` — no pocket is open",
            navigation: .init(says: "⇧-drag moves", modifier: "⇧"),
            structure: loaded))
        #expect(line?.level == .problem)
    }

    /// **AN ARMED TOOL IS A MODE, and a mode must stay on screen.** Holding
    /// a modifier mid-measurement would otherwise leave the user armed with
    /// nothing saying so — the same trap as a mode that never exits.
    @Test("an armed tool outranks the hint")
    func toolWins() {
        let line = OverlayLine.resolve(.init(
            tool: OverlayLine.ArmedTool(name: "measure"),
            navigation: .init(says: "⇧-drag moves", modifier: "⇧"),
            structure: loaded))
        #expect(line?.level == OverlayLine.Level.tool)
        #expect(line?.subject == "Measure")
    }

    /// **AND THE HINT OUTRANKS THE POINTER.** Holding ⇧ is a question the
    /// user asked; a hovered residue is something they merely did. The
    /// question wins.
    @Test("the hint outranks what the pointer is over")
    func hintBeatsPointer() {
        let line = OverlayLine.resolve(.init(
            pointer: OverlayLine.Pointed(label: "ARG 45/A", evidence: nil),
            navigation: .init(says: "⇧-drag moves", modifier: "⇧"),
            structure: loaded))
        let lost = "the hovered residue covered the answer to the user's "
            + "own question about the modifier they are holding"
        #expect(line?.level == .navigation, "\(lost)")
    }

    @Test("the hint outranks a selection and a result")
    func hintBeatsSelectionAndResult() {
        let line = OverlayLine.resolve(.init(
            navigation: .init(says: "⇧-drag moves", modifier: "⇧"),
            result: OverlayLine.Answered(value: "3.21 Å",
                                        criteria: "N–O", isFrozen: false),
            selection: OverlayLine.Selected(phrase: "the ligand",
                                            detail: "21 atoms",
                                            resolved: nil),
            structure: loaded))
        #expect(line?.level == .navigation)
    }

    // -------------------------------------------------- the first load

    /// At first load there is no modifier to name, so the hint is the whole
    /// subject: *drag turns · scroll zooms*.
    @Test("the first-load hint is the subject, with no modifier")
    func firstLoad() {
        let line = OverlayLine.resolve(.init(
            navigation: .init(says: NavigationBindings.firstLoadHint()),
            structure: loaded))
        #expect(line?.level == .navigation)
        #expect(line?.subject == "drag turns · scroll zooms")
        #expect(line?.detail == "")
    }

    /// **EVERY WORD THE LINE CAN SAY COMES OFF THE TABLE.** The hint must
    /// not be a fourth place where a gesture is spelled — that is the whole
    /// argument for 2+4 over a glass card.
    @Test("the line never spells a gesture of its own")
    func noSecondSource() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPStyle/OverlayLine.swift")
        for gesture in ["⇧-drag", "pinch", "two-finger", "⌥-scroll"] {
            // In a comment is fine; in code is a second source.
            let lines = src.components(separatedBy: "\n").filter {
                $0.contains(gesture)
                    && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                    && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("///")
            }
            let copied = "`OverlayLine` spells `\(gesture)` itself: \(lines)"
            #expect(lines.isEmpty, "\(copied)")
        }
    }
}

/// **AND IT IS WIRED, which is the half that keeps going missing.**
///
/// `built-but-not-wired` is this repository's commonest defect and four of
/// Marc's six items on 2026-12-17 were instances of it. A
/// `NavigationBindings` table, an `OverlayLine.navigation` level and nine
/// green tests would be the fifth if nothing in the app read any of it. The
/// app target is not testable, so these are source assertions — the only
/// instrument there is for app wiring, and better than none.
@Suite("the hint reaches the app, and the app reaches the table")
struct NavigationHintWiringTests {

    private func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("the one line is handed the hint")
    func theLineIsFed() throws {
        let src = try app()
        let unreachable = "`OverlayLine.resolve` is never given a hint, so "
            + "the level exists and nothing can ever reach it"
        #expect(src.contains("navigation: navigationHint"), "\(unreachable)")
    }

    @Test("the viewport reports its modifiers and the shell listens")
    func theViewportReports() throws {
        let src = try app()
        #expect(src.contains("onModifiers: { shift, option in"),
                "the canvas never reports a held modifier")
        #expect(src.contains("modifiersChanged(shift: shift, option: option)"),
                "the canvas reports modifiers to nobody")
        let host = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/MetalLayerHost.swift")
        // A monitor, because the viewport is never first responder — the
        // first fact the decision sheet read out of the source.
        let never = "an override of `flagsChanged` would never fire: the "
            + "command field holds focus"
        #expect(host.contains("addLocalMonitorForEvents"), "\(never)")
        #expect(host.contains("NSEvent.removeMonitor"),
                "the monitor is never torn down")
    }

    /// **THE MONITOR MUST NOT SWALLOW THE EVENT.** `flagsChanged` carries
    /// ⌘ for additive select and every menu key equivalent in the app; a
    /// monitor returning nil would break all of them, and nothing on screen
    /// would say why.
    /// **ANCHORED ON THE MONITOR, NOT ON A CHARACTER COUNT.** This read
    /// `prefix(1200)` after the FIRST `addLocalMonitorForEvents` in the
    /// file. On 2026-12-23 a second monitor was installed above the first —
    /// space, for `Next residue` — and the window slid onto it: the test
    /// failed reporting that the modifier monitor swallows `flagsChanged`,
    /// which it does not and never did. A window measured in characters
    /// cannot say which monitor it landed on. These slice between two
    /// anchors that are in the source for their own reasons.
    @Test("the monitor passes the event on")
    func theMonitorIsTransparent() throws {
        let host = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/MetalLayerHost.swift")
        guard let start = host.range(of: "matching: .flagsChanged"),
              let end = host.range(of: "let l = displayLink(target: self")
        else {
            Issue.record("the modifier monitor, or the line after it, is gone")
            return
        }
        let body = String(host[start.upperBound..<end.lowerBound])
        // **THE SLICE IS THE RIGHT ONE**, or everything below is vacuous: a
        // range that ended up empty, or that missed the closure, would pass
        // every check in this test.
        #expect(body.contains("onModifiers"),
                "the slice between the anchors is not the modifier monitor")
        let swallowed = "the modifier monitor swallows `flagsChanged`, "
            + "which takes ⌘-click's additive select and the menu shortcuts "
            + "with it"
        #expect(!body.contains("return nil"), "\(swallowed)")
    }

    /// **AND THE ONE MONITOR THAT DOES SWALLOW IS GATED.**
    ///
    /// The companion to the test above, and the reason it had to become
    /// precise rather than be relaxed. Space IS taken from the responder
    /// chain — that is how `Next residue` reaches a view which is never
    /// first responder — and taking it unconditionally would delete the
    /// spaces from `zoom the view to 20 angstroms` as the user typed them.
    /// The guard is the whole of the safety, so the guard is what is
    /// asserted: an empty field, and no modifiers.
    @Test("the space monitor takes the key only from an empty field")
    func theSpaceMonitorIsGated() throws {
        let host = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/MetalLayerHost.swift")
        guard let start = host.range(of: "matching: .keyDown"),
              let end = host.range(of: "matching: .flagsChanged")
        else {
            let missing = "the space monitor is gone, or no longer sits "
                + "above the modifier monitor"
            Issue.record("\(missing)")
            return
        }
        let body = String(host[start.upperBound..<end.lowerBound])
        #expect(body.contains("onNextResidue"),
                "the slice between the anchors is not the space monitor")
        // It swallows — that is the point of it.
        let passed = "the space monitor passes space on, so the field gets "
            + "a space as well as the view getting a step"
        #expect(body.contains("return nil"), "\(passed)")
        // And only behind both halves of the guard.
        let ungated = "the space monitor takes space from a field with "
            + "text in it, which deletes spaces as a sentence is typed"
        #expect(body.contains("field.string.isEmpty"), "\(ungated)")
        let chords = "the space monitor does not check the modifiers, so "
            + "it eats ⌘-space and every other chord through space"
        #expect(body.contains("isDisjoint"), "\(chords)")
        #expect(body.contains("49"),
                "the space monitor no longer tests for the space key code")
    }

    /// **AND THE APP SPELLS NO GESTURE OF ITS OWN**, which is the argument
    /// for 2+4 over a glass card: one table, or the bindings drift between
    /// the hint, the help page and the code.
    @Test("the app never writes a gesture out by hand")
    func noFourthSource() throws {
        let src = try app()
        for gesture in ["⇧-drag moves", "drag turns", "scroll zooms",
                        "two-finger scroll"] {
            let lines = src.components(separatedBy: "\n").filter {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return t.contains(gesture) && !t.hasPrefix("//")
                    && !t.hasPrefix("///")
            }
            let copied = "the app spells `\(gesture)` itself: \(lines)"
            #expect(lines.isEmpty, "\(copied)")
        }
    }

    /// The first-load hint is armed where there is first something to turn,
    /// and it leaves on its own — a hint with no dismiss control that waits
    /// to be dismissed is the banner the line forbids.
    @Test("the first-load hint is armed once and retires itself")
    func firstLoadIsArmedAndRetires() throws {
        let src = try app()
        #expect(src.contains("firstLoadHintSpent"),
                "nothing arms the once-at-first-load hint")
        #expect(src.contains("NavigationBindings.firstLoadHint("),
                "the first-load hint is not read off the table")
        guard let r = src.range(of: "if !firstLoadHintSpent {") else {
            Issue.record("the first-load hint is no longer armed on load")
            return
        }
        let body = String(src[r.upperBound...].prefix(1600))
        let returns = "the hint is armed and never spent, so it returns on "
            + "every load"
        #expect(body.contains("firstLoadHintSpent = true"), "\(returns)")
        let sits = "the first-load hint never retires, so it sits on the "
            + "line over everything beneath it"
        #expect(body.contains("navigationHint = nil"), "\(sits)")
    }
}
