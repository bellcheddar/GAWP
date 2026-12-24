import Testing
import Foundation
import simd
@testable import GAWPStyle
@testable import GAWPGrammar

/// **THE PANEL'S XYZ IS THE CANVAS'S, AND ONE SLIDER MOVES ONE AXIS.**
///
/// Marc, 2026-12-24: *"the translation sliders y and z need adding, and
/// some of the sliders produce diagonal movement which doesn't make sense,
/// the xyz needs to be relative to the screen and canvas"*.
///
/// The old template was `pan the view to %@ 0 0`. Every test here fails
/// against it: it zeroes two axes, and its x is the file's.
@Suite("the pan sliders move along the canvas")
struct ViewAxisPanTests {

    /// A camera that has been orbited, so that NO screen axis coincides
    /// with a file axis. A basis aligned with the file would let the old
    /// world-space behaviour pass by luck, which is the whole trap.
    static let right = SIMD3<Float>(0.6, 0.8, 0)
    static let up = SIMD3<Float>(-0.48, 0.36, 0.8)
    static let forward = simd_cross(right, up)
    /// 6XOX's measured centre: the structure that moved 209 Å.
    static let target = SIMD3<Float>(113.4, 117.1, 130.6)

    private func numbers(_ sentence: String) throws -> SIMD3<Float> {
        let parts = sentence.split(separator: " ").compactMap { Float($0) }
        #expect(parts.count == 3, "three coordinates in \(sentence)")
        return SIMD3(parts[0], parts[1], parts[2])
    }

    @Test("the resting value leaves the camera where it is")
    func restingValueIsNoMove() throws {
        for axis in CommandLayer.ViewAxis.allCases {
            let s = try #require(CommandLayer.axisPan(
                axis, angstroms: 0, from: Self.target,
                right: Self.right, up: Self.up, forward: Self.forward))
            let t = try numbers(s)
            let moved = simd_length(t - Self.target)
            // THE DEFECT, EXACTLY: the old template's resting sentence was
            // `pan the view to 0 0 0`, which moved 6XOX 208.9 A.
            #expect(moved < 0.1,
                    "\(axis.rawValue) at rest moved the target \(moved) A")
        }
    }

    @Test("each slider moves along its own axis and no other")
    func noDiagonal() throws {
        let basis: [CommandLayer.ViewAxis: SIMD3<Float>] = [
            .across: simd_normalize(Self.right),
            .up: simd_normalize(Self.up),
            .towards: simd_normalize(Self.forward),
        ]
        for (axis, direction) in basis {
            let s = try #require(CommandLayer.axisPan(
                axis, angstroms: 10, from: Self.target,
                right: Self.right, up: Self.up, forward: Self.forward))
            let delta = try numbers(s) - Self.target
            // Parallel to its own axis: the component along it is the whole
            // length, so nothing is left over for the other two.
            let along = simd_dot(delta, direction)
            let sideways = simd_length(delta - direction * along)
            #expect(abs(along - 10) < 0.2,
                    "\(axis.rawValue) moved \(along) A along itself, wanted 10")
            #expect(sideways < 0.2,
                    "\(axis.rawValue) also moved \(sideways) A sideways")
        }
    }

    @Test("the axes are the camera's, not the file's")
    func axesAreTheCameras() throws {
        // `across` on this orbited camera must NOT be the file's x. The old
        // template could only ever move along the file's x, so this is the
        // half of the report about the screen rather than the diagonal.
        let s = try #require(CommandLayer.axisPan(
            .across, angstroms: 10, from: Self.target,
            right: Self.right, up: Self.up, forward: Self.forward))
        let delta = try numbers(s) - Self.target
        let fileX = SIMD3<Float>(1, 0, 0)
        let offFileAxis = simd_length(delta - fileX * simd_dot(delta, fileX))
        #expect(offFileAxis > 1,
                "across the canvas came out parallel to the file's x")
    }

    @Test("every slider value parses at both ends and in the middle")
    func wholeRangeParses() throws {
        for axis in CommandLayer.ViewAxis.allCases {
            for a in stride(from: -30.0, through: 30.0, by: 1.0) {
                let s = try #require(CommandLayer.axisPan(
                    axis, angstroms: a, from: Self.target,
                    right: Self.right, up: Self.up, forward: Self.forward))
                #expect((try? Canon.parse(s)) != nil,
                        "GAWP refused \(s)")
            }
        }
    }

    @Test("a degenerate basis writes no sentence rather than a NaN one")
    func degenerateBasisIsRefused() {
        #expect(CommandLayer.axisPan(.across, angstroms: 5, from: Self.target,
                                     right: .zero, up: Self.up,
                                     forward: Self.forward) == nil)
        #expect(CommandLayer.axisPan(.across, angstroms: .nan,
                                     from: Self.target, right: Self.right,
                                     up: Self.up,
                                     forward: Self.forward) == nil)
    }

    /// The phrase an orbited camera's forward vector produces. Written the
    /// way `Camera.axisPhrase` writes it -- three decimals, `about the
    /// axis` -- because the point of the test is that the PARSER takes it.
    /// The first version of `viewRoll` spelled it `about 0.3 0.5 0.8` and
    /// every sentence was refused.
    static let orbitedPhrase = "about the axis 0.640 -0.480 0.600"

    @Test("a roll turns about the axis the camera looks along")
    func rollIsAboutTheViewAxis() throws {
        let s = try #require(CommandLayer.viewRoll(degrees: 15,
                                                  about: Self.orbitedPhrase))
        #expect((try? Canon.parse(s)) != nil, "GAWP refused \(s)")
        #expect(s == "turn the view 15 degrees " + Self.orbitedPhrase,
                "unexpected sentence: \(s)")
        // And it is not the file's z, which is what `about z` meant.
        #expect(!s.hasSuffix("about z"),
                "the roll axis came out as the file's z")
    }

    @Test("a roll about a named axis keeps the short spelling")
    func namedAxisStaysShort() throws {
        // `Camera.axisPhrase` snaps to `about z` when the numbers would say
        // the same, so a camera that has not been orbited still writes the
        // sentence a reader would type.
        let s = try #require(CommandLayer.viewRoll(degrees: -90,
                                                  about: "about z"))
        #expect(s == "turn the view -90 degrees about z", "got \(s)")
        #expect((try? Canon.parse(s)) != nil, "GAWP refused \(s)")
    }

    @Test("every roll angle parses, named axis and general")
    func rollRangeParses() throws {
        for phrase in ["about z", Self.orbitedPhrase] {
            for d in stride(from: -180.0, through: 180.0, by: 5.0) {
                let s = try #require(CommandLayer.viewRoll(degrees: d,
                                                           about: phrase))
                #expect((try? Canon.parse(s)) != nil, "GAWP refused \(s)")
            }
        }
    }
}

