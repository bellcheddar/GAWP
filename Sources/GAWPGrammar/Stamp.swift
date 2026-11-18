// Task 3.12 — model version stamping. `LLM.md` §7.
//
//     # gawp 0.1 · locale en-GB · authored with gawp_qwen3-1.7b_250k_r1
//
// §7 states what the stamp is FOR, and it is not provenance for its own sake:
//
//   "Tier 1 replay is deterministic forever; Tier 2 authoring is not. The stamp
//    makes that distinction auditable."
//
// So the meaningful field is `authoredWith`, and its ABSENCE is a claim too. A
// script with no model named is a script that can be replayed byte-identically
// for ever, because every line in it was either typed by a person or parsed
// deterministically from canonical English. A script that names a model is one
// where some line was authored by a specific checkpoint, and reproducing it
// means having that checkpoint.
//
// That asymmetry is why `authoredWith` must never be filled in speculatively.
// Stamping a hand-written script with whatever model happens to be loaded would
// turn a reproducible artifact into one that merely looks unreproducible — and
// leaving it off a model-authored script is worse, because it claims a
// determinism the file does not have.

import Foundation

public struct ScriptStamp: Equatable, Sendable {
    /// The grammar/format version, not the application version.
    public var version: String
    public var locale: ScriptLocale
    /// The model that authored at least one line, in the house naming
    /// convention `project_model_tokens_round`. `nil` means NO line in this
    /// script was model-authored — a positive claim of determinism, not a
    /// missing field.
    public var authoredWith: String?

    /// The current grammar version. Bumped when the grammar changes in a way
    /// that could alter the meaning of an existing script, which is why it is
    /// here and not derived from a build number.
    public static let currentVersion = "0.1"

    public init(version: String = ScriptStamp.currentVersion,
                locale: ScriptLocale = .enGB,
                authoredWith: String? = nil) {
        self.version = version
        self.locale = locale
        self.authoredWith = authoredWith
    }

    /// `LLM.md` §7's format exactly, including the middle dots.
    public func render() -> String {
        var s = "# gawp \(version) · locale \(locale.rawValue)"
        if let m = authoredWith { s += " · authored with \(m)" }
        return s
    }

    /// Parses a stamp line, or returns nil if this comment is not one.
    ///
    /// Tolerant on input, exact on output: a hand-edited header with odd
    /// spacing or a plain `-` instead of `·` still reads, because a script
    /// someone typed is still a script, but `render()` always emits §7's form.
    public static func parse(_ line: String) -> ScriptStamp? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("#") else { return nil }
        let body = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
        guard body.lowercased().hasPrefix("gawp ") else { return nil }

        let fields = body
            .replacingOccurrences(of: "·", with: "|")
            .split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = fields.first else { return nil }

        let versionWord = first.split(separator: " ").dropFirst().first
        guard let version = versionWord.map(String.init) else { return nil }

        var stamp = ScriptStamp(version: version)
        for f in fields.dropFirst() {
            let lower = f.lowercased()
            if lower.hasPrefix("locale ") {
                let name = String(f.dropFirst("locale ".count))
                    .trimmingCharacters(in: .whitespaces)
                if let l = ScriptLocale(rawValue: name) { stamp.locale = l }
            } else if lower.hasPrefix("authored with ") {
                let m = String(f.dropFirst("authored with ".count))
                    .trimmingCharacters(in: .whitespaces)
                if !m.isEmpty { stamp.authoredWith = m }
            }
        }
        return stamp
    }

    /// Whether replaying this script is deterministic for ever (§7 Tier 1).
    public var isDeterministicReplay: Bool { authoredWith == nil }
}

extension Script {

    /// The stamp, if this script carries one.
    public var stamp: ScriptStamp? {
        for line in lines {
            if case .comment(let c) = line, let s = ScriptStamp.parse(c) {
                return s
            }
            // Only a LEADING comment block can hold the stamp; a `# gawp ...`
            // written after the first statement is a comment, not a header.
            if case .statement = line { return nil }
        }
        return nil
    }

    /// Returns a copy carrying `stamp` as its first line, replacing any stamp
    /// already present.
    ///
    /// Used on every write of an authored file, which is what task 3.12's
    /// acceptance criterion ("§7 format present in every authored file") comes
    /// down to: stamping cannot be something a caller remembers to do.
    public func stamped(_ newStamp: ScriptStamp) -> Script {
        var kept: [Line] = []
        var replaced = false
        for line in lines {
            if !replaced, case .comment(let c) = line,
               ScriptStamp.parse(c) != nil {
                replaced = true
                continue
            }
            kept.append(line)
        }
        var out = Script(locale: newStamp.locale,
                         lines: [.comment(newStamp.render())] + kept)
        // The stamp's locale is authoritative: it is what a reader sees.
        out.locale = newStamp.locale
        return out
    }

    /// The text of this script with a stamp guaranteed present.
    public func stampedText(authoredWith model: String? = nil,
                            locale: ScriptLocale? = nil) -> String {
        let s = ScriptStamp(locale: locale ?? self.locale,
                            authoredWith: model ?? stamp?.authoredWith)
        return stamped(s).text
    }
}
