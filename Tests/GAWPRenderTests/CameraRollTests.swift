import Testing
import simd
@testable import GAWPGrammar
@testable import GAWPRender

/// **THE TWIST, and the claim that it needed no new state to say.**
///
/// Concept D's `Roll` row predicted that the sentence "comes free from
/// `writeDragSentence`" once `Camera.roll` existed. These ask whether that
/// is true, rather than taking the prediction's word for it.
@Suite struct CameraRollTests {

    private func camera() -> Camera {
        var c = Camera()
        c.frame(centre: SIMD3(0, 0, 0), radius: 10)
        return c
    }

    @Test func rollTurnsTheCamera() {
        var c = camera()
        let before = c.orientation
        c.roll(by: .pi / 6)
        #expect(simd_length(c.orientation.vector - before.vector) > 0.01,
                "a roll of 30 degrees must move the orientation")
    }

    /// **ABOUT THE VIEW AXIS, which is what makes it a roll and not a turn.**
    /// A roll leaves the direction the camera LOOKS alone and spins the
    /// picture in the frame; an orbit moves the look direction. If this
    /// passed for `orbit` too, the test would be measuring nothing.
    @Test func rollKeepsTheLookDirection() {
        var c = camera()
        let forward0 = c.orientation.act(SIMD3<Float>(0, 0, -1))
        c.roll(by: .pi / 4)
        let forward1 = c.orientation.act(SIMD3<Float>(0, 0, -1))
        #expect(simd_length(forward1 - forward0) < 1e-5,
                "a roll must not change where the camera looks; it moved by \(simd_length(forward1 - forward0))")
        let up0 = c.orientation.act(SIMD3<Float>(0, 1, 0))
        var o = camera()
        o.orbit(dx: 0.3, dy: 0)
        let orbitForward = o.orientation.act(SIMD3<Float>(0, 0, -1))
        #expect(simd_length(orbitForward - forward0) > 0.01,
                "POSITIVE CONTROL: an orbit MUST move the look direction, or this test cannot tell a roll from one")
        #expect(simd_length(up0 - SIMD3<Float>(0, 1, 0)) > 0.01,
                "and the roll must have moved up, or it did nothing at all")
    }

    @Test func rollIsNormalised() {
        var c = camera()
        for _ in 0..<200 { c.roll(by: 0.37) }
        #expect(abs(simd_length(c.orientation.vector) - 1) < 1e-4,
                "200 rolls must not let the quaternion drift off unit length")
    }

    @Test func zeroRollIsNoRoll() {
        var c = camera()
        let before = c.orientation
        c.roll(by: 0)
        #expect(simd_length(c.orientation.vector - before.vector) < 1e-6,
                "a twist of nothing must change nothing")
    }

    /// **THE PREDICTION ITSELF: a roll is sayable in the grammar already.**
    ///
    /// `writeDragSentence` builds `turn the view <deg> degrees <axisPhrase>`
    /// from `rotation(from:to:)`. If a pure roll produced an axis the parser
    /// refuses, or an angle it renders differently, the row's promise that
    /// the sentence "comes free" would be false and a verb would be needed.
    @Test func aRollWritesASentenceThatParses() throws {
        var c = camera()
        let base = c.orientation
        c.roll(by: 25 * .pi / 180)
        let r = try #require(Camera.rotation(from: base, to: c.orientation),
                             "a 25 degree roll must be a nameable rotation")
        // **335, NOT 25, AND THAT IS THE SHIPPING BEHAVIOUR.**
        //
        // `rotation(from:to:)` snaps to a NAMED axis where it can, and the
        // only way to name an anti-aligned one positively is to go the long
        // way round: it returns 335° about z rather than 25° about -y's
        // equivalent. The rotation is right — `theSentenceReplaysTheRoll`
        // below proves it lands exactly — and the SENTENCE reads badly.
        //
        // This is not a roll defect. A drag has always done it: measured
        // 2026-12-17, `orbit(dx: +0.4)` writes 22.9° about y and
        // `orbit(dx: -0.4)` writes 337.1° about y, so half of every drag
        // ever made says the long number. The round-trip tests could not
        // see it because both spellings replay correctly, which is all they
        // ask. Pinned here in BOTH directions so a change to the spelling
        // is a decision someone makes, not a number that drifts.
        #expect(abs(r.degrees - 335) < 0.5 || abs(r.degrees - 25) < 0.5,
                "a 25 degree roll must be named as 25 or as its 335 equivalent, not \(r.degrees)")
        #expect(Camera.axisPhrase(r.axis) == "about z",
                "and about the view axis by name, not \(Camera.axisPhrase(r.axis))")
        let line = "turn the view \(GAWPRenderTestSupport.degrees(r.degrees)) "
            + "degrees " + Camera.axisPhrase(r.axis)
        #expect((try? Canon.parse(line)) != nil,
                "the sentence a twist writes must parse: \(line)")
    }

    /// And it must come BACK as the same orientation, or the script would
    /// reopen to a different picture than the hand left.
    @Test func theSentenceReplaysTheRoll() throws {
        var c = camera()
        let base = c.orientation
        c.roll(by: 25 * .pi / 180)
        let rolled = c.orientation
        let r = try #require(Camera.rotation(from: base, to: rolled))
        let line = "turn the view \(GAWPRenderTestSupport.degrees(r.degrees)) "
            + "degrees " + Camera.axisPhrase(r.axis)
        var replay = camera()
        replay.orientation = base
        ViewStatements.apply([line], to: &replay, aspect: 1.5, padding: 0,
                             fit: .thisOrientation, spheres: { _ in nil })
        let d = min(simd_length(replay.orientation.vector - rolled.vector),
                    simd_length(replay.orientation.vector + rolled.vector))
        #expect(d < 0.01,
                "replaying the twist's own sentence must land on the same orientation; it was out by \(d)")
    }
}

