import Foundation
import GAWPGrammar

/// **A SCRIPT THAT RUNS ANOTHER SCRIPT**, 2027-01-01.
///
/// `load 1atp.pml` — which is also PyMOL's `@1atp.pml`, ChimeraX's `open
/// 1atp.cxc` and the English `run the script 1atp.pml` — was handed to
/// the structure reader and came back NOT FOUND, whether the file was
/// there or not. The app could open each of these formats from the File
/// menu and no sentence could.
///
/// **THE FILE'S STATEMENTS TAKE THE LINE'S PLACE, IN THE TEXT, BEFORE
/// ANYTHING RUNS.** Not a statement that reads a file when it is
/// reached, for two reasons:
///
/// 1. §1 makes the script the state, and §7 puts the script inside the
///    figure. A figure whose script says "and whatever was in that other
///    file on the day" cannot be rebuilt from itself. Expanded, it can.
/// 2. Both binaries make several passes over a script before drawing —
///    the structure-changing statements are replayed from the file, the
///    scene resolves against the final structure — and a statement that
///    produced more statements halfway through one pass would be seen by
///    that pass only. Text in, text out, and every pass sees one script.
///
/// One function, which `gawp-cli run` and the app's replay both call, so
/// the two cannot disagree about what a line that names a script means.
public enum ScriptInclusion {

    /// The extensions that are a script and not a structure.
    public static let extensions: [String] =
        ["gawp"] + PymolReader.readableExtensions
        + ChimeraXReader.readableExtensions

    /// The file a statement asks to be run, when it asks that.
    public static func scriptNamed(by statement: Statement) -> String? {
        guard statement.verb == .load,
              let said = statement.object?.text else { return nil }
        let name = said.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        let ext = (name as NSString).pathExtension.lowercased()
        return extensions.contains(ext) ? name : nil
    }

    /// What one file contributed.
    public struct Included: Equatable, Sendable {
        public let name: String
        /// `GAWP`, `PyMOL` or `ChimeraX`.
        public let language: String
        public let statements: Int
        /// The lines of another viewer's script that were not translated,
        /// each with its reason, as the reader gives them.
        public let skipped: [String]

        /// One line for a report.
        public var describing: String {
            let n = "\(statements) statement\(statements == 1 ? "" : "s")"
            let from = language == "GAWP"
                ? "from a GAWP script" : "translated from \(language)"
            let lost = skipped.isEmpty ? ""
                : ", \(skipped.count) line\(skipped.count == 1 ? "" : "s") "
                    + "not translated"
            return "\(name): \(n) \(from), run in its place\(lost)"
        }
    }

    public struct Result: Equatable, Sendable {
        public let text: String
        /// In the order met, inner files after the file that named them.
        public let included: [Included]
        /// Named and not found. The line is left as it was, so the run
        /// reports it where it stands.
        public let missing: [String]
    }

    public enum Failure: Error, CustomStringConvertible, Equatable {
        /// `a.gawp` runs `b.gawp` runs `a.gawp`.
        case runsItself([String])
        case unreadable(String, String)

        public var description: String {
            switch self {
            case .runsItself(let chain):
                return "\(chain.joined(separator: " runs ")), which would "
                    + "never end"
            case .unreadable(let name, let why):
                return "\(name) could not be read as a script: \(why)"
            }
        }
    }

    /// A file found by name: its text, and what to call it when asking
    /// whether it is already being run — a full path, so two names for
    /// one file are one file.
    public typealias Reader = (_ name: String, _ from: String?)
        -> (text: String, key: String)?

    /// `text` with every line that names a script replaced by that
    /// script's statements.
    ///
    /// - `key`: what `text` itself is called, so a script that names
    ///   itself is caught on the first line and not the second lap.
    public static func expand(_ text: String, key: String? = nil,
                              read: Reader) throws -> Result {
        var included: [Included] = []
        var missing: [String] = []
        let out = try expand(text, chain: key.map { [$0] } ?? [],
                             read: read, &included, &missing)
        return Result(text: out, included: included, missing: missing)
    }

