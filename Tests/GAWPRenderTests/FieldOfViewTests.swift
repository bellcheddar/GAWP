import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPGrammar

/// `use the 40° perspective view`, 2027-01-01: PyMOL's `set
/// field_of_view`, which GAWP refused until then as something it "cannot
/// say yet". The camera had the field all along and no statement reached
/// it.
@Suite("a field of view is something a script says")
struct FieldOfViewTests {

    private func walk(_ script: [String], from camera: Camera = Camera())
        -> (Camera, [String]) {
        var c = camera
        let said = ViewStatements.apply(script, to: &c, spheres: { _ in nil })
        return (c, said)
    }

    @Test("the angle is set, and the view is in perspective")
    func set() {
        for start in [Camera(), Camera(isOrthographic: true)] {
            let (c, said) = walk(["use the 40° perspective view"], from: start)
            #expect(c.fieldOfView == 40, "\(c.fieldOfView)")
            #expect(!c.isOrthographic)
            #expect(c.statedProjection == .perspective)
            #expect(said.count == 1 && said[0].contains("40°")
                    && said[0].contains("perspective"), "\(said)")
        }
    }

    /// Half the height of what is seen at the target is distance ·
    /// tan(angle / 2). 100 · tan(15°) = 26.795; at 60° the eye must be
    /// 26.795 / tan(30°) = 46.410 away for the same picture there.
    @Test("what is looked at stays the size it was: the eye moves instead")
    func framingHeld() {
        var start = Camera()
        start.distance = 100
        #expect(start.fieldOfView == 30, "the unsaid angle moved: \(start.fieldOfView)")
        let (c, _) = walk(["use the 60° perspective view"], from: start)
        #expect(abs(c.distance - 46.410) < 0.01, "\(c.distance)")
    }

    @Test("an angle that is not a field of view is refused aloud, and nothing moves")
    func outOfRange() {
        for bad in ["use the 150° perspective view", "use the 2° perspective view",
                    "use the 0° perspective view"] {
            let start = Camera(isOrthographic: true)
            let (c, said) = walk([bad], from: start)
            #expect(c == start, "\(bad) moved the camera")
            #expect(said.count == 1 && said[0].contains("NOT APPLIED"), "\(said)")
        }
    }

    @Test("the orthographic view afterwards is parallel again, at the same size")
    func andBack() {
        var start = Camera(isOrthographic: true)
        start.distance = 80
        let (c, _) = walk(["use the 60° perspective view",
                           "use the orthographic view"], from: start)
        #expect(c.isOrthographic)
        let before = start.distance * tan(start.fieldOfView * .pi / 360)
        let after = c.distance * tan(c.fieldOfView * .pi / 360)
        #expect(abs(before - after) / before < 1e-4, "\(before) against \(after)")
    }

    @Test("an angle is not a name a view can be saved under")
    func notAName() {
        let (c, said) = walk(["save the view as 40° perspective",
                              "turn the view 30 degrees about y",
                              "use the 40° perspective view"])
        #expect(said.first?.contains("no view is saved as") == true, "\(said)")
        #expect(c.fieldOfView == 40)
    }

    @Test("how the angle may be written", arguments: [
        ("40° perspective", Float(40)), ("40 degree perspective", 40),
        ("22.5° perspective", 22.5), ("40 degrees perspective", 40),
    ])
    func names(_ name: String, _ angle: Float) {
        #expect(ViewStatements.fieldOfView(named: name) == angle)
    }

    @Test("and what is still just a view's name", arguments: [
        "perspective", "front", "40°", "wide perspective",
        "40° front", "a 40° perspective", "-40° perspective",
    ])
    func notAngles(_ name: String) {
        #expect(ViewStatements.fieldOfView(named: name) == nil)
    }

    @Test("as PyMOL and a person say it", arguments: [
        ("set field_of_view, 30", "use the 30° perspective view"),
        ("set field_of_view, 22.5", "use the 22.5° perspective view"),
        ("set the field of view to 40 degrees", "use the 40° perspective view"),
        ("set the field of view to 40°", "use the 40° perspective view"),
        ("use a 45 degree field of view", "use the 45° perspective view"),
        ("change the fov to 50", "use the 50° perspective view"),
    ])
    func spellings(_ said: String, _ means: String) throws {
        #expect(try Canon.parse(said).render() == means)
        #expect(try Canon.parse(means).render() == means)
    }

    @Test("a field of view OF something is not this sentence", arguments: [
        "set the field of view of the ligand to 3",
        "set the field of view",
        "set the field of view to 30 and 40",
    ])
    func notThis(_ said: String) {
        #expect((try? Canon.parse(said))?.render().contains("perspective view") != true)
    }
}
