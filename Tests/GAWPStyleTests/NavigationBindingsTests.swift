import Testing
import Foundation
@testable import GAWPStyle

/// **THE ONE TABLE BEHIND THE HINT AND THE HELP PAGE.**
///
/// Marc, 2026-12-17, choosing from "How the figure should be moved": concept
/// **D · Surface**, legend **2+4** — *"The one line on modifier-hold, plus a
/// generated help section"* — `look at` clears a slab, and **keep the
/// context menu**, so ⌃-drag is not bound.
///
/// The sheet's argument for 2+4 was that one `NavigationBindings` value
/// *"feeds the help page, the one line, and the router's own tests, so a
/// binding cannot be documented and not exist"*. These are the tests that
/// make that sentence true rather than aspirational. The half that needs the
/// routers themselves is in `NavigationBindingsReachTests`, in the module
/// that has them.
@Suite("what the user is told about moving the figure")
struct NavigationBindingsTests {

    /// **THE GUARD THAT MATTERS.** A gesture has no parser, so `MenuCatalogue`'s
    /// trick — put every sentence through `Canon.parse` — has no equivalent
    /// here. `status` is the substitute: nothing reaches a user without
    /// `.works`, and `.works` is checked against the code elsewhere.
    @Test("nothing planned is ever shown to the user")
    func plannedStaysHidden() {
        let planned = NavigationBindings.all.filter { !$0.status.isLive }
        #expect(!planned.isEmpty,
                "every row claims to work, so this check proves nothing")
        let shown = NavigationBindings.helpRows()
            .map(\.gestures).joined(separator: " ")
            + PointingDevice.allCases
                .map { NavigationBindings.firstLoadHint(on: $0) }
                .joined(separator: " ")
            + HeldModifier.allCases.flatMap { m in
                PointingDevice.allCases.compactMap {
                    NavigationBindings.hint(holding: m, on: $0)
                }
            }.joined(separator: " ")
        for b in planned {
            // The gesture TEXT, because that is what a user would try. A
            // planned action may share its name with a live one on another
            // device; the gesture is the thing that would not work.
            let leaked = "`\(b.gesture)` is planned (\(b.status)) and is "
                + "shown to the user anyway"
            #expect(!shown.contains(b.gesture), "\(leaked)")
        }
    }

    @Test("every planned row says why it is not here yet")
    func plannedRowsCarryAReason() {
        for b in NavigationBindings.all {
            guard case .planned(let why) = b.status else { continue }
            let thin = "\(b.action) on \(b.device.rawValue) is planned with "
                + "no reason worth reading: \"\(why)\""
            #expect(why.count > 20, "\(thin)")
        }
    }

    /// **THE THREE THAT ALREADY WORKED, AND THE ONE THAT WAS BUILT.**
    ///
    /// Marc's message opened by asking for translation; translation has been
    /// there since the camera was built, and the first three rows went live
    /// on 2026-12-17 by being written down rather than by being built.
    /// `Centre on a residue` is the first row of this table that went live
    /// because the gesture was wired — `MetalLayerHost.onDoubleClick` and
    /// `CanvasWorkspace.recentreSentence`, the same day.
    ///
    /// Named rather than counted: if any of these stops being `.works` the
    /// hint goes quiet and the help page loses a row, and a count would not
    /// say which.
    @Test("the live bindings are exactly the ones with a hand behind them")
    func theLiveOnes() {
        let live = NavigationBindings.all.filter(\.status.isLive)
        let actions = Set(live.map(\.action))
        #expect(actions == ["Turn the figure", "Move the figure", "Zoom",
                            "Centre on a residue", "Thicken the slab",
                            "Roll", "Move the slab", "Next residue"],
                "the live set changed: \(actions.sorted())")
        // **AND ONE OF THEM IS A KEYBOARD ROW**, which was true of none of
        // them until 2026-12-23. `Next residue` is space, through a local
        // `keyDown` monitor that takes the key only while the focused field
        // is empty — see `MetalLayerHost.onNextResidue`. Asserted here
        // because the table's standing claim is that no view is ever first
        // responder, and a reader of this list is entitled to know which
        // row is the exception and why.
        let keys = live.filter { $0.device == .keyboard }.map(\.gesture)
        #expect(keys == ["space"], "live keyboard rows: \(keys)")
        // The re-centre is live on BOTH devices: macOS reports a two-finger
        // tap as a click on the same `mouseUp`, so routing the mouse row
        // routed the trackpad row too, and claiming one without the other
        // would be a row the table cannot back up.
        for d in [PointingDevice.mouse, .trackpad] {
            let missing = "`Centre on a residue` is not live on \(d.rawValue)"
            #expect(NavigationBindings.all.contains {
                $0.action == "Centre on a residue" && $0.device == d
                    && $0.status.isLive
            }, "\(missing)")
        }
        #expect(NavigationBindings.all.contains {
            $0.gesture == "⇧-drag" && $0.status.isLive
        }, "⇧-drag is no longer live — the translation Marc asked for")
        #expect(NavigationBindings.all.contains {
            $0.gesture == "pinch" && $0.device == .trackpad
                && $0.status.isLive
        }, "pinch-to-zoom is no longer live")
    }

    /// **⌃ IS NOT A MODIFIER HERE, which is Marc's ruling and not an
    /// omission.** *"Keep the context menu — don't bind ⌃-drag."* ⌃-click is
    /// a secondary click on macOS and `.contextMenu { viewportContextMenu }`
    /// sits on the viewport. A row for it would be the one binding that
    /// breaks a platform convention.
    @Test("control is not bound to anything")
    func controlIsLeftAlone() {
        #expect(HeldModifier.allCases.count == 2,
                "a third modifier appeared: \(HeldModifier.allCases)")
        #expect(!HeldModifier.allCases.contains { $0.rawValue == "⌃" })
        for b in NavigationBindings.all {
            let took = "\(b.action) binds `\(b.gesture)` — Marc kept the "
                + "context menu on ⌃-click"
            #expect(!b.gesture.contains("⌃"), "\(took)")
        }
    }

    @Test("the first-load hint is the one from the decision sheet")
    func firstLoadHintReadsOffTheTable() {
        let hint = NavigationBindings.firstLoadHint(on: .mouse)
        #expect(hint == "drag turns · scroll zooms", "the hint is `\(hint)`")
        // **AND IT IS GENERATED.** Every clause must be a live row's own
        // gesture and verb, or the hint is a fourth copy of the bindings.
        //
        // Matched against whole gestures rather than first words: the table
        // carries `double-click it` and `two-finger double-tap`, and
        // splitting a clause on spaces checked `double-click`, which no row
        // carries. The check passed only because every live gesture
        // happened to be one word.
        for piece in hint.components(separatedBy: " · ") {
            let row = NavigationBindings.all.first {
                $0.status.isLive && piece.hasPrefix("\($0.gesture) ")
            }
            let unknown = "the hint says `\(piece)`, whose gesture no live "
                + "row carries"
            #expect(row != nil, "\(unknown)")
        }
    }

    /// **AND THE HINT LEAVES OUT WHAT NEEDS AN ATOM UNDER THE POINTER.**
    ///
    /// It is read once, before the user has pointed at anything. A double-
    /// click on background writes nothing by design, so a hint promising it
    /// would be wrong wherever the pointer happened to be and would teach a
    /// new user that GAWP ignores them.
    @Test("the hint offers only gestures that work anywhere on the canvas")
    func hintSkipsTargetedGestures() {
        let hint = NavigationBindings.firstLoadHint(on: .mouse)
        for b in NavigationBindings.all where b.status.isLive
            && b.needsATarget {
            let promised = "the hint promises `\(b.gesture)`, which does "
                + "nothing unless an atom is under the pointer"
            #expect(!hint.contains(b.gesture), "\(promised)")
        }
        // And the rule is not vacuous: something IS live and targeted.
        #expect(NavigationBindings.all.contains {
            $0.status.isLive && $0.needsATarget
        }, "no live row needs a target, so this test proves nothing")
        // While the help section, read with the molecule in front of you,
        // still lists it.
        #expect(NavigationBindings.helpRows().contains {
            $0.action.hasPrefix("Centre on")
        }, "the help page does not mention the re-centre at all")
    }

    /// Holding ⇧ is the whole of legend option 2 today: it is the one
    /// modifier with a live row, and saying so is the fix for the request
    /// Marc opened with.
    @Test("holding shift says what shift does, on both devices")
    func shiftHint() {
        // **THE TWO DEVICES SAY IT DIFFERENTLY, and that is the fix.**
        // Both said `⇧-drag moves` until 2026-12-23, while the turn row
        // one line above said `click-drag` for the trackpad and `drag` for
        // the mouse. Put side by side in the navigation panel, one hand
        // appeared to have two different gestures for the same thing.
        let expected: [PointingDevice: String] = [
            .mouse: "⇧-drag moves", .trackpad: "⇧-click-drag moves",
        ]
        for (device, want) in expected {
            let hint = NavigationBindings.hint(holding: .shift, on: device)
            #expect(hint == want,
                    "\(device.rawValue) says \(hint ?? "nothing") on ⇧")
        }
    }

    /// **HOLDING ⌥ NOW SAYS SOMETHING, and until 2026-12-17 it deliberately
    /// did not.**
    ///
    /// This test used to assert the hint was `nil` on every device, under a
    /// comment saying a line reading "⌥-scroll thickens the slab" over an
    /// app with no slab would be the exact defect the table exists to
    /// prevent. `Camera.Slab` and `clip the view to N angstroms` were built
    /// the same day, so the sentence is now true and the silence would be
    /// the defect instead — a working gesture nobody is told about.
    ///
    /// The table is what changed, not this test's rule: a hint appears when
    /// a row goes `.works` and not before.
    @Test("holding option says what option does, now that it does it")
    func optionHintSpeaks() {
        for device in [PointingDevice.mouse, .trackpad] {
            let hint = NavigationBindings.hint(holding: .option, on: device)
            let silent = "⌥ on \(device.rawValue) says nothing, though a "
                + "depth row is live there"
            let h = try? #require(hint, "\(silent)")
            #expect(h?.contains("⌥-scroll") == true,
                    "⌥ on \(device.rawValue) says `\(hint ?? "")`")
        }
        // **AND THE KEYBOARD STILL SAYS NOTHING**, because it has no depth
        // row — the hint is read off the table per device, not assumed.
        #expect(NavigationBindings.hint(holding: .option, on: .keyboard)
                == nil, "the keyboard claims a depth gesture")
        #expect(HeldModifier.option.meaning == "depth")
    }

    @Test("the help section lists each live action once")
    func helpRowsAreOnePerAction() {
        let rows = NavigationBindings.helpRows()
        // Eight since 2026-12-23: `Next residue` is the eighth, and the
        // first that is a key rather than a hand.
        #expect(rows.count == 8, "\(rows.count) sections, expected 8")
        #expect(Set(rows.map(\.action)).count == rows.count,
                "an action is listed twice")
        for row in rows {
            #expect(!row.gestures.isEmpty,
                    "\(row.action) is listed with no gesture")
            // Every gesture names the device it belongs to: concept D's
            // whole premise is that the two devices answer differently.
            #expect(row.gestures.contains("("),
                    "\(row.action) does not say which device")
        }
    }

    @Test("no two rows claim the same gesture on the same device")
    func noDuplicateGestures() {
        var seen: Set<String> = []
        for b in NavigationBindings.all where b.status.isLive {
            let key = "\(b.device.rawValue)/\(b.gesture)"
            let clash = "`\(b.gesture)` on \(b.device.rawValue) is claimed "
                + "by \(b.action) and by something else"
            #expect(!seen.contains(key), "\(clash)")
            seen.insert(key)
        }
    }

    /// The modifier hold is a real number with a reason, not a magic one.
    @Test("the hold is long enough not to flash on a chord")
    func holdIsReasonable() {
        #expect(NavigationBindings.holdBeforeHint >= 0.2,
                "the hint flashes on every ⇧-drag the user already knows")
        #expect(NavigationBindings.holdBeforeHint <= 0.6,
                "the hint arrives after the user has given up")
    }
}
