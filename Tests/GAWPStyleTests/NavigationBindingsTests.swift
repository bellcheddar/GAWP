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

    /// **THE THREE THAT ALREADY WORKED.** Marc's message opened by asking for
    /// translation; translation has been there since the camera was built.
    /// If any of these three ever stops being `.works`, the hint goes quiet
    /// and the help page loses a row — so they are named rather than counted.
    @Test("the three bindings that already worked are the live ones")
    func theLiveOnes() {
        let live = NavigationBindings.all.filter(\.status.isLive)
        let actions = Set(live.map(\.action))
        #expect(actions == ["Turn the figure", "Move the figure", "Zoom"],
                "the live set changed: \(actions.sorted())")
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
        // **AND IT IS GENERATED.** Every word of it must be a gesture the
        // table carries, or the hint is a fourth copy of the bindings.
        for piece in hint.components(separatedBy: " · ") {
            let gesture = piece.components(separatedBy: " ").first ?? ""
            #expect(NavigationBindings.all.contains {
                $0.gesture == gesture && $0.status.isLive
            }, "the hint says `\(gesture)`, which no live row carries")
        }
    }

    /// Holding ⇧ is the whole of legend option 2 today: it is the one
    /// modifier with a live row, and saying so is the fix for the request
    /// Marc opened with.
    @Test("holding shift says what shift does, on both devices")
    func shiftHint() {
        for device in [PointingDevice.mouse, .trackpad] {
            let hint = NavigationBindings.hint(holding: .shift, on: device)
            #expect(hint == "⇧-drag moves",
                    "\(device.rawValue) says \(hint ?? "nothing") on ⇧")
        }
    }

    /// **AND HOLDING ⌥ SAYS NOTHING, which is the point of the status
    /// field.** ⌥ means depth, every depth row is planned, and a line
    /// reading "⌥-scroll thickens the slab" over an app with no slab would
    /// be the exact defect this table exists to prevent.
    @Test("holding option says nothing while there is no slab")
    func optionHintIsSilent() {
        for device in PointingDevice.allCases {
            let hint = NavigationBindings.hint(holding: .option, on: device)
            let lied = "⌥ on \(device.rawValue) promises `\(hint ?? "")` and "
                + "GAWP has no slab state at all"
            #expect(hint == nil, "\(lied)")
        }
        // The modifier still means something, so a hint that wants to say
        // "⌥ is depth" without naming a gesture can.
        #expect(HeldModifier.option.meaning == "depth")
    }

    @Test("the help section lists each live action once")
    func helpRowsAreOnePerAction() {
        let rows = NavigationBindings.helpRows()
        #expect(rows.count == 3, "\(rows.count) sections, expected 3")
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
