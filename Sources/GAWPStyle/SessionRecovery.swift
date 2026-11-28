// SessionRecovery.swift — the script survives a crash, because nothing else can.
//
// **`V1_3.md` §3, RECORDED AND STILL TRUE UNTIL TONIGHT:** *"⌘S writes a file.
// Nothing auto-saves, and a crash loses the session — the script is in the
// window and nowhere else until somebody presses ⌘S."* Of everything left on
// that list this was the only item that loses a user's work rather than
// failing to help them, which is why it is the one built first.
//
// **§1 MAKES IT AS SMALL AS IT COULD BE.** The script is the state, so a
// recovery file is the script: no new format, no second record that could
// disagree with the first, and a file `gawp-cli` and the app already read. A
// recovered session is an opened script.
//
// **WHERE IT GOES, which `saveSession`'s own comment got half right.** That
// comment explains the save panel — "a sandboxed app has no writable place of
// its own… A session written into the container's caches would be invisible to
// them and deleted by the system when space ran short" — and that is true of
// **Caches**. The container also has **Application Support**, which the
// sandbox lets GAWP write without any user interaction and which the system
// does not purge. So this is possible where that comment implies it is not,
// and the save panel is still right for a session the user is KEEPING: this
// file is for the one they have not saved yet.
//
// **IT LIVES IN `GAWPStyle` SO IT CAN BE TESTED**, for the same reason
// `UnappliedStatements` does: neither `GAWPApp` nor `gawp-cli` can be imported
// by a test bundle. The app supplies the directory; every rule about what gets
// written, what comes back, and when the file is removed is here and under
// test against a temporary directory.
import Foundation
import GAWPGrammar

public enum SessionRecovery {

    /// The file, inside a `GAWP` folder of whatever base the caller gives.
    ///
    /// A folder rather than a bare file, because Application Support is
    /// shared with anything else the container holds and a loose
    /// `recovered.gawp` in it is litter.
    public static func fileURL(in base: URL) -> URL {
        base.appendingPathComponent("GAWP", isDirectory: true)
            .appendingPathComponent("recovered.gawp")
    }

    /// **WRITES THE SCRIPT, OR REMOVES THE FILE WHEN THERE IS NO SCRIPT.**
    ///
    /// An empty script means an empty window, and leaving yesterday's file
    /// behind would offer to recover a session the user has already closed —
    /// a recovery prompt for work that is not missing is how a safety net
    /// becomes noise.
    ///
    /// The text is `Script.text`, not the lines joined by hand: §11's format
    /// carries a header, continuation lines and indented `->` bindings, and a
    /// second writer of it is a second thing to get wrong. A line that will
    /// not parse is dropped rather than failing the write — a recovery file
    /// is best-effort by definition, and a window holding one bad line should
    /// still have the other twenty recoverable.
    @discardableResult
    public static func write(_ lines: [String], in base: URL) -> Bool {
        let url = fileURL(in: base)
        let statements = lines.compactMap { try? Canon.parse($0) }
        guard !statements.isEmpty else {
            clear(in: base)
            return false
        }
        // **THE SAME TWO LINES `saveSession` USES**, deliberately: joining
        // the statements and letting `Script.parse` produce the text means
        // one writer of §11's format, not two. Its own comment says why —
        // "the app joining lines with newlines would be a second writer of
        // a format `Script.text` already owns, which is how two readers of
        // the same file come to disagree about it."
        let joined = statements.map { $0.render() }.joined(separator: "\n")
        let canonical = (try? Script.parse(joined))?.text ?? joined
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try (canonical + "\n").write(to: url, atomically: true,
                                         encoding: .utf8)
            return true
        } catch {
            // **SILENT, AND THAT IS THE ONE PLACE IT IS RIGHT.** This runs
            // after every statement a user types. A badge on each one
            // because the disk is full would bury the figure under the
            // warning, and the user has lost nothing they had: the script is
            // still in the window, and ⌘S still works and still reports.
            return false
        }
    }

    /// The statements of a recovered session, or nil when there is nothing
    /// to recover.
    ///
    /// Nil rather than an empty array for an unreadable or unparseable file,
    /// so a caller cannot mistake "nothing was lost" for "something was lost
    /// and could not be read".
    public static func read(in base: URL) -> [String]? {
        let url = fileURL(in: base)
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let script = try? Script.parse(text),
              !script.statements.isEmpty else { return nil }
        return script.statements.map { $0.render() }
    }

    /// Removes the file. Called when a session is saved deliberately and
    /// after a recovery is accepted: in both cases the work is no longer
    /// missing, and a stale file would offer it again.
    public static func clear(in base: URL) {
        try? FileManager.default.removeItem(at: fileURL(in: base))
    }

    /// **WHAT THE USER IS TOLD, from the file rather than from a guess.**
    ///
    /// Names the structure and the number of statements, because "a session
    /// was recovered" is not information: the question anyone has is whether
    /// it is the session they care about.
    public static func describe(_ lines: [String]) -> String {
        let loaded = lines.compactMap { line -> String? in
            guard let st = try? Canon.parse(line), st.verb == .load
            else { return nil }
            return st.object?.text
        }
        let what = loaded.isEmpty ? "no structure" : loaded.joined(separator: ", ")
        return "\(lines.count) statement(s), \(what)"
    }
}
