import Testing
import Foundation
@testable import GAWPStyle

/// **The App Store description is a claim surface, and nothing checked it.**
///
/// It lived only on Apple's servers, where no test could reach it, and it
/// accumulated two false claims:
///
/// - *"the PyMOL and ChimeraX command files you have already written"* —
///   ChimeraX was never built. `GAWPMigrate`'s own doc comment had promised
///   it since Phase 3.
/// - *"Ask for them on a cartoon and GAWP refuses"* — true until build 7,
///   false after, so the listing was telling users a capability did not
///   exist.
///
/// Both were found by reading. The text now lives in
/// `resources/appstore/description.txt`, is pushed from there on every
/// build, and each load-bearing claim is paired below with the code that
/// would make it false — the same shape as `DocumentedStateTests`, which
/// covers the repo's own documents.
///
/// **This cannot check Apple's copy**, only the repo's. What makes that
/// enough is that `listing.sh` pushes the repo's copy every build, so the
/// two cannot diverge for longer than one build.
@Suite("the store description matches the code")
struct ListingClaimsTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func read(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    /// **THE BADGE IS A CLAIM, AND IT SPELLS ITS SPACE `%20`.**
    ///
    /// The README states the verb count eight times, once of them in the
    /// shields.io badge on line 5 as `27%20verbs`. That badge is the first
    /// number a reader meets and the last one anybody checks: the test
    /// count beside it sat 160 behind the prose for months, invisible to
    /// the gate's own duplicate-count scan because `3%2C446%20green`
    /// matches nothing looking for "3,446 tests".
    ///
    /// So the escapes are decoded before counting, and the figure is taken
    /// from `HelpContent.grammar()` — the same call the help page counts
    /// for its own heading — rather than from a list kept by hand. Add a
    /// verb with an example and this fails until the README says so.
    @Test("every verb count in the README is the number of verbs")
    func readmeVerbCountIsReal() throws {
        let verbs = HelpContent.grammar().count
        let decoded = try Self.read("README.md")
            .replacingOccurrences(of: "%2C", with: ",")
            .replacingOccurrences(of: "%20", with: " ")
        let pattern = try NSRegularExpression(pattern: "([0-9]+) verbs")
        let range = NSRange(decoded.startIndex..., in: decoded)
        var claims: Set<Int> = []
        for m in pattern.matches(in: decoded, range: range) {
            guard let r = Range(m.range(at: 1), in: decoded),
                  let n = Int(decoded[r]) else { continue }
            claims.insert(n)
        }
        #expect(!claims.isEmpty, "the README states no verb count at all")
        let listed = claims.sorted().map(String.init).joined(separator: ", ")
        #expect(claims == [verbs], """
            the README says \(listed) verbs; HelpContent.grammar() has \
            \(verbs). The badge on line 5 counts here too — it spells its \
            space %20, which is how the test-count badge drifted 160 \
            behind the prose without anything noticing.
            """)
    }

    /// Each phrase in the listing, and a token in the code that must exist
    /// for it to be true.
    static let claims: [(phrase: String, file: String, token: String)] = [
        ("ChimeraX command files",
         "Sources/GAWPMigrate/ChimeraXReader.swift", "struct ChimeraXReader"),
        ("PyMOL", "Sources/GAWPMigrate/PymolReader.swift", "struct PymolReader"),
        ("BinaryCIF", "Sources/GAWPData/BinaryCIF.swift", "BinaryCIF"),
        // Added when the reader was, not before: the description said
        // nothing about PDB while the app's empty state and the support
        // page both claimed it, which is how one false claim survives in
        // three places and is checked in none.
        ("legacy PDB", "Sources/GAWPData/PDBReader.swift", "enum PDBReader"),
        ("path traced", "Sources/GAWPRender/RayTracedTierC.swift", "func trace"),
        ("Air-Gap Mode", "Sources/GAWPApp/GAWPApp.swift", "airGapped"),
        ("ledger", "Sources/GAWPData/Egress.swift", "EgressLedger"),
    ]

    @Test("every claim in the description is backed by code")
    func claimsAreBacked() throws {
        let listing = try Self.read("resources/appstore/description.txt")
        #expect(!listing.isEmpty, "the description file is empty")
        var unbacked: [String] = []
        for c in Self.claims where listing.contains(c.phrase) {
            let code = (try? Self.read(c.file)) ?? ""
            if !code.contains(c.token) {
                unbacked.append("\(c.phrase) — \(c.file) has no \(c.token)")
            }
        }
        #expect(unbacked.isEmpty,
                "the listing claims things the code does not do: \(unbacked)")
    }

    /// **THE CARTOON-SHADOWS CLAIM, BY NAME.** It survived a build because
    /// it was prose nobody re-read, and it is the one most likely to come
    /// back if the refusal is ever restored.
    @Test("the listing does not say cartoons are refused shadows")
    func cartoonShadowsClaim() throws {
        let listing = try Self.read("resources/appstore/description.txt")
        let traced = try Self.read("Sources/GAWPRender/TracedFigure.swift")
        let cartoonsTrace = traced.contains("ribbon: state.ribbon")
        if cartoonsTrace {
            #expect(!listing.contains("on a cartoon and GAWP refuses"),
                    "cartoons are traced and the listing says they are refused")
        }
    }

    /// Length is checked HERE rather than by App Store Connect, which
    /// truncates some fields silently and refuses others — neither tells you
    /// which sentence was lost.
    @Test("every field is inside its limit")
    func lengths() throws {
        for (file, limit) in [("description.txt", 4000), ("keywords.txt", 100),
                              ("promotional.txt", 170)] {
            let text = (try? Self.read("resources/appstore/\(file)"))?
                .trimmingCharacters(in: .newlines) ?? ""
            #expect(text.count <= limit,
                    "\(file) is \(text.count) characters, over \(limit)")
        }
    }

    // MARK: - numbers and hosts, the two kinds of claim that drifted

    /// **"Fourteen structures ship inside it."**
    ///
    /// On 2026-12-04 three documents each named a different number for one
    /// fact: the description said twelve, the README fourteen, and the App
    /// Review notes at Apple eleven. The app ships what is in
    /// `fixtures/cif`, and `GAWPApp.bundledSamples` counts the `.cif` files
    /// there, so that directory is the answer and everything else is a copy
    /// of it.
    ///
    /// Spelled out rather than numeric because that is how the prose reads;
    /// a reader of the store page never sees "14".
    ///
    /// **THE TABLE RUNS WELL PAST THE CURRENT COUNT ON PURPOSE.** It ended
    /// at eighteen and a nineteenth fixture failed the gate — not because
    /// the listing was wrong, which it was not, but because the test could
    /// not read the word the listing used. A guard that fails when the
    /// thing it guards is correct teaches people to edit the guard, and
    /// this one has now been edited three times for exactly that reason.
    /// `\(n)` is still the fallback, so the next number past this table
    /// gives a legible failure rather than a silent pass.
    static let spelled = [11: "Eleven", 12: "Twelve", 13: "Thirteen",
                          14: "Fourteen", 15: "Fifteen", 16: "Sixteen",
                          17: "Seventeen", 18: "Eighteen", 19: "Nineteen",
                          20: "Twenty", 21: "Twenty-one",
                          22: "Twenty-two", 23: "Twenty-three",
                          24: "Twenty-four", 25: "Twenty-five",
                          26: "Twenty-six", 27: "Twenty-seven",
                          28: "Twenty-eight", 29: "Twenty-nine",
                          30: "Thirty", 31: "Thirty-one",
                          32: "Thirty-two", 33: "Thirty-three",
                          34: "Thirty-four", 35: "Thirty-five",
                          36: "Thirty-six"]

    static var bundledCount: Int {
        let dir = root.appendingPathComponent("fixtures/cif")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        // `.cif` ONLY, matching `GAWPApp.bundledSamples`: `1ubq.bcif` is the
        // same entry in a second format and the app does not list it twice.
        return files.filter { $0.pathExtension == "cif" }.count
    }

    @Test("the structure count the store and the reviewer are told is the count that ships")
    func bundledStructureCount() throws {
        let n = Self.bundledCount
        #expect(n > 0, "no .cif files in fixtures/cif")
        let word = Self.spelled[n] ?? "\(n)"
        for file in ["description.txt", "review-notes.txt"] {
            let text = (try? Self.read("resources/appstore/\(file)")) ?? ""
            guard text.contains("structures") else { continue }
            // The sentence names a count; find whichever number word it used
            // and require it to be the right one. Searching for the RIGHT
            // word alone would pass a file that never mentions the count.
            let used = Self.spelled.values.first { text.contains("\($0) structures") }
            #expect(used != nil,
                    "\(file) talks about structures but names no count")
            #expect(used == word,
                    "\(file) says '\(used ?? "nothing") structures'; fixtures/cif holds \(n), which is '\(word)'")
        }
    }

    /// **The privacy policy says it lists every host, so it must.**
    ///
    /// `klifs.net` and `gpcrdb.org` were added to `Connector.swift` in build
    /// 60 and reached the markdown policy but not the HTML served at
    /// mdeller.com, which is the copy Apple and every user actually read.
    /// It claimed, in the same sentence, to list every host. The HTML is
    /// generated from the markdown now (`scripts/make-site.py`), and this
    /// checks the markdown against the code, so the chain holds end to end.
    @Test("the privacy policy lists every host the app can contact")
    func privacyPolicyListsEveryHost() throws {
        let connector = try Self.read("Sources/GAWPData/Connector.swift")
        let app = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        let policy = try Self.read("resources/appstore/privacy-policy.md")

        // Every `host: "..."` in the connector registry, plus the search
        // host, which lives in the app because completions are a UI concern.
        var hosts = Set<String>()
        for source in [connector, app] {
            var rest = Substring(source)
            while let r = rest.range(of: "host: \"") {
                let after = rest[r.upperBound...]
                guard let end = after.firstIndex(of: "\"") else { break }
                // THE EMPTY HOST IS THE LOCAL FILESYSTEM CONNECTOR, which
                // reaches no network at all and so belongs in no list of
                // hosts. Skipped by being empty rather than by name: any
                // future connector that contacts nothing is the same case.
                let host = String(after[..<end])
                if !host.isEmpty { hosts.insert(host) }
                rest = after[end...]
            }
        }
        hosts.insert("search.rcsb.org")

        #expect(hosts.count >= 8,
                "found only \(hosts.count) hosts; the parser has stopped finding them")
        let missing = hosts.filter { !policy.contains($0) }.sorted()
        #expect(missing.isEmpty,
                "the privacy policy does not list: \(missing.joined(separator: ", "))")
    }

    /// **THE POLICY NAMES A VERSION, AND THE VERSION WENT STALE.**
    ///
    /// Its lede reads "Applies to GAWP for macOS, version 1.62". On
    /// 2026-12-04, with build 62 at Apple, it still said 1.61 — a date and
    /// a version written by hand beside release notes that already said
    /// otherwise. Nobody owns a sentence like that, which is why it is
    /// checked rather than remembered.
    ///
    /// `release-notes.txt` is the comparison because it is the one file in
    /// the repository that names the build being shipped, in its first
    /// line, and `listing.sh` pushes it to Apple every release. The version
    /// number is not derivable from `version.sh`, which takes the build
    /// number from the environment.
    @Test("the privacy policy names the version that is shipping")
    func privacyPolicyNamesTheShippingVersion() throws {
        let notes = try Self.read("resources/appstore/release-notes.txt")
        let policy = try Self.read("resources/appstore/privacy-policy.md")

        func version(in text: String) -> String? {
            // `1.62` in "Build 62 (1.62):" and in "version 1.62." alike.
            guard let r = text.range(of: #"\b\d+\.\d+\b"#,
                                     options: .regularExpression) else { return nil }
            return String(text[r])
        }
        let shipping = version(in: notes.prefix(120).description)
        #expect(shipping != nil,
                "release-notes.txt does not name a version in its first line")

        // The POLICY'S OWN claim, not the first number anywhere in it:
        // the host table is full of numbers and one of them would pass.
        guard let lede = policy.split(separator: "\n")
            .first(where: { $0.contains("Applies to GAWP") }) else {
            Issue.record("the privacy policy has no 'Applies to GAWP' lede")
            return
        }
        let claimed = version(in: String(lede))
        #expect(claimed == shipping,
                "the privacy policy says version \(claimed ?? "none") while release-notes.txt is shipping \(shipping ?? "none")")
    }

    /// **THE WALK CAN TAKE THE VISIBLE BOX; THE APP HAS TO HAND IT OVER.**
    ///
    /// `LookAtFramingTests` proves `ViewStatements.apply` honours the
    /// padding it is given. That is half of it: the defect was that
    /// `applyCamera` never gave it one, so `look at` framed to the whole
    /// drawable while `fitVisible` framed the load to the part the panels
    /// leave. Built and not wired, which is this project's commonest
    /// defect and invisible to any test of the walk alone.
    ///
    /// A source check because the app's camera cannot run without a
    /// window. It pins the call's ARGUMENTS and not its surroundings, the
    /// smallest thing that would really change if the wiring came out.
    @Test("the app frames look at through the visible box")
    func applyCameraPassesTheVisibleBox() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("engine.visibleFrame"),
                "nothing reads the visible box any more")
        #expect(src.contains("aspect: box.aspect, padding: box.padding"),
                "applyCamera no longer hands the walk the visible box")
        // And the load still goes through the same numbers, or the two
        // framings have drifted apart again.
        #expect(src.contains("camera.frame(points: spheres, aspect: box.aspect,"),
                "fitVisible no longer frames through visibleFrame")
        // The insets arrive a frame late, so something has to re-apply.
        #expect(src.contains("chromeInsetsChanged"),
                "nothing re-frames when the chrome's insets are measured")
    }

    /// The ruler row follows the figure when a database assigns motifs.
    @Test("adopting motifs moves the ruler row, not only the figure")
    func motifAdoptionMovesTheRow() throws {
        let src = try Self.read("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("requests.sequenceColouring = .motif"),
                "adoptMotifs no longer moves the row")
        #expect(src.contains("sequenceColouringChosen"),
                "nothing records whether a person picked the colouring")
    }
}
