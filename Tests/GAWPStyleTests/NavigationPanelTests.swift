import Testing
@testable import GAWPStyle

/// **THE PANEL'S CONTENT, AND WHETHER IT IS A FOURTH COPY.**
///
/// Marc chose concept R on 2026-12-23 — a glass card at the top left of the
/// canvas with a device switch in its header. `NavigationBindings`' own
/// header records that a glass card was considered and REJECTED a week
/// earlier, for saying the bindings in a second place; what makes this one
/// allowed is that it says them in no place of its own. These tests are that
/// claim.
@Suite("what the navigation panel says, and where it got it")
struct NavigationPanelTests {

    // ------------------------------------------------------------------
    // THE CHORD SPLIT.

    @Test("a chord splits into what is held and what is done")
    func theSplit() {
        let cases: [(String, String, String)] = [
            ("drag", "", "drag"),
            ("⇧-drag", "⇧", "drag"),
            ("⇧-click-drag", "⇧", "click-drag"),
            ("⌥-scroll", "⌥", "scroll"),
            ("⇧⌥-scroll", "⇧⌥", "scroll"),
            // **THE HYPHEN IS NOT THE SEPARATOR.** Both of these carry one
            // and no modifier; splitting on the first `-` would file `click`
            // and `two` as keys.
            ("click-drag", "", "click-drag"),
            ("two-finger twist", "", "two-finger twist"),
            ("double-tap it", "", "double-tap it"),
            ("pinch", "", "pinch"),
        ]
        for (gesture, keys, hand) in cases {
            let got = NavigationPanel.split(gesture)
            let wrong = "`\(gesture)` split to keys `\(got.keys)` and hand "
                + "`\(got.hand)`, expected `\(keys)` and `\(hand)`"
            #expect(got.keys == keys && got.hand == hand, "\(wrong)")
        }
    }

