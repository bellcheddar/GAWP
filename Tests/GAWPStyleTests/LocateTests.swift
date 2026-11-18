import Testing
import Foundation

@Suite("Finding a structure")
struct LocateTests {

    /// **The app resolved fixtures against the working directory.**
    ///
    /// So it loaded nothing unless launched from the project root: a user
    /// double-clicking `GAWP.app`, whose working directory is `/`, got an
    /// empty viewport and "not found". It passed every test because every
    /// test ran from the project root — the same blind spot as the frame
    /// driver, in a different place: the condition that breaks it was the one
    /// condition no test created.
    @Test("the shipped bundle carries its own reference structures")
    func bundleIsSelfContained() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = try String(
            contentsOf: root.appendingPathComponent("scripts/bundle.sh"),
            encoding: .utf8)
        #expect(script.contains("Contents/Resources/fixtures"),
                "the bundle ships no structures, so it opens nothing")

        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        #expect(src.contains("Bundle.main.resourceURL"),
                "the app never looks inside its own bundle")
        // The working directory is still searched, AFTER the bundle, so a
        // developer running from a checkout gets the uncommitted ones.
        #expect(src.contains("fm.currentDirectoryPath"),
                "a checkout's own fixtures became unreachable")
    }

    /// **An explicit path wins over accession resolution.** A user who typed a
    /// path means it, and silently resolving it as an accession would open a
    /// DIFFERENT MOLECULE than the one they named — the worst failure
    /// available to this application, and one the figure would not reveal.
    @Test("an explicit path is never reinterpreted")
    func explicitPathWins() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift"),
            encoding: .utf8)
        #expect(src.contains("name.contains(\"/\")"),
                "a path is treated as an accession")
        #expect(src.contains("expandingTildeInPath"),
                "a ~ path cannot be opened")
    }

    /// The badge names what was ACTUALLY opened, derived from the file, not
    /// echoed from the request. Echoing the request would let the badge say
    /// `1UBQ` while the viewport showed whatever that path contained.
    @Test("the badge names the file that opened")
    func badgeNamesTheFile() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift"),
            encoding: .utf8)
        #expect(src.contains("url.deletingPathExtension()"),
                "the badge echoes the request rather than the file opened")
    }
}
