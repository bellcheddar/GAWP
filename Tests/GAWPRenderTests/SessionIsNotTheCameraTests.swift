import Testing
@testable import GAWPGrammar
@testable import GAWPRender

/// **A NEW NOUN UNDER AN EXISTING VERB SILENTLY REUSES THAT VERB'S
/// EXECUTOR**, which is this project's commonest defect wearing a new hat.
///
/// `save` took only `the view` until 2026-11-27, so `ViewStatements
/// .savedName` asked no question about the object at all. With `the session`
/// added under the same verb, `save the session as yesterday` would have
/// stored the CAMERA under the name "yesterday" — and written no file,
/// reported success, and left the session exactly as lost as before.
@Suite("the camera does not answer for the session")
struct SessionIsNotTheCameraTests {

    @Test("`savedName` is about the view and nothing else")
    func savedNameIsAboutTheView() throws {
        let view = try Canon.parse("save the view as closed")
        #expect(ViewStatements.savedName(of: view) == "closed")

        let session = try Canon.parse("save the session as yesterday")
        #expect(ViewStatements.savedName(of: session) == nil,
                "the camera claimed the session's name")

        // And a camera walk over a script containing both ends up with one
        // saved view, not two.
        let script = [
            try Canon.parse("save the view as closed"),
            try Canon.parse("save the session as yesterday"),
        ]
        let names = script.compactMap { ViewStatements.savedName(of: $0) }
        #expect(names == ["closed"], "got \(names)")
    }
}