/// **THE TABLE ITSELF, not just the functions it calls.**
///
/// `ViewAxisPanTests` and `NavigationControlTests` both passed with one
/// translate control reverted to `template: "pan the view to %@ 0 0"` --
/// the exact defect Marc reported. Neither could see it: the pure function
/// was still correct, and `panMovesWhatItSays` SKIPS anything that is not
/// `.pan`, so reverting a control to a template removed it from the test
/// rather than failing it. A guard whose coverage shrinks when the code
/// regresses is the shape this project keeps finding.
///
/// The property is about the table: a sentence that names a POSITION must
/// be computed from the camera, because a position in the file is not
/// something a slider can know.
@Suite("the panel's own table cannot hold a world-space pan")
struct PanControlTableTests {

    @Test("no control writes a pan or a roll from a template")
    func noTemplatedMotion() {
        for (action, cs) in NavigationPanel.controls {
            for c in cs {
                let fixed = c.motion == .fixed
                let t = c.template
                let who = "\(action) · \(c.label)"
                let panned = "\(who) templates a pan: '\(t)' — a position in the file cannot come from a slider"
                let turned = "\(who) templates a rotation axis: '\(t)' — a named axis is the file's, not the screen's"
                #expect(!(fixed && t.contains("pan the view to")), "\(panned)")
                #expect(!(fixed && t.contains("degrees about")), "\(turned)")
            }
        }
    }

    @Test("the translate row carries all three axes of the canvas")
    func translateHasThreeAxes() throws {
        let cs = try #require(NavigationPanel.controls["Move the figure"])
        let axes = cs.compactMap { c -> CommandLayer.ViewAxis? in
            if case .pan(let a) = c.motion { return a }
            return nil
        }
        let covered = axes.map(\.rawValue).sorted().joined(separator: ", ")
        let note = "the translate row covers \(covered), not all three axes of the canvas"
        #expect(Set(axes) == Set(CommandLayer.ViewAxis.allCases), "\(note)")
        #expect(axes.count == 3, "\(axes.count) pan sliders, wanted 3")
    }