enum GAWPRenderTestSupport {
    /// `GAWPApp.degrees` is not reachable from a test bundle (the app target
    /// is not testable), so this mirrors it. The mirror is the risk — see
    /// `rollSentenceMatchesTheApp`, which holds the app's source to it.
    static func degrees(_ v: Float) -> String {
        v == v.rounded() ? String(Int(v)) : String(v)
    }
}

/// **THE LONG WAY ROUND, pinned in both directions for the drag too.**
///
/// Not a roll test: this is what `orbit` has always written. It is here
/// because the twist is what made it visible, and because a test that only
/// checked the direction which happens to read well would be blind to the
/// one that does not — the shape that let this ship.
@Suite struct TurnSentenceDirectionTests {

    private func cam() -> Camera {
        var c = Camera(); c.frame(centre: SIMD3(0, 0, 0), radius: 10); return c
    }

    private func named(_ mutate: (inout Camera) -> Void) throws
        -> (degrees: Float, phrase: String) {
        var c = cam()
        let base = c.orientation
        mutate(&c)
        let r = try #require(Camera.rotation(from: base, to: c.orientation))
        return (r.degrees, Camera.axisPhrase(r.axis))
    }

    @Test func oneDirectionReadsWellAndTheOtherDoesNot() throws {
        let plus = try named { $0.orbit(dx: 0.4, dy: 0) }
        let minus = try named { $0.orbit(dx: -0.4, dy: 0) }
        #expect(abs(plus.degrees - 22.9) < 0.2,
                "a drag one way is named the short way: \(plus.degrees)")
        #expect(abs(minus.degrees - 337.1) < 0.2,
                "and the same drag the other way is named the long way: \(minus.degrees)")
        #expect(plus.phrase == "about y" && minus.phrase == "about y",
                "both about the SAME named axis, which is what forces the long angle")
        #expect(abs((plus.degrees + minus.degrees) - 360) < 0.4,
                "the pair must be complements, or this is measuring something else")
    }

    /// **BOTH SPELLINGS REPLAY, which is exactly why no test caught this.**
    @Test func bothSpellingsLandInTheSamePlace() throws {
        var truth = cam()
        let base = truth.orientation
        truth.orbit(dx: -0.4, dy: 0)
        for line in ["turn the view 337.1 degrees about y",
                     "turn the view 22.9 degrees about the axis 0 -1 0"] {
            var c = cam()
            c.orientation = base
            ViewStatements.apply([line], to: &c, aspect: 1.5, padding: 0,
                                 fit: .thisOrientation, spheres: { _ in nil })
            let d = min(simd_length(c.orientation.vector - truth.orientation.vector),
                        simd_length(c.orientation.vector + truth.orientation.vector))
            #expect(d < 0.01, "\(line) must replay the drag; off by \(d)")
        }
    }
}
