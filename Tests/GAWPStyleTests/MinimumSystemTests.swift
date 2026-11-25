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

/// **THE BUILD SCRIPT MUST NOT EVALUATE ITS OWN DOCUMENTATION.**
///
/// `bundle.sh` writes `Info.plist` from a heredoc. The delimiter was
/// unquoted — `<<PLIST` — which makes the shell perform command substitution
/// as well as variable substitution, and the plist is full of prose comments
/// that quote identifiers in backticks. So every build ran them:
///
///     ./scripts/bundle.sh: line 60: GAWPMigrate: command not found
///     ./scripts/bundle.sh: line 60: DCDReader: command not found
///
/// and every backticked word was deleted from the comment explaining it:
/// `grep -c Package.swift build/GAWP.app/Contents/Info.plist` returned 0 on
/// a bundle built from a script that mentions it four times.
///
/// Nothing broke, which is why it survived thirty-two builds. It breaks the
/// first time a comment names a real command: one mentioning `date` injects
/// a date into the XML, and one whose output contains `-->` closes the
/// comment early and the plist stops parsing. That is a build failure whose
/// message would name the plist and not the shell.
///
/// Checked by reading the script rather than by building, because the
/// failure is in the script's text and a test that builds a bundle is a test
/// nobody runs.
@Suite("scripts/bundle.sh writes the plist literally")
struct BundleHeredocTests {

    static func heredoc() throws -> Substring {
        let s = try MinimumSystemTests.text("scripts/bundle.sh")
        guard let open = s.range(of: "Contents/Info.plist\" <<") else {
            Issue.record("bundle.sh no longer writes Info.plist from a heredoc")
            return ""
        }
        guard let close = s.range(of: "\nPLIST\n", range: open.upperBound..<s.endIndex) else {
            Issue.record("the Info.plist heredoc has no terminator")
            return ""
        }
        return s[open.lowerBound..<close.upperBound]
    }

    @Test("the heredoc delimiter is quoted, so backticks are text")
    func delimiterIsQuoted() throws {
        let block = try Self.heredoc()
        guard !block.isEmpty else { return }
        #expect(block.contains("<<'PLIST'") || block.contains("<<\"PLIST\""),
                "the Info.plist heredoc delimiter is unquoted, so every backticked word in its comments runs as a shell command and is deleted from the plist")
    }

    /// A quoted delimiter with no substitution step afterwards would ship
    /// `__GAWP_VERSION__` as the version string, which App Store Connect
    /// rejects — so the two halves of the fix are checked together.
    @Test("the version and build number are substituted after the heredoc")
    func placeholdersAreFilledIn() throws {
        let s = try MinimumSystemTests.text("scripts/bundle.sh")
        let block = try Self.heredoc()
        guard !block.isEmpty else { return }
        for token in ["__GAWP_VERSION__", "__GAWP_BUILD_NUMBER__"] {
            #expect(block.contains(token),
                    "the plist no longer carries \(token); if the heredoc expands variables again the backtick fault is back")
            let after = s[block.endIndex...]
            #expect(after.contains(token),
                    "\(token) is written into the plist and never replaced, so the bundle would declare it literally")
        }
    }

    /// The two placeholders are the ONLY substitution, so a `$` added to the
    /// plist later cannot silently vanish.
    @Test("nothing inside the heredoc relies on shell expansion")
    func noDollarExpansion() throws {
        let block = try Self.heredoc()
        guard !block.isEmpty else { return }
        let body = block.drop(while: { $0 != "\n" })
        #expect(!body.contains("$"),
                "the Info.plist heredoc is literal, so a `$` in it reaches the plist verbatim and almost certainly is not what was meant")
    }
}