    /// **EVERY LIVE GESTURE SPLITS WITHOUT LOSING A CHARACTER.** A split that
    /// dropped or duplicated anything would show up as a row that reads
    /// wrong, and the cases above are only the ones I thought of.
    @Test("no live gesture loses anything in the split")
    func theSplitIsLossless() {
        for b in NavigationBindings.all where b.status.isLive {
            let (keys, hand) = NavigationPanel.split(b.gesture)
            let rebuilt = keys.isEmpty ? hand : "\(keys)-\(hand)"
            #expect(rebuilt == b.gesture,
                    "`\(b.gesture)` rebuilt as `\(rebuilt)`")
        }
    }

    /// **`held` IS THE WRONG FIELD, and this is the row that proves it.**
    ///
    /// `Move the slab` is `⇧⌥-scroll` and carries `held: .option`. A KEY
    /// column driven by `held` would say ⌥, and a user following the panel
    /// would thicken the slab instead of moving it — the two gestures the
    /// scroll handler deliberately tests in order precisely because ⇧⌥
    /// contains ⌥.
    @Test("the key column does not come from held")
    func heldWouldBeWrong() throws {
        let row = try #require(NavigationBindings.all.first {
            $0.action == "Move the slab" && $0.device == .mouse
        })
        let premise = "the premise changed: held is now "
            + "\(String(describing: row.held))"
        #expect(row.held == .option, "\(premise)")
        #expect(NavigationPanel.split(row.gesture).keys == "⇧⌥",
                "the panel would say \(NavigationPanel.split(row.gesture).keys)")
    }

    // ------------------------------------------------------------------
    // THE CAPS.

    /// **⌘ IS IMPLICIT ON EVERY MENU SHORTCUT**, because
    /// `GAWPApp.modifiers(_:)` starts from `[.command]`. A cap reading `⌥1`
    /// would be wrong on all six protein styles.
    @Test("a menu cap carries the command key the app always adds")
    func capsCarryCommand() throws {
        let cartoon = try #require(NavigationPanel.keyedCommands.first {
            $0.sentence == "show the protein as cartoon"
        })
        #expect(NavigationPanel.cap(for: cartoon) == "⌥⌘1",
                "cartoon reads \(NavigationPanel.cap(for: cartoon) ?? "nil")")
        let ligand = try #require(NavigationPanel.keyedCommands.first {
            $0.sentence == "look at the ligand"
        })
        #expect(NavigationPanel.cap(for: ligand) == "⇧⌘0",
                "the ligand reads \(NavigationPanel.cap(for: ligand) ?? "nil")")
    }

    @Test("a command with no shortcut gets no cap")
    func noKeyNoCap() {
        let bare = MenuCommand("Something", "select nothing")
        #expect(NavigationPanel.cap(for: bare) == nil,
                "a keyless command was given a cap")
    }

    // ------------------------------------------------------------------
    // THE GROUPS.

    @Test("the view group is the only one open on load")
    func oneGroupOpen() {
        let groups = NavigationPanel.groups(on: .trackpad)
        let open = groups.filter(\.openOnLoad).map(\.title)
        #expect(open == ["Move the view"], "open on load: \(open)")
        #expect(groups.count > 1, "there is only one group, so nothing folds")
    }

    /// **ONE ROW PER ACTION, NOT PER BINDING.** The trackpad has two live
    /// `Zoom` rows and the panel must show one line saying both.
    @Test("the trackpad's two zoom bindings become one row")
    func zoomJoins() throws {
        let rows = NavigationPanel.viewRows(on: .trackpad)
        let zoom = try #require(rows.first { $0.name == "Zoom" })
        #expect(rows.filter { $0.name == "Zoom" }.count == 1,
                "Zoom appears \(rows.filter { $0.name == "Zoom" }.count) times")
        #expect(zoom.hand == "pinch or scroll", "zoom reads `\(zoom.hand)`")
        #expect(zoom.keys.isEmpty, "zoom claims the key `\(zoom.keys)`")
    }

    /// **ROLL IS A TRACKPAD ROW AND A MOUSE HAS NO SUBSTITUTE FOR IT.** The
    /// panel must not invent one, and must not drop the fact either: on a
    /// mouse the action is simply absent, which is what a one-surface device
    /// means.
    @Test("roll is on the trackpad and nowhere on the mouse")
    func rollIsTrackpadOnly() {
        let pad = NavigationPanel.viewRows(on: .trackpad).map(\.name)
        let mouse = NavigationPanel.viewRows(on: .mouse).map(\.name)
        #expect(pad.contains("Roll"), "the trackpad lost Roll")
        #expect(!mouse.contains("Roll"), "the mouse claims it can Roll")
    }

    /// **THE KEYBOARD ROW SHOWS ON BOTH DEVICES.** `space` is a key, so it
    /// is as true with a mouse in hand as with a trackpad, and it belongs in
    /// the KEY column with nothing for the hand.
    @Test("the space row rides along on both devices")
    func spaceOnBoth() throws {
        for device in [PointingDevice.trackpad, .mouse] {
            let rows = NavigationPanel.viewRows(on: device)
            let next = try #require(rows.first { $0.name == "Next residue" },
                                    "\(device.rawValue) has no Next residue")
            #expect(next.keys == "space", "it reads `\(next.keys)`")
            #expect(next.hand.isEmpty,
                    "it claims the hand does `\(next.hand)`")
        }
    }

    /// **THE GUARD THAT MATTERS: NOTHING IS SILENTLY DROPPED.**
    ///
    /// The panel groups the catalogue's keyed commands by the menu tree they
    /// came from. Add a tree to `MenuCatalogue` and forget to list it in
    /// `commandSources` and its shortcuts vanish from the panel with nothing
    /// to say so — the exact shape of defect the one-table rule exists to
    /// prevent. This asserts the two sets are equal.
    @Test("every keyed command in the catalogue reaches the panel")
    func nothingIsDropped() {
        let inPanel = Set(NavigationPanel.groups(on: .trackpad)
            .flatMap(\.rows).compactMap(\.sentence))
        let inCatalogue = Set(NavigationPanel.keyedCommands.map(\.sentence))
        let missing = inCatalogue.subtracting(inPanel)
        let gone = "the panel drops \(missing.count) keyed command(s): "
            + "\(missing.sorted().prefix(5).joined(separator: " | "))"
        #expect(missing.isEmpty, "\(gone)")
        // And the inverse: the panel invents nothing.
        let invented = inPanel.subtracting(inCatalogue)
        let made = "the panel shows \(invented.sorted()) which the "
            + "catalogue does not have"
        #expect(invented.isEmpty, "\(made)")
    }

    /// **AND THE SET IS NOT EMPTY**, or every assertion above is vacuous.
    ///
    /// The row count was `>= 20` here and failed at 18 — a number I guessed
    /// rather than measured, which is the wrong kind of check twice over: it
    /// passes a panel missing two rows and fails a correct one. It asserts
    /// the exact identity instead, which needs no maintaining as rows are
    /// added: the panel's rows are its view rows plus the catalogue's keyed
    /// commands, and nothing else.
    @Test("the catalogue has keyed commands at all")
    func theControl() {
        let few = "only \(NavigationPanel.keyedCommands.count) keyed "
            + "commands, so the drop test proves little"
        #expect(NavigationPanel.keyedCommands.count >= 10, "\(few)")
        let rows = NavigationPanel.groups(on: .trackpad).flatMap(\.rows)
        let want = NavigationPanel.viewRows(on: .trackpad).count
            + NavigationPanel.keyedCommands.count
        let off = "the panel has \(rows.count) rows; its sources hold "
            + "\(want) (\(NavigationPanel.viewRows(on: .trackpad).count) "
            + "gestures + \(NavigationPanel.keyedCommands.count) keys)"
        #expect(rows.count == want, "\(off)")
        #expect(!rows.isEmpty, "the panel is empty")
    }

    /// **A TITLE COLLISION MUST FAIL, NOT VANISH.**
    ///
    /// The group builder used to deduplicate rows by name, so two keyed
    /// commands sharing a title would have silently become one. None do
    /// today. `MenuCatalogue.paths`' own comment is the warning: leaf titles
    /// stopped being unique when nouns moved into submenus, and `Sticks` is
    /// three items. If a second one ever takes a shortcut, this says so.
    @Test("no two rows in a group share a title")
    func titlesAreUnique() {
        for group in NavigationPanel.groups(on: .trackpad) {
            let names = group.rows.map(\.name)
            let dupes = Set(names.filter { n in
                names.filter { $0 == n }.count > 1
            })
            let clash = "\(group.title) lists \(dupes.sorted()) twice, so "
                + "the panel shows one row where two shortcuts exist"
            #expect(dupes.isEmpty, "\(clash)")
        }
    }

    /// **NO ROW IS BLANK IN BOTH COLUMNS.** A line with neither a key nor a
    /// gesture tells the reader nothing and means the row was assembled from
    /// a binding the panel did not understand.
    @Test("no row is empty in both columns")
    func noMuteRows() {
        for device in [PointingDevice.trackpad, .mouse] {
            for row in NavigationPanel.groups(on: device).flatMap(\.rows) {
                let mute = "\(device.rawValue): `\(row.name)` has neither a "
                    + "key nor a gesture"
                #expect(!(row.keys.isEmpty && row.hand.isEmpty), "\(mute)")
            }
        }
    }

    // ------------------------------------------------------------------
    // THE VIEW. Source reads, because `GAWPApp` is not a testable target —
    // anchored on the call itself rather than on a character window, which
    // is the mistake `theMonitorIsTransparent` was just repaired for.

    /// **IT MUST NOT REACH AN EXPORT, which is half of why the card was
    /// rejected in the first place.**
    ///
    /// `NavigationBindings`' header: *"a legend drawn on the canvas is
    /// furniture, which exports — a navigation hint in the PNG is a defect,
    /// not a feature."* Every other surface flattens to the glass fallback
    /// while a snapshot rasterises; this one has to vanish, and
    /// `glassSurface`'s fallback would have drawn it instead.
    @Test("the panel disappears while a snapshot is rasterising")
    func notInTheExport() throws {
        let view = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/NavigationPanelView.swift")
        guard let r = view.range(of: "GAWPApp.isRenderingSnapshot") else {
            let exported = "the panel does not consult isRenderingSnapshot, "
                + "so it draws into exported figures"
            Issue.record("\(exported)")
            return
        }
        // The branch taken must be EmptyView, not a flattened card.
        let after = String(view[r.upperBound...].prefix(120))
        #expect(after.contains("EmptyView"),
                "the snapshot branch is `\(after.prefix(60))`")
    }

    /// **AND IT MUST BE REACHED.** A view that compiles and is called from
    /// nowhere is this project's commonest defect; the panel is useless if
    /// the canvas never draws it.
    @Test("the canvas draws the panel, top-leading, canvas only")
    func theCanvasDrawsIt() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: "NavigationPanelView(") else {
            Issue.record("nothing in the app builds a NavigationPanelView")
            return
        }
        // The guards sit immediately above the call, so a slice back from
        // it is the overlay that holds it.
        let lo = app.index(r.lowerBound, offsetBy: -400,
                           limitedBy: app.startIndex) ?? app.startIndex
        let above = String(app[lo..<r.lowerBound])
        #expect(above.contains("topLeading"),
                "the panel is not in a top-leading overlay")
        #expect(above.contains("workspace == .canvas"),
                "the panel draws in workspaces that have no figure")
        #expect(above.contains("showingHelp"),
                "the panel draws over the help page")
    }

    /// **THE VIEW SPELLS NO BINDING OF ITS OWN**, which is the whole of the
    /// argument that this card is allowed to exist. `noFourthSource` holds
    /// the same property over the app; this holds it over the one file whose
    /// entire job is displaying bindings.
    @Test("the panel view contains no gesture and no key")
    func theViewSpellsNothing() throws {
        let view = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/NavigationPanelView.swift")
        // **STRING LITERALS, NOT LINES.** Scanning whole lines made this
        // fail on `dragStart` and `monospacedDigit` — an identifier that
        // happens to contain "drag" or "space" is not the view spelling a
        // gesture, and a test that cannot tell those apart would be
        // answered by renaming a variable. What the claim is actually
        // about is text the view could DRAW, so it reads the quoted
        // strings and nothing else.
        for literal in ["drag", "scroll", "pinch", "twist", "double-tap",
                        "space", "⌘", "⇧", "⌥"] {
            let found = Self.quoted(in: view).filter { $0.contains(literal) }
            let copied = "the view spells `\(literal)` itself, in: \(found)"
            #expect(found.isEmpty, "\(copied)")
        }
    }

    /// Every string literal in a Swift source, by a scan that knows an
    /// escaped quote from a closing one.
    static func quoted(in source: String) -> [String] {
        var out: [String] = []
        var current = ""
        var inside = false
        var escaped = false
        for ch in source {
            if escaped { if inside { current.append(ch) }; escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "\"" {
                if inside { out.append(current); current = "" }
                inside.toggle()
                continue
            }
            if inside { current.append(ch) }
            if ch == "\n" { inside = false; current = "" }
        }
        return out
    }
}

