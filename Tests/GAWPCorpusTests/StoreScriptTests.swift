import Foundation
import Testing

/// **EVERY APP STORE PICTURE COMES FROM A FILE YOU CAN READ — checked,
/// because for eight builds one of them did not.**
///
/// `scripts/screenshots.sh` opens with the claim that each PNG it pushes is
/// *"shot by `shots.sh` from a `.gawp` script in `screenshots/scripts/`, so
/// every picture on the store page is reproducible from a file you can
/// read"*. On 2026-12-10 `08-help.gawp` was **zero bytes**. The help page
/// opens from a menu item and two links and from nothing any sentence can
/// say, so no script could ever have produced that picture: it was taken by
/// hand, and the empty file sat beside it asserting otherwise.
///
/// An empty script is worse than a missing one. A missing file is a gap
/// anybody can see; an empty file passes a directory listing, passes
/// `screenshots.sh`, and shoots the splash screen instead — which looks
/// enough like a screenshot that it reached the App Store.
///
/// A script now carries what it needs in a `# shots:` line, which the
/// grammar already allows (`GRAMMAR.md` 94) and `shots.sh` reads.
@Suite struct StoreScriptTests {
    static var scriptsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("resources/appstore/screenshots/scripts")
    }

    static func scripts() throws -> [(name: String, text: String)] {
        let files = try FileManager.default
            .contentsOfDirectory(at: scriptsDirectory,
                                 includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "gawp" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map {
            ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8))
        }
    }

    @Test func everyStorePictureHasAScriptThatDoesSomething() throws {
        let scripts = try Self.scripts()
        #expect(!scripts.isEmpty,
                "no scripts found in \(Self.scriptsDirectory.path)")
        for (name, text) in scripts {
            let lines = text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let sentences = lines.filter { !$0.isEmpty && !$0.hasPrefix("#") }
            let flags = lines.filter { $0.hasPrefix("# shots:") }
            #expect(!sentences.isEmpty || !flags.isEmpty,
                    """
                    \(name) tells the app to do nothing: no sentence and no \
                    `# shots:` line. The picture it claims to produce cannot \
                    come from it, which is how an empty 08-help.gawp let a \
                    hand-taken screenshot onto the App Store.
                    """)
        }
    }

    /// Each shipped PNG has a script of the same name, and each script a PNG.
    /// The two lists drifting is the same failure one step earlier.
    @Test func thePicturesAndTheScriptsAreTheSameSet() throws {
        let shots = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("resources/appstore/screenshots")
        let pictures = Set(try FileManager.default
            .contentsOfDirectory(at: shots, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }
            .map { $0.deletingPathExtension().lastPathComponent })
        let scripts = Set(try Self.scripts().map {
            ($0.name as NSString).deletingPathExtension
        })
        #expect(pictures == scripts,
                """
                the store's pictures and their scripts have drifted apart: \
                \(pictures.symmetricDifference(scripts).sorted()) is in one \
                list and not the other.
                """)
    }
}
