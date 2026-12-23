import Testing
import Foundation
import simd
@testable import GAWPStyle
@testable import GAWPRender
@testable import GAWPGrammar

/// **A BINDING CANNOT BE DOCUMENTED AND NOT EXIST.**
///
/// That sentence is the decision sheet's argument for legend 2+4, which Marc
/// chose on 2026-12-17, and `NavigationBindingsTests` can only get half way
/// to it: the table lives in `GAWPStyle` and the routing that implements it
/// lives here. So this is the other half — every row the table calls
/// `.works` is put to the code that would have to be doing the work.
///
/// **NOT A SOURCE GREP WHERE A CALL WILL DO.** Two of the three live actions
/// are decidable values — `DragRouting` and `ScrollZoom` were extracted on
/// 2026-12-16 for exactly this reason, after Marc ruled that the pointer
/// checks lost with the locked screen be replaced by tests of the routing
/// they exercised. The third, ⇧-drag, is a SwiftUI gesture modifier on the
/// view and has no value to call; it is asserted in `GAWPStyleTests`, which
/// holds this repository's source assertions.
@Suite("every binding GAWP claims works is answered by the code")
struct NavigationBindingsReachTests {

    /// **"Turn the figure" — a bare drag orbits.** The table says so for
    /// both devices; `DragRouting` is what decides it.
    @Test("a bare drag is routed to orbit, which is what the table claims")
    func bareDragOrbits() {
        let claimed = NavigationBindings.all.filter {
            $0.action == "Turn the figure" && $0.status.isLive
        }
        #expect(!claimed.isEmpty, "nothing claims the bare drag any more")

        let action = DragRouting.change(
            tool: .select, titleStripOwnsStart: false,
            location: CGPoint(x: 100, y: 100),
            translation: CGSize(width: 10, height: 4),
            lastDrag: .zero)
        guard case .orbit(let dx, let dy) = action else {
            let wrong = "a bare drag routes to \(action), not to orbit — "
                + "the table tells users it turns the figure"
            Issue.record("\(wrong)")
            return
        }
        // Not just "an orbit": the right sign and scale, because a router
        // that returned `.orbit(0, 0)` would satisfy the case and move
        // nothing, which is what the table's claim would then be worth.
        #expect(dx > 0 && dy > 0, "a drag right and down orbits backwards")
        #expect(dx == 10 * Camera.radiansPerPoint)
        #expect(dy == 4 * Camera.radiansPerPoint)
    }

    /// **"Zoom" — scroll zooms, on both devices.** Three live rows: the
    /// mouse's scroll, the trackpad's scroll, and the trackpad's pinch.
    /// `ScrollZoom` answers the first two.
    @Test("a scroll is worth a zoom on both devices, as the table claims")
    func scrollZooms() {
        let rows = NavigationBindings.all.filter {
            $0.action == "Zoom" && $0.gesture == "scroll" && $0.status.isLive
        }
        let devices = Set(rows.map(\.device))
        let branches = "the table claims scroll zooms on \(devices), and "
            + "`ScrollZoom` has exactly two branches"
        #expect(devices == [.mouse, .trackpad], "\(branches)")

        // **THE SIGN THE TABLE IMPLIES.** "scroll zooms" with scrolling up
        // zooming OUT would be a true sentence and the wrong program; every
        // comparable viewer zooms in.
        for precise in [true, false] {
            let up = ScrollZoom.factor(deltaY: 3, precise: precise)
            let down = ScrollZoom.factor(deltaY: -3, precise: precise)
            let which = precise ? "trackpad" : "mouse wheel"
            #expect(up < 1, "scrolling up on a \(which) zooms out")
            #expect(down > 1, "scrolling down on a \(which) zooms in")
            // A notch up undoes a notch down, which is what makes the
            // binding feel like one gesture rather than two.
            #expect(abs(up * down - 1) < 1e-5,
                    "a \(which) notch does not undo itself")
            #expect(ScrollZoom.factor(deltaY: 0, precise: precise) == 1,
                    "a \(which) event with no movement still zooms")
        }
    }

    /// **AND THE TWO DEVICES ARE REALLY DIFFERENT**, which is concept D's
    /// entire premise — *"designed for the hardware on your desk"*. If the
    /// branch collapsed, the table would be describing one device twice.
    @Test("the table's two devices are two branches, not one")
    func theDevicesDiffer() {
        let wheel = ScrollZoom.factor(deltaY: 1, precise: false)
        let pad = ScrollZoom.factor(deltaY: 1, precise: true)
        let same = "a trackpad delta and a wheel notch are worth the same, "
            + "so concept D's two columns describe one device"
        #expect(wheel != pad, "\(same)")
        let ratio = (1 - wheel) / (1 - pad)
        let collapsed = "the 20x step difference is \(ratio)x — one of the "
            + "two devices is being driven at the other's scale"
        #expect(ratio > 15 && ratio < 25, "\(collapsed)")
    }

    /// **THE LASSO AND THE TITLE STRIP STILL WIN**, which the table does not
    /// mention and must not break. A navigation hint that said "drag turns
    /// the figure" while a drag in lasso mode drew a path would be accurate
    /// about the camera and wrong about the app.
    @Test("the hint's bare drag yields to the two things that outrank it")
    func whatOutranksTheBareDrag() {
        #expect(DragRouting.change(
            tool: .select, titleStripOwnsStart: true,
            location: .zero, translation: CGSize(width: 10, height: 10),
            lastDrag: .zero) == .titleStrip)
        let lasso = DragRouting.change(
            tool: .lasso, titleStripOwnsStart: false,
            location: CGPoint(x: 7, y: 9),
            translation: CGSize(width: 10, height: 10), lastDrag: .zero)
        #expect(lasso == .lasso(CGPoint(x: 7, y: 9)))
    }
}

