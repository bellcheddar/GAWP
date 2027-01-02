import Testing
@testable import GAWPStyle
import GAWPGrammar

/// What the command bar says to a request for a state the figure is
/// already in: the answer, and no line in the script.
@Suite("A state the figure is already in, typed")
struct AlreadySoEchoTests {

    private func answer(_ typed: String) -> String? {
        let echo = CommandLayer.compile(typed)
        guard echo.lines.isEmpty,
              case .answered(let text)? = echo.problem else { return nil }
        return text
    }

    @Test("English is answered without being told it is English")
    func english() throws {
        let aa = try #require(answer("turn on antialiasing"))
        #expect(aa.hasPrefix("GAWP always antialiases"))
        #expect(!aa.contains("English"))
        let surface = try #require(
            answer("color the surface to match the atoms"))
        #expect(surface.contains("take the colour of the atoms"))
        #expect(!surface.contains("English"))
    }

    @Test("another viewer's command is still named as that viewer's")
    func foreign() throws {
        #expect(try #require(answer("set antialias, 2"))
            .hasPrefix("That is PyMOL. GAWP always antialiases"))
        #expect(try #require(answer("color /I fromatoms"))
            .hasPrefix("That is ChimeraX. "))
    }

    @Test("asking for antialiasing off is refused, not answered")
    func off() {
        let echo = CommandLayer.compile("turn off antialiasing")
        #expect(echo.lines.isEmpty)
        guard case .refused(let why)? = echo.problem else {
            Issue.record("came back as \(String(describing: echo.problem))")
            return
        }
        #expect(why.contains("always antialiases"))
    }
}
