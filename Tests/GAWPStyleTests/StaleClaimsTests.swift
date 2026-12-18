import Testing
import Foundation
@testable import GAWPStyle

/// **A MESSAGE THAT WAS HONEST WHEN WRITTEN AND IS NOW FALSE.**
///
/// This happened three times in one week, each time in a sentence a user
/// reads and believes:
///
/// - The rail said **"lasso: not built"** and **"measure: not built on the
///   rail"** after both were wired to gestures. A tester reads that and
///   stops trying.
/// - `launch-check.sh` said **"LOG OUT AND BACK IN, or reboot"** for a wedge
///   that `pkill -9 -f secinitd` clears in under a second.
/// - The CLI's spin notice said **"the Timeline workspace is post-v1
///   (BUILD.md §4)"** after trajectories landed and the Timeline existed.
///
/// All three were true when written. None was caught by a test, because a
/// message is not a behaviour and nothing compares prose against the code it
/// describes.
///
/// So the features below are ones that ARE built, and no user-facing string
/// may say otherwise. This is deliberately a LIST rather than a clever
/// inference: a list is checked by reading it, and the failure mode here is
/// precisely a claim nobody re-read.
@Suite("nothing built is described as unbuilt")
struct StaleClaimsTests {

    /// Sources a user's eyes reach: both binaries' messages, and the scripts
    /// that print diagnostics.
    static func userFacingText() throws -> [(String, String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var out: [(String, String)] = []
        for rel in ["Sources/GAWPApp/GAWPApp.swift",
                    "Sources/gawp-cli/ExecuteScript.swift",
                    "Sources/gawp-cli/main.swift",
                    "Sources/GAWPStyle/UnappliedStatements.swift",
                    "scripts/launch-check.sh"] {
            if let t = try? String(contentsOf: root.appendingPathComponent(rel),
                                   encoding: .utf8) {
                out.append((rel, t))
            }
        }
        return out
    }

    /// Phrases that would be false, paired with what makes them false.
    static let forbidden: [(phrase: String, because: String)] = [
        ("lasso: not built", "the lasso is wired to a drag gesture"),
        ("measure: not built", "measure is wired to two picks"),
        ("Timeline workspace is post-v1", "the Timeline exists and loads DCD trajectories"),
        ("LOG OUT AND BACK IN", "pkill -9 -f secinitd clears the wedge in under a second"),
        ("ChimeraX is not", "ChimeraXReader exists"),
        ("the script cannot say its ground",
         "`colour the background in black` sets it, and the exported corner pixels differ"),
    ]

    @Test("no user-facing message claims a built feature is missing")
    func noStaleClaims() throws {
        var found: [String] = []
        for (name, text) in try Self.userFacingText() {
            let lines = text.components(separatedBy: "\n")
            for f in Self.forbidden {
                // **A COMMENT IS DOCUMENTATION, NOT A MESSAGE.** Recording
                // why a wording changed is the fix working; the bug is a
                // claim a user READS. So only a line that is not a comment
                // counts.
                //
                // The first version of this test checked for a quote mark
                // immediately before the phrase, and flagged this very
                // file's own history note -- because the phrase there spans
                // a line break. A detector that cannot tell its own
                // documentation from a defect reports the wrong thing with
                // perfect confidence.
                // **AND A MESSAGE IS NOT A LINE.**
                //
                // This matched line by line, and a Swift message long
                // enough to be worth checking is written as `"…" + "…"`
                // across several. The `--ground` refusal of 2026-11-24 read
                // `"…and the script cannot say its " + "ground. Journals
                // want white…"`, so the claim a reader sees in one sentence
                // existed in the source as two fragments and no phrase
                // spanning the join could ever be found.
                //
                // It was added to `forbidden` on 2026-12-18 with the old
                // message still in the tree, and PASSED — a guard that
                // could not fail, added to the very suite that exists
                // because nobody re-reads. The control is what said so.
                //
                // So non-comment lines are glued back into the message a
                // user reads before matching: the `" + "` seam between
                // adjacent literals is removed, which is exactly the join
                // the compiler performs. Comments are still dropped first,
                // which is what keeps this file's own history note above
                // from reporting itself.
                let message = lines
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.hasPrefix("//") && !$0.hasPrefix("#")
                              && !$0.hasPrefix("*") }
                    .joined(separator: "\n")
                    .replacingOccurrences(of: "\" +\n+ \"", with: "")
                    .replacingOccurrences(of: "\"\n+ \"", with: "")
                    .replacingOccurrences(of: "\" + \"", with: "")
                if message.contains(f.phrase) {
                    found.append("\(name): \"\(f.phrase)\" — \(f.because)")
                }
            }
        }
        #expect(found.isEmpty,
                "these messages tell the user something is unbuilt that is built: \(found)")
    }

    /// The companion: the three that WERE stale must still be recorded
    /// somewhere, so the next person meets the history rather than the
    /// surprise.
    @Test("the three stale messages are documented where they happened")
    func historyIsKept() throws {
        let texts = try Self.userFacingText()
        let all = texts.map(\.1).joined(separator: "\n")
        #expect(all.contains("lasso: not built"),
                "the rail's stale note is no longer recorded anywhere")
        #expect(all.contains("post-v1"),
                "the Timeline claim's history is no longer recorded")
    }
}