/// **A RE-CENTRE MOVES THE PIVOT AND NOT THE ZOOM.**
///
/// `PivotRecentreTests` in `GAWPStyleTests` holds the sentence — that it
/// parses, canonicalises to itself, uses `pan` rather than `lookAt`, and
/// writes its numbers the way the drag does. It cannot hold this one:
/// `Camera` is in `GAWPRender` and `GAWPStyle` does not depend on it.
///
/// The claim is the one the menu item's title rests on. Concept D's row is
/// headed "Centre of rotation", and a sentence that parsed, read back
/// correctly and quietly changed the distance would pass every test in the
/// other file.
@Suite("a re-centre moves the pivot and leaves the zoom alone")
struct PivotRecentreCameraTests {

    @Test("moving the target does not move the distance")
    func targetMovesAlone() {
        var camera = Camera(isOrthographic: false)
        camera.target = SIMD3<Float>(0, 0, 0)
        let distance = camera.distance
        let eye = camera.eye
        camera.target = SIMD3<Float>(5, -3, 2)
        #expect(camera.distance == distance,
                "the pivot moved and took the zoom with it")
        let stuck = "the target moved and the eye did not, so the camera "
            + "is looking somewhere else from the same place"
        #expect(camera.eye != eye, "\(stuck)")
    }

    /// **AND `lookAt` IS THE ONE THAT DOES BOTH**, which is why the
    /// re-centre is not written as one. If framing ever stopped changing
    /// the distance, `pan` and `look at` would be the same verb and this
    /// distinction — and the menu item's title — would be arbitrary.
    @Test("framing is the verb that does move the distance")
    func framingMovesIt() throws {
        var camera = Camera(isOrthographic: false)
        let s = try VectorFigureTests.structure("1ubq.cif")
        let before = camera.distance
        _ = camera.frame(on: Array(0..<s.atomCount), in: s)
        let same = "framing left the distance alone, so `pan` and `look "
            + "at` are the same gesture and the item's title is arbitrary"
        #expect(camera.distance != before, "\(same)")
    }
}

/// **THE RE-CENTRE'S POINT, ON A REAL STRUCTURE.**
///
/// The reach tests in `GAWPStyleTests` say the app calls
/// `ViewportLabels.anchor` and `PivotRecentre.sentence`; neither says the
/// pair produces a usable point on a real molecule. The app target is not
/// testable and the pick needs a window, so this exercises the half that
/// does not: residue → anchor → sentence, which is every line of
/// `recentreSentence` after the pick.
@Suite("where a double-tap puts the pivot on a real structure")
struct PivotAnchorTests {

