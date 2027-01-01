import Testing
@testable import GAWPGrammar

/// The spellings of `use the orthographic view` and `use the perspective
/// view`, 2026-12-31. PyMOL's and ChimeraX's were REFUSED until then, on
/// purpose: the sentence existed for a day on 2026-12-30 and was taken out
/// because the path tracer drew in perspective whatever the script said.
@Suite("the projection, as three programs and a person say it")
struct ProjectionGrammarTests {

    @Test("parallel", arguments: [
        "use an orthographic camera", "use the orthographic view",
        "use orthographic projection", "switch to orthographic",
        "switch to parallel projection", "turn off perspective",
        "disable perspective", "make the view orthographic",
        "turn on orthographic mode",
        "set orthoscopic, 1", "set orthoscopic, on", "camera ortho",
    ])
    func orthographic(_ said: String) throws {
        #expect(try Canon.parse(said).render() == "use the orthographic view")
    }

    @Test("converging", arguments: [
        "use a perspective camera", "use the perspective view",
        "switch to perspective", "turn on perspective",
        "make the camera perspective", "disable orthographic projection",
        "set orthoscopic, 0", "camera mono", "camera perspective",
    ])
    func perspective(_ said: String) throws {
        #expect(try Canon.parse(said).render() == "use the perspective view")
    }

    /// A whole sentence or nothing: these name a style sheet, a saved
    /// view, or something else entirely, and are left as they were.
    @Test("and what is not a projection is not made one", arguments: [
        ("use the orthographic style", "use the orthographic style"),
        ("use the front view", "use the front view"),
        ("use the press style", "use the press style"),
        ("show the protein", "show the protein"),
        ("hide the cartoon", "hide the cartoon"),
    ])
    func untouched(_ said: String, _ want: String) throws {
        #expect(try Canon.parse(said).render() == want)
    }

    @Test("a stereo camera is still refused by name")
    func stereo() {
        #expect(throws: (any Error).self) { try Canon.parse("camera sbs") }
    }
}