import AppKit

/// **EVERY BORROWED GLYPH RESOLVES.** The whole app, not just the panel.
///
/// `Image(systemName:)` with a name SwiftUI does not know draws NOTHING —
/// no placeholder, no warning, no crash. `dot.grid.2x3` looked like a real
/// symbol, compiled, passed every test, and the navigation panel's drag
/// handle was simply absent until someone looked at a screenshot. Fourteen
/// other names across four files were one typo away from the same.
extension NavigationPanelTests {

    /// **IT STARTS AS THE PILL.** Marc, 2026-12-23. The top-left corner is
    /// the part of the window this project has twice emptied on purpose, so
    /// a reference card that opens over the figure every launch is the
    /// furniture that was removed, returning. One click opens it.
    ///
    /// Two facts, because the second is the one that rots: the default is
    /// the pill, AND `resetSession` puts it back to the pill rather than to
    /// the card. A reset that opened the panel would quietly undo the
    /// decision on every new session, and nothing else would notice.
    /// **THIS READ THE SOURCE AND HAS BEEN MADE TO RUN THE DECISION.**
    ///
    /// It asserted `shell.contains("var navigationMinimised = true")`, and
    /// on 2026-12-24 it went red for an edit that did not change the
    /// behaviour: the literal became an expression evaluating to `true`. A
    /// prose match fails when the spelling moves and passes when the
    /// MEANING moves, which is the wrong way round. `startsMinimised` is a
    /// function in `GAWPStyle` now and this calls it.
    @Test("the panel opens minimised, and a reset leaves it that way")
    func startsMinimised() throws {
        #expect(NavigationPanel.startsMinimised(launchArguments: []),
                "the navigation panel no longer starts as its pill")
        #expect(NavigationPanel.startsMinimised(
                    launchArguments: ["GAWP", "--open", "1atp"]),
                "an ordinary launch no longer starts as the pill")
        // The one thing that opens it, and the reason it has to: `--navrow`
        // names a row INSIDE the card.
        #expect(!NavigationPanel.startsMinimised(
                    launchArguments: ["GAWP", "--navrow", "Move the figure"]),
                "--navrow left the card shut, so it photographs the pill")

        // And nothing in the app opens it behind the decision's back --
        // `resetSession` puts it back to the pill rather than to the card.
        let shell = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!shell.contains("navigationMinimised = false"),
                "something sets the panel open; it starts and resets as the pill")
    }

    // ------------------------------------------------------------------
    // NOT OVER THE SPLASH.

    /// **THE CARD AND THE SPLASH DOORS CANNOT BOTH DRAW.**
    ///
    /// 1.85 shipped with the card over the opening doors. The overlay asked
    /// whether the canvas was the active workspace and whether help was up,
    /// and both answers were the permissive one on launch — because the
    /// splash is not a workspace and not a sheet. It is the ABSENCE of a
    /// structure, which neither condition mentioned.
    ///
    /// This asserts the relationship rather than the literal: the doors draw
    /// on `structure == nil` and the card on `structure != nil`, so they are
    /// complements and no third state can show both. A test naming only the
    /// card's own condition would still pass if someone changed what the
    /// doors key on.
    @Test("the card is gated on a loaded structure, the splash on none")
    func notOverTheSplash() throws {
        let shell = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/GAWPApp.swift")

        let doors = "if structure == nil, GAWPApp.snapshotFigure == nil {"
        let doorsMoved = "the splash doors no longer draw on an absent"
            + " structure, so the navigation card's guard is no longer its"
            + " complement"
        #expect(shell.contains(doors), "\(doorsMoved)")

        // The card's own guard, taken as the lines between the overlay and
        // the view it builds, so a condition added later is read too.
        let opened = shell.components(
            separatedBy: ".overlay(alignment: .topLeading) {")
        let count = opened.count - 1
        let notOne = "expected exactly one top-leading overlay in the shell,"
            + " found \(count)"
        #expect(opened.count == 2, "\(notOne)")
        let guardText = opened.last?
            .components(separatedBy: "NavigationPanelView(").first ?? ""
        // **`shownStructure`, NOT `structure` — 2026-12-29.**
        //
        // The card is gated on a structure being loaded, and that is still
        // what this asserts; what changed is WHICH structure it reads. The
        // raw `@State` is nil in an offscreen render, so the card was the
        // one piece of chrome no capture could show. `shownStructure` is
        // the same value in a live session and the snapshot's fallback in
        // a render, so the complement with the splash doors holds either
        // way: a store shot has a figure, so the doors stay away, and
        // `--splash` has neither, so the card does.
        //
        // Asserted on the capital S, because "shownStructure != nil"
        // contains neither "structure != nil" nor the old spelling — a
        // matcher that passed on both would be measuring nothing.
        let ungated = "the navigation card is not gated on a loaded"
            + " structure, so it draws over the splash doors as 1.85 did"
        #expect(guardText.contains("shownStructure != nil"), "\(ungated)")
    }
}