    @Test("every residue of 1UBQ yields a sentence the grammar accepts")
    func everyResidue() throws {
        let s = try VectorFigureTests.structure("1ubq.cif")
        let caID = ViewportLabels.alphaCarbonID(in: s)
        #expect(caID != nil, "1UBQ has no atom named CA")
        var written = 0
        for r in 0..<s.residueCount {
            guard let p = ViewportLabels.anchor(of: r, in: s, caID: caID)
            else { continue }
            let line = PivotRecentre.sentence(x: p.x, y: p.y, z: p.z)
            let refused = "residue \(r) anchors at \(p) and writes "
                + "`\(line)`, which the grammar refuses"
            #expect((try? Canon.parse(line)) != nil, "\(refused)")
            written += 1
        }
        #expect(written == s.residueCount,
                "\(written) of \(s.residueCount) residues anchor anywhere")
    }

    /// **THE Cα, NOT THE CENTROID, where there is one** — the claim the
    /// anchor was made public on. An arginine's centroid is over a Å from
    /// its Cα, which is a pivot visibly off the ribbon it is named for.
    @Test("it centres on the alpha carbon, not the sidechain's middle")
    func notTheCentroid() throws {
        let s = try VectorFigureTests.structure("1ubq.cif")
        let caID = try #require(ViewportLabels.alphaCarbonID(in: s))
        var differed = 0
        for r in 0..<s.residueCount {
            let res = s.residues[r]
            guard res.atoms.count > 4 else { continue }
            guard let onCA = ViewportLabels.anchor(of: r, in: s, caID: caID),
                  let centroid = ViewportLabels.anchor(of: r, in: s,
                                                       caID: nil)
            else { continue }
            if simd_length(onCA - centroid) > 0.5 { differed += 1 }
            // And the point IS an atom of the residue, which a centroid
            // need not be — the pivot has to sit on the molecule.
            let sits = res.atoms.contains {
                simd_length(SIMD3(s.atoms.x[$0], s.atoms.y[$0],
                                  s.atoms.z[$0]) - onCA) < 0.001
            }
            let adrift = "residue \(r) anchors at \(onCA), which is not "
                + "any of its atoms"
            #expect(sits, "\(adrift)")
        }
        let blind = "no residue's Cα differs from its centroid by 0.5 Å, "
            + "so this test cannot tell the two apart and proves nothing"
        #expect(differed > 20, "\(blind)")
    }
}

/// **WHAT THE SPACE KEY STEPS THROUGH**, Marc 2026-12-23.
///
/// `ViewportLabels.nextAnchored` is the only part of the step a test can
/// reach — the monitor needs a window and the app target is not testable —
/// and it is also the only part with a bug to find. Both of its behaviours
/// are failure modes first: a walk that stops on an atomless residue makes
/// space a dead key, and a walk that wraps flies the camera the length of
/// the molecule on one press.
@Suite("where the space key steps")
struct NextResidueStepTests {