    private static func expand(_ text: String, chain: [String],
                               read: Reader,
                               _ included: inout [Included],
                               _ missing: inout [String]) throws -> String {
        let raw = text.components(separatedBy: "\n")
        var out: [String] = []
        for (n, line) in raw.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // A comment, a blank, a continuation or a frozen binding is
            // not a statement's first line. And a line whose NEXT line
            // continues it is left whole for `Script.parse`.
            let indented = line.first == " " || line.first == "\t"
            let continued = n + 1 < raw.count
                && (raw[n + 1].first == " " || raw[n + 1].first == "\t")
                && !raw[n + 1].trimmingCharacters(in: .whitespaces).isEmpty
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !indented,
                  !continued,
                  let sts = try? Canon.parseAll(trimmed), sts.count == 1,
                  let name = scriptNamed(by: sts[0]) else {
                out.append(line)
                continue
            }
            guard let found = read(name, chain.last) else {
                missing.append(name)
                out.append(line)
                continue
            }
            guard !chain.contains(found.key) else {
                throw Failure.runsItself(
                    (chain + [found.key]).map {
                        ($0 as NSString).lastPathComponent
                    })
            }
            let ext = (name as NSString).pathExtension.lowercased()
            let language: String
            let body: String
            var skipped: [String] = []
            do {
                if PymolReader.readableExtensions.contains(ext) {
                    let r = try GAWPMigrate.fromPymol(found.text)
                    (language, body, skipped) = ("PyMOL", r.script, r.skipped)
                } else if ChimeraXReader.readableExtensions.contains(ext) {
                    let r = try GAWPMigrate.fromChimeraX(found.text)
                    (language, body, skipped) = ("ChimeraX", r.script,
                                                 r.skipped)
                } else {
                    (language, body) = ("GAWP", found.text)
                }
            } catch {
                throw Failure.unreadable(name, "\(error)")
            }
            // Its own inclusions, before it is counted: the count is of
            // what runs.
            let slot = included.count
            included.append(Included(name: name, language: language,
                                     statements: 0, skipped: skipped))
            let inner = try expand(body, chain: chain + [found.key],
                                   read: read, &included, &missing)
            let count: Int
            do {
                count = try Script.parse(inner).statements.count
            } catch {
                throw Failure.unreadable(name, "\(error)")
            }
            included[slot] = Included(name: name, language: language,
                                      statements: count, skipped: skipped)
            out.append("# \(included[slot].describing)")
            for s in skipped { out.append("# not translated: \(s)") }
            var lines = inner.components(separatedBy: "\n")
            while lines.last == "" { lines.removeLast() }
            out.append(contentsOf: lines)
            out.append("# end of \(name)")
        }
        return out.joined(separator: "\n")
    }

    /// The reader both binaries use: beside the script that named it,
    /// then each root, then the fixture directories under each.
    public static func reader(roots: [URL]) -> Reader {
        { name, from in
            let fm = FileManager.default
            let typed = (name as NSString).expandingTildeInPath
            var candidates: [URL] = []
            if typed.hasPrefix("/") {
                candidates.append(URL(fileURLWithPath: typed))
            } else {
                if let from {
                    candidates.append(URL(fileURLWithPath: from)
                        .deletingLastPathComponent()
                        .appendingPathComponent(typed))
                }
                let ext = (name as NSString).pathExtension.lowercased()
                for root in roots {
                    for sub in ["", "fixtures", "fixtures/scripts",
                                "fixtures/\(ext)"] {
                        candidates.append(root.appendingPathComponent(sub)
                            .appendingPathComponent(typed))
                    }
                }
            }
            for url in candidates where fm.fileExists(atPath: url.path) {
                guard let text = try? String(contentsOf: url,
                                             encoding: .utf8)
                else { continue }
                return (text, url.standardizedFileURL.path)
            }
            return nil
        }
    }
}
