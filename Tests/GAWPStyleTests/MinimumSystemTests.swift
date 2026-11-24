// MinimumSystemTests.swift — the bundle's minimum must be the one it was built for.
import Testing
import Foundation

@Suite("the declared minimum system matches the build")
struct MinimumSystemTests {

    static func text(_ rel: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(rel)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **THE INSTALLER BELIEVES THE PLIST, NOT THE BINARY.**
    ///
    /// `LSMinimumSystemVersion` stayed at `14.0` for a day after the
    /// deployment target was raised to macOS 26. Nothing failed: the app
    /// built, every test passed, CI was green across 48 stages, and the
    /// bundle said it would run on a Mac where it strongly links a framework
    /// that does not exist. The App Store and the Finder both read the
    /// plist, so the only person who would have found this is a user on an
    /// older Mac watching it fail to open.
    ///
    /// Derived from `Package.swift` rather than pinned, so raising the
    /// target once updates one place and this check follows.
    @Test("LSMinimumSystemVersion matches Package.swift's platform")
    func minimumMatchesTarget() throws {
        let pkg = try Self.text("Package.swift")
        guard let r = pkg.range(of: #"platforms: \[\.macOS\(\.v(\d+)\)\]"#,
                                options: .regularExpression) else {
            Issue.record("Package.swift no longer declares a macOS platform")
            return
        }
        let major = String(pkg[r]).filter(\.isNumber)
        let bundle = try Self.text("scripts/bundle.sh")
        #expect(bundle.contains(
            "<key>LSMinimumSystemVersion</key><string>\(major).0</string>"),
            "Package.swift targets macOS \(major) and the bundle declares a different minimum; the installer believes the bundle")
    }

    /// And the store listing says the same thing to a reader.
    @Test("the App Store listing names the same minimum")
    func listingAgrees() throws {
        let pkg = try Self.text("Package.swift")
        guard let r = pkg.range(of: #"\.macOS\(\.v(\d+)\)"#,
                                options: .regularExpression) else { return }
        let major = String(pkg[r]).filter(\.isNumber)
        // **BOTH FILES.** The first version of this read `APPSTORE.md`
        // alone — the document ABOUT the listing — and passed while
        // `resources/appstore/description.txt`, the text actually submitted
        // to Apple, still said macOS 14. That is the same mistake as a check
        // that reads one file of a multi-file target: it reports on the file
        // it can see.
        for file in ["APPSTORE.md", "resources/appstore/description.txt"] {
            let store = try Self.text(file)
            #expect(store.contains("Requires macOS \(major) or later."),
                    "\(file) names a macOS version the build does not target")
        }
    }
}