@Suite("Borrowed glyphs exist")
struct SystemSymbolTests {

    @Test("every Image(systemName:) in the app names a real symbol")
    func everySymbolResolves() throws {
        let dir = SourceAssertionReachTests.root
            .appendingPathComponent("Sources/GAWPApp")
        var missing: [String] = []
        var found: Set<String> = []
        var checked = 0
        for file in try FileManager.default
            .contentsOfDirectory(atPath: dir.path).filter({ $0.hasSuffix(".swift") }) {
            let src = try String(contentsOf: dir.appendingPathComponent(file),
                                 encoding: .utf8)
            for raw in src.components(separatedBy: "systemName: \"").dropFirst() {
                guard let name = raw.components(separatedBy: "\"").first,
                      !name.isEmpty else { continue }
                checked += 1
                found.insert(name)
                if NSImage(systemSymbolName: name,
                           accessibilityDescription: nil) == nil {
                    missing.append("\(file): \(name)")
                }
            }
        }
        // **THE POSITIVE CONTROL, ANCHORED ON A NAME AND NOT A NUMBER.**
        // A count would be a threshold I guessed — and the first guess was
        // wrong, because only LITERAL names are scannable: several call
        // sites build the name from a ternary or a function, which no
        // source scan can resolve. Naming one symbol the panel certainly
        // draws fails loudly if the scan ever stops finding anything,
        // without pretending to know how many there are.
        #expect(found.contains("chevron.up"),
                "the scan found \(checked) names and not chevron.up, which the panel draws — the scan is broken, not the app")
        let names = missing.sorted().joined(separator: ", ")
        #expect(missing.isEmpty,
                "these draw nothing at all, silently: \(names)")
    }
}
