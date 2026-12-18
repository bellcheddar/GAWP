import Testing
import Foundation
import GAWPGrammar
import simd
@testable import GAWPRender

/// **§4's own example did not parse, which is an R1 violation.**
///
/// The verb table gives `look at NOUN [from DIRECTION]`,
/// `Modifier.Kind.fromDirection` has existed since Phase 1, and **no clause
/// produced it** — so `look at ATP from the front`, written in the spec,
/// was refused by the parser the spec describes. It had been recorded as an
/// open item on the grounds that `DIRECTION` is a non-terminal §5 never
/// defines, and building it meant inventing a vocabulary.
///
/// The vocabulary is the six faces of a box. That is the choice most
/// consistent with the specs rather than a free invention: §4 names `the
/// front`, so `front` must be in it, and the natural closure of one face is
/// the other five. Symmetry-relative views — `down the two-fold` — are
/// deliberately out: they need an axis the statement does not name, and that
/// is the language decision the entry was actually waiting on.
@Suite("look at NOUN from DIRECTION")
struct ViewDirectionTests {

    @Test("the spec's own example parses and round-trips")
    func specExampleParses() throws {
        let line = "look at ATP from the front"
        let parsed = try Canon.parse(line)
        #expect(parsed.verb == .lookAt)
        #expect(parsed.render() == line, "\(parsed.render())")
        let d = parsed.modifiers.first { $0.kind == .fromDirection }
        #expect(d?.operands.first == "front", "\(d?.operands ?? [])")
    }

    @Test("every direction parses, and the article is canonical")
    func everyDirection() throws {
        for d in ["front", "back", "left", "right", "top", "bottom"] {
            let withArticle = "look at ATP from the \(d)"
            #expect(try Canon.parse(withArticle).render() == withArticle,
                    "\(withArticle)")
            // Dropped on the way in, restored on the way out: §4 writes the
            // article, so that is the canonical form.
            let bare = "look at ATP from \(d)"
            let rendered = try Canon.parse(bare).render()
            #expect(rendered == withArticle, "\(bare) → \(rendered)")
        }
    }

    /// **`from` heads a distance filter too**, and claiming it for directions
    /// unconditionally would break every one of them. The discrimination has
    /// to exist on BOTH sides — the modifier declines `from` unless a
    /// direction follows, and the filter declines it when one does. Measured
    /// while building: with only one side done, `from the front` parsed and
    /// `from top` did not, because a bare name backtracks out of a filter
    /// and an entity does not. Half a discrimination looks built.
    @Test("distance filters still take from")
    func distanceFiltersSurvive() throws {
        for line in ["hide the water more than 6 Å from the ligand",
                     "select residues more than 6 Å from ATP",
                     "select residues from 1 to 40",
                     "show sidechains within 4.5 Å of ATP as sticks"] {
            #expect(try Canon.parse(line).render() == line, "\(line)")
        }
    }

    /// A word that is not a direction is not one.
    @Test("an invented direction is refused")
    func inventedDirectionRefused() {
        #expect((try? Canon.parse("look at ATP from the northeast")) == nil,
                "`northeast` was accepted as a direction")
    }

    /// **The camera must actually turn.** Parsing a direction and leaving the
    /// view where it was would replace one silent no-op with another, which
    /// is the defect this project found eight times in a day.
    @Test("five directions turn the camera and front does not")
    func directionsTurnTheCamera() {
        var base = Camera(isOrthographic: true)
        base.orient([SIMD3(-10, 0, 0), SIMD3(10, 0, 0),
                     SIMD3(0, -4, 0), SIMD3(0, 4, 0),
                     SIMD3(0, 0, -1), SIMD3(0, 0, 1)])
        var front = base
        front.look(from: "front")
        #expect(front.orientation.vector == base.orientation.vector,
                "`from the front` moved the camera away from the oriented view")

        var seen: [SIMD3<Float>] = [front.forward]
        for d in ["back", "left", "right", "top", "bottom"] {
            var c = base
            c.look(from: d)
            let f = c.forward
            // Each direction is its own view, and none of them is `front`.
            for other in seen {
                let same = abs(simd_dot(f, other))
                let why = "`from the \(d)` looks along \(f), already seen"
                #expect(simd_dot(f, other) < 0.99, "\(why) · \(same)")
            }
            seen.append(f)
        }
        #expect(seen.count == 6, "\(seen.count) distinct views")
    }

    /// An unknown direction leaves the camera alone rather than defaulting to
    /// the front, so a seventh direction added to the vocabulary without a
    /// case here fails loudly instead of silently showing the front.
    @Test("an unknown direction does not quietly show the front")
    func unknownDirectionIsNotFront() {
        var c = Camera(isOrthographic: true)
        c.orbit(dx: 0.3, dy: 0.2)
        let before = c.orientation.vector
        c.look(from: "northeast")
        #expect(c.orientation.vector == before,
                "an unknown direction moved the camera")
    }
}
