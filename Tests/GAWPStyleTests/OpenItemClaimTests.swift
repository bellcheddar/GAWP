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
/// "five sheets ship and five is the set" are falsifiable by looking, and
/// they are the two claims §4 has left — both of them, since 2026-12-15,
/// decisions rather than gaps: XTC declined in `DCDReader.swift` and the
/// painter sheets closed at five by Marc. A decision is exactly the kind
/// of claim that rots quietly, because the next person to add an
/// `XTCReader` or a sixth sheet has no reason to read §4 first. So these
/// go red on the build that makes them false, which is the build whose
/// author is in a position to fix the sentence.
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

    /// `BUILD.md` §4, as it reads after Marc's ruling of 2026-12-15:
    /// *"five sheets ship and five is the set."*
    ///
    /// **THE CLAIM CHANGED SHAPE, SO THIS TEST DID TOO.** Until tonight §4
    /// said *"Ten of the fifteen remain"* and this asserted the
    /// arithmetic of that sentence. The answer `stop-at-five` retires the
    /// fifteen: there is no remainder to count, and a test still checking
    /// `5 + 10 == 15` would be holding the repository to a plan that was
    /// cancelled. What is left is a SET claim, which is the stronger one —
    /// these five and no others.
    ///
    /// A count in prose is the kind of claim that drifts silently: adding
    /// a sixth sheet is a satisfying commit and editing a sentence in
    /// another file is not. A sixth sheet now makes §4 false, so it has to
    /// make this red.
    @Test("the painter sheets on disk are the set §4 closed on")
    func painterSheetCount() throws {
        let root = Self.repoRoot()
        let build = try String(
            contentsOf: root.appendingPathComponent("BUILD.md"),
            encoding: .utf8)
        guard build.contains("five sheets ship and five is the set") else {
            let gone = "BUILD.md no longer closes the painter sheets at "
                + "five; delete this test or restate it"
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
            + "and says five is the SET, not the first five of fifteen; a "
            + "sheet was added or removed and the sentence was not told"
        #expect(sheets == named, "\(why)")
        // The set claim, stated as a count as well, because `==` above
        // would also pass a `named` someone had edited to match disk.
        #expect(sheets.count == 5,
                "\(sheets.count) sheets ship where §4 closed on five")
    }
}
