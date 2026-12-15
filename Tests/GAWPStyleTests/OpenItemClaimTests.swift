import Testing
import Foundation

/// **PROSE DOES NOT NOTICE WHEN IT STOPS BEING TRUE.**
///
/// `BUILD.md` §4 says that about itself, in the entry explaining why its
/// own closed-item list had gone stale. On 2026-12-15 three of the five
/// items in that list were found DONE and still written as open, inside
/// one afternoon:
///
/// - item 2, the B-factor button, built with its legend and its strip;
/// - item 3, the Ramachandran plot, ruled on by Marc at 10:56 and shipped
///   in `599bb01`, while the entry went on saying *"nothing moves until
///   that is answered"*;
/// - item 5, the sequence ruler, satisfied by the `outlined:` track.
///
/// Three in one day makes the LIST the defect rather than any entry, and
/// §4's own answer to that — written about the control-grammar table — is
/// *"THE TABLE IS NOT THE DELIVERABLE, THE TEST THAT REGENERATES IT IS."*
///
/// **What can actually be tested is a claim of ABSENCE.** "This is done"
/// is a judgement no test can make. "There is still no `.xtc` reader" and
/// "five sheets ship, ten of fifteen remain" are falsifiable by looking,
/// and they are the two claims §4 has left. So these go red on the build
/// that makes them false, which is the build whose author is in a
/// position to fix the sentence.
///
/// This is deliberately NOT a reader of §4's prose shape. A test that
/// parsed the list's formatting would be the ninth source-reading proxy
/// in this repository to fail on a correct change — see
/// `SequenceSearchWiringTests`. It anchors on the two claims by their
/// content and says, when it fails, which line to edit.
@Suite("BUILD.md's claims of absence")
struct OpenItemClaimTests {

    static func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// `BUILD.md` §4: *"There is still no `.xtc` reader."*
    ///
    /// `DCDReader` exists and is wired, so the Timeline does run over MD;
    /// the gap is one format. The day someone writes `XTCReader`, this
    /// fails and the sentence gets corrected in the same commit.
    @Test("there is still no .xtc reader, as §4 says")
    func noXTCReader() throws {
        let root = Self.repoRoot()
        let build = try String(
            contentsOf: root.appendingPathComponent("BUILD.md"),
            encoding: .utf8)
        guard build.contains("There is still no `.xtc` reader") else {
            // The claim was edited. That is fine — but then this test is
            // about nothing and should go with it.
            let gone = "BUILD.md no longer claims there is no .xtc "
                + "reader; delete this test or restate it"
            Issue.record("\(gone)")
            return
        }
        let sources = root.appendingPathComponent("Sources")
        var found: [String] = []
        if let walk = FileManager.default.enumerator(
            at: sources, includingPropertiesForKeys: nil) {
            for case let f as URL in walk where f.pathExtension == "swift" {
                guard let t = try? String(contentsOf: f, encoding: .utf8)
                else { continue }
                if t.contains("struct XTCReader")
                    || t.contains("class XTCReader")
                    || t.contains("enum XTCReader") {
                    found.append(f.lastPathComponent)
                }
            }
        }
        let why = "an .xtc reader exists in \(found) — BUILD.md §4 still "
            + "says \"There is still no `.xtc` reader\" and \"The one "
            + "still open\" names it; correct both"
        #expect(found.isEmpty, "\(why)")
    }

    /// `BUILD.md` §4: *"Five sheets ship: `cut`, `elora`, `ink`, `press`,
    /// `wash`. Ten of the fifteen remain."*
    ///
    /// A COUNT in prose is the kind of claim that drifts silently: adding
    /// a sixth sheet is a satisfying commit and editing a sentence in
    /// another file is not. Both halves are checked, because five that
    /// ship and ten that remain only add to fifteen while both are right.
    @Test("the painter sheets on disk are the ones §4 counts")
    func painterSheetCount() throws {
        let root = Self.repoRoot()
        let build = try String(
            contentsOf: root.appendingPathComponent("BUILD.md"),
            encoding: .utf8)
        guard build.contains("Ten of the fifteen remain") else {
            let gone = "BUILD.md no longer counts the painter sheets; "
                + "delete this test or restate it"
            Issue.record("\(gone)")
            return
        }
        let dir = root.appendingPathComponent("styles")
        let sheets = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(5)) }
            .sorted()
        let named = ["cut", "elora", "ink", "press", "wash"]
        let why = "styles/ holds \(sheets) — BUILD.md §4 names \(named) "
            + "and says \"Ten of the fifteen remain\"; a sheet was added "
            + "or removed and the sentence was not told"
        #expect(sheets == named, "\(why)")
        // And the arithmetic the sentence asserts.
        #expect(sheets.count + 10 == 15,
                "\(sheets.count) ship and ten remain, which is not fifteen")
    }
}