    @Test("the slab moves along the view and nowhere else")
    func slabMovesAlongTheView() throws {
        let cs = try #require(NavigationPanel.controls["Move the slab"])
        let c = try #require(cs.first)
        #expect(c.motion == .pan(.towards),
                "the slab's depth slider is \(c.motion), not a view-axis pan")
    }
}

/// **THE THREE SLIDERS SHARE ONE LINE, so they have to share an anchor.**
///
/// `CommandLayer.replaceTrailingCamera` replaces a trailing `pan` rather
/// than appending one, so a row's three sliders write into a single
/// statement. Two things follow, and the first version of this change got
/// both wrong:
///
/// * a sentence naming only its own axis DISCARDS the other two; and
/// * computed from the camera's current target rather than from a fixed
///   anchor, each drag compounds the last — 10 then 20 moves 30, and
///   back to 0 moves nothing instead of returning.
///
/// Neither is visible in a screenshot and neither breaks a parse.
@Suite("the canvas sliders compose and mean what they read")
struct CanvasPanTests {

    static let anchor = SIMD3<Float>(113.4, 117.1, 130.6)
    static let right = simd_normalize(SIMD3<Float>(0.6, 0.8, 0))
    static let up = simd_normalize(SIMD3<Float>(-0.48, 0.36, 0.8))
    static let forward = simd_normalize(simd_cross(Self.right, Self.up))

    private func target(_ across: Double, _ upward: Double,
                        _ towards: Double) throws -> SIMD3<Float> {
        let s = try #require(CommandLayer.canvasPan(
            from: Self.anchor, right: Self.right, up: Self.up,
            forward: Self.forward, across: across, upward: upward,
            towards: towards))
        let n = s.split(separator: " ").compactMap { Float($0) }
        #expect(n.count == 3, "three coordinates in '\(s)'")
        return SIMD3(n[0], n[1], n[2])
    }

    @Test("dragging one slider leaves the other two standing")
    func axesCompose() throws {
        let both = try target(10, 7, 0)
        let want = Self.anchor + Self.right * 10 + Self.up * 7
        let off = simd_length(both - want)
        #expect(off < 0.2, "across+up landed \(off) Å from the sum of the two")
        // And the third, so no axis is quietly dropped.
        let all3 = try target(10, 7, -5)
        let want3 = want + Self.forward * -5
        #expect(simd_length(all3 - want3) < 0.2, "the third axis was dropped")
    }

    @Test("a slider is absolute against its anchor, not a nudge")
    func notANudge() throws {
        // The defect: 10 then 20 moved 30. Against the anchor, 20 is 20
        // however many times the handle passed through other values.
        let at20 = try target(20, 0, 0)
        let moved = simd_length(at20 - Self.anchor)
        #expect(abs(moved - 20) < 0.2, "the slider reading 20 Å moved \(moved)")
    }

    @Test("back to zero returns to the anchor")
    func zeroReturns() throws {
        let back = try target(0, 0, 0)
        let moved = simd_length(back - Self.anchor)
        #expect(moved < 0.1, "zero on every slider still moved \(moved) Å")
    }

    @Test("every combination of ends parses")
    func combinationsParse() throws {
        for a in [-30.0, 0, 30] {
            for u in [-30.0, 0, 30] {
                for t in [-30.0, 0, 30] {
                    let s = try #require(CommandLayer.canvasPan(
                        from: Self.anchor, right: Self.right, up: Self.up,
                        forward: Self.forward, across: a, upward: u,
                        towards: t))
                    #expect((try? Canon.parse(s)) != nil, "GAWP refused \(s)")
                }
            }
        }
    }

    @Test("a control builds its sentence from its siblings")
    func controlCarriesSiblings() throws {
        let cs = try #require(NavigationPanel.controls["Move the figure"])
        let across = try #require(cs.first {
            if case .pan(.across) = $0.motion { return true }
            return false
        })
        let basis = NavigationPanel.ViewBasis(
            target: Self.anchor, right: Self.right, up: Self.up,
            forward: Self.forward, forwardPhrase: "about z")
        let s = try #require(across.sentence(at: 10, basis: basis,
                                             others: [.up: 7]))
        let n = s.split(separator: " ").compactMap { Float($0) }
        #expect(n.count == 3, "three coordinates in '\(s)'")
        guard n.count == 3 else { return }
        let want = Self.anchor + Self.right * 10 + Self.up * 7
        let off = simd_length(SIMD3(n[0], n[1], n[2]) - want)
        #expect(off < 0.2, "the sibling's 7 Å was dropped: '\(s)'")
    }
}