    @Test("it walks every residue of 1UBQ in order, once each")
    func walksTheChain() throws {
        let s = try VectorFigureTests.structure("1ubq.cif")
        let caID = ViewportLabels.alphaCarbonID(in: s)
        var seen: [Int] = []
        var cursor = -1
        while let hit = ViewportLabels.nextAnchored(
                from: cursor + 1, in: s, caID: caID) {
            seen.append(hit.residue)
            cursor = hit.residue
        }
        let walked = "the walk visited \(seen.count) of \(s.residueCount) "
            + "residues, first \(seen.prefix(3)) last \(seen.suffix(3))"
        #expect(seen == Array(0..<s.residueCount), "\(walked)")
        // **AND THE WALK ENDS.** The loop above terminating is itself the
        // assertion that it does not wrap; this says so out loud, because a
        // wrapping walk would have hung the test rather than failed it.
        #expect(ViewportLabels.nextAnchored(
            from: s.residueCount, in: s, caID: caID) == nil,
            "the walk wrapped past the last residue")
    }

    /// **THE POSITIVE CONTROL, AND THE FIRST VERSION OF IT WAS A NO-OP.**
    ///
    /// This asked 1UBQ for an atomless residue, and returned early when it
    /// found none. It passed in 21 ms having tested nothing — and 1UBQ has
    /// none by construction: `PivotAnchorTests.everyResidue`, forty lines
    /// up, asserts that every one of its residues anchors. The skip branch
    /// in `nextAnchored` was unverified while a green test stood over it.
    ///
    /// An atomless residue is a real thing, not a defensive guess:
    /// `Residue.isObserved` is *"false when the sequence declares this
    /// residue but no atom was observed — a disordered loop"*, and `atoms`
    /// is documented as *"Empty when unobserved"*. So the fixture has to be
    /// one with a disordered loop in it, and the test has to SAY SO when it
    /// cannot find one, rather than passing quietly.
    @Test("an atomless residue is stepped over, not stopped on")
    func skipsTheEmpty() throws {
        // Ordered worst-behaved first: a spike and a GPCR are the structures
        // most likely to carry unmodelled loops.
        let candidates = ["6vxx.cif", "2rh1.cif", "5va2.cif", "1bl8.cif",
                          "1n8z.cif", "1hho.cif"]
        var exercised = 0
        var checked: [String] = []
        for name in candidates {
            guard let s = try? VectorFigureTests.structure(name) else {
                continue
            }
            checked.append(name)
            let caID = ViewportLabels.alphaCarbonID(in: s)
            let gaps = (0..<s.residueCount).filter {
                s.residues[$0].atoms.isEmpty
            }
            guard let gap = gaps.first else { continue }
            // **STEPPED OVER, AND TO THE RIGHT PLACE.** Asking from the gap
            // itself must return a LATER residue, never the gap and never
            // nil — unless the gap runs to the end of the file, which is
            // itself the stop-at-the-end case and not this one.
            let hit = ViewportLabels.nextAnchored(from: gap, in: s,
                                                  caID: caID)
            let tailIsAllGap = (gap..<s.residueCount).allSatisfy {
                s.residues[$0].atoms.isEmpty
            }
            if tailIsAllGap {
                let ran = "\(name): residue \(gap) begins an unobserved "
                    + "tail, so the walk should stop, and it returned "
                    + "\(String(describing: hit?.residue))"
                #expect(hit == nil, "\(ran)")
            } else {
                let stopped = "\(name): the walk stopped on residue "
                    + "\(gap), which has no atoms, instead of stepping "
                    + "over it to \(String(describing: hit?.residue))"
                #expect(hit != nil, "\(stopped)")
                #expect(hit.map { $0.residue > gap } == true, "\(stopped)")
            }
            exercised += 1
        }
        // **THE CONTROL ITSELF.** If no fixture on this machine has an
        // unobserved residue then the branch above never ran, and this test
        // is the no-op its first version was. Fail, rather than pass in
        // silence.
        let none = "none of the fixtures read (\(checked.joined(separator: ", "))) has an atomless residue, so the skip branch was never exercised and this test proves nothing"
        #expect(exercised > 0, "\(none)")
    }

    /// **THE INVERTED CHECK.** A walker that returned nil for everything
    /// would pass "it stops at the end" and "it skips the empty" both. The
    /// first residue must actually come back.
    @Test("it does not simply refuse everything")
    func givesSomethingBack() throws {
        let s = try VectorFigureTests.structure("1ubq.cif")
        let caID = ViewportLabels.alphaCarbonID(in: s)
        let first = try #require(
            ViewportLabels.nextAnchored(from: 0, in: s, caID: caID),
            "nothing anchors in 1UBQ at all")
        #expect(first.residue == 0, "the walk starts at \(first.residue)")
        let stubbed = "residue 0 anchors at the origin, which is the value "
            + "a stubbed anchor returns"
        #expect(first.point != SIMD3<Float>(repeating: 0), "\(stubbed)")
        // A negative cursor is what an unset one becomes: `(nil ?? -1) + 1`.
        let fromNegative = ViewportLabels.nextAnchored(
            from: -5, in: s, caID: caID)
        #expect(fromNegative?.residue == 0,
                "a cursor before the chain did not clamp to its start")
    }
}
